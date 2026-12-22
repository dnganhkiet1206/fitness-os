public import Foundation
public import Observation

extension WorkoutSessionRecord {
  /// `kind` của hàng outbox — cùng tên với hàng đợi bền của baseline
  /// (`offline-write.ts`, `kind: 'workout'`).
  public static let outboxKind = "workout"
  /// Bản ghi lại toàn bộ hàng sau khi nối thêm / gỡ set (#296, #398): upsert
  /// GHI ĐÈ theo `id` buổi. Id hàng outbox là `"<buổi>@r<n>"`, `n` đếm bền trong
  /// `DayState.loggedRevision` — bản ghi bền cùng giao dịch với số đếm, nên phát
  /// lại không nhân đôi, và hai bản khác nhau không bao giờ trùng id.
  public static let revisionKind = "workout-revision"
  /// Gỡ set CUỐI CÙNG của buổi: xoá cả hàng (`use-fitness-data.ts:746`). Payload
  /// chỉ có `id`; id hàng outbox cùng dạng `"<buổi>@r<n>"`.
  public static let deleteKind = "workout-delete"
}

/// Application layer of a workout day: the UI calls this, this calls the domain (`WorkoutDay`) and the
/// store (`WorkoutStore`).
///
/// Tầng ứng dụng của màn tập một ngày: UI gọi vào đây, đây gọi domain
/// (`WorkoutDay`, `WorkoutSessionRecord`) và cổng lưu (`WorkoutStore`). Không
/// UI, không mạng — build và test trên Linux.
///
/// ── luật ghi ──
///
/// Mỗi thao tác đổi trạng thái trên bộ nhớ NGAY (màn phản hồi tức thì), rồi
/// ghi bản chụp xuống máy qua một chuỗi ghi TUẦN TỰ. Hàm trả về khi bản chụp
/// ấy đã bền; `unsaved` nói thật khi ghi máy hỏng. Tuần tự là bắt buộc chứ
/// không phải cho gọn: hai bản chụp hạ cánh sai thứ tự thì bản cũ đè bản mới —
/// và nếu bản cũ đè lên lần chốt buổi thì ngày "chưa chốt" trở lại, nút Chốt
/// sáng lại, và lần bấm sau là một buổi thứ hai.
///
/// ── chốt buổi ──
///
/// kiểm → dựng bản ghi → MỘT giao dịch ghi (hàng outbox + ngày đã chốt) → trả
/// tổng kết. Không đợi mạng: gửi lên server là việc của vòng sync. Id buổi sinh
/// MỘT lần và giữ qua các lần thử lại, nên bấm hai lần, ghi hỏng rồi bấm lại,
/// hay app chết giữa chừng rồi bấm lại đều không thể thành hai buổi.
///
/// ── chưa làm ở bản này (baseline có) ──
///
/// Nối thêm set vào buổi đã chốt (`appending`, `useAppendToSession`): baseline
/// chỉ cho nối khi online vì phải đọc hàng hiện tại. Ở đây ngày đã chốt là chỉ
/// đọc. Kỷ lục cá nhân: luôn `false`, như đường offline của baseline (WS-10).
@MainActor @Observable
public final class WorkoutSessionController {
  public struct Plan: Sendable, Hashable {
    /// Khoá ngày của buổi không theo template nào.
    public static let adHocKey = "adhoc"

    public let date: LocalDate
    /// Id hàng `workout_templates`, hoặc `nil` cho buổi tự do. Đây là KHOÁ
    /// NGOẠI trên server (`workout_sessions.template_id`): id bịa là 23503,
    /// lỗi vĩnh viễn — buổi tập vào `dead`. Không có template thật thì để nil,
    /// như sheet ghi tự do của baseline.
    public let templateId: String?
    public let templateName: String
    public let rows: [PlannedSet]

    public init(date: LocalDate, templateId: String?, templateName: String, rows: [PlannedSet]) {
      self.date = date
      self.templateId = templateId
      self.templateName = templateName
      self.rows = rows
    }
  }

  public enum Phase: Sendable, Hashable {
    /// Đang đọc điểm quay lại từ máy.
    case loading
    /// Chưa tick set nào.
    case idle
    /// Đã tick ít nhất một set, chưa chốt. Đang nghỉ hay không là việc của
    /// `RestTimerController` — một nguồn sự thật cho quãng nghỉ (#227 H5).
    case active
    case finished(sessionId: String)
  }

  public enum FinishRefusal: Error, Sendable, Hashable {
    case loading
    /// Đang có một lần chốt chạy — lần bấm thứ hai không làm gì.
    case inProgress
    /// Ngày trong tương lai: tick được, ghi thì chờ tới ngày (baseline `future`).
    case futureDay
    case nothingDone
    /// Ngày đã chốt từ trước (mở lại app sau khi chốt) — không có tổng kết
    /// trong bộ nhớ để trả lại.
    case alreadyLogged(sessionId: String)
    /// Server đã có buổi của ngày này (ghi từ app RN, máy khác) — baseline
    /// `logged = sessions.length > 0` cũng tắt nút Chốt (`day-plan.tsx:1297`).
    case loggedElsewhere
    /// Nối thêm: không có hàng mới nào, hoặc có hàng chưa đủ (`pendingReady`).
    case nothingToAppend
    /// Giao dịch ghi máy hỏng: KHÔNG có gì được ghi, bấm lại là an toàn và
    /// dùng lại đúng id cũ.
    case storage(LocalWriteError)
  }

  /// Bỏ tick một set ĐÃ nằm trong buổi đã chốt (#398) — hoàn tác được trong
  /// `undoWindowMillis`.
  public struct Removal: Sendable, Hashable {
    public let key: String
    public let sessionId: String
    public let expiresAt: EpochMillis
    /// Đó là set cuối cùng: cả hàng buổi bị xoá (hoàn tác dựng lại nó).
    public let deletedSession: Bool
  }

  public enum RemoveRefusal: Error, Sendable, Hashable {
    case loading
    /// Đang có một lần ghi buổi (chốt / nối / gỡ / hoàn tác) chạy — chặn ở cửa
    /// như baseline (`cutSet.isPending`, `day-plan.tsx:1181`).
    case inProgress
    /// Hàng không nằm trong buổi đã chốt — không có gì để gỡ.
    case notLogged
    /// Buổi ghi từ máy khác: không có bản đầy đủ của hàng để ghi lại.
    case loggedElsewhere
    /// Hết cửa sổ hoàn tác, hoặc buổi đã đổi từ lúc gỡ.
    case expired
    case storage(LocalWriteError)
  }

  /// Cửa sổ hoàn tác: `ACTION_HIDE_MS` của baseline (`day-plan.tsx:1236`).
  public static let undoWindowMillis: Int64 = 8_000

  /// What this day is trained with. Changes only while loading, when the saved day was started on an earlier version of
  /// the template (`DayState.planned`).
  public private(set) var plan: Plan
  public let userId: String
  public private(set) var progress = DayProgress()
  public private(set) var loggedSessionId: String?
  /// Các hàng đã nằm trong buổi đã chốt (#296).
  public private(set) var loggedKeys: Set<String> = []
  private var loggedAt: EpochMillis?
  private var loggedPR = false
  private var loggedRevision = 0
  private var loggedRpe: Int?
  private var loggedRpeSource = "unknown"
  public private(set) var loaded = false
  /// Lần đọc gần nhất từ máy hỏng (lỗi SQLite, không phải "chưa có gì"). Màn
  /// hình nói "Không đọc được buổi đã lưu" và cho thử lại; mọi thao tác ghi bị
  /// từ chối cho tới khi đọc được.
  public private(set) var loadFailed = false
  /// Template của buổi đã bị xoá khi buổi còn mở (#401). Buổi vẫn tập / chốt /
  /// nối thêm bình thường, nhưng hàng ghi lên KHÔNG trỏ vào nó nữa.
  ///
  /// RN BUG FOUND: xoá template (`templates.tsx`) trong lúc màn ngày tập của
  /// nó còn mở, rồi chốt → `insert workout_sessions` mang `template_id` của
  /// hàng đã mất → 23503 (FK) / RLS "Session points at own template" → lỗi
  /// vĩnh viễn; bản offline vào thẳng `dead`. Mất cả buổi tập.
  /// NATIVE FIX: buổi chốt sau khi template bị xoá ghi `template_id = null` —
  /// đúng thứ server tự làm với buổi chốt TRƯỚC đó (`ON DELETE SET NULL`).
  /// (test `deletedTemplateDetachesTheOpenSession`.)
  public private(set) var templateDetached = false
  /// Lần ghi máy gần nhất hỏng: những gì trên màn CHƯA bền.
  public private(set) var unsaved: LocalWriteError?
  /// Tổng kết của lần chốt trong phiên này (màn Tổng kết của C đọc nó).
  public private(set) var summary: WorkoutSummary?
  private var finishing = false
  /// Id của lần chốt chưa thành — giữ để lần thử lại không sinh buổi mới.
  private var pendingId: String?

  private let store: any WorkoutStore
  private let clock: any WallClock
  private let timeZone: TimeZone
  private let makeId: @Sendable () -> String
  private let onRest: @MainActor (RestEvent, PlannedSet?) -> Void
  private let onEnqueued: @MainActor (OutboxEntry) -> Void
  /// The server already has THIS session (or could not say which one it has), so finishing here would log it twice.
  /// Another workout on the same day (an Apple Health run, another template, a free session with none of these
  /// exercises) does not lock it: the plan still offers this session (`DailyPlan`), so it must be possible to finish.
  ///
  /// Ngày này đã có buổi trên server. Chốt thì không (baseline `logged`). Có
  /// `remoteSessions` thì máy này NHẬN buổi mới nhất (`adoptRemote`) — rồi gỡ /
  /// nối thêm vào buổi ấy như RN; không có thì chỉ tick được.
  public let loggedElsewhere: Bool
  /// Buổi trên server của ngày này, mới trước (`TrainingHistory.sessions`).
  /// Máy này chưa có buổi riêng thì NHẬN buổi mới nhất (`adoptRemote`).
  private let remoteSessions: [JSONValue]
  /// Đã nhận buổi ghi từ máy khác (lượt `load` này).
  public private(set) var adoptedRemote = false
  /// Đơn vị người dùng xem và gõ tạ (#527 1.9-A) — của tài khoản
  /// (`profiles.units_weight`), không của từng set. Mặc định của mọi lần chốt /
  /// nối thêm / gỡ / hoàn tác: chữ trong ô đọc theo đơn vị này rồi đổi về kg.
  ///
  /// RN behavior (giữ nguyên): đổi đơn vị giữa ngày thì chữ người dùng ĐÃ GÕ
  /// đọc lại theo đơn vị mới (`performed`, `day-plan.tsx:1041`) — "100" gõ lúc
  /// còn kg thành 100 lb. Hàng nhận từ máy khác là số trên server, không phải
  /// chữ gõ: điền lại theo đơn vị mới, vẫn mang đúng số kg ấy.
  public private(set) var weightUnit: WeightUnit = .kg

  /// Đổi đơn vị (hồ sơ nạp xong, đổi ở máy khác). Chữ người dùng đã gõ giữ
  /// nguyên; ô của set nhận từ server điền lại theo đơn vị mới.
  public func setWeightUnit(_ unit: WeightUnit) {
    guard unit != weightUnit else { return }
    weightUnit = unit
    for (key, remote) in progress.remoteWeight where progress.weightText[key] == remote.text {
      let text = unit.text(remote.kg)
      progress.weightText[key] = text
      progress.remoteWeight[key] = RemoteWeight(text: text, kg: remote.kg)
    }
  }
  /// Bảng tốt-nhất để so kỷ lục lúc chốt (#295); `nil` = chưa biết lịch sử →
  /// không nhận kỷ lục (như baseline khi đọc lịch sử lỗi).
  private let bests: @MainActor () -> PersonalRecords.Bests?
  private var writes: Task<(any Error)?, Never>?
  private var issued = 0
  private var settled = 0

  /// - Parameters:
  ///   - onRest: tick/bỏ tick sinh ra việc cho quãng nghỉ; app nối nó vào
  ///     `RestTimerController.handle(_:target:)`. Hàng kèm theo là set KẾ TIẾP
  ///     mà quãng nghỉ chuẩn bị cho (RT-12).
  ///   - onEnqueued: hàng outbox vừa bền — vòng sync nên thử gửi.
  public init(
    plan: Plan, userId: String, store: any WorkoutStore, clock: any WallClock = SystemWallClock(),
    timeZone: TimeZone = .current, loggedElsewhere: Bool = false, remoteSessions: [JSONValue] = [],
    bests: @escaping @MainActor () -> PersonalRecords.Bests? = { nil },
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onRest: @escaping @MainActor (RestEvent, PlannedSet?) -> Void = { _, _ in },
    onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in }
  ) {
    self.plan = plan
    self.userId = userId
    self.store = store
    self.clock = clock
    self.timeZone = timeZone
    self.makeId = makeId
    self.onRest = onRest
    self.onEnqueued = onEnqueued
    // Trước 22/12 bất kỳ buổi nào trong ngày cũng khoá nút Chốt: chạy bộ buổi sáng bằng Apple Watch là chiều không
    // lưu được buổi tạ. Không đọc được buổi nào (`remoteSessions` rỗng) thì vẫn khoá: chưa biết là buổi gì.
    let same = remoteSessions.filter { Self.mayBeThisSession($0, plan) }
    self.loggedElsewhere = loggedElsewhere && (remoteSessions.isEmpty || !same.isEmpty)
    self.remoteSessions = same
    self.bests = bests
  }

  /// Mọi hàng của ngày: theo kế hoạch, rồi các bài thêm (#399).
  /// Theo thứ tự bài người dùng đã kéo (`DayProgress.order`), nếu có.
  public var rows: [PlannedSet] {
    let all = WorkoutDay.ordered(plan.rows + WorkoutPlanning.adHocRows(progress.extra), by: progress.order)
    guard !progress.removed.isEmpty || !progress.replacedRows.isEmpty else { return all }
    let removed = Set(progress.removed)
    let replaced = Set(progress.replacedRows)
    return all.filter { !removed.contains(WorkoutFocus.exerciseKey($0)) && !replaced.contains($0.key) }
  }

  /// Kéo thả thứ tự bài trong buổi (19/10). Chỉ trước khi chốt: buổi đã ghi
  /// giữ thứ tự của nó trên server.
  public var canReorder: Bool { loaded && !finishing && loggedSessionId == nil }

  @discardableResult
  public func reorderExercises(_ keys: [String]) async -> Bool {
    guard canReorder else { return false }
    progress.order = keys
    return await persist()
  }

  public var key: String {
    DayProgressStore.key(date: plan.date, templateId: plan.templateId ?? Plan.adHocKey)
  }

  public var phase: Phase {
    if !loaded { return .loading }
    if let id = loggedSessionId, !emptied { return .finished(sessionId: id) }
    return progress.done.values.contains(true) ? .active : .idle
  }

  /// Ngày có một buổi ĐANG nằm trong lịch sử. Buổi bị gỡ hết set (bỏ tick set
  /// cuối, hay xoá từ lịch sử — #400) thì hàng server đã xoá: ngày giữ id buổi
  /// (khoá của `WorkoutStore`, để dựng lại đúng buổi ấy) nhưng KHÔNG còn là
  /// "đã ghi" — tập lại được, và "Hoàn thành" dựng lại buổi cùng id.
  /// (14/10, chủ dự án: "bỏ tích hết, lịch sử không còn buổi mà vẫn tính là
  /// đã ghi, không sửa được".)
  public var isLogged: Bool { loggedSessionId != nil && !emptied }

  /// Buổi của ngày đã bị gỡ hết set — `finish()` dựng lại nó.
  private var emptiedSessionId: String? { emptied ? loggedSessionId : nil }

  /// Hàng buổi đã bị XOÁ vì gỡ hết set (bản ghi lại không còn set, hay xoá từ
  /// lịch sử: `loggedKeys` bền là `[]`). Khác với ngày bị khoá bởi controller
  /// khác (`DayAlreadyLogged`): khi ấy máy này chưa biết set nào — `loggedKeys`
  /// rỗng mà buổi vẫn còn nguyên.
  private var emptied = false

  public var isFuture: Bool { plan.date > LocalDate(clock.nowMillis(), in: timeZone) }

  /// Nút Chốt sáng khi nào (baseline `canFinish`, nhánh ghi mới).
  public var canFinish: Bool {
    loaded && !isLogged && (emptiedSessionId != nil || !loggedElsewhere) && !finishing && !isFuture
      && rows.contains { progress.done[$0.key] == true }
  }

  /// Hàng tick sau khi chốt, chưa có trong buổi (`pendingRows`, `day-plan.tsx:1260`).
  public var pendingRows: [PlannedSet] {
    guard isLogged else { return [] }
    return rows.filter {
      progress.done[$0.key] == true && !loggedKeys.contains($0.key) && !olderProven.contains($0.key)
    }
  }

  /// Nút "nối thêm" sáng khi nào (baseline `appending`, `day-plan.tsx:1329`):
  /// buổi của chính máy này, có hàng mới và MỌI hàng mới đều đủ.
  ///
  /// RN behavior: chỉ khi online (đọc hàng hiện tại rồi `update`).
  /// Native behavior: cả khi offline — bản ghi lại toàn bộ hàng đi qua outbox.
  /// Buổi ghi từ máy khác: được, sau khi đã nhận buổi ấy (`adoptRemote`) — bản
  /// ghi lại mang đúng set server làm `base`, và gửi đi thì gộp lên hàng server
  /// (`SessionRevisionMerge`), nên set của máy kia không mất, không nhân đôi.
  public var canAppend: Bool {
    let pending = pendingRows
    return loaded && loggedSessionId != nil && !finishing && !isFuture
      && !pending.isEmpty && pending.allSatisfy { WorkoutDay.isReady($0, progress) }
  }

  public func performed(_ row: PlannedSet, toKg: ((Double) -> Double)? = nil) -> PerformedSet {
    WorkoutDay.performed(row, progress, toKg: toKg ?? weightUnit.toKg)
  }

  // MARK: - đọc

  /// Mở lại ngày từ máy — local-first, không đợi mạng. Đọc hỏng thì màn mở
  /// trống và `unsaved` nói lý do, chứ không treo ở `.loading`.
  public func load() async {
    do {
      if let s = try await store.loadDay(key) {
        let reopened = s.reopened(on: plan.rows)
        if reopened.rows != plan.rows {
          plan = Plan(date: plan.date, templateId: plan.templateId, templateName: plan.templateName, rows: reopened.rows)
        }
        progress = reopened.progress
        // Older drafts could store an RPE before a set was completed. Such a value
        // is not evidence of perceived effort and must not become an actual RPE later.
        for key in Array(progress.rpe.keys) {
          guard progress.done[key] == true, (1...10).contains(progress.rpe[key] ?? 0) else {
            progress.rpe[key] = nil
            progress.rpeActual[key] = nil
            continue
          }
          // Old drafts did not record when an RPE was entered. Preserve the value,
          // but never guess that it was reported after the set was completed.
          if progress.rpeActual[key] != true {
            progress.remoteUnknownRpe[key] = progress.rpe[key]
            progress.rpe[key] = nil
          }
        }
        loggedSessionId = s.loggedSessionId
        // Blob trước #296 không có `loggedKeys`: mọi hàng đã tick lúc ấy.
        loggedKeys = Set(s.loggedKeys ?? s.progress.done.filter(\.value).map(\.key))
        loggedAt = s.loggedAt
        loggedPR = s.loggedPR ?? false
        loggedRevision = s.loggedRevision ?? 0
        loggedRpe = s.loggedRpe
        loggedRpeSource = s.loggedRpeSource ?? "unknown"
        olderProven = Set(s.provenElsewhere ?? [])
        emptied = s.loggedSessionId != nil && s.loggedKeys?.isEmpty == true
        // Buổi đã bị xoá từ lịch sử (#400): không còn gì để tổng kết.
        if loggedKeys.isEmpty { summary = nil }
      }
    } catch {
      // Không đọc được ≠ không có gì. Coi là "chưa có gì" thì lần tick đầu
      // tiên ghi một ngày rỗng ĐÈ lên các set đã lưu (RN còn tệ hơn: ghi đè
      // ngay khi đọc hỏng, chưa cần chạm). Ở lại `.loading`, không cho sửa;
      // `load()` gọi lại được (`WorkoutFlow` thử lại khi ra tiền cảnh / làm mới).
      loadFailed = true
      return
    }
    loadFailed = false
    loaded = true
    if loggedSessionId == nil, loggedElsewhere, !remoteSessions.isEmpty {
      await adoptRemote()
    }
  }

  /// Could a server session be the one in this plan? The same template, or no template but at least one of its exercises.
  ///
  /// Buổi này của mẫu khác thì không phải; buổi không ghi mẫu thì xem có bài nào trùng không (Apple Health: không có
  /// set nào nên không bao giờ trùng).
  static func mayBeThisSession(_ row: JSONValue, _ plan: Plan) -> Bool {
    if let id = row["template_id"]?.stringValue, !id.isEmpty {
      return id.lowercased() == plan.templateId?.lowercased()
    }
    guard case .array(let sets)? = row["sets"] else { return false }
    let named = plan.rows.map { (key: $0.key, exerciseName: $0.exerciseName) }
    return !TodayRules.sessionAssignment(rows: named, setNames: sets.map { $0["exerciseName"]?.stringValue }).isEmpty
  }

  /// Buổi của ngày này đã được ghi ở máy KHÁC (Android, iPhone khác) và máy
  /// này chưa có buổi riêng: nhận buổi mới nhất làm buổi đã chốt của máy này.
  ///
  /// RN behavior (`day-plan.tsx`): `proven = sessionTicks(rows, sessions.sets)`
  ///   — các hàng buổi ấy chứng minh hiện ĐÃ TÍCH và không tính là hàng mới;
  ///   tích thêm thì "Ghi thêm" nối vào `sessions[0].id`; bỏ tích hàng đã
  ///   chứng minh thì gỡ set khỏi buổi ấy.
  /// Native behavior: như vậy. Hàng được chứng minh lấy tạ / reps / RPE THẬT
  ///   của buổi trên server (không phải số kế hoạch), nên bản ghi lại sau này
  ///   mang đúng nội dung server; gửi đi thì `SessionRevisionMerge` gộp lên
  ///   hàng server — set máy kia ghi ngoài kế hoạch vẫn ở nguyên.
  /// Hàng do buổi CŨ hơn (cùng ngày) chứng minh: tích nhưng khoá — RN cũng chỉ
  ///   sửa `sessions[0]`.
  private func adoptRemote() async {
    func sets(_ row: JSONValue) -> [JSONValue] {
      if case .array(let a)? = row["sets"] { return a }
      return []
    }
    let sorted = remoteSessions.sorted {
      (EpochMillis(iso8601: $0["date_time"]?.stringValue ?? "")?.millis ?? 0)
        > (EpochMillis(iso8601: $1["date_time"]?.stringValue ?? "")?.millis ?? 0)
    }
    guard let newest = sorted.first, let id = newest["id"]?.stringValue,
      let at = EpochMillis(iso8601: newest["date_time"]?.stringValue ?? "")
    else { return }
    let named = rows.map { (key: $0.key, exerciseName: $0.exerciseName) }
    // Lần hạ tạ (drop set, 16/12) không phải một hàng: gắn vào set chính đứng
    // ngay trước nó, để ghi lại buổi vẫn mang đủ các lần hạ.
    let allSets = sets(newest)
    var newestSets: [JSONValue] = []
    var dropsOf: [Int: [JSONValue]] = [:]
    for set in allSets {
      if set["technique"]?.stringValue == SetTechnique.drop.rawValue, !newestSets.isEmpty {
        dropsOf[newestSets.count - 1, default: []].append(set)
      } else {
        newestSets.append(set)
      }
    }
    let assigned = TodayRules.sessionAssignment(rows: named, setNames: newestSets.map { $0["exerciseName"]?.stringValue })
    guard !assigned.isEmpty else { return }
    for (key, index) in assigned {
      let s = newestSets[index]
      progress.done[key] = true
      if let note = s["note"]?.stringValue.flatMap(SetTechniques.cleanNote) { progress.note[key] = note }
      if let drops = dropsOf[index] {
        progress.drops[key] = drops.map { d in
          let reps = d["durationSec"]?.intValue.flatMap { $0 > 0 ? "\($0)s" : nil } ?? String(d["reps"]?.intValue ?? 0)
          return DropEntry(weightText: weightUnit.text(d["weight"]?.doubleValue ?? 0), repsText: reps)
        }
      }
      // Số server (kg) điền theo đơn vị đang xem, như ô hạt giống của RN
      // (`day-plan.tsx:1011`): 61.23 kg → "135" lb / "61.2" kg — kèm số kg
      // thật, để ghi lại đúng set ấy chứ không phải số đọc lại từ chữ.
      let kg = s["weight"]?.doubleValue ?? 0
      let text = weightUnit.text(kg)
      progress.weightText[key] = text
      progress.remoteWeight[key] = RemoteWeight(text: text, kg: kg)
      if let d = s["durationSec"]?.intValue, d > 0 {
        progress.repsText[key] = "\(d)s"
      } else {
        progress.repsText[key] = String(s["reps"]?.intValue ?? 0)
      }
      // Only an explicitly reported per-set RPE may become a local override.
      if let r = s["rpe"]?.intValue, (1...10).contains(r) {
        switch s["rpe_actual"]?.boolValue {
        case .some(true):
          progress.rpe[key] = r
          progress.rpeActual[key] = true
          progress.remotePlannedRpe[key] = nil
          progress.remoteUnknownRpe[key] = nil
        case .some(false):
          progress.rpeActual[key] = nil
          progress.remotePlannedRpe[key] = r
          progress.remoteUnknownRpe[key] = nil
        case .none:
          progress.rpeActual[key] = nil
          progress.remotePlannedRpe[key] = nil
          progress.remoteUnknownRpe[key] = r
        }
      }
    }
    // Hàng do các buổi cũ hơn chứng minh: tích (bằng chứng chỉ lấp chỗ trống,
    // RN `mergeProgress`), không thuộc buổi được nhận nên không gỡ được.
    let older = sorted.dropFirst().flatMap { sets($0).map { $0["exerciseName"]?.stringValue } }
    let unassigned = named.filter { assigned[$0.key] == nil }
    for (key, _) in TodayRules.sessionTicks(rows: unassigned, setNames: older) where progress.done[key] == nil {
      progress.done[key] = true
      olderProven.insert(key)
    }
    loggedSessionId = id
    loggedKeys = Set(assigned.keys)
    loggedAt = at
    loggedPR = newest["pr_detected"]?.boolValue ?? false
    loggedRpe = newest["session_rpe"]?.intValue.flatMap { (1...10).contains($0) ? $0 : nil }
    loggedRpeSource = newest["session_rpe_source"]?.stringValue ?? "unknown"
    loggedRevision = 0
    adoptedRemote = true
    _ = await persist()
  }

  /// Hàng do một buổi CŨ hơn trên server chứng minh — tích, khoá.
  public private(set) var olderProven: Set<String> = []
  /// Kỷ lục của lần tick gần nhất; bỏ tick hay set thường thì về `nil`.
  public private(set) var liveRecord: PersonalRecord?
  /// The set `liveRecord` speaks about: the last one ticked.
  private var recordKey: String?

  // MARK: - ghi

  /// Tick / bỏ tick. Tick BẬT một hàng chưa đủ (không tên, không reps) bị từ
  /// chối như baseline (`rowReady`). Trả `true` khi thay đổi đã bền.
  @discardableResult
  public func toggle(_ key: String) async -> Bool {
    guard editable(key), let row = row(key) else { return false }
    let on = !(progress.done[key] ?? false)
    if on && !WorkoutDay.isReady(row, progress) { return false }
    var event = WorkoutDay.toggle(row, &progress)
    if on { WorkoutDay.carryForward(from: row, in: rows, &progress) }
    // Audit 24/11: set CUỐI của cả buổi không mở quãng nghỉ — không còn set nào để nghỉ chờ,
    // người tập phải bấm "Bỏ qua nghỉ" mới tới "Hoàn thành buổi tập" (RT-1 của RN bỏ, Kiệt 19/10).
    if on, rows.allSatisfy({ progress.done[$0.key] == true }) { event = .cancel }
    // Superset (16/12): còn bài cùng vòng thì sang ngay, không nghỉ.
    let group = WorkoutFocus.exerciseKey(row)
    if on, SetTechniques.skipsRest(after: group, rows, progress) {
      event = .cancel
    } else if on, case .start = event, let round = SetTechniques.roundRest(after: group, rows, progress), round > 0 {
      // Hết vòng superset: nghỉ theo bài cần nghỉ lâu nhất trong vòng (17/12).
      event = .start(seconds: round)
    }
    updateClock()
    let upcoming = SetTechniques.superset(of: group, in: progress) != nil
      ? WorkoutFocus.next(rows, progress) : WorkoutDay.next(after: row, in: rows)
    onRest(event, upcoming)
    liveRecord = on ? record(of: row) : nil
    recordKey = on ? key : nil
    return await persist()
  }

  /// Corrects a set that is already ticked, in place: the tick, the rest timer and the session clock stay. The next
  /// open set follows when it still holds the numbers carried over from the old values, and the live record is
  /// recomputed if it was about this set. `nil` keeps a value.
  ///
  /// Sửa set vừa tập ngay tại chỗ (22/12). Trước đây "Sửa" bỏ tích set, mất giờ nghỉ, quên tích lại là mất set; và
  /// set kế vẫn giữ con số gõ nhầm đã mang sang.
  @discardableResult
  public func correctSet(_ key: String, weightText: String? = nil, repsText: String? = nil, rpe: Int? = nil) async -> Bool {
    guard editable(key), let row = row(key), progress.done[key] == true else { return false }
    let old = (weight: progress.weightText[key], reps: progress.repsText[key])
    if let weightText {
      progress.weightText[key] = NumberInput.decimal(weightText)
      progress.remoteWeight[key] = nil
    }
    if let repsText { progress.repsText[key] = repsText }
    if let next = WorkoutDay.carryTarget(from: row, in: rows, progress) {
      if weightText != nil, let carried = old.weight, progress.weightText[next.key] == carried {
        progress.weightText[next.key] = nil
        progress.remoteWeight[next.key] = nil
      }
      if repsText != nil, let carried = old.reps, progress.repsText[next.key] == carried {
        progress.repsText[next.key] = nil
      }
      WorkoutDay.carryForward(from: row, in: rows, &progress)
    }
    if let rpe, (1...10).contains(rpe) {
      progress.rpe[key] = rpe
      progress.rpeActual[key] = true
      progress.remotePlannedRpe[key] = nil
      progress.remoteUnknownRpe[key] = nil
    }
    if recordKey == key { liveRecord = record(of: row) }
    return await persist()
  }

  /// Đồng hồ buổi: chạy từ set đầu tiên được tích; bỏ tích hết trước khi chốt thì về chưa bắt đầu.
  /// Buổi đã chốt giữ nguyên mốc (set nối thêm không làm đồng hồ chạy lại).
  private func updateClock() {
    guard loggedSessionId == nil || emptied else { return }
    let ticked = progress.done.values.contains(true)
    if ticked, progress.startedAt == nil { progress.startedAt = clock.nowMillis() }
    if !ticked { progress.startedAt = nil }
  }

  /// Lúc bắt đầu buổi (set đầu tiên được tích), `nil` khi chưa bắt đầu.
  public var startedAt: EpochMillis? { progress.startedAt }

  /// Số giây từ lúc bắt đầu tới `now`; `nil` khi chưa bắt đầu.
  public func elapsedSeconds(at now: EpochMillis) -> Int? {
    progress.startedAt.map { max(0, Int((now.millis - $0.millis) / 1000)) }
  }

  /// Kỷ lục của set vừa tick, so với lịch sử và các set đã xong trước nó trong buổi.
  private func record(of row: PlannedSet) -> PersonalRecord? {
    guard let bests = bests() else { return nil }
    func set(_ r: PlannedSet) -> RecordSet {
      let p = performed(r)
      return RecordSet(
        exerciseName: r.exerciseName, weightKg: p.weightKg, reps: p.reps, warmup: r.warmup, durationSec: p.durationSec)
    }
    let earlier = rows.prefix { $0.key != row.key }.filter { progress.done[$0.key] == true }.map(set)
    return PersonalRecords.newRecord(set(row), earlier: earlier, bests: bests)
  }

  /// Ô tạ lọc qua `decText` như `day-plan.tsx:1979`: máy tiếng Việt gõ `71,5`,
  /// lưu nguyên thì `performed()` đọc ra 0 kg — mất tạ mà không báo gì.
  @discardableResult
  public func setWeightText(_ text: String, for key: String) async -> Bool {
    guard editable(key), row(key) != nil else { return false }
    progress.weightText[key] = NumberInput.decimal(text)
    progress.remoteWeight[key] = nil
    return await persist()
  }

  @discardableResult
  public func setRepsText(_ text: String, for key: String) async -> Bool {
    guard editable(key), row(key) != nil else { return false }
    progress.repsText[key] = text
    return await persist()
  }

  /// Thời gian nghỉ của hàng, kẹp [0, 600] (RT-16).
  @discardableResult
  public func setRest(_ seconds: Int, for key: String) async -> Bool {
    guard editable(key), let row = row(key) else { return false }
    WorkoutDay.setRest(seconds, for: row, &progress)
    return await persist()
  }

  /// Đổi một hàng thành / khỏi set khởi động (18/10). Set khởi động vẫn được
  /// ghi, nhưng khối lượng / kỷ lục / số set bỏ nó.
  @discardableResult
  public func toggleWarmup(_ key: String) async -> Bool {
    guard editable(key), let row = row(key) else { return false }
    WorkoutDay.toggleWarmup(row, &progress)
    return await persist()
  }

  public func isWarmup(_ key: String) -> Bool {
    guard let row = row(key) else { return false }
    return WorkoutDay.isWarmup(row, progress)
  }

  /// RPE 1…10; ngoài khoảng là dữ liệu hỏng, không ghi.
  @discardableResult
  public func setRpe(_ value: Int, for key: String) async -> Bool {
    guard editable(key), row(key) != nil, progress.done[key] == true, (1...10).contains(value) else { return false }
    progress.rpe[key] = value
    progress.rpeActual[key] = true
    progress.remotePlannedRpe[key] = nil
    progress.remoteUnknownRpe[key] = nil
    return await persist()
  }

  /// Sets (or clears, with `nil`) the target RPE of sets not done yet. Done or
  /// locked keys are skipped. Returns how many sets changed.
  ///
  /// RPE mục tiêu chỉ cho set chưa tập; set đã tập thì chấm RPE thực tế
  /// (`setRpe` / `editLoggedSet`). Về đúng kế hoạch thì bỏ khoá.
  @discardableResult
  public func setTargetRpe(_ value: Int?, for keys: [String]) async -> Int {
    if let value, !(1...10).contains(value) { return 0 }
    var changed = 0
    for key in keys {
      guard editable(key), let row = row(key), progress.done[key] != true else { continue }
      let next = value == row.plannedRpe ? nil : value
      guard progress.targetRpe[key] != next else { continue }
      progress.targetRpe[key] = next
      changed += 1
    }
    guard changed > 0 else { return 0 }
    return await persist() ? changed : 0
  }

  /// Chốt buổi. Trả tổng kết khi hàng outbox ĐÃ bền — không sớm hơn.
  /// Gọi lại sau khi đã chốt trả lại đúng tổng kết cũ, không ghi gì thêm.
  public func finish(toKg: ((Double) -> Double)? = nil) async throws(FinishRefusal) -> WorkoutSummary {
    let toKg = toKg ?? weightUnit.toKg
    if let id = emptiedSessionId { return try await rebuild(id, toKg: toKg) }
    if let id = loggedSessionId {
      if let s = summary, s.sessionId == id { return s }
      throw .alreadyLogged(sessionId: id)
    }
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard !isFuture else { throw .futureDay }
    guard !loggedElsewhere else { throw .loggedElsewhere }
    let now = clock.nowMillis()
    let id = pendingId ?? makeId()
    guard let draft = WorkoutSessionRecord(
      id: id, userId: userId,
      dateTime: WorkoutSessionRecord.stamp(
        for: plan.date, today: LocalDate(now, in: timeZone), now: now, timeZone: timeZone),
      templateId: recordTemplateId, templateName: plan.templateName,
      sets: WorkoutDay.sessionSets(rows, progress, toKg: toKg))
    else { throw .nothingDone }
    // Kỷ lục: so với lịch sử TRƯỚC buổi này (`use-fitness-data.ts:350`), một
    // lần, lúc chốt — `pr_detected` nằm trong hàng outbox, phát lại không đổi.
    let records = bests().map { PersonalRecords.findRecords(draft.recordSets, bests: $0) } ?? []
    var record = WorkoutSessionRecord(
      id: draft.id, userId: draft.userId, dateTime: draft.dateTime, templateId: draft.templateId,
      templateName: draft.templateName, sets: draft.sets, prDetected: !records.isEmpty)!
    record.durationSec = elapsedSeconds(at: now)
    record.startedAt = progress.startedAt
    record.skippedExercises = SkippedExercise.of(planned: plan.rows, progress)

    pendingId = id
    finishing = true
    defer { finishing = false }
    let entry = OutboxEntry(
      id: id, userId: userId, kind: WorkoutSessionRecord.outboxKind, payload: record.row, createdAt: now)
    // Điểm quay lại GIỮ NGUYÊN, khoá bằng `loggedSessionId`: mở lại app lúc
    // offline vẫn thấy đã làm gì. Baseline xoá nó vì "đã chốt" của baseline
    // đọc từ server; ở đây nó là read model của chính ngày ấy.
    let keys = rows.filter { progress.done[$0.key] == true }.map(\.key)
    let anchored = Self.anchoring(keys, in: progress, toKg: toKg)
    let state = DayState(
      progress: anchored, loggedSessionId: id, loggedKeys: keys, loggedAt: record.dateTime,
      loggedPR: record.prDetected, loggedRevision: 0, loggedRpe: record.sessionRpe,
      loggedRpeSource: record.sessionRpeSource,
      provenElsewhere: olderProven.isEmpty ? nil : olderProven.sorted(), planned: plannedToSave)
    let store = self.store, key = self.key
    if let failure = await write({ _ = try await store.commitFinish(key, state, entry) }) {
      if let logged = failure as? DayAlreadyLogged {
        pendingId = nil
        throw .alreadyLogged(sessionId: logged.sessionId)
      }
      throw .storage(LocalWriteError("\(failure)"))
    }
    pendingId = nil
    adoptAnchors(anchored)
    loggedSessionId = id
    loggedKeys = Set(keys)
    loggedAt = record.dateTime
    loggedPR = record.prDetected
    loggedRevision = 0
    loggedRpe = record.sessionRpe
    loggedRpeSource = record.sessionRpeSource ?? "unknown"
    var result = WorkoutSummary(record, records: records)
    result.durationSec = elapsedSeconds(at: now)
    summary = result
    onEnqueued(entry)
    // Buổi đã chốt: không còn set nào để nghỉ chờ. Trước 22/12 đồng hồ chạy tiếp, chuông "hết nghỉ" kêu sau khi đã
    // về nhà và buổi sau mở ra với "XONG SET!".
    onRest(.cancel, nil)
    return result
  }

  /// Chốt lại một ngày mà buổi đã bị gỡ hết set: ghi lại TOÀN BỘ hàng đã tick
  /// thành buổi CÙNG id (ngày đã khoá vào id ấy — `WorkoutStore`), qua cùng
  /// đường bản ghi lại như nối thêm / hoàn tác: hàng outbox upsert dựng lại
  /// hàng server đã xoá. Kỷ lục so với lịch sử như một lần chốt mới.
  private func rebuild(_ sessionId: String, toKg: @escaping (Double) -> Double) async throws(FinishRefusal) -> WorkoutSummary {
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard !isFuture else { throw .futureDay }
    let done = rows.filter { progress.done[$0.key] == true }
    let sets = WorkoutDay.sessionSets(done, progress, toKg: toKg).map {
      RecordSet(exerciseName: $0.exerciseName, weightKg: $0.weightKg, reps: $0.reps, warmup: $0.warmup, durationSec: $0.durationSec)
    }
    guard !sets.isEmpty else { throw .nothingDone }
    let records = bests().map { PersonalRecords.findRecords(sets, bests: $0) } ?? []
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(sessionId: sessionId, keys: Set(done.map(\.key)), pr: !records.isEmpty, toKg: toKg)
    } catch {
      switch error {
      case .alreadyLogged(let id): throw .alreadyLogged(sessionId: id)
      case .storage(let e): throw .storage(e)
      }
    }
    guard let record = outcome.record else { throw .nothingDone }
    var result = WorkoutSummary(record, records: records)
    result.durationSec = elapsedSeconds(at: clock.nowMillis())
    summary = result
    onRest(.cancel, nil)
    return result
  }

  /// Nối các hàng mới vào buổi đã chốt (#296, `useAppendToSession`). Trả về
  /// tổng kết của CẢ buổi sau khi nối, khi bản ghi lại đã bền.
  ///
  /// RN behavior: đọc hàng trên server, CỘNG mảng `sets`, `update`
  ///   (`use-fitness-data.ts:599`) — không idempotent: timeout sau khi server
  ///   đã ghi, lần thử lại nối set HAI LẦN; chỉ online.
  /// Native behavior: dựng lại TOÀN BỘ hàng (hàng đã có + hàng mới) cùng `id`
  ///   buổi và cùng dấu thời gian, upsert ghi đè qua outbox. Id hàng outbox xác
  ///   định theo số hàng → phát lại / bấm lại không nhân đôi; chạy cả offline;
  ///   volume, RPE, số set tính lại từ đủ set (không cộng dồn lệch).
  /// Kỷ lục: chỉ xét set MỚI, so với bảng đã gồm phần đầu của buổi; `pr_detected`
  ///   chỉ bật lên, không tắt (baseline).
  public func append(toKg: ((Double) -> Double)? = nil) async throws(FinishRefusal) -> WorkoutSummary {
    let toKg = toKg ?? weightUnit.toKg
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard let sessionId = loggedSessionId, canAppend else {
      if loggedElsewhere { throw .loggedElsewhere }
      throw .nothingToAppend
    }
    let pending = pendingRows
    let allKeys = loggedKeys.union(pending.map(\.key))
    let added = WorkoutDay.sessionSets(pending, progress, toKg: toKg).map {
      RecordSet(exerciseName: $0.exerciseName, weightKg: $0.weightKg, reps: $0.reps, warmup: $0.warmup, durationSec: $0.durationSec)
    }
    let records = bests().map { PersonalRecords.findRecords(added, bests: $0) } ?? []
    let pr = loggedPR || !records.isEmpty
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(sessionId: sessionId, keys: allKeys, pr: pr, toKg: toKg)
    } catch {
      switch error {
      case .alreadyLogged(let id): throw .alreadyLogged(sessionId: id)
      case .storage(let e): throw .storage(e)
      }
    }
    guard let record = outcome.record else { throw .nothingToAppend }
    var result = WorkoutSummary(record, records: records)
    result.durationSec = summary?.durationSec
    summary = result
    onRest(.cancel, nil)
    return result
  }

  // MARK: - bài thêm ngoài kế hoạch (#399)

  /// Thêm một bài trống, một hiệp (`addExercise`, `day-plan.tsx:987`). Trả id
  /// của bài — màn đặt con trỏ vào ô tên của nó.
  @discardableResult
  public func addExercise() async -> String? {
    guard loaded, !finishing else { return nil }
    let id = makeId()
    progress.extra.append(AdHocExercise(id: id))
    return await persist() ? id : nil
  }

  /// Adds a named exercise chosen in the "Add exercise" sheet, or adds sets to
  /// one already in the workout when `joining` names its group key
  /// (`WorkoutFocus.exerciseKey`). Returns the key to pin, or `nil` if refused.
  ///
  /// Kiệt 15/12: gõ trùng một bài đã có trong buổi thì gộp, thêm set — không
  /// hiện hai bài cùng tên. Bài thêm đã có thì tăng số set của nó; bài theo kế
  /// hoạch thì thêm một bài thêm "nhập" vào nhóm của nó (`AdHocExercise.joins`).
  /// Số set kẹp [1, 20] cho cả nhóm.
  @discardableResult
  public func addExercise(
    name: String, exerciseId: String? = nil, sets: Int, targetRpe: Int? = nil, rest: Int? = nil,
    joining: String? = nil
  ) async -> String? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard loaded, !finishing, !trimmed.isEmpty else { return nil }
    let rpe = targetRpe.map { min(10, max(1, $0)) }
    if let joining {
      let existing = rows.filter { WorkoutFocus.exerciseKey($0) == joining }
      guard !existing.isEmpty else { return nil }
      let room = WorkoutPlanning.maxSets - existing.count
      guard room > 0 else { return nil }
      let count = min(room, max(1, sets))
      if joining.hasPrefix("x:"), let i = progress.extra.firstIndex(where: { "x:\($0.id)" == joining }) {
        progress.extra[i].sets += count
      } else {
        let first = existing[0]
        progress.extra.append(AdHocExercise(
          id: makeId(), name: first.exerciseName, sets: count, exerciseId: first.exerciseId,
          targetRpe: rpe ?? existing.last?.plannedRpe, rest: rest ?? existing.last?.plannedRest, joins: joining))
      }
      return await persist() ? joining : nil
    }
    let id = makeId()
    progress.extra.append(AdHocExercise(
      id: id, name: trimmed, sets: min(WorkoutPlanning.maxSets, max(1, sets)), exerciseId: exerciseId,
      targetRpe: rpe, rest: rest))
    return await persist() ? "x:\(id)" : nil
  }

  /// Adds one open set to any exercise in the session (planned or added). A planned exercise
  /// gets a joined added set (`AdHocExercise.joins`); an FST-7 exercise keeps its 35 s rest.
  /// Returns `false` at the 20-set cap.
  ///
  /// "+ Set" trên thẻ đang tập (Kiệt 17/12): bài theo kế hoạch cũng thêm được set.
  @discardableResult
  public func addSet(toGroup group: String) async -> Bool {
    if group.hasPrefix("x:") {
      return await addSet(to: String(group.dropFirst(2)))
    }
    guard let last = rows.last(where: { WorkoutFocus.exerciseKey($0) == group }) else { return false }
    let rest = isFST7(group) ? SetTechniques.fst7RestSeconds : nil
    return await addExercise(name: last.exerciseName, sets: 1, rest: rest, joining: group) != nil
  }

  /// Adds one set to an exercise that was forgotten, copying the last set's
  /// weight and reps, and ticks it. After the session was saved the new set is
  /// pending until `append` writes it. Returns the new row key.
  ///
  /// Sửa bài đã tập (Kiệt 15/12): quên thêm set thì thêm, không phải tập lại.
  @discardableResult
  public func addSetCopying(to group: String) async -> String? {
    let before = rows.filter { WorkoutFocus.exerciseKey($0) == group }
    guard let last = before.last,
      await addExercise(name: last.exerciseName, sets: 1, joining: group) != nil,
      let added = rows.last(where: { WorkoutFocus.exerciseKey($0) == group && !before.contains($0) })
    else { return nil }
    let p = performed(last)
    // Cùng số kg với set trước, không qua chữ (lb "132.3" không thành 60.01 kg).
    let text = progress.weightText[last.key] ?? (p.weightKg > 0 ? weightUnit.seed(p.weightKg) : "")
    progress.weightText[added.key] = text
    if p.weightKg > 0 { progress.remoteWeight[added.key] = RemoteWeight(text: text, kg: p.weightKg) }
    progress.repsText[added.key] = progress.repsText[last.key] ?? (p.durationSec.map { "\($0)s" } ?? String(p.reps))
    progress.rest[added.key] = progress.rest[last.key]
    guard await persist() else { return nil }
    return await toggle(added.key) ? added.key : nil
  }

  /// Đổi tên bài thêm. Bị từ chối khi bài đã có set nằm trong buổi đã chốt —
  /// xem `adHocLocked`.
  @discardableResult
  public func renameExercise(_ id: String, to name: String) async -> Bool {
    guard loaded, !finishing, !adHocLocked(id), let i = progress.extra.firstIndex(where: { $0.id == id }) else {
      return false
    }
    progress.extra[i].name = name
    return await persist()
  }

  /// Thêm một hiệp cho bài thêm, trần 20 (`addSet`, `:994`). Được cả sau khi
  /// chốt: hiệp mới là hàng nối thêm (#296).
  @discardableResult
  public func addSet(to id: String) async -> Bool {
    guard loaded, !finishing, let i = progress.extra.firstIndex(where: { $0.id == id }),
      progress.extra[i].sets < WorkoutPlanning.maxSets
    else { return false }
    // Bài nhập vào bài khác: trần 20 tính cho cả nhóm.
    if let group = progress.extra[i].joins,
      rows.filter({ WorkoutFocus.exerciseKey($0) == group }).count >= WorkoutPlanning.maxSets
    { return false }
    progress.extra[i].sets += 1
    return await persist()
  }

  /// Bỏ một bài thêm (`removeExtra`, `:998`), cùng mọi ghi đè của các hàng của
  /// nó — không thì dấu tích mồ côi giữ `phase` ở `.active` cho hàng không còn.
  @discardableResult
  public func removeExercise(_ id: String) async -> Bool {
    guard loaded, !finishing, !adHocLocked(id), progress.extra.contains(where: { $0.id == id }) else { return false }
    let keys = Set(rows.filter { $0.adHoc == id }.map(\.key))
    progress.extra.removeAll { $0.id == id }
    for k in keys { clearOverrides(k) }
    return await persist()
  }

  /// Whether a whole exercise (planned or added) can be removed from today's
  /// session: none of its sets is in the saved session.
  ///
  /// Bỏ được cả bài khi chưa set nào của nó nằm trong buổi đã chốt — set đã ghi
  /// thì gỡ trước (`removeLoggedSet`), để buổi đã lưu luôn khớp với màn.
  public func canRemoveExercise(group: String) -> Bool {
    guard loaded, !finishing else { return false }
    let keys = rows.filter { WorkoutFocus.exerciseKey($0) == group }.map(\.key)
    return !keys.isEmpty && !keys.contains { loggedKeys.contains($0) }
  }

  /// Removes a whole exercise from today's session, planned or added, with the
  /// sets and overrides of its rows. The template is unchanged.
  ///
  /// Xoá bài khỏi buổi (Kiệt 16/12). Bài thêm: bỏ khỏi `extra` như
  /// `removeExercise`. Bài theo kế hoạch: ghi khoá bài vào `removed` (mẫu tập
  /// không đổi), bỏ cả các bài thêm đã nhập vào nó. Dấu tích và ô nhập của các
  /// hàng bị xoá đi theo — không thì `phase` kẹt ở `.active` vì hàng không còn.
  @discardableResult
  public func removeExercise(group: String) async -> Bool {
    guard canRemoveExercise(group: group) else { return false }
    let keys = Set(rows.filter { WorkoutFocus.exerciseKey($0) == group }.map(\.key))
    progress.extra.removeAll { "x:\($0.id)" == group || $0.joins == group }
    if plan.rows.contains(where: { WorkoutFocus.exerciseKey($0) == group }), !progress.removed.contains(group) {
      progress.removed.append(group)
    }
    progress.order.removeAll { $0 == group }
    progress.fst7.removeAll { $0 == group }
    progress.fst7Added[group] = nil
    progress.supersets = progress.supersets.map { $0.filter { $0 != group } }.filter { $0.count > 1 }
    for k in keys { clearOverrides(k) }
    return await persist()
  }

  /// Whether an exercise can be swapped mid-session (WRK-03): it still has
  /// sets not done, and none of those is in the saved session.
  ///
  /// Thay được khi bài còn set chưa tập và các set ấy chưa nằm trong buổi
  /// đã chốt. Bài xong hết thì không còn gì để thay.
  public func canSwapExercise(group: String) -> Bool {
    guard loaded, !finishing else { return false }
    let remaining = rows.filter {
      WorkoutFocus.exerciseKey($0) == group && progress.done[$0.key] != true
    }
    return !remaining.isEmpty && !remaining.contains { loggedKeys.contains($0.key) }
  }

  /// Remaining sets of a group as prescribed today — the input to
  /// `ExerciseSwap.plan`.
  ///
  /// Phần chưa tập của một bài, đúng prescription hôm nay — đầu vào của
  /// `ExerciseSwap.plan`.
  public func remainingSets(group: String) -> [ExerciseSwap.RemainingSet] {
    rows
      .filter { WorkoutFocus.exerciseKey($0) == group && progress.done[$0.key] != true }
      .map { row in
        ExerciseSwap.RemainingSet(
          warmup: WorkoutDay.isWarmup(row, progress), reps: row.reps,
          repsText: progress.repsText[row.key],
          restSeconds: WorkoutDay.restSeconds(row, progress),
          targetRpe: WorkoutDay.targetRpe(row, progress))
      }
  }

  /// Swaps the not-yet-done part of an exercise for a replacement, in one
  /// persisted step. Done sets stay under the original exercise; the
  /// replacement takes the original's place in the order (and its superset
  /// / FST-7 slot). Returns the new group key, or `nil` if refused.
  ///
  /// Thay phần chưa tập của một bài bằng bài khác (WRK-03), một lần ghi
  /// bền duy nhất — app chết giữa chừng không để lại buổi nửa vời. Set đã
  /// xong ở lại dưới tên bài cũ (lịch sử thật); bài mới đứng đúng chỗ bài
  /// cũ trong thứ tự, thừa hưởng chỗ trong superset / FST-7. Prescription
  /// từng set do `ExerciseSwap.plan` quyết (tạ không mang từ bài cũ, reps
  /// lệch loại timed thì không mang). Ghi chú / drop set của set chưa tập
  /// thuộc về bài cũ nên không sang bài mới. Mẫu tập không đổi.
  @discardableResult
  public func swapExercise(
    group: String, to replacement: LibraryExercise, plan swapPlan: ExerciseSwap.Plan
  ) async -> String? {
    let name = replacement.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard canSwapExercise(group: group), !name.isEmpty else { return nil }
    let groupRows = rows.filter { WorkoutFocus.exerciseKey($0) == group }
    let remaining = groupRows.filter { progress.done[$0.key] != true }
    guard remaining.count == swapPlan.sets.count, !remaining.isEmpty else { return nil }
    // Thay bằng bài đã có trong buổi là gộp set, không phải thay — sheet
    // đã loại, controller chặn lại để không đường nào lọt.
    let taken = Set(rows.map { PersonalRecords.exerciseKey($0.exerciseName) })
    guard !taken.contains(PersonalRecords.exerciseKey(name)) else { return nil }

    let orderBefore = WorkoutFocus.exercises(rows, progress).map(\.key)
    let id = makeId()
    let newGroup = "x:\(id)"
    let firstWorking = swapPlan.sets.first { !$0.warmup } ?? swapPlan.sets[0]
    progress.extra.append(AdHocExercise(
      id: id, name: name, sets: swapPlan.sets.count, exerciseId: replacement.id,
      targetRpe: firstWorking.targetRpe, rest: firstWorking.restSeconds))
    // Prescription từng set: ghi đè đúng từng hàng mới (khởi động, reps,
    // nghỉ, RPE mục tiêu), tạ hạt giống kèm neo kg đúng như set chép.
    let warmupCount = swapPlan.sets.filter(\.warmup).count
    var warmupIndex = 0
    for (index, set) in swapPlan.sets.enumerated() {
      let key = "x\(id)-\(index)"
      if set.warmup { progress.warmup[key] = true }
      if let repsText = set.repsText { progress.repsText[key] = repsText }
      progress.rest[key] = set.restSeconds
      progress.targetRpe[key] = set.targetRpe
      if let seed = swapPlan.seedWeightKg, seed > 0 {
        let kg = set.warmup
          ? WorkoutPlanning.warmupWeight(seed, set: warmupIndex, of: warmupCount) : seed
        if set.warmup { warmupIndex += 1 }
        if kg > 0 {
          let text = weightUnit.seed(kg)
          progress.weightText[key] = text
          progress.remoteWeight[key] = RemoteWeight(text: text, kg: kg)
        }
      }
    }
    // Phần chưa tập của bài cũ ẩn đi; ghi đè của chúng đi theo để không
    // còn dấu tích / chữ mồ côi.
    for row in remaining {
      if !progress.replacedRows.contains(row.key) { progress.replacedRows.append(row.key) }
      clearOverrides(row.key)
    }
    if !progress.replacedGroups.contains(group) { progress.replacedGroups.append(group) }
    // Đúng chỗ cũ: còn set đã xong thì bài mới đứng ngay sau bài cũ, không
    // thì thay chỗ của nó.
    var order = orderBefore
    if groupRows.contains(where: { progress.done[$0.key] == true }) {
      if let at = order.firstIndex(of: group) { order.insert(newGroup, at: at + 1) } else { order.append(newGroup) }
    } else if let at = order.firstIndex(of: group) {
      order[at] = newGroup
    } else {
      order.append(newGroup)
    }
    progress.order = order
    progress.supersets = progress.supersets.map { members in
      members.map { $0 == group ? newGroup : $0 }
    }
    if progress.fst7.contains(group) {
      progress.fst7.removeAll { $0 == group }
      progress.fst7.append(newGroup)
      progress.fst7Added[group] = nil
    }
    return await persist() ? newGroup : nil
  }

  private func clearOverrides(_ k: String) {
    progress.done[k] = nil
    progress.rpe[k] = nil
    progress.rpeActual[k] = nil
    progress.remotePlannedRpe[k] = nil
    progress.remoteUnknownRpe[k] = nil
    progress.targetRpe[k] = nil
    progress.rest[k] = nil
    progress.weightText[k] = nil
    progress.repsText[k] = nil
    progress.remoteWeight[k] = nil
    progress.warmup[k] = nil
    progress.note[k] = nil
    progress.drops[k] = nil
  }

  // MARK: - ghi chú, drop set, FST-7, superset (Kiệt 16/12)

  /// Ghi chú của một set. Rỗng = xoá. Được cả khi set đã xong (chưa chốt).
  @discardableResult
  public func setNote(_ text: String, for key: String) async -> Bool {
    guard editable(key), row(key) != nil else { return false }
    progress.note[key] = SetTechniques.cleanNote(text)
    return await persist()
  }

  /// Thêm một lần hạ tạ sau set `key`: tạ ~80 % của lần trước, reps như set chính.
  @discardableResult
  public func addDrop(to key: String) async -> Bool {
    guard editable(key), let r = row(key), !WorkoutDay.isWarmup(r, progress) else { return false }
    var list = progress.drops[key] ?? []
    guard list.count < SetTechniques.maxDrops else { return false }
    // Tạ theo đơn vị đang xem: lần hạ trước, không thì set chính.
    let p = performed(r)
    let previous = list.last.map(\.weightText) ?? (p.weightKg > 0 ? weightUnit.seed(p.weightKg) : "")
    let weight = SetTechniques.nextDropWeight(
      from: Double(NumberInput.decimal(previous)) ?? 0, unit: weightUnit)
    let reps = list.last?.repsText ?? (p.durationSec.map { "\($0)s" } ?? String(p.reps))
    list.append(DropEntry(weightText: weight, repsText: reps))
    progress.drops[key] = list
    return await persist()
  }

  @discardableResult
  public func updateDrop(_ index: Int, of key: String, weightText: String? = nil, repsText: String? = nil) async -> Bool {
    guard editable(key), var list = progress.drops[key], list.indices.contains(index) else { return false }
    if let weightText { list[index].weightText = NumberInput.decimal(weightText) }
    if let repsText { list[index].repsText = repsText }
    progress.drops[key] = list
    return await persist()
  }

  @discardableResult
  public func removeDrop(_ index: Int, of key: String) async -> Bool {
    guard editable(key), var list = progress.drops[key], list.indices.contains(index) else { return false }
    list.remove(at: index)
    progress.drops[key] = list.isEmpty ? nil : list
    return await persist()
  }

  public func isFST7(_ group: String) -> Bool { progress.fst7.contains(group) }

  /// Bật / tắt FST-7 cho một bài: đủ 7 set làm việc (thêm set chép từ set cuối),
  /// nghỉ 35 s cho các set chưa xong. Tắt: bỏ các set FST-7 đã thêm mà chưa làm,
  /// nghỉ về như kế hoạch. Không đổi khi bài có set đã nằm trong buổi đã chốt.
  @discardableResult
  public func setFST7(_ on: Bool, for group: String) async -> Bool {
    guard loaded, !finishing, on != isFST7(group) else { return false }
    let groupRows = rows.filter { WorkoutFocus.exerciseKey($0) == group }
    guard !groupRows.isEmpty else { return false }
    if on {
      let working = groupRows.filter { !WorkoutDay.isWarmup($0, progress) }
      let missing = SetTechniques.fst7Sets - working.count
      if missing > 0, let last = working.last ?? groupRows.last {
        let before = Set(progress.extra.map(\.id))
        guard await addExercise(name: last.exerciseName, sets: missing, rest: SetTechniques.fst7RestSeconds, joining: group) != nil
        else { return false }
        if let id = progress.extra.first(where: { !before.contains($0.id) })?.id {
          progress.fst7Added[group] = id
        } else if group.hasPrefix("x:") {
          // Bài thêm: số set của chính nó tăng (không có bài mới).
          progress.fst7Added[group] = nil
        }
        // Set mới chép tạ / reps của set cuối.
        let p = performed(last)
        for r in rows where WorkoutFocus.exerciseKey(r) == group && !groupRows.contains(r) {
          if p.weightKg > 0 {
            let text = progress.weightText[last.key] ?? weightUnit.seed(p.weightKg)
            progress.weightText[r.key] = text
            progress.remoteWeight[r.key] = RemoteWeight(text: text, kg: p.weightKg)
          }
          progress.repsText[r.key] = progress.repsText[last.key] ?? String(p.reps)
        }
      }
      for r in rows where WorkoutFocus.exerciseKey(r) == group && progress.done[r.key] != true {
        progress.rest[r.key] = SetTechniques.fst7RestSeconds
      }
      progress.fst7.append(group)
    } else {
      progress.fst7.removeAll { $0 == group }
      if let id = progress.fst7Added[group] {
        let added = rows.filter { $0.adHoc == id }
        if !added.contains(where: { progress.done[$0.key] == true || loggedKeys.contains($0.key) }) {
          progress.extra.removeAll { $0.id == id }
          for r in added { clearOverrides(r.key) }
        }
        progress.fst7Added[group] = nil
      }
      for r in rows where WorkoutFocus.exerciseKey(r) == group && progress.done[r.key] != true {
        progress.rest[r.key] = nil
      }
    }
    return await persist()
  }

  /// Superset chứa bài này (thứ tự trong nhóm), hoặc `nil`.
  public func superset(of group: String) -> [String]? { SetTechniques.superset(of: group, in: progress) }

  /// Ghép bài `group` với `partner` thành superset (hoặc thêm `partner` vào
  /// superset sẵn có của `group`, tối đa 3 bài). Hai bài được kéo đứng liền nhau.
  @discardableResult
  public func makeSuperset(_ group: String, with partner: String) async -> Bool {
    guard loaded, !finishing, group != partner else { return false }
    let keys = WorkoutFocus.exercises(rows, progress).map(\.key)
    guard keys.contains(group), keys.contains(partner) else { return false }
    progress.supersets = progress.supersets.map { $0.filter { $0 != partner } }.filter { $0.count > 1 }
    if let i = progress.supersets.firstIndex(where: { $0.contains(group) }) {
      guard progress.supersets[i].count < SetTechniques.maxSupersetSize else { return false }
      progress.supersets[i].append(partner)
    } else {
      progress.supersets.append([group, partner])
    }
    // Bài trong nhóm đứng liền nhau, theo thứ tự nhóm, ở chỗ bài đầu.
    let members = superset(of: group) ?? [group, partner]
    var order = keys.filter { !members.contains($0) || $0 == members[0] }
    if let at = order.firstIndex(of: members[0]) { order.replaceSubrange(at...at, with: members) }
    progress.order = order
    return await persist()
  }

  /// Tách một bài khỏi superset của nó (nhóm còn một bài thì bỏ hẳn nhóm).
  @discardableResult
  public func leaveSuperset(_ group: String) async -> Bool {
    guard loaded, !finishing, superset(of: group) != nil else { return false }
    progress.supersets = progress.supersets.map { $0.filter { $0 != group } }.filter { $0.count > 1 }
    return await persist()
  }

  /// Bài thêm có set đã nằm trong buổi đã chốt: không đổi tên, không bỏ được.
  ///
  /// RN behavior: đổi tên / bỏ bài lúc nào cũng được — chỉ đổi màn, còn
  ///   `workout_sessions` vẫn giữ các set cũ dưới tên cũ: màn và buổi đã lưu
  ///   nói hai điều khác nhau.
  /// Native behavior: gỡ các set ấy trước (`removeLoggedSet`, #398), rồi mới
  ///   đổi tên / bỏ bài — buổi đã lưu luôn khớp với màn.
  public func adHocLocked(_ id: String) -> Bool {
    loggedSessionId != nil && rows.contains { $0.adHoc == id && loggedKeys.contains($0.key) }
  }

  // MARK: - gỡ set đã chốt (#398)

  /// Gỡ được hàng này không: nằm trong buổi đã chốt của chính máy này.
  /// Ô tạ / reps của hàng này có sửa được lúc này không — cùng luật với
  /// `setWeightText` / `setRepsText` (đã tải, không đang chốt, chưa nằm trong
  /// buổi đã chốt). View khoá ô theo nó, để ô không hiện con số bị từ chối.
  public func canEdit(_ key: String) -> Bool { editable(key) && row(key) != nil }

  public func canRemove(_ key: String) -> Bool {
    loaded && !finishing && loggedSessionId != nil && loggedKeys.contains(key)
  }

  /// Bỏ tick một set đã nằm trong buổi (`useRemoveSetFromSession`). Màn hình hỏi
  /// lại TRƯỚC khi gọi (hộp destructive, `day-plan.tsx:1206`).
  ///
  /// RN behavior: đọc hàng trên server, gỡ set CUỐI cùng tên bài, `update` (hoặc
  ///   `delete` nếu hết set); chỉ online; hoàn tác = upsert ảnh chụp hàng cũ.
  /// Native behavior: gỡ ĐÚNG set của hàng bị bỏ tick — native biết hàng nào
  ///   là set nào (`loggedKeys`), còn RN chỉ có tên bài nên phải chọn "set cuối"
  ///   để các dấu tích không nhảy chỗ (`:700`). Ghi lại TOÀN BỘ hàng qua outbox
  ///   (cùng đường với nối thêm, #296): chạy cả offline, idempotent, không có
  ///   cuộc đua đọc–sửa–ghi. Set cuối cùng → hàng outbox xoá buổi.
  /// Giữ như RN: `session_rpe` không đổi; volume tính lại, bỏ khởi động.
  public func removeLoggedSet(_ key: String, toKg: ((Double) -> Double)? = nil) async throws(RemoveRefusal) -> Removal {
    let toKg = toKg ?? weightUnit.toKg
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    // Máy khác đã ghi mà máy này chưa có (chưa nhận) buổi nào: không có buổi
    // để gỡ. Đã nhận buổi ấy (`adoptRemote`) thì gỡ được như RN.
    guard !(loggedElsewhere && loggedSessionId == nil) else { throw .loggedElsewhere }
    guard let sessionId = loggedSessionId, loggedKeys.contains(key) else { throw .notLogged }
    let wasDone = progress.done[key]
    progress.done[key] = false
    let keys = loggedKeys.subtracting([key])
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(sessionId: sessionId, keys: keys, pr: loggedPR, toKg: toKg)
    } catch {
      progress.done[key] = wasDone
      switch error {
      case .alreadyLogged: throw .expired
      case .storage(let e): throw .storage(e)
      }
    }
    summary = outcome.record.map { WorkoutSummary($0, records: []) }
    onRest(.cancel, nil)
    return Removal(
      key: key, sessionId: sessionId, expiresAt: clock.nowMillis() + Self.undoWindowMillis,
      deletedSession: outcome.record == nil)
  }

  /// True when the saved session has no effort the athlete reported (no set RPE they entered and
  /// no session rating), so its training load cannot be counted. The summary asks "how hard was
  /// it?" only then.
  ///
  /// Buổi đã chốt chưa có gắng sức người dùng tự ghi → tải không tính được; màn tổng kết hỏi
  /// "Buổi này nặng cỡ nào?" chỉ khi ấy (Kiệt duyệt mock 20/12).
  public var needsEffortRating: Bool {
    isLogged && loggedRpeSource != "actual" && loggedRpeSource != "self_reported"
  }

  /// Records the athlete's own 1–10 rating of the whole saved session (`self_reported`) and
  /// rewrites the session row through the outbox, so training load and readiness can count it.
  /// A higher set RPE the athlete entered still wins (`max`). Out-of-range values are ignored.
  ///
  /// Chấm cả buổi sau khi chốt: ghi lại hàng buổi với `session_rpe_source = self_reported`.
  @discardableResult
  public func rateSession(_ rpe: Int, toKg: ((Double) -> Double)? = nil) async throws(RemoveRefusal) -> Bool {
    let toKg = toKg ?? weightUnit.toKg
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard let sessionId = loggedSessionId, !emptied else { throw .notLogged }
    guard (1...10).contains(rpe) else { return false }
    let (oldRpe, oldSource) = (loggedRpe, loggedRpeSource)
    loggedRpe = rpe
    loggedRpeSource = "self_reported"
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(sessionId: sessionId, keys: loggedKeys, pr: loggedPR, toKg: toKg)
    } catch {
      loggedRpe = oldRpe
      loggedRpeSource = oldSource
      switch error {
      case .alreadyLogged: throw .notLogged
      case .storage(let e): throw .storage(e)
      }
    }
    summary = outcome.record.map { WorkoutSummary($0, records: summary?.records ?? []) }
    return true
  }

  /// Corrects a set that is already in the saved session: new weight text,
  /// reps text and/or actual RPE. The whole session row is rewritten through the
  /// outbox, like `removeLoggedSet`, with the previous values as the merge base
  /// so other devices' sets are not overwritten. On failure nothing changes.
  ///
  /// Kiệt 15/12: "cho phép sửa các bài đã log" — quên hay gõ sai sau khi lưu
  /// buổi vẫn sửa được. `nil` = giữ nguyên trường ấy.
  @discardableResult
  public func editLoggedSet(
    _ key: String, weightText: String? = nil, repsText: String? = nil, rpe: Int? = nil,
    toKg: ((Double) -> Double)? = nil
  ) async throws(RemoveRefusal) -> Bool {
    let toKg = toKg ?? weightUnit.toKg
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard let sessionId = loggedSessionId, loggedKeys.contains(key), row(key) != nil else { throw .notLogged }
    if let rpe, !(1...10).contains(rpe) { return false }
    let old = progress
    if let weightText {
      let clean = NumberInput.decimal(weightText)
      if progress.weightText[key] != clean || progress.remoteWeight[key]?.text != clean {
        progress.weightText[key] = clean
        progress.remoteWeight[key] = nil
      }
    }
    if let repsText { progress.repsText[key] = repsText }
    if let rpe {
      progress.rpe[key] = rpe
      progress.rpeActual[key] = true
      progress.remotePlannedRpe[key] = nil
      progress.remoteUnknownRpe[key] = nil
    }
    guard progress != old else { return false }
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(sessionId: sessionId, keys: loggedKeys, pr: loggedPR, toKg: toKg, basis: old)
    } catch {
      progress = old
      switch error {
      case .alreadyLogged: throw .expired
      case .storage(let e): throw .storage(e)
      }
    }
    summary = outcome.record.map { WorkoutSummary($0, records: []) }
    return true
  }

  /// This session was corrected from the history: copies the new weights and reps onto the rows of this board and saves
  /// them. Writes nothing to the outbox, the history already did.
  ///
  /// Buổi này vừa được sửa số ở Lịch sử: bảng của ngày hiện đúng số mới.
  func adoptCorrection(_ sets: JSONValue?) async {
    guard loaded, !finishing, loggedSessionId != nil, case .array(let all)? = sets else { return }
    var main: [JSONValue] = []
    var dropsOf: [Int: [DropEntry]] = [:]
    for s in all {
      if s["technique"]?.stringValue == SetTechnique.drop.rawValue, !main.isEmpty {
        let reps = s["durationSec"]?.intValue.flatMap { $0 > 0 ? "\($0)s" : nil } ?? String(s["reps"]?.intValue ?? 0)
        dropsOf[main.count - 1, default: []].append(
          DropEntry(weightText: weightUnit.text(s["weight"]?.doubleValue ?? 0), repsText: reps))
      } else {
        main.append(s)
      }
    }
    let logged = rows.filter { loggedKeys.contains($0.key) }
    let assigned = TodayRules.sessionAssignment(
      rows: logged.map { ($0.key, $0.exerciseName) }, setNames: main.map { $0["exerciseName"]?.stringValue })
    var changed = false
    for row in logged {
      guard let i = assigned[row.key] else { continue }
      let kg = main[i]["weight"]?.doubleValue ?? 0
      let reps = main[i]["reps"]?.intValue ?? 0
      let hold = main[i]["durationSec"]?.intValue.flatMap { $0 > 0 ? $0 : nil }
      let was = performed(row)
      if WorkoutMath.round2(was.weightKg) != kg {
        let text = weightUnit.text(kg)
        progress.weightText[row.key] = text
        progress.remoteWeight[row.key] = RemoteWeight(text: text, kg: kg)
        changed = true
      }
      if was.reps != reps || was.durationSec != hold {
        progress.repsText[row.key] = hold.map { "\($0)s" } ?? String(reps)
        changed = true
      }
      if let drops = dropsOf[i], progress.drops[row.key] != nil, progress.drops[row.key] != drops {
        progress.drops[row.key] = drops
        changed = true
      }
    }
    guard changed else { return }
    summary = nil
    _ = await persist()
  }

  /// Hoàn tác một lần gỡ trong cửa sổ 8 giây: set trở lại buổi, hàng được ghi
  /// lại (dựng lại nếu đã bị xoá).
  public func undo(_ removal: Removal, toKg: ((Double) -> Double)? = nil) async throws(RemoveRefusal) {
    let toKg = toKg ?? weightUnit.toKg
    guard loaded else { throw .loading }
    guard !finishing else { throw .inProgress }
    guard clock.nowMillis() < removal.expiresAt, removal.sessionId == loggedSessionId,
      !loggedKeys.contains(removal.key), row(removal.key) != nil
    else { throw .expired }
    let wasDone = progress.done[removal.key]
    progress.done[removal.key] = true
    let outcome: Revised
    do throws(RevisionFailure) {
      outcome = try await revise(
        sessionId: removal.sessionId, keys: loggedKeys.union([removal.key]), pr: loggedPR, toKg: toKg)
    } catch {
      progress.done[removal.key] = wasDone
      switch error {
      case .alreadyLogged: throw .expired
      case .storage(let e): throw .storage(e)
      }
    }
    summary = outcome.record.map { WorkoutSummary($0, records: []) }
  }

  /// Template đã bị xoá trên máy này (lệnh xoá đã bền). Không phải template
  /// của buổi thì không làm gì.
  public func templateDeleted(_ id: String) {
    if plan.templateId?.lowercased() == id.lowercased() { templateDetached = true }
  }

  private var recordTemplateId: String? { templateDetached ? nil : plan.templateId }

  private struct Revised {
    /// `nil` = không còn set nào: hàng buổi bị xoá.
    let record: WorkoutSessionRecord?
  }

  private enum RevisionFailure: Error {
    case alreadyLogged(String)
    case storage(LocalWriteError)
  }

  /// Ghi lại TOÀN BỘ hàng buổi từ các hàng `keys`, cùng `id` buổi và cùng dấu
  /// thời gian, qua outbox — một giao dịch với trạng thái ngày. Không còn set
  /// nào → hàng outbox xoá buổi.
  private func revise(
    sessionId: String, keys: Set<String>, pr: Bool, toKg: (Double) -> Double, basis: DayProgress? = nil
  ) async throws(RevisionFailure) -> Revised {
    let kept = rows.filter { keys.contains($0.key) && progress.done[$0.key] == true }
    let stamp = loggedAt ?? clock.nowMillis()
    let record = WorkoutSessionRecord(
      id: sessionId, userId: userId, dateTime: stamp, templateId: recordTemplateId,
      templateName: plan.templateName, sets: WorkoutDay.sessionSets(kept, progress, toKg: toKg),
      prDetected: pr, sessionRpeFloor: loggedRpe,
      sessionRpeFloorIsActual: loggedRpeSource == "actual" || loggedRpeSource == "self_reported",
      sessionRpeFloorSource: loggedRpeSource)
    let revision = loggedRevision + 1
    // Các set ĐÃ ghi trước lần sửa này: hàng đã ghi không sửa được, nên tính
    // lại từ `loggedKeys` ra đúng mảng đã gửi (gỡ set đã bỏ tick hàng ấy trước
    // khi gọi vào đây, nên đặt lại "đã làm" cho mọi hàng đã ghi). Writer gộp
    // phần thay đổi lên hàng server lúc gửi, không đè set máy khác (#523 P1).
    // `basis`: tiến độ TRƯỚC khi sửa một set đã ghi (`editLoggedSet`) — mảng
    // đã gửi tính từ đó, không từ số vừa sửa.
    var before = basis ?? progress
    for k in loggedKeys { before.done[k] = true }
    let base = WorkoutSessionRecord(
      id: sessionId, userId: userId, dateTime: stamp, templateId: recordTemplateId,
      templateName: plan.templateName,
      sets: WorkoutDay.sessionSets(rows.filter { loggedKeys.contains($0.key) }, before, toKg: toKg)
    )?.row["sets"] ?? .array([])
    let entry = OutboxEntry(
      id: "\(sessionId)@r\(revision)", userId: userId,
      kind: record == nil ? WorkoutSessionRecord.deleteKind : WorkoutSessionRecord.revisionKind,
      payload: record?.row ?? WorkoutSessionRecord.deletePayload(id: sessionId, at: stamp), createdAt: clock.nowMillis(),
      base: base)
    let rpe = record?.sessionRpe ?? loggedRpe
    let anchored = Self.anchoring(keys, in: progress, toKg: toKg)
    let state = DayState(
      progress: anchored, loggedSessionId: sessionId, loggedKeys: keys.sorted(), loggedAt: stamp,
      loggedPR: pr, loggedRevision: revision, loggedRpe: rpe,
      loggedRpeSource: record?.sessionRpeSource ?? loggedRpeSource,
      provenElsewhere: olderProven.isEmpty ? nil : olderProven.sorted(), planned: plannedToSave)
    finishing = true
    defer { finishing = false }
    let store = self.store, key = self.key
    if let failure = await write({ _ = try await store.commitFinish(key, state, entry) }) {
      if let logged = failure as? DayAlreadyLogged { throw .alreadyLogged(logged.sessionId) }
      throw .storage(LocalWriteError("\(failure)"))
    }
    adoptAnchors(anchored)
    loggedKeys = keys
    loggedPR = pr
    loggedRevision = revision
    loggedRpe = rpe
    loggedRpeSource = record?.sessionRpeSource ?? loggedRpeSource
    emptied = record == nil
    onEnqueued(entry)
    return Revised(record: record)
  }

  // MARK: - nội bộ

  /// Hàng vừa vào buổi đã chốt mang số kg ĐÃ GỬI (#527 1.9-D), như hàng nhận
  /// từ server (`DayProgress.remoteWeight`).
  ///
  /// RN gỡ set theo TÊN bài (`useRemoveSetFromSession`: set cuối trùng tên),
  /// nên không phụ thuộc đơn vị. Native gộp theo NỘI DUNG
  /// (`SessionRevisionMerge`), nên bản ghi lại phải tính ra đúng số đã gửi:
  /// không có mốc này, "135" gõ dưới lbs (gửi 61.23 kg) đọc lại thành 135 kg
  /// sau khi hồ sơ đổi sang kg → gỡ set ấy không khớp gì trên server, set nằm
  /// lại. Chỉ hàng có chữ gõ, tạ dương; hàng theo kế hoạch đã là kg chuẩn.
  static func anchoring(_ keys: some Sequence<String>, in progress: DayProgress, toKg: (Double) -> Double) -> DayProgress {
    var out = progress
    for k in keys {
      guard let text = out.weightText[k], out.remoteWeight[k]?.text != text,
        let v = Double(text.trimmingCharacters(in: .whitespaces)), v.isFinite, v > 0
      else { continue }
      out.remoteWeight[k] = RemoteWeight(text: text, kg: toKg(v))
    }
    return out
  }

  /// Nhận các mốc vừa ghi bền — chỉ khi ô vẫn đúng chữ ấy.
  private func adoptAnchors(_ anchored: DayProgress) {
    for (k, a) in anchored.remoteWeight where progress.weightText[k] == a.text && progress.remoteWeight[k] != a {
      progress.remoteWeight[k] = a
    }
  }

  /// Ngày chưa chốt: mọi hàng sửa được. Đã chốt: chỉ hàng CHƯA nằm trong buổi
  /// (hàng sẽ được nối thêm). Bỏ tick hàng đã ghi đi qua `removeLoggedSet`
  /// (có hộp hỏi lại và hoàn tác), không qua `toggle`.
  private func editable(_ key: String) -> Bool {
    loaded && !finishing && !olderProven.contains(key) && (loggedSessionId == nil || !loggedKeys.contains(key))
  }

  private func row(_ key: String) -> PlannedSet? { rows.first { $0.key == key } }

  /// Free workouts have no plan to keep.
  private var plannedToSave: [PlannedSet]? { plan.rows.isEmpty ? nil : plan.rows }

  private var dayState: DayState {
    DayState(
      progress: progress, loggedSessionId: loggedSessionId,
      loggedKeys: loggedSessionId == nil ? nil : loggedKeys.sorted(), loggedAt: loggedAt,
      loggedPR: loggedSessionId == nil ? nil : loggedPR,
      loggedRevision: loggedSessionId == nil ? nil : loggedRevision, loggedRpe: loggedRpe,
      loggedRpeSource: loggedSessionId == nil ? nil : loggedRpeSource,
      provenElsewhere: olderProven.isEmpty ? nil : olderProven.sorted(), planned: plannedToSave)
  }

  private func persist() async -> Bool {
    let state = dayState
    let store = self.store, key = self.key, userId = self.userId
    return await write({ try await store.saveDay(key, state, userId: userId) }) == nil
  }

  /// Xếp một lần ghi vào sau mọi lần ghi trước, đợi nó bền. `nil` = thành.
  ///
  /// `unsaved` chỉ nghe lần ghi MỚI NHẤT đã xong: bản chụp sau chứa mọi thứ
  /// của bản trước, nên một lần cũ hỏng được lần mới thành "chữa", còn một lần
  /// cũ thành không được xoá lỗi của lần mới hơn. Tầng lưu báo ngày đã bị chốt
  /// ở nơi khác thì màn chuyển sang đã chốt — đó không phải dữ liệu chưa bền.
  private func write(_ op: @escaping @Sendable () async throws -> Void) async -> (any Error)? {
    issued += 1
    let ticket = issued
    let previous = writes
    let task = Task<(any Error)?, Never> {
      _ = await previous?.value
      do {
        try await op()
        return nil
      } catch {
        return error
      }
    }
    writes = task
    let failure = await task.value
    if let logged = failure as? DayAlreadyLogged {
      loggedSessionId = logged.sessionId
    }
    if ticket > settled {
      settled = ticket
      unsaved = failure.flatMap { $0 is DayAlreadyLogged ? nil : LocalWriteError("\($0)") }
    }
    return failure
  }
}
