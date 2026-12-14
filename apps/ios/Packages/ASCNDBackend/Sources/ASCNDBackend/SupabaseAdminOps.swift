public import ASCNDCore
import Foundation
import Supabase

/// Admin operations through `admin_user_ai` / `admin_refund_ai_call` / `admin_ops_health`.
///
/// Vận hành cho admin: ba RPC của migration `20261214130000_xsuite_admin_ops.sql` (quyền kiểm ở
/// database — người không phải admin nhận 42501 → `.forbidden`).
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

  public func opsHealth() async throws -> JSONValue {
    do {
      return try await client.rpc("admin_ops_health").execute().value
    } catch {
      throw SupabaseModeration.failure(error)
    }
  }
}
