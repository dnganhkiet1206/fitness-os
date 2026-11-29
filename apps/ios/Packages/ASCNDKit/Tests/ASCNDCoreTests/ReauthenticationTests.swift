import ASCNDCore
import Foundation
import Testing

/// SEC-06: đăng nhập lại trước khi xoá tài khoản.
struct ReauthOutcomeTests {
  @Test func serverAskingForReauthIsItsOwnOutcome() {
    let body = Data(#"{"error":"reauth_required","partial":false}"#.utf8)
    #expect(AccountDeletion.outcome(status: 403, body: body) == .reauthRequired)
  }

  /// Chỉ đúng mã + đúng lỗi mới là "đăng nhập lại"; 403 khác vẫn là lỗi thường.
  @Test func otherForbiddenStaysAFailure() {
    #expect(AccountDeletion.outcome(status: 403, body: Data(#"{"error":"nope"}"#.utf8)) == .failed(partial: false))
    #expect(
      AccountDeletion.outcome(status: 500, body: Data(#"{"error":"reauth_required"}"#.utf8)) == .failed(partial: false))
  }

  @Test func providerReadsSupabaseMetadata() {
    #expect(AuthProvider(metadata: "email") == .email)
    #expect(AuthProvider(metadata: "apple") == .apple)
    #expect(AuthProvider(metadata: "google") == .google)
    #expect(AuthProvider(metadata: "github") == .other)
    #expect(AuthProvider(metadata: nil) == .other)
  }
}

/// `AuthAPI` giả: đăng nhập có thể ném lỗi, hay đổi sang tài khoản khác.
private final class ReauthAuth: AuthAPI, @unchecked Sendable {
  private let lock = NSLock()
  private var current: AuthSession?
  private var continuation: AsyncStream<(AuthEvent, AuthSession?)>.Continuation?
  var failure: (any Error)?
  /// Phiên sau khi đăng nhập lại (Apple/Google chọn tài khoản khác).
  var afterSignIn: AuthSession?
  private(set) var signIns: [(String, String)] = []

  init(session: AuthSession?) { current = session }
  func currentSession() async throws -> AuthSession? { lock.withLock { current } }
  func stateChanges() -> AsyncStream<(AuthEvent, AuthSession?)> { AsyncStream { c in lock.withLock { continuation = c } } }
  func signUp(email: String, password: String, name: String) async throws {}
  private func signedIn() throws {
    if let failure { throw failure }
    lock.withLock { if let afterSignIn { current = afterSignIn } }
  }
  func signIn(email: String, password: String) async throws {
    lock.withLock { signIns.append((email, password)) }
    try signedIn()
  }
  func signInWithApple(identityToken: String, rawNonce: String) async throws { try signedIn() }
  func signInWithGoogle() async throws { try signedIn() }
  func resetPassword(email: String) async throws {}
  func updatePassword(_ password: String) async throws {}
  func signOut() async throws {}
}

@MainActor
struct ReauthenticationTests {
  private let alice = AuthSession(userId: "u-alice", email: "a@example.com", provider: .email)
  private let bob = AuthSession(userId: "u-bob", email: "b@example.com", provider: .apple)

  private func store(_ api: ReauthAuth) async -> SessionStore {
    let s = SessionStore(api: api)
    await s.start()
    return s
  }

  /// Mật khẩu đi cùng ĐÚNG email đang mở — không phải email người dùng gõ.
  @Test func passwordUsesTheOpenAccountsEmail() async throws {
    let api = ReauthAuth(session: alice)
    let s = await store(api)
    try await s.reauthenticate(password: "hunter22")
    #expect(api.signIns.map(\.0) == ["a@example.com"])
    #expect(api.signIns.map(\.1) == ["hunter22"])
  }

  @Test func wrongPasswordIsRejected() async {
    let api = ReauthAuth(session: alice)
    struct Invalid: Error {}
    api.failure = Invalid()
    let s = await store(api)
    await #expect(throws: ReauthFailure.rejected) { try await s.reauthenticate(password: "x") }
  }

  @Test func offlineIsOffline() async {
    let api = ReauthAuth(session: alice)
    api.failure = URLError(.notConnectedToInternet)
    let s = await store(api)
    await #expect(throws: ReauthFailure.offline) { try await s.reauthenticate(password: "x") }
  }

  /// Apple/Google chọn tài khoản khác → không được xoá (tài khoản bị xoá sẽ
  /// là tài khoản vừa chọn).
  @Test func switchingAccountsIsRefused() async {
    let api = ReauthAuth(session: alice)
    api.afterSignIn = bob
    let s = await store(api)
    await #expect(throws: ReauthFailure.differentAccount) {
      try await s.reauthenticateWithApple(identityToken: "t", rawNonce: "n")
    }
    await #expect(throws: ReauthFailure.differentAccount) { try await s.reauthenticateWithGoogle() }
  }

  @Test func sameAccountViaAppleOrGooglePasses() async throws {
    let api = ReauthAuth(session: bob)
    let s = await store(api)
    try await s.reauthenticateWithApple(identityToken: "t", rawNonce: "n")
    try await s.reauthenticateWithGoogle()
  }

  @Test func signedOutCannotReauthenticate() async {
    let api = ReauthAuth(session: nil)
    let s = await store(api)
    await #expect(throws: ReauthFailure.notSignedIn) { try await s.reauthenticate(password: "x") }
  }
}
