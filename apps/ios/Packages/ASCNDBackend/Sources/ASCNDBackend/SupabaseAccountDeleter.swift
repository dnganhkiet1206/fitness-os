public import ASCNDCore
import Foundation
import Supabase

/// Calls `delete-account` with the session token (identity from the token, never the body); reads the
/// error body to keep `partial`.
///
/// Gọi `delete-account` bằng token của phiên (danh tính lấy từ token, không từ
/// thân yêu cầu). Đọc cả thân lỗi để giữ cờ `partial`.
public struct SupabaseAccountDeleter: AccountDeleter {
  private let client: SupabaseClient

  public init(backend: Backend) {
    self.client = backend.client
  }

  public func deleteAccount(appleAuthorizationCode: String?) async -> AccountDeletion {
    guard let session = try? await client.auth.session else { return .notSignedIn }
    var body: [String: String] = [:]
    if let appleAuthorizationCode { body["apple_authorization_code"] = appleAuthorizationCode }
    do {
      try await client.functions.invoke(
        EdgeFunction.Name.deleteAccount.rawValue,
        options: FunctionInvokeOptions(headers: ["Authorization": "Bearer \(session.accessToken)"], body: body))
      return .deleted
    } catch let FunctionsError.httpError(code, data) {
      return AccountDeletion.outcome(status: code, body: data)
    } catch {
      return AccountDeletion.outcome(transport: error)
    }
  }
}
