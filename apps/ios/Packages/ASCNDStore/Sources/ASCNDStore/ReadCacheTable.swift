public import ASCNDCore
import Foundation
import GRDB

/// The account `read_cache` currently serves — ONE gate for every per-user read model.
///
/// Tài khoản mà bảng `read_cache` đang phục vụ (#431) — MỘT chốt cho mọi
/// read model theo người dùng.
///
/// Không có chốt này, ranh giới giữa hai tài khoản chỉ dựa vào THỨ TỰ: đăng
/// xuất xoá bảng, đăng nhập dọn của người khác. Một lượt làm mới của người vừa
/// rời đi về SAU lượt xoá (mạng chậm, controller chưa kịp huỷ) ghi lại hồ sơ /
/// lịch sử / kế hoạch của họ lên đĩa — và nó nằm đó suốt lúc máy không ai đăng
/// nhập, cho tới khi người kế tiếp đăng nhập (#335 chỉ dọn ở thời điểm ấy).
///
/// Với chốt: đọc và ghi chỉ đi qua cho đúng người đang đăng nhập; mọi thứ khác
/// (người cũ, người khác, lúc không ai đăng nhập) là không có gì.
public final class AccountScope: @unchecked Sendable {
  public enum State: Sendable, Hashable {
    /// Chưa ai đặt chốt — công cụ / test dựng cache trực tiếp. App đặt
    /// `signedOut` ngay khi mở database.
    case unrestricted
    case signedIn(String)
    case signedOut
  }

  private let lock = NSLock()
  private var state: State = .unrestricted

  public init() {}

  public var current: State { lock.withLock { state } }

  public func signIn(_ userId: String) { lock.withLock { state = .signedIn(userId.lowercased()) } }
  public func signOut() { lock.withLock { state = .signedOut } }

  /// Chủ của hàng `workout_day` cũ (trước v4) — không tài khoản nào trùng.
  public static let legacyOwner = "#legacy"

  /// Chủ của dữ liệu theo người dùng lúc này: người đang đăng nhập; `""` khi
  /// chưa ai đặt chốt (công cụ / test); `nil` khi không ai đăng nhập — đọc
  /// không thấy gì, ghi bị từ chối.
  public var owner: String? {
    switch current {
    case .unrestricted: ""
    case .signedIn(let who): who
    case .signedOut: nil
    }
  }

  /// Hàng của `userId` có được đọc / ghi lúc này không.
  public func allows(_ userId: String) -> Bool { Self.allows(userId, in: current) }

  /// Chủ để ghi CHO `userId` (#454): `owner` nếu `userId` được phép, không
  /// thì `nil`. Đọc chốt MỘT lần — `owner` rồi `allows` riêng rẽ để hở một khe:
  /// đổi tài khoản giữa hai lần đọc thì phép ghi cho người mới mang chủ cũ.
  public func owner(writingFor userId: String) -> String? {
    let state = current
    guard Self.allows(userId, in: state) else { return nil }
    return switch state {
    case .unrestricted: ""
    case .signedIn(let who): who
    case .signedOut: nil
    }
  }

  private static func allows(_ userId: String, in state: State) -> Bool {
    let id = userId.lowercased()
    guard !id.isEmpty else { return false }
    return switch state {
    case .unrestricted: true
    case .signedIn(let who): who == id
    case .signedOut: false
    }
  }
}

/// Namespaces of `read_cache`; every per-user cache declares its `kind` here so a test can list them
/// all.
///
/// Các không gian tên của `read_cache` — mỗi cache theo người dùng khai báo
/// `kind` của nó ở ĐÂY, để một test liệt kê được tất cả (#431).
public enum ReadCacheNamespace {
  public static let templates = "templates"
  public static let recordBests = "record-bests"
  public static let lastPerformance = "last-performance"
  public static let workoutHistory = "workout-history"
  public static let exerciseInsights = "exercise-insights"
  public static let exerciseLibrary = "exercise-library"
  public static let exerciseGuide = "exercise-guide:"
  public static let onboardingDraft = "onboarding-draft"
  public static let onboardingCompleted = "onboarding-completed"
  public static let profile = "profile"
  public static let water = "water"
  public static let supplements = "supplements"

  /// `kind` đúng bằng.
  public static let fixed: Set<String> = [
    templates, recordBests, lastPerformance, workoutHistory, exerciseInsights, exerciseLibrary, onboardingDraft,
    onboardingCompleted, profile, water, supplements,
  ]
  /// `kind` = tiền tố + khoá (hướng dẫn theo bài × ngôn ngữ).
  public static let prefixes: [String] = [exerciseGuide]

  public static func isRegistered(_ kind: String) -> Bool {
    fixed.contains(kind) || prefixes.contains { kind.hasPrefix($0) && kind.count > $0.count }
  }
}

/// The ONLY door into `read_cache`: keyed by (user, namespace), through the account gate.
///
/// Cửa DUY NHẤT vào bảng `read_cache`: khoá (người, không gian tên), qua chốt
/// tài khoản. Mọi cache theo người dùng dùng nó thay vì tự viết SQL — chín bản
/// chép cùng một câu lệnh là chín chỗ có thể quên lọc `userId`.
///
/// Mọi lối — đọc, ghi, XOÁ — hỏi chốt TRONG giao dịch của chính nó (#459): hỏi
/// trước rồi mới xếp hàng chờ SQLite thì lượt ghi của A đã qua cửa có thể nằm
/// chờ qua cả đăng xuất lẫn lượt dọn, rồi ghi xuống sau đó. Trong giao dịch,
/// nó và lượt dọn (cũng là một giao dịch) xếp hàng nối nhau: hoặc nó chạy
/// trước và bị dọn, hoặc chạy sau và thấy chốt đã đóng. Xoá xuyên tài khoản
/// chỉ có ở `ReadCacheCleanup`.
struct ReadCacheTable: Sendable {
  let db: DatabaseQueue
  let accounts: AccountScope
  private let clock: any WallClock

  init(_ database: ASCNDDatabase, clock: any WallClock = SystemWallClock()) {
    db = database.queue
    accounts = database.accounts
    self.clock = clock
  }

  /// JSON thô của (người, kind); `nil` khi không có hoặc chốt không cho đọc.
  func string(userId: String, kind: String) async throws -> String? {
    try await db.read { [accounts] db in
      guard accounts.allows(userId) else { return nil }
      return try String.fetchOne(
        db, sql: "SELECT json FROM read_cache WHERE userId = ? AND kind = ?", arguments: [userId, kind])
    }
  }

  /// - Parameter lenient: bản lưu không giải mã được (bản build khác ghi) là
  ///   "không có" thay vì lỗi.
  func load<T: Decodable>(_ type: T.Type, userId: String, kind: String, lenient: Bool = false) async throws -> T? {
    guard let json = try await string(userId: userId, kind: kind) else { return nil }
    if lenient { return try? JSONDecoder().decode(T.self, from: Data(json.utf8)) }
    return try JSONDecoder().decode(T.self, from: Data(json.utf8))
  }

  /// Ghi đè (người, kind). Chốt không cho thì bỏ — không lỗi: lượt làm mới
  /// muộn của người đã rời đi không có gì để báo cho ai. Mỗi lần ghi đóng dấu
  /// `updatedAt` (v5): lượt cắt hướng dẫn theo tuổi đọc dấu này, không đọc
  /// lúc mở — "tuổi" là từ lần làm mới cuối, không phải lần xem cuối.
  func put(_ json: String, userId: String, kind: String) async throws {
    assert(ReadCacheNamespace.isRegistered(kind), "kind chưa khai báo trong ReadCacheNamespace: \(kind)")
    let stamped = clock.nowMillis().millis
    try await db.write { [accounts] db in
      guard accounts.allows(userId) else { return }
      try db.execute(
        sql: """
          INSERT INTO read_cache (userId, kind, json, updatedAt) VALUES (?, ?, ?, ?)
          ON CONFLICT(userId, kind) DO UPDATE SET json = excluded.json, updatedAt = excluded.updatedAt
          """,
        arguments: [userId, kind, json, stamped])
    }
  }

  func save<T: Encodable>(_ value: T, userId: String, kind: String) async throws {
    try await put(try OutboxStore.json(value), userId: userId, kind: kind)
  }

  /// Xoá (người, kind) — chỉ của người chốt cho phép (#459). Không thì bỏ, như
  /// `put`: A không xoá được của B, lúc không ai đăng nhập không xoá được của ai.
  func delete(userId: String, kind: String) async throws {
    try await db.write { [accounts] db in
      guard accounts.allows(userId) else { return }
      try db.execute(sql: "DELETE FROM read_cache WHERE userId = ? AND kind = ?", arguments: [userId, kind])
    }
  }
}

/// Cross-account cleanup of `read_cache`, for the session lifecycle only.
///
/// Dọn `read_cache` XUYÊN tài khoản — chỉ cho vòng đời phiên (`AppServices`):
/// hết phiên thì bỏ hết, phiên mới thì bỏ của mọi người khác. Không đi qua
/// chốt, nên không nằm trên `ReadCacheTable` — một cache thường không có lý do
/// gì để xoá hàng của người khác (#459).
public struct ReadCacheCleanup: Sendable {
  /// Trần hàng hướng dẫn (`exercise-guide:`) của một người (R2-SYNC-03): các
  /// kind cố định mỗi người một hàng theo khoá chính, chỉ kind theo bài ×
  /// ngôn ngữ mới phình theo số bài đã xem. Quá trần thì hàng lâu không làm
  /// mới nhất rời đi trước. Giá trị ghi ở
  /// `docs/CONSTRAINTS_AND_DEFERRED.md` §5 (17/11/2026).
  public static let maxExerciseGuideRows = 100
  /// Tuổi tối đa của một hàng hướng dẫn (30 ngày, R2-SYNC-03) kể từ lần làm
  /// mới cuối (`updatedAt`, v5).
  public static let exerciseGuideMaxAgeMillis: Int64 = 30 * 24 * 3_600_000

  private let db: DatabaseQueue

  public init(_ database: ASCNDDatabase) {
    db = database.queue
  }

  /// Bỏ mọi hàng của mọi người. Trả về số hàng bỏ.
  @discardableResult
  public func forgetEveryone() async throws -> Int {
    try await db.write { db in
      try db.execute(sql: "DELETE FROM read_cache")
      return db.changesCount
    }
  }

  /// Bỏ mọi hàng của người KHÁC `userId` — so không phân biệt hoa thường,
  /// như chốt (`AccountScope.allows`). Trả về số hàng bỏ.
  @discardableResult
  public func forgetEveryone(except userId: String) async throws -> Int {
    try await db.write { db in
      try db.execute(sql: "DELETE FROM read_cache WHERE lower(userId) != lower(?)", arguments: [userId])
      return db.changesCount
    }
  }

  /// Cắt hàng hướng dẫn (`exercise-guide:`) của `userId` về giới hạn
  /// (R2-SYNC-03): bỏ hàng quá tuổi kể từ lần làm mới cuối, rồi hàng lâu
  /// không làm mới nhất nếu còn quá trần. Hàng không có dấu (trước v5) không
  /// bị cắt theo tuổi — chỉ rời đi khi quá trần, trước hàng có dấu. Chỉ chạm
  /// kind hướng dẫn của đúng người ấy; kind cố định (kế hoạch, hồ sơ…) và
  /// hàng của người khác để nguyên. Cache thì tải lại được, nên cắt là an
  /// toàn. Trả về số hàng bỏ.
  @discardableResult
  public func pruneExerciseGuides(userId: String, now: EpochMillis) async throws -> Int {
    try await db.write { db in
      var rows: [(rowid: Int64, updatedAt: Int64?)] = []
      for row in try Row.fetchAll(
        db,
        sql: "SELECT rowid, updatedAt FROM read_cache WHERE lower(userId) = lower(?) AND kind LIKE ? ORDER BY rowid",
        arguments: [userId, ReadCacheNamespace.exerciseGuide + "%"])
      {
        let rowid: Int64 = row[0]
        let updatedAt: Int64? = row[1]
        rows.append((rowid, updatedAt))
      }
      let cutoff = now.millis - Self.exerciseGuideMaxAgeMillis
      var victims: [Int64] = []
      var survivors = rows.filter { row in
        if let updatedAt = row.updatedAt, updatedAt < cutoff {
          victims.append(row.rowid)
          return false
        }
        return true
      }
      if survivors.count > Self.maxExerciseGuideRows {
        // Cũ nhất trước: hàng không dấu trước, rồi theo dấu tăng dần; cùng
        // dấu thì hàng chèn trước (rowid nhỏ) trước.
        survivors.sort {
          switch ($0.updatedAt, $1.updatedAt) {
          case (nil, nil): $0.rowid < $1.rowid
          case (nil, _): true
          case (_, nil): false
          case (let a?, let b?): a == b ? $0.rowid < $1.rowid : a < b
          }
        }
        victims += survivors.prefix(survivors.count - Self.maxExerciseGuideRows).map(\.rowid)
      }
      for rowid in victims {
        try db.execute(sql: "DELETE FROM read_cache WHERE rowid = ?", arguments: [rowid])
      }
      return victims.count
    }
  }
}
