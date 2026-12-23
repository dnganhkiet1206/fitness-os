public import Foundation
public import Observation

/// Workout history entry ("Logged sessions" screen).
///
/// Lịch sử buổi tập (#400) — màn "Các buổi đã tập" (`app/sessions.tsx`).
///
/// Nguồn baseline (`fac9ac2`):
/// - đọc: `useWorkoutSessions(90)` (`use-fitness-data.ts:848`) — các cột `id,
///   date_time, template_name, session_rpe, volume_load, pr_detected, sets`,
///   `user_id` của mình, mới trước;
/// - xoá: `useDeleteWorkoutSession` (`:210`) — `delete` theo `id` + `user_id`,
///   hỏi lại trước (`sessions.tsx:64`), rồi dựng lại `daily_log` của ngày ấy
///   và hôm nay.
///
/// Một dòng lịch sử — đúng các con số màn Tổng kết hiện cho buổi ấy, đếm cùng
/// một luật (`WorkoutSummary`).
public struct HistoryEntry: Sendable, Hashable, Codable, Identifiable {
  public let id: String
  public let at: EpochMillis
  public let templateName: String
  public let sessionRpe: Int
  /// Provenance is optional for backward-compatible cached history rows.
  public let sessionRpeSource: String?
  public let volumeKg: Int
  public let prDetected: Bool
  /// Set đã làm, không tính khởi động (như `WorkoutSummary.completedSets`).
  public let completedSets: Int
  public let exerciseCount: Int
  /// Cột `sets` nguyên văn — cho màn chi tiết (#428). Tuỳ chọn: cache ghi
  /// trước #428 không có, đọc ra `nil` (chi tiết khi ấy chưa có set, chờ lần
  /// làm mới) thay vì làm hỏng cả cache.
  public let sets: JSONValue?
  /// `volume_load` như đã lưu; `nil` khi cột trống (`volume_load != null` của
  /// `session-row.tsx` — không hiện "0 kg" cho một con số không có).
  public let volumeLoad: Int?

  public init(
    id: String, at: EpochMillis, templateName: String, sessionRpe: Int, volumeKg: Int, prDetected: Bool,
    completedSets: Int, exerciseCount: Int, sets: JSONValue? = nil, volumeLoad: Int? = nil,
    sessionRpeSource: String? = nil
  ) {
    self.id = id
    self.at = at
    self.templateName = templateName
    self.sessionRpe = sessionRpe
    self.sessionRpeSource = sessionRpeSource
    self.volumeKg = volumeKg
    self.prDetected = prDetected
    self.completedSets = completedSets
    self.exerciseCount = exerciseCount
    self.sets = sets
    self.volumeLoad = volumeLoad
  }

  /// Một hàng `workout_sessions` (server, hoặc payload outbox của buổi vừa
  /// chốt). Không có `id` hay thời điểm đọc được → `nil`: không đoán buổi ấy
  /// thuộc ngày nào.
  public init?(row: JSONValue) {
    guard let id = row["id"]?.stringValue, !id.isEmpty,
      let at = row["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
    else { return nil }
    let sets = PersonalRecords.sets(fromJSON: row["sets"])
    let counted = sets.filter { !$0.warmup && ($0.reps > 0 || ($0.durationSec ?? 0) > 0) }
    self.init(
      id: id.lowercased(), at: at,
      templateName: row["template_name"]?.stringValue ?? "Workout",
      sessionRpe: PersonalRecords.jsNumber(row["session_rpe"]).map { Int($0) } ?? 0,
      volumeKg: PersonalRecords.jsNumber(row["volume_load"]).map { Int($0) } ?? 0,
      prDetected: row["pr_detected"]?.boolValue == true,
      completedSets: counted.count,
      exerciseCount: Set(counted.map { PersonalRecords.exerciseKey($0.exerciseName) }).count,
      sets: row["sets"],
      volumeLoad: row["volume_load"] == nil || row["volume_load"] == .null
        ? nil : PersonalRecords.jsNumber(row["volume_load"]).map { Int($0) },
      sessionRpeSource: row["session_rpe_source"]?.stringValue)
  }

  /// Mới trước (`.order('date_time', { ascending: false })`); cùng thời điểm
  /// thì theo id, để thứ tự không đổi giữa hai lần đọc.
  static func newestFirst(_ a: HistoryEntry, _ b: HistoryEntry) -> Bool {
    a.at != b.at ? a.at > b.at : a.id < b.id
  }
}

/// Reads raw history rows from the server.
///
/// Đọc từ server (`ASCNDBackend.SupabaseHistorySource`): các hàng thô.
public protocol HistorySource: Sendable {
  func sessions(userId: String, since: EpochMillis) async throws -> [JSONValue]
}

/// Per-user history cache (`read_cache`).
///
/// Cache theo người dùng (`ASCNDStore`, bảng `read_cache`).
public protocol HistoryCache: Sendable {
  func load(userId: String) async throws -> [HistoryEntry]?
  func save(userId: String, _ entries: [HistoryEntry]) async throws
}

/// History read model, local-first (same pattern as `RecordBook` / `PerformanceBook`).
///
/// Read model lịch sử, local-first — cùng mẫu với `RecordBook` / `PerformanceBook`.
///
/// RN behavior: đọc 90 ngày mỗi lần mở màn; offline thì lỗi; xoá chỉ online,
///   đợi server rồi mới biến khỏi danh sách.
/// Native behavior: cache hiện ngay (kể cả offline); buổi vừa chốt hiện ngay,
///   không đợi sync (`absorb`, WH-4a); xoá biến khỏi danh sách ngay và đi qua
///   outbox (chạy cả offline, idempotent) — cùng đường xoá với #398.
/// Mở lại app (#429): lịch sử = bản server ⊕ buổi còn trong outbox
///   (`PendingSessions`) — buổi đã xoá mà lệnh xoá chưa gửi không sống lại,
///   buổi vừa chốt mà chưa gửi không biến mất.
/// Chưa port: dựng lại `daily_log` / readiness sau khi xoá (WH-3a) — thuộc
///   quyết định #266.
@MainActor @Observable
public final class HistoryBook {
  /// Cửa sổ của màn (`sessions.tsx:27`, `DAYS = 90`).
  public static let windowDays = 90

  public let userId: String
  /// Mới trước.
  public private(set) var entries: [HistoryEntry] = []
  /// Đã có gì để hiện chưa (cache hoặc server).
  public private(set) var loaded = false
  public private(set) var failure: TodayController.RefreshFailure?

  @ObservationIgnored private let source: any HistorySource
  @ObservationIgnored private let cache: any HistoryCache
  @ObservationIgnored private let store: any WorkoutStore
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let makeId: @Sendable () -> String
  @ObservationIgnored private let onEnqueued: @MainActor (OutboxEntry) -> Void
  @ObservationIgnored private let pending: (any PendingWrites)?
  @ObservationIgnored private var log = SessionChangeLog()
  /// Buổi đã xoá trên máy mà server có thể chưa biết — lần làm mới không được
  /// hồi sinh chúng trước khi lệnh xoá tới nơi.
  @ObservationIgnored private var deleted: Set<String> = []
  /// Buổi vừa xoá (id, thời điểm) — `WorkoutFlow` nối vào để Today, "lần
  /// trước" và buổi tập đang mở theo ngay.
  @ObservationIgnored public var onDeleted: (@MainActor (String, EpochMillis) async -> Void)?
  /// Buổi vừa được sửa số (`correct`): bảng kỷ lục, "lần trước", phân tích và bảng tập của ngày ấy theo.
  @ObservationIgnored public var onCorrected: (@MainActor (OutboxEntry) async -> Void)?
  /// Chỗ ghi bản sửa; `nil` = màn không mời sửa.
  @ObservationIgnored let outbox: (any PlanWriteStore)?
  public var canCorrect: Bool { outbox != nil }

  public init(
    userId: String, source: any HistorySource, cache: any HistoryCache, store: any WorkoutStore,
    clock: any WallClock = SystemWallClock(),
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in },
    pending: (any PendingWrites)? = nil, outbox: (any PlanWriteStore)? = nil
  ) {
    self.outbox = outbox
    self.pending = pending
    self.userId = userId
    self.source = source
    self.cache = cache
    self.store = store
    self.clock = clock
    self.makeId = makeId
    self.onEnqueued = onEnqueued
  }

  /// Cache trước, rồi server.
  public func load() async {
    if !loaded, let cached = try? await cache.load(userId: userId) {
      entries = cached.filter { !deleted.contains($0.id) }
      loaded = true
    }
    await refresh()
  }

  public func refresh() async {
    let since = clock.nowMillis() - Int64(Self.windowDays) * 86_400_000
    // Hàng chờ đọc TRƯỚC truy vấn (xem `SessionChangeLog`). Đọc hỏng (đĩa) thì
    // giữ nguyên thứ đang có thay vì coi là "không có gì chờ".
    let mark = log.mark
    guard let queued = await pending.changes(userId: userId) else { return }
    do {
      let fetched = try await source.sessions(userId: userId, since: since)
      let rows = PendingSessions.apply(queued + log.settle(since: mark), to: fetched)
      var seen = Set<String>()
      entries = rows.compactMap(HistoryEntry.init(row:))
        .filter { !deleted.contains($0.id) && seen.insert($0.id).inserted }
        .sorted(by: HistoryEntry.newestFirst)
      loaded = true
      failure = nil
      try? await cache.save(userId: userId, entries)
    } catch {
      failure = TodayController.failure([error])
    }
  }

  /// Hàng outbox vừa bền (chốt / nối / gỡ set / xoá): danh sách theo ngay.
  public func absorb(_ entry: OutboxEntry) async {
    if let change = SessionChange(entry, userId: userId) { log.record(change) }
    if entry.kind == WorkoutSessionRecord.deleteKind {
      guard let id = entry.payload["id"]?.stringValue else { return }
      deleted.insert(id)
      entries.removeAll { $0.id == id }
    } else {
      guard let e = HistoryEntry(row: entry.payload) else { return }
      deleted.remove(e.id)
      entries.removeAll { $0.id == e.id }
      entries.append(e)
      entries.sort(by: HistoryEntry.newestFirst)
    }
    loaded = true
    try? await cache.save(userId: userId, entries)
  }

  func newOperationId() -> String { makeId() }
  func now() -> EpochMillis { clock.nowMillis() }
  func corrected(_ entry: OutboxEntry) async {
    onEnqueued(entry)
    await onCorrected?(entry)
  }

  public enum DeleteRefusal: Error, Sendable, Hashable {
    /// Không có buổi này trong lịch sử của mình (WH-2b: không xoá được buổi
    /// của người khác — cache theo người dùng, server lọc thêm `user_id`).
    case notFound
    case storage(LocalWriteError)
  }

  /// Xoá một buổi (màn hỏi lại TRƯỚC, `sessions.tsx:64`). Bền trên máy rồi mới
  /// trả về; buổi biến khỏi danh sách ngay.
  ///
  /// Cùng một giao dịch: hàng outbox xoá + mở khoá ngày đã chốt trên máy (nếu
  /// buổi ấy được chốt ở máy này) — không thì Today vẫn "đã tập" và lần nối
  /// thêm sau dựng lại đúng buổi vừa xoá.
  public func delete(_ id: String) async throws(DeleteRefusal) {
    guard let victim = entries.first(where: { $0.id == id }) else { throw .notFound }
    let entry = OutboxEntry(
      id: "\(id)@del-\(makeId())", userId: userId, kind: WorkoutSessionRecord.deleteKind,
      payload: WorkoutSessionRecord.deletePayload(id: id, at: victim.at), createdAt: clock.nowMillis())
    do {
      try await store.commitDelete(sessionId: id, entry)
    } catch {
      throw .storage(LocalWriteError("\(error)"))
    }
    await absorb(entry)
    onEnqueued(entry)
    await onDeleted?(id, victim.at)
  }
}

/// Weekly volume for the history chart (Monday → Sunday, local days; empty weeks are zero).
///
/// Khối lượng theo tuần cho biểu đồ đầu màn Lịch sử (14/10): `count` tuần
/// gần nhất (Thứ Hai → Chủ nhật, theo ngày địa phương), tuần không tập là 0
/// — biểu đồ phải cho thấy chỗ trống chứ không co lại.
public enum HistoryWeeks {
  public struct Week: Sendable, Hashable, Identifiable {
    /// Thứ Hai của tuần.
    public let start: LocalDate
    public let volumeKg: Int
    public let sessions: Int
    public var id: LocalDate { start }
  }

  public static func weeks(
    _ entries: [HistoryEntry], count: Int = 8, timeZone: TimeZone, now: EpochMillis
  ) -> [Week] {
    let today = LocalDate(now, in: timeZone)
    let thisMonday = today.weekStart
    let starts = (0..<max(0, count)).reversed().map { thisMonday.adding(days: -7 * $0) }
    var volume: [LocalDate: Int] = [:]
    var sessions: [LocalDate: Int] = [:]
    for e in entries {
      let d = LocalDate(e.at, in: timeZone)
      let monday = d.weekStart
      volume[monday, default: 0] += e.volumeKg
      sessions[monday, default: 0] += 1
    }
    return starts.map { Week(start: $0, volumeKg: volume[$0] ?? 0, sessions: sessions[$0] ?? 0) }
  }

  /// Tên buổi để lọc: khác nhau, theo lần dùng gần nhất trước.
  public static func names(_ entries: [HistoryEntry]) -> [String] {
    var seen = Set<String>()
    return entries.sorted { $0.at > $1.at }.compactMap { seen.insert($0.templateName).inserted ? $0.templateName : nil }
  }
}
