public import Foundation
public import Observation

/// One `moderation_audit_log` row, append only.
public struct AdminAuditRow: Sendable, Hashable, Identifiable {
  public let id: Int
  public let action: String
  public let reason: String
  public let createdAt: String
  /// Tên hiển thị, rồi @handle, rồi id của người làm; `nil` là hệ thống.
  public let actor: String?

  public init(row: JSONValue) {
    id = AdminCount.of(row["id"])
    action = row["action"]?.stringValue ?? ""
    reason = row["reason"]?.stringValue ?? ""
    createdAt = row["created_at"]?.stringValue ?? ""
    let who = row["actor"]
    actor = who?["user_id"]?.stringValue.map { id in
      AdminUserRow.firstNonEmpty(who?["display_name"]?.stringValue, who?["handle"]?.stringValue.map { $0.isEmpty ? "" : "@\($0)" })
        ?? id
    }
  }
}

/// One account in the admin user list (`admin_users`).
public struct AdminUserRow: Sendable, Hashable, Identifiable {
  public let userId: String
  public let email: String?
  public let displayName: String?
  public let role: AppRole

  public var id: String { userId }
  public var name: String { Self.firstNonEmpty(displayName, email) ?? userId }

  public init?(row: JSONValue) {
    guard let userId = row["user_id"]?.stringValue else { return nil }
    self.userId = userId
    email = row["email"]?.stringValue
    displayName = row["display_name"]?.stringValue
    role = AppRole.from(row["role"]?.stringValue)
  }

  static func firstNonEmpty(_ values: String?...) -> String? {
    values.compactMap { $0 }.first { !$0.isEmpty }
  }
}

/// One account in detail (`admin_user`): identity, role and admin history.
public struct AdminUserDetail: Sendable, Hashable {
  public let userId: String
  public let email: String?
  public let displayName: String?
  public let role: AppRole
  public let history: [AdminAuditRow]

  public var name: String { AdminUserRow.firstNonEmpty(displayName, email) ?? userId }

  public init?(row: JSONValue) {
    guard let userId = row["user_id"]?.stringValue else { return nil }
    self.userId = userId
    email = row["email"]?.stringValue
    displayName = row["profile"]?["display_name"]?.stringValue
    role = AppRole.from(row["role"]?.stringValue)
    if case .array(let rows)? = row["history"] { history = rows.map(AdminAuditRow.init(row:)) } else { history = [] }
  }
}

/// Server side of the account and audit screens. Throws `AdminFailure`, already mapped.
public protocol AdminRemote: Sendable {
  func myRole() async throws -> String
  func adminAudit(action: String?) async throws -> [JSONValue]
  func adminUsers(query: String) async throws -> [JSONValue]
  func adminUser(id: String) async throws -> JSONValue
  func setRole(user: String, role: AppRole, reason: String) async throws
}

/// Admin panel of ONE account (admins only).
///
/// Bảng quản trị của MỘT tài khoản (chỉ admin).
@MainActor @Observable
public final class AdminBook {
  public let userId: String
  /// `nil` = chưa hỏi.
  public private(set) var role: AppRole?
  public private(set) var phase: AdminPhase = .loading
  public private(set) var failure: AdminFailure?
  public private(set) var users: [AdminUserRow] = []
  public private(set) var usersQuery = ""
  public private(set) var audit: [AdminAuditRow] = []
  public private(set) var auditAction: String?
  /// Quyết định đang có lệnh chưa xong (chặn bấm đúp).
  public private(set) var working: Set<String> = []

  // MARK: - Màn chi tiết một người

  public private(set) var userPhase: AdminPhase = .loading
  public private(set) var userFailure: AdminFailure?
  public private(set) var userDetail: AdminUserDetail?

  @ObservationIgnored private let remote: any AdminRemote
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var closed = false
  @ObservationIgnored private var currentUser: String?

  public init(userId: String, remote: any AdminRemote) {
    self.userId = userId
    self.remote = remote
  }

  public func close() { closed = true }

  public func settingRole(user: String) -> Bool { working.contains("role:\(user)") }

  /// Người dùng + nhật ký. Luôn hỏi lại vai trò trước; chỉ
  /// admin mới tải — moderator / người thường dừng ở `.notStaff`, không gọi
  /// RPC admin nào.
  public func load() async {
    generation += 1
    let gen = generation
    do {
      let role = try await checkRole()
      guard !closed, gen == generation else { return }
      guard role == .admin else {
        phase = .notStaff
        return
      }
      async let us = remote.adminUsers(query: usersQuery)
      async let au = remote.adminAudit(action: auditAction)
      let (u, a) = try await (us, au)
      guard !closed, gen == generation else { return }
      users = u.compactMap(AdminUserRow.init(row:))
      audit = a.map(AdminAuditRow.init(row:))
      failure = nil
      phase = .ready
    } catch {
      guard !closed, gen == generation else { return }
      failure = AdminFailure.map(error)
      if phase != .ready { phase = .failed }
    }
  }

  /// Tìm người dùng: chỉ đọc lại danh sách (màn chờ người gõ dừng 300ms rồi
  /// mới gọi, như RN — mỗi phím một lượt quét `auth.users` là phí).
  /// Xoá kết quả cũ + về `.loading` trước khi đọc (như `selectReports`,
  /// Devin #924): đọc hỏng thì màn hiện lỗi thay vì hiện kết quả cũ dưới
  /// truy vấn mới.
  public func searchUsers(_ query: String) async {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard q != usersQuery else { return }
    usersQuery = q
    guard role == .admin, !closed else { return }
    users = []
    phase = .loading
    do {
      users = try await remote.adminUsers(query: q).compactMap(AdminUserRow.init(row:))
      failure = nil
      phase = .ready
    } catch {
      guard !closed else { return }
      failure = AdminFailure.map(error)
      phase = .failed
    }
  }

  /// Lọc nhật ký theo hành động: chỉ đọc lại nhật ký. Xoá nhật ký cũ +
  /// về `.loading` trước khi đọc (như `selectReports`, Devin #924).
  public func selectAuditAction(_ action: String?) async {
    guard action != auditAction else { return }
    auditAction = action
    guard role == .admin, !closed else { return }
    audit = []
    phase = .loading
    do {
      audit = try await remote.adminAudit(action: action).map(AdminAuditRow.init(row:))
      failure = nil
      phase = .ready
    } catch {
      guard !closed else { return }
      failure = AdminFailure.map(error)
      phase = .failed
    }
  }

  /// Chi tiết một người.
  public func loadUser(id: String) async {
    currentUser = id
    if role == .user || role == .moderator {
      userPhase = .notStaff
      return
    }
    userPhase = .loading
    userFailure = nil
    userDetail = nil
    do {
      let row = try await remote.adminUser(id: id)
      guard !closed, currentUser == id else { return }
      guard let d = AdminUserDetail(row: row) else {
        userPhase = .failed
        userFailure = .server(code: nil)
        return
      }
      userDetail = d
      userPhase = .ready
    } catch {
      guard !closed, currentUser == id else { return }
      userPhase = .failed
      userFailure = AdminFailure.map(error)
    }
  }

  // MARK: - Quyết định

  /// Đổi vai trò, bắt buộc lý do. Không đổi vai trò của chính mình (server
  /// cũng chặn) và không hạ admin cuối cùng (server chặn — màn hiện lỗi).
  public func setRole(user: String, role: AppRole, reason: String) async -> AdminDecision {
    let key = "role:\(user)"
    guard self.role == .admin, !working.contains(key), !closed else { return .ignored }
    guard user != userId, !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .ignored }
    working.insert(key)
    defer { working.remove(key) }
    do {
      try await remote.setRole(user: user, role: role, reason: reason)
    } catch {
      return .failed(AdminFailure.map(error))
    }
    guard !closed else { return .done }
    await refreshAll()
    return .done
  }

  // MARK: - Nội bộ

  private func checkRole() async throws -> AppRole {
    let role = AppRole.from(try await remote.myRole())
    self.role = role
    return role
  }

  /// Đọc lại mọi danh sách + chi tiết đang mở (nếu có).
  private func refreshAll() async {
    await load()
    if let id = currentUser, userPhase == .ready {
      await loadUser(id: id)
    }
  }
}
