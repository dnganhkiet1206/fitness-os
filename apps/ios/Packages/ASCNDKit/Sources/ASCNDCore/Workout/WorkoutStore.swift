public import Foundation

/// Durable state of a workout day — what must survive an app kill.
///
/// Trạng thái bền của một ngày tập — thứ phải sống sót khi app bị kill.
///
/// `progress` là điểm quay lại của baseline (`routine-day:<ngày>:<template>`).
/// `loggedSessionId` là thứ baseline KHÔNG có ở máy: ở RN, "ngày này đã chốt"
/// đọc từ server (`sessions.length > 0`) hoặc từ mutation đang treo
/// (`queue.isPending`). Native ghi nó cùng giao dịch với hàng outbox, nên mở lại
/// app lúc offline vẫn biết ngày đã chốt và nút Chốt vẫn tắt — luật chặn ghi
/// trùng không phụ thuộc vào việc có sóng hay không.
public struct DayState: Sendable, Hashable, Codable {
  public var progress: DayProgress
  public var loggedSessionId: String?
  /// Các hàng đã nằm trong buổi (#296) — hàng tick SAU khi chốt mà không có
  /// ở đây là hàng được nối thêm (`pendingRows` của baseline). `nil` (blob cũ)
  /// = mọi hàng đã tick lúc ấy.
  public var loggedKeys: [String]?
  /// Thời điểm đóng dấu của buổi — lần nối thêm ghi lại đúng dấu ấy.
  public var loggedAt: EpochMillis?
  /// `pr_detected` của buổi: chỉ bật lên, không bao giờ tắt (`use-fitness-data.ts:673`).
  public var loggedPR: Bool?
  /// Số bản ghi lại đã sinh cho buổi (#398) — id hàng outbox `"<buổi>@r<n>"`.
  /// Đếm, không suy từ số set: gỡ set rồi nối lại cho cùng số set, và id trùng
  /// một bản còn chờ gửi thì `INSERT OR IGNORE` lặng lẽ bỏ bản mới.
  public var loggedRevision: Int?
  /// `session_rpe` đã ghi: gỡ set không làm nó giảm (`use-fitness-data.ts:756`).
  public var loggedRpe: Int?
  /// Provenance of the persisted session RPE; nil in legacy day-state blobs.
  public var loggedRpeSource: String?
  /// Bản nháp của màn ghi buổi thủ công (#418) — `nil` với ngày theo kế hoạch.
  public var manual: ManualDraft?
  /// Hàng do một buổi KHÁC (cũ hơn, cùng ngày, ghi ở máy khác) chứng minh: đã
  /// tích, khoá, không phải hàng mới để nối (#523). `nil` (blob cũ) = không có.
  public var provenElsewhere: [String]?
  /// The planned rows this day was trained with. Row keys are positions ("exercise-set"), so once the template can be
  /// edited, ticks read against the new template would land on other exercises. `nil` (older blob) = today's template.
  ///
  /// Các hàng kế hoạch của chính ngày này. Khoá hàng là vị trí, nên sửa mẫu mà không giữ bản cũ thì dấu tích của bài
  /// này hiện thành của bài khác.
  public var planned: [PlannedSet]?

  public init(
    progress: DayProgress = DayProgress(), loggedSessionId: String? = nil,
    loggedKeys: [String]? = nil, loggedAt: EpochMillis? = nil, loggedPR: Bool? = nil,
    loggedRevision: Int? = nil, loggedRpe: Int? = nil, loggedRpeSource: String? = nil, manual: ManualDraft? = nil,
    provenElsewhere: [String]? = nil, planned: [PlannedSet]? = nil
  ) {
    self.progress = progress
    self.loggedSessionId = loggedSessionId
    self.loggedKeys = loggedKeys
    self.loggedAt = loggedAt
    self.loggedPR = loggedPR
    self.loggedRevision = loggedRevision
    self.loggedRpe = loggedRpe
    self.loggedRpeSource = loggedRpeSource
    self.manual = manual
    self.provenElsewhere = provenElsewhere
    self.planned = planned
  }

  /// Does this day hold work: a ticked set, or sets already in a logged session?
  ///
  /// Ngày đã có việc làm: có set đã tích, hay buổi đã ghi còn set.
  var isTouched: Bool {
    progress.done.values.contains(true) || (loggedSessionId != nil && loggedKeys?.isEmpty != true)
  }

  /// The rows to show for this day when the template now says `current`: the ones it was trained with if it holds work,
  /// else the template's. An untouched day drops numbers typed for a row that is now another exercise.
  ///
  /// Hàng để mở lại ngày này khi mẫu đang là `current`.
  func reopened(on current: [PlannedSet]) -> (rows: [PlannedSet], progress: DayProgress) {
    guard let planned, planned != current else { return (current, progress) }
    if isTouched { return (planned, progress) }
    let now = Dictionary(current.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    var kept = progress
    for old in planned where now[old.key].map(WorkoutFocus.exerciseKey) != WorkoutFocus.exerciseKey(old) {
      kept.forget(row: old.key)
    }
    return (current, kept)
  }
}

/// Storage port of the workout screen; `ASCNDStore` (GRDB) implements it, tests use an in-memory one.
///
/// Cổng lưu của màn tập. Core chỉ biết hợp đồng; `ASCNDStore` (GRDB) hiện thực
/// nó ở A2, test dùng bản trong bộ nhớ.
///
/// Hợp đồng — mọi hiện thực phải giữ:
/// - hàm trả về thì dữ liệu ĐÃ bền (commit xong), không phải "đã xếp hàng ghi";
/// - `commitFinish` là MỘT giao dịch: hàng outbox và trạng thái ngày cùng có
///   hoặc cùng không. Kill giữa chừng không bao giờ để lại "outbox có buổi mà
///   ngày chưa chốt" (chốt lại được → buổi thứ hai) hay ngược lại (ngày chốt mà
///   buổi không bao giờ gửi → mất set);
/// - `commitFinish` idempotent theo `entry.id`: gọi lại với cùng id không chèn
///   hàng thứ hai (INSERT OR IGNORE), và trả `false`;
/// - ngày đã chốt là KHOÁ, kiểm trong chính giao dịch: `commitFinish` /
///   `saveDay` mang `state.loggedSessionId` khác buổi đã chốt ném `DayAlreadyLogged`
///   và không ghi gì. Id idempotent chỉ chặn được cùng một controller bấm lại;
///   hai controller cùng mở một ngày (hai màn, khôi phục chồng lên nhau) sinh
///   hai id — chỉ khoá ở tầng lưu mới chặn được buổi thứ hai, và chặn được bản
///   chụp cũ "mở khoá" ngày đã chốt.
/// - mỗi phép ghi nói nó ghi CHO AI (#454): `saveDay(userId:)`, và
///   `entry.userId` của `commitFinish` / `commitDelete`. Bản lưu theo tài khoản
///   (GRDB) từ chối — trước khi có gì bền — phép ghi cho người không phải người
///   đang đăng nhập, hay khi không ai đăng nhập: lượt ghi muộn của controller
///   cũ không lọt vào ngày của người kế tiếp.
public protocol WorkoutStore: Sendable {
  func loadDay(_ key: String) async throws -> DayState?
  func saveDay(_ key: String, _ state: DayState, userId: String) async throws
  /// `true` nếu hàng outbox mới được chèn, `false` nếu id đã có từ trước.
  @discardableResult
  func commitFinish(_ key: String, _ state: DayState, _ entry: OutboxEntry) async throws -> Bool

  /// Xoá cả buổi từ lịch sử (#400): MỘT giao dịch — hàng outbox xoá, và mọi
  /// ngày trên máy đã chốt bằng `sessionId` thôi giữ set nào trong buổi
  /// (`loggedKeys` rỗng: Today hết "đã tập", tick lại thì nối thêm dựng lại
  /// buổi) và bỏ mọi tick (12/11: ngày về "chờ tập", không còn "đang tập dở"; số đã
  /// điền giữ lại). Id hàng outbox đã có → không ghi lại gì.
  func commitDelete(sessionId: String, _ entry: OutboxEntry) async throws
}

/// The day was already finished with session `sessionId` — not a disk error, nothing to retry.
///
/// Ngày đã được chốt bằng buổi `sessionId` — bởi controller khác, hay trước
/// lần mở này. Không phải lỗi đĩa: không có gì để thử lại.
public struct DayAlreadyLogged: Error, Sendable, Hashable {
  public let sessionId: String
  public init(sessionId: String) { self.sessionId = sessionId }
}

/// A LOCAL write error (to the device), unlike `WriteFailure` (to the server): nothing is durable, the
/// screen must say so.
///
/// Lỗi ghi XUỐNG MÁY — khác hẳn `WriteFailure` (ghi lên server). Ghi máy hỏng
/// thì không có gì để thử lại sau: dữ liệu chưa bền, và màn phải nói thế.
public struct LocalWriteError: Error, Sendable, Hashable {
  public let message: String
  public init(_ message: String) { self.message = message }
}

extension LocalDate {
  /// Ngày lịch của thời điểm `t` ở múi `timeZone` — "hôm nay" của người dùng.
  /// Lệch múi lấy tại chính thời điểm ấy, nên đúng cả ngày đổi giờ.
  public init(_ t: EpochMillis, in timeZone: TimeZone) {
    let offset = Int64(timeZone.secondsFromGMT(for: t.date)) * 1000
    let local = t.millis + offset
    let dayMs: Int64 = 86_400_000
    let days = local >= 0 ? local / dayMs : (local - dayMs + 1) / dayMs
    self.init(daysSinceEpoch: Int(days))
  }
}
