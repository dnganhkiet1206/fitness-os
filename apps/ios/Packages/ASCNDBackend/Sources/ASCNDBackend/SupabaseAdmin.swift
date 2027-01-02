public import ASCNDCore
import Foundation
import Supabase

/// Account and audit screens for admins, through the `admin_*` RPCs.
///
/// Mọi hàm tự kiểm quyền ở database; người thường gọi thì nhận 42501 → `.forbidden`.
public struct SupabaseAdmin: AdminRemote {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  /// `my_app_role()`: vai trò của chính người đang đăng nhập.
  public func myRole() async throws -> String {
    do {
      let role: String = try await client.rpc("my_app_role").execute().value
      return role
    } catch {
      throw Self.failure(error)
    }
  }

  /// Như RN: tối đa 200 dòng nhật ký.
  public func adminAudit(action: String?) async throws -> [JSONValue] {
    do {
      return rpcRows(try await client.rpc(
        "admin_audit", params: AuditParams(p_limit: 200, p_action: action)
      ).execute().value)
    } catch {
      throw Self.failure(error)
    }
  }

  public func adminUsers(query: String) async throws -> [JSONValue] {
    do {
      return rpcRows(try await client.rpc(
        "admin_users", params: UsersParams(p_query: query, p_limit: 100)
      ).execute().value)
    } catch {
      throw Self.failure(error)
    }
  }

  public func adminUser(id: String) async throws -> JSONValue {
    do {
      return try await client.rpc("admin_user", params: UserParams(p_user: id)).execute().value
    } catch {
      throw Self.failure(error)
    }
  }

  public func setRole(user: String, role: AppRole, reason: String) async throws {
    do {
      try await client.rpc(
        "admin_set_role", params: SetRoleParams(p_user: user, p_role: role.rawValue, p_reason: reason)
      ).execute()
    } catch {
      throw Self.failure(error)
    }
  }

  // MARK: - Nội bộ

  struct AuditParams: Encodable, Sendable {
    let p_limit: Int
    let p_action: String?
  }

  struct UsersParams: Encodable, Sendable {
    let p_query: String
    let p_limit: Int
  }

  struct SetRoleParams: Encodable, Sendable {
    let p_user: String
    let p_role: String
    let p_reason: String
  }

  struct UserParams: Encodable, Sendable {
    let p_user: String
  }

  private func rpcRows(_ v: JSONValue) -> [JSONValue] {
    if case .array(let a) = v { return a }
    return []
  }

  static func failure(_ error: any Error) -> AdminFailure {
    if NetworkFailure.isOffline(error) { return .offline }
    let code = (error as? PostgrestError)?.code
    if code == "42501" { return .forbidden }
    if code == "P0002" { return .gone }
    // Hạ admin cuối cùng: server chặn bằng 22023 — phân biệt bằng thông điệp
    // để màn hiện lỗi rõ thay vì "máy chủ lỗi".
    if code == "22023", (error as? PostgrestError)?.message.contains("cannot remove the last admin") == true {
      return .lastAdmin
    }
    return .server(code: code)
  }
}
