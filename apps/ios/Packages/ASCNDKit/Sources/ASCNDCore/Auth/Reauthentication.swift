public import Foundation

/// Re-authentication before account deletion (SEC-06): the server requires a strong sign-in within 10
/// minutes.
///
/// Đăng nhập lại ngay trước khi xoá tài khoản (Master Audit 28/11, SEC-06).
///
/// `delete-account` chỉ nhận token có một lần đăng nhập mạnh (mật khẩu /
/// Apple / Google) trong 10 phút vừa qua; phiên mở từ link đặt lại mật khẩu
/// không xoá được tài khoản. App hỏi đăng nhập lại bằng đúng cách tài khoản
/// dùng, rồi mới gọi xoá.
///
/// Apple và Google có thể chọn một tài khoản KHÁC trong tấm của hệ thống. Khi
/// đó phiên đã đổi sang người khác (và `SessionStore` đã dọn dữ liệu người
/// trước như mọi lần đổi tài khoản): KHÔNG được xoá — tài khoản bị xoá sẽ là
/// tài khoản vừa chọn, không phải tài khoản người dùng định xoá.
public enum ReauthFailure: Error, Sendable, Hashable {
  /// Không còn phiên, hay phiên không có email để hỏi mật khẩu.
  case notSignedIn
  /// Mật khẩu sai (hay server từ chối đăng nhập).
  case rejected
  /// Đã đăng nhập vào tài khoản khác — chưa xoá gì.
  case differentAccount
  /// Không tới được server.
  case offline
}

extension SessionStore {
  /// Đăng nhập lại bằng mật khẩu của chính email đang mở.
  public func reauthenticate(password: String) async throws(ReauthFailure) {
    guard let s = session, let email = s.email, !email.isEmpty else { throw .notSignedIn }
    do {
      try await authAPI.signIn(email: email, password: password)
    } catch {
      throw NetworkFailure.isOffline(error) ? .offline : .rejected
    }
    try await confirmSameAccount(s.userId)
  }

  /// Đăng nhập lại bằng Apple (token + nonce thô của đúng lượt vừa xin).
  public func reauthenticateWithApple(identityToken: String, rawNonce: String) async throws(ReauthFailure) {
    guard let s = session else { throw .notSignedIn }
    do {
      try await authAPI.signInWithApple(identityToken: identityToken, rawNonce: rawNonce)
    } catch {
      throw NetworkFailure.isOffline(error) ? .offline : .rejected
    }
    try await confirmSameAccount(s.userId)
  }

  /// Đăng nhập lại bằng Google. Người dùng đóng tấm Google → ném lỗi gốc
  /// (`CancellationError` / lỗi phiên web) để màn coi là huỷ, không phải lỗi.
  public func reauthenticateWithGoogle() async throws {
    guard let s = session else { throw ReauthFailure.notSignedIn }
    try await authAPI.signInWithGoogle()
    try await confirmSameAccount(s.userId)
  }

  private func confirmSameAccount(_ userId: String) async throws(ReauthFailure) {
    let now = try? await authAPI.currentSession()
    guard let now else { throw .notSignedIn }
    guard now.userId == userId else { throw .differentAccount }
  }
}
