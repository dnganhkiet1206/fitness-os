public import ASCNDCore
import Foundation
import GRDB

/// `WorkoutStore` on SQLite — same file as `OutboxStore`, so finishing a session is ONE transaction
/// (outbox row + finished day).
///
/// `WorkoutStore` trên SQLite — cùng tệp với `OutboxStore`, nên chốt buổi là
/// MỘT transaction thật: hàng outbox và ngày đã chốt cùng có hoặc cùng không.
///
/// Giữ đúng hợp đồng của `WorkoutStore` (ASCNDCore):
/// - trả về sau COMMIT;
/// - `commitFinish` idempotent theo id (INSERT OR IGNORE);
/// - ngày đã chốt là khoá, kiểm TRONG transaction: id khác → `DayAlreadyLogged`,
///   không ghi gì. Kiểm ở đây chứ không ở controller vì hai controller có thể
///   cùng mở một ngày, và chỉ tầng lưu thấy cả hai.
///
/// Theo tài khoản (#452): mỗi hàng `workout_day` có chủ — người đang đăng nhập
/// theo `AccountScope` của database (chốt DUY NHẤT, cùng chốt với
/// `read_cache`). Đọc / ghi / chốt / xoá chỉ chạm hàng của chủ ấy; không ai
/// đăng nhập thì đọc không thấy gì và ghi bị từ chối (`AccountScopeClosed`)
/// trước khi có gì bền. Chủ được đọc TRONG transaction, cùng lúc với phép ghi.
///
/// Hàng rào ghi (#454): mỗi phép ghi nói nó ghi cho ai — `saveDay(userId:)`,
/// `entry.userId` của `commitFinish` / `commitDelete`. Người ấy phải là người
/// đang đăng nhập (so như `AccountScope.allows`: không phân biệt hoa thường,
/// rỗng không bao giờ), không thì `AccountScopeClosed`, kiểm TRƯỚC câu lệnh
/// ghi đầu tiên của giao dịch — giao dịch chốt vẫn là tất-cả-hoặc-không. Không
/// thế thì lượt ghi muộn của controller của A, tới sau khi B đã đăng nhập,
/// được ghi dưới tên B: ngày của A dựng lại trong ngày của B, hàng outbox của
/// A nằm cạnh hàng của B.
public final class GRDBWorkoutStore: WorkoutStore {
  private let db: DatabaseQueue
  private let accounts: AccountScope

  public init(_ database: ASCNDDatabase) {
    db = database.queue
    accounts = database.accounts
  }

  /// Chủ của lượt ghi cho `userId`, hoặc từ chối: không ai đăng nhập, hay
  /// người đăng nhập không phải `userId`.
  private func writer(for userId: String) throws -> String {
    guard let owner = accounts.owner(writingFor: userId) else { throw AccountScopeClosed() }
    return owner
  }

  public func loadDay(_ key: String) async throws -> DayState? {
    try await db.read { [accounts] db in
      guard let owner = accounts.owner else { return nil }
      return try Self.day(db, owner, key)
    }
  }

  public func saveDay(_ key: String, _ state: DayState, userId: String) async throws {
    let json = try OutboxStore.json(state)
    try await db.write { db in
      let owner = try self.writer(for: userId)
      try Self.ensureUnlocked(db, owner, key, for: state.loggedSessionId)
      try Self.upsert(db, owner, key, json)
    }
  }

  @discardableResult
  public func commitFinish(_ key: String, _ state: DayState, _ entry: OutboxEntry) async throws -> Bool {
    let day = try OutboxStore.json(state)
    let row = try OutboxStore.json(entry)
    return try await db.write { db in
      let owner = try self.writer(for: entry.userId)
      try Self.ensureUnlocked(db, owner, key, for: state.loggedSessionId)
      try Self.upsert(db, owner, key, day)
      try db.execute(
        sql: "INSERT OR IGNORE INTO outbox (id, userId, entry) VALUES (?, ?, ?)",
        arguments: [entry.id, entry.userId, row])
      return db.changesCount > 0
    }
  }

  public func commitDelete(sessionId: String, _ entry: OutboxEntry) async throws {
    let row = try OutboxStore.json(entry)
    try await db.write { db in
      let owner = try self.writer(for: entry.userId)
      let exists = try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM outbox WHERE id = ?)", arguments: [entry.id]) ?? false
      guard !exists else { return }
      for key in try String.fetchAll(db, sql: "SELECT key FROM workout_day WHERE userId = ?", arguments: [owner]) {
        guard var state = try Self.day(db, owner, key), state.loggedSessionId == sessionId else { continue }
        state.loggedKeys = []
        // buổi đã xoá thì ngày về "chờ tập", không còn "đang tập dở" (12/11); số tạ / reps đã điền giữ lại
        state.progress.done = [:]
        state.progress.startedAt = nil
        try Self.upsert(db, owner, key, try OutboxStore.json(state))
      }
      try db.execute(
        sql: "INSERT OR IGNORE INTO outbox (id, userId, entry) VALUES (?, ?, ?)",
        arguments: [entry.id, entry.userId, row])
    }
  }

  /// Dọn điểm quay lại quá 14 ngày (`DayProgressStore.stale`). Ngày đã chốt
  /// cũng bị dọn: buổi của nó đã nằm ở outbox/server, và cửa sổ mở lại cũng
  /// chỉ 14 ngày. Trả về số ngày bỏ.
  ///
  /// CHỈ ngày của người đang đăng nhập (#469), như mọi lối khác của bảng:
  /// không ai đăng nhập → `AccountScopeClosed`, không chạm gì. Hàng của người
  /// khác / hàng `#legacy` không phải việc của lượt dọn này — chúng đi theo
  /// vòng đời phiên: `clearAll(except:)` lúc phiên mở dọn của mọi người khác,
  /// và kết thúc phiên không xoá gì nữa (R3-DATA-01) — ngày của người rời đi
  /// đỗ lại theo chủ như hàng đợi, chỉ đi khi người khác mở phiên, khi đã quá
  /// hạn lúc mở app (`pruneStaleDays(except:today:)`, ngoại lệ #469 — chỉ
  /// hàng quá hạn của người khác), hoặc khi tài khoản bị xoá (`purge(userId:)`).
  /// Chủ đọc trong giao dịch.
  @discardableResult
  public func pruneDays(today: LocalDate) async throws -> Int {
    try await db.write { [accounts] db in
      guard let owner = accounts.owner else { throw AccountScopeClosed() }
      let keys = try String.fetchAll(db, sql: "SELECT key FROM workout_day WHERE userId = ?", arguments: [owner])
      var removed = 0
      for k in DayProgressStore.stale(keys, today: today) {
        try db.execute(sql: "DELETE FROM workout_day WHERE userId = ? AND key = ?", arguments: [owner, k])
        removed += db.changesCount
      }
      return removed
    }
  }

  /// Dọn ngày đỗ quá hạn của mọi người TRỪ `userId` — lượt dọn lúc mở app
  /// (`AccountLifecycle.pruneParkedStaleDays`). Cùng cửa sổ và cùng ngữ nghĩa
  /// với `pruneDays` (`DayProgressStore.stale`, quá 14 ngày): ngày của tài
  /// khoản không bao giờ quay lại không nằm trên máy vô hạn, trong khi ngày
  /// trong cửa sổ của họ vẫn đỗ lại cho lần đăng nhập sau (R3-DATA-01).
  ///
  /// XUYÊN tài khoản như `clearAll(except:)` / `purge(userId:)`: không hỏi
  /// chốt — lúc mở app chốt còn đóng — nên CHỈ `AccountLifecycle` được gọi.
  /// `userId == nil` (không có phiên khôi phục) thì dọn ngày quá hạn của mọi
  /// người, kể cả hàng `#legacy`. So chủ không phân biệt hoa thường, như chốt.
  /// Trả về số ngày bỏ.
  @discardableResult
  public func pruneStaleDays(except userId: String?, today: LocalDate) async throws -> Int {
    let kept = (userId ?? "").lowercased()
    return try await db.write { db in
      var removed = 0
      for owner in try String.fetchAll(db, sql: "SELECT DISTINCT userId FROM workout_day") {
        guard kept.isEmpty || owner.lowercased() != kept else { continue }
        let keys = try String.fetchAll(db, sql: "SELECT key FROM workout_day WHERE userId = ?", arguments: [owner])
        for k in DayProgressStore.stale(keys, today: today) {
          try db.execute(sql: "DELETE FROM workout_day WHERE userId = ? AND key = ?", arguments: [owner, k])
          removed += db.changesCount
        }
      }
      return removed
    }
  }

  /// Tài khoản đã bị xoá trên server: bỏ hẳn ngày của nó — như
  /// `OutboxStore.purge(userId:)` bỏ hàng đợi của nó. Kết thúc phiên thường
  /// (đăng xuất, token hết hạn, đổi tài khoản) KHÔNG xoá gì nữa (R3-DATA-01):
  /// ngày của người rời đi đỗ lại theo chủ, và chỉ đi khi người KHÁC mở phiên
  /// (`clearAll(except:)`) hoặc khi chính tài khoản ấy bị xoá (hàm này). Trả
  /// về số ngày bỏ.
  @discardableResult
  public func purge(userId: String) async throws -> Int {
    try await db.write { db in
      try db.execute(sql: "DELETE FROM workout_day WHERE userId = ?", arguments: [userId.lowercased()])
      return db.changesCount
    }
  }

  /// Bỏ ngày của mọi người TRỪ `userId` (#455): lúc phiên mở, dọn ngày của
  /// người trước (kể cả hàng `#legacy`) để người mới không thấy gì của họ.
  /// Khi đổi thẳng tài khoản, người mới có thể đã đăng nhập và ghi TRƯỚC khi
  /// lượt dọn này chạy tới — ngày của họ được giữ.
  @discardableResult
  public func clearAll(except userId: String) async throws -> Int {
    try await db.write { db in
      try db.execute(sql: "DELETE FROM workout_day WHERE userId != ?", arguments: [userId.lowercased()])
      return db.changesCount
    }
  }

  /// Blob không giải mã được (bản build khác ghi, tệp hỏng) = không có điểm
  /// quay lại: bắt đầu lại ngày, như baseline ("a corrupt entry is not worth a
  /// crash — start the workout fresh", `day-plan.tsx:906`).
  ///
  /// Trước đây lỗi giải mã được ném ra. `ensureUnlocked` cũng đọc qua hàm này,
  /// nên mọi `saveDay` / `commitFinish` của ngày ấy hỏng VĨNH VIỄN: không lưu
  /// được set nào, không chốt được buổi nào. Lỗi của SQLite vẫn ném như cũ.
  private static func day(_ db: Database, _ owner: String, _ key: String) throws -> DayState? {
    guard
      let json = try String.fetchOne(
        db, sql: "SELECT state FROM workout_day WHERE userId = ? AND key = ?", arguments: [owner, key])
    else { return nil }
    return try? JSONDecoder().decode(DayState.self, from: Data(json.utf8))
  }

  private static func ensureUnlocked(_ db: Database, _ owner: String, _ key: String, for id: String?) throws {
    if let logged = try day(db, owner, key)?.loggedSessionId, logged != id {
      throw DayAlreadyLogged(sessionId: logged)
    }
  }

  private static func upsert(_ db: Database, _ owner: String, _ key: String, _ json: String) throws {
    try db.execute(
      sql: """
        INSERT INTO workout_day (userId, key, state) VALUES (?, ?, ?)
        ON CONFLICT(userId, key) DO UPDATE SET state = excluded.state
        """,
      arguments: [owner, key, json])
  }
}

/// Refused: writing `workout_day` with nobody signed in, or for someone other than the signed-in user.
///
/// Ghi `workout_day` khi không ai đăng nhập (#452), hoặc cho người không phải
/// người đang đăng nhập (#454): từ chối trước khi có gì bền — lượt ghi muộn
/// của người vừa rời đi không dựng lại ngày của họ, ở máy trống hay trong
/// phiên của người kế tiếp.
public struct AccountScopeClosed: Error, Sendable, Hashable {
  public init() {}
}
