@testable import ASCNDCore
import Foundation
import Testing

/// Admin accounts and audit log: parsing of the `admin_*` rows and the role gate of `AdminBook`.
@MainActor
struct AdminBookTests {
  actor Remote: AdminRemote {
    var role = "admin"
    var calls: [String] = []
    var failing = false
    init(role: String = "admin") { self.role = role }
    func fail(_ on: Bool) { failing = on }
    func myRole() async throws -> String { role }
    func adminAudit(action: String?) async throws -> [JSONValue] {
      calls.append("audit:\(action ?? "all")")
      if failing { throw AdminFailure.offline }
      return [.object(["id": .number(7), "action": .string("ROLE_CHANGE"), "actor": .null])]
    }
    func adminUsers(query: String) async throws -> [JSONValue] {
      calls.append("users:\(query)")
      if failing { throw AdminFailure.offline }
      return [.object(["user_id": .string("u1"), "email": .string("a@b.c"), "role": .string("user")])]
    }
    func adminUser(id: String) async throws -> JSONValue {
      calls.append("user:\(id)")
      return .object(["user_id": .string(id), "profile": .object(["display_name": .string("Anna")])])
    }
    func setRole(user: String, role: AppRole, reason: String) async throws { calls.append("role:\(user):\(role.rawValue)") }
  }

  @Test func rowsFallBackFromNameToEmailToId() throws {
    func name(_ v: [String: JSONValue]) throws -> String {
      try #require(AdminUserRow(row: .object(v.merging(["user_id": .string("u")]) { a, _ in a }))).name
    }
    #expect(try name(["display_name": .string("Kiệt"), "email": .string("a@b.c")]) == "Kiệt")
    #expect(try name(["display_name": .string(""), "email": .string("a@b.c")]) == "a@b.c")
    #expect(try name([:]) == "u")
    #expect(AdminUserRow(row: .object([:])) == nil)
    #expect(AppRole.from("superadmin") == .user, "vai trò lạ là người thường")
  }

  @Test func auditActorFallsBackToHandleThenSystem() {
    func actor(_ v: JSONValue) -> String? { AdminAuditRow(row: .object(["id": .number(1), "actor": v])).actor }
    #expect(actor(.object(["user_id": .string("u"), "handle": .string("koa"), "display_name": .string("Koa")])) == "Koa")
    #expect(actor(.object(["user_id": .string("u"), "handle": .string("koa")])) == "@koa")
    #expect(actor(.object(["user_id": .string("u"), "handle": .string("")])) == "u")
    #expect(actor(.null) == nil)
  }

  /// Chỉ admin mới gọi dữ liệu quản trị; người khác dừng ở câu hỏi vai trò.
  @Test(arguments: ["user", "moderator"]) func othersSendNoAdminCall(role: String) async {
    let remote = Remote(role: role)
    let book = AdminBook(userId: "me", remote: remote)
    await book.load()
    #expect(book.phase == .notStaff)
    #expect(await remote.calls.isEmpty)
    #expect(await book.setRole(user: "u1", role: .admin, reason: "x") == .ignored)
    #expect(await remote.calls.isEmpty)
  }

  @Test func roleChangeNeedsAReasonAndNeverTargetsYourself() async {
    let remote = Remote()
    let book = AdminBook(userId: "me", remote: remote)
    await book.load()
    #expect(book.phase == .ready && book.users.map(\.userId) == ["u1"] && book.audit.map(\.action) == ["ROLE_CHANGE"])
    #expect(await book.setRole(user: "u1", role: .admin, reason: "  ") == .ignored)
    #expect(await book.setRole(user: "me", role: .user, reason: "x") == .ignored)
    #expect(await book.setRole(user: "u1", role: .admin, reason: "x") == .done)
    #expect(await remote.calls.filter { $0.hasPrefix("role:") } == ["role:u1:admin"])
  }

  /// Tìm hỏng thì báo lỗi, không để kết quả cũ dưới từ khoá mới.
  @Test func failedSearchShowsNoStaleRows() async {
    let remote = Remote()
    let book = AdminBook(userId: "me", remote: remote)
    await book.load()
    await remote.fail(true)
    await book.searchUsers("anna")
    #expect(book.phase == .failed && book.failure == .offline && book.users.isEmpty)
  }
}
