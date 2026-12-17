public import ASCNDCore
import Foundation
import Supabase

/// Admin operations through `admin_user_ai` / `admin_refund_ai_call` / `admin_ops_health` and
/// `admin_reset_ai_usage` (today's free AI calls of one account).
///
/// Vận hành cho admin: ba RPC của migration `20261214130000_xsuite_admin_ops.sql` và reset lượt
/// hôm nay của `20261217160000_xsuite_admin_ai_usage_reset.sql` (quyền kiểm ở database — người
/// không phải admin nhận 42501 → `.forbidden`).
public struct SupabaseAdminOps: AdminOpsRemote {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func myRole() async throws -> String {
    do {
      let role: String = try await client.rpc("my_app_role").execute().value
      return role
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func userAI(id: String) async throws -> JSONValue {
    do {
      return try await client.rpc("admin_user_ai", params: ["p_user": id]).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func refundAICall(operation: String, reason: String) async throws -> JSONValue {
    do {
      return try await client.rpc(
        "admin_refund_ai_call", params: ["p_reservation": operation, "p_reason": reason]
      ).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func resetAIUsage(user: String, kind: String?, reason: String) async throws -> JSONValue {
    do {
      return try await client.rpc(
        "admin_reset_ai_usage", params: ResetParams(p_user: user, p_kind: kind, p_reason: reason)
      ).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  /// `nil` kind is sent as `null` (every feature), so PostgREST picks the 3-argument function.
  struct ResetParams: Encodable, Sendable {
    let p_user: String
    let p_kind: String?
    let p_reason: String

    func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(p_user, forKey: .p_user)
      try c.encode(p_kind, forKey: .p_kind)
      try c.encode(p_reason, forKey: .p_reason)
    }

    enum CodingKeys: String, CodingKey { case p_user, p_kind, p_reason }
  }

  public func aiSwitches() async throws -> JSONValue {
    do {
      return try await client.rpc("admin_ai_switches").execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  public func setAISwitch(kind: String, enabled: Bool, reason: String?) async throws -> JSONValue {
    do {
      return try await client.rpc(
        "admin_set_ai_switch", params: SwitchParams(p_kind: kind, p_enabled: enabled, p_reason: reason)
      ).execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }

  /// `nil` được mã hoá thành `null` để PostgREST chọn đúng hàm 3 tham số.
  struct SwitchParams: Encodable, Sendable {
    let p_kind: String
    let p_enabled: Bool
    let p_reason: String?

    func encode(to encoder: any Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(p_kind, forKey: .p_kind)
      try c.encode(p_enabled, forKey: .p_enabled)
      try c.encode(p_reason, forKey: .p_reason)
    }

    enum CodingKeys: String, CodingKey { case p_kind, p_enabled, p_reason }
  }

  public func opsHealth() async throws -> JSONValue {
    do {
      return try await client.rpc("admin_ops_health").execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }
}
