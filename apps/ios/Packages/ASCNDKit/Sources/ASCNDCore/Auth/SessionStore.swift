public import Foundation
public import Observation

/// The signed-in session as the rest of the app sees it.
///
/// Phiên đăng nhập như phần còn lại của app thấy nó.
public struct AuthSession: Sendable, Hashable {
  public let userId: String
  public let email: String?
  /// Cách tài khoản được tạo (`app_metadata.provider`) — màn xoá tài khoản hỏi
  /// đăng nhập lại bằng đúng cách ấy (SEC-06).
  public let provider: AuthProvider
  public init(userId: String, email: String?, provider: AuthProvider = .email) {
    self.userId = userId
    self.email = email
    self.provider = provider
  }
}

/// The account's sign-in provider (email, Apple, Google).
///
/// Nhà cung cấp đăng nhập của tài khoản.
public enum AuthProvider: String, Sendable, Hashable {
  case email, apple, google, other

  /// Đọc `app_metadata.provider` của Supabase; lạ hay thiếu → `.other`.
  public init(metadata: String?) {
    self = metadata.flatMap(AuthProvider.init(rawValue:)) ?? .other
  }
}

/// Session events from the backend, without exposing Supabase types.
///
/// Những gì backend báo về phiên — đủ cho app, không lộ kiểu của supabase.
public enum AuthEvent: Sendable, Hashable {
  case initialSession, signedIn, signedOut, tokenRefreshed, userUpdated, passwordRecovery, other
}

/// Port to the authentication service. Real implementation wraps supabase-swift; tests use a fake, so
/// `SessionStore` runs on Linux.
///
/// Cổng tới dịch vụ đăng nhập. Bản thật bọc supabase-swift (`ASCNDBackend`);
/// test dùng bản giả — nên `SessionStore` chạy được trên Linux.
public protocol AuthAPI: Sendable {
  /// Phiên đang lưu (Keychain). Ném lỗi = không đọc được.
  func currentSession() async throws -> AuthSession?
  /// Mọi thay đổi phiên, kể cả những thay đổi không do nút nào (token hết
  /// hạn, tài khoản bị xoá, đổi mật khẩu ở máy khác).
  func stateChanges() -> AsyncStream<(AuthEvent, AuthSession?)>
  func signUp(email: String, password: String, name: String) async throws
  func signIn(email: String, password: String) async throws
  func signInWithApple(identityToken: String, rawNonce: String) async throws
  /// Google qua OAuth của Supabase. PHẢI là yêu cầu của giao thức (không chỉ có ở
  /// `extension`): gọi qua `any AuthAPI` thì bản trong extension luôn thắng bản thật.
  func signInWithGoogle() async throws
  func resetPassword(email: String) async throws
  /// Đổi mật khẩu của phiên đang mở (`auth.updateUser({ password })`). Nên
  /// ném `PasswordChangeFailure` đã gọi đúng tên.
  func updatePassword(_ password: String) async throws
  func signOut() async throws
  /// Mở phiên từ link email (`auth.session(from:)`). Nên ném
  /// `AuthLinkFailure` đã gọi đúng tên.
  func session(from url: URL) async throws
}

extension AuthAPI {
  /// Mặc định: không hỗ trợ link — bản giả trong test không cần viết.
  public func session(from url: URL) async throws { throw AuthLinkFailure.invalid }
  /// Mặc định: không có Google (bản giả trong test).
  public func signInWithGoogle() async throws { throw AuthLinkFailure.invalid }
}

/// The app's sign-in state — one observable source. Every way a session ends runs the per-user cleanup.
///
/// Trạng thái đăng nhập của app — một nguồn, quan sát được.
///
/// Theo `native/src/hooks/use-auth.tsx` @ fac9ac2:
/// - đọc phiên lỗi thì là ĐÃ ĐĂNG XUẤT, không kẹt ở "đang tải" (màn chờ không
///   bao giờ được là một ngõ cụt);
/// - MỌI cách một phiên kết thúc — không chỉ nút Đăng xuất — đều chạy dọn dẹp
///   dữ liệu của người dùng (`forgetPreviousAccount`): refresh token hết hạn,
///   tài khoản bị xoá, đổi mật khẩu ở máy khác đều đi qua sự kiện `signedOut`;
/// - đăng xuất bằng nút thì đợi dọn xong rồi mới trả về — "đã đăng xuất" nghĩa
///   là việc dọn đã xong. Dọn chạy hai lần là vô hại (idempotent).
@MainActor
@Observable
public final class SessionStore {
  public enum Phase: Sendable, Hashable {
    case loading
    case signedOut
    case signedIn(AuthSession)
  }

  public private(set) var phase: Phase = .loading
  /// Link email auth đang mở (`open(_:)`); `nil` khi không có.
  public private(set) var authLink: AuthLinkState?

  public var session: AuthSession? {
    if case .signedIn(let s) = phase { return s }
    return nil
  }

  @ObservationIgnored private let api: any AuthAPI
  /// Cho các phần mở rộng trong module (đổi mật khẩu, #423).
  var authAPI: any AuthAPI { api }
  /// Dọn dữ liệu của người dùng vừa rời đi (hàng đợi offline theo #241, cache,
  /// tiến độ ngày…). Mỗi chủ dữ liệu tự đăng ký phần của mình.
  @ObservationIgnored private var cleanups: [@MainActor @Sendable () async -> Void] = []
  @ObservationIgnored private var listener: Task<Void, Never>?

  public init(api: any AuthAPI) {
    self.api = api
  }

  public func onSignedOut(_ cleanup: @escaping @MainActor @Sendable () async -> Void) {
    cleanups.append(cleanup)
  }

  /// Đọc phiên đã lưu rồi nghe mọi thay đổi. Gọi một lần lúc app mở.
  public func start() async {
    guard listener == nil else { return }
    let changes = api.stateChanges()
    listener = Task { [weak self] in
      for await (event, session) in changes {
        await self?.apply(event, session)
      }
    }
    do {
      let s = try await api.currentSession()
      // Nếu sự kiện đến trước và đã quyết, đừng đè bằng kết quả đọc muộn.
      if phase == .loading { phase = s.map(Phase.signedIn) ?? .signedOut }
    } catch {
      if phase == .loading { phase = .signedOut }
    }
  }

  public func stop() {
    listener?.cancel()
    listener = nil
  }

  private func apply(_ event: AuthEvent, _ session: AuthSession?) async {
    let previous = self.session?.userId
    phase = session.map(Phase.signedIn) ?? .signedOut
    // `initialSession` không có phiên là một lần mở app chưa từng đăng nhập —
    // không phải một lần đăng xuất, không có gì của ai để dọn.
    let ended = event == .signedOut || (previous != nil && session == nil && event != .initialSession)
    // Đổi thẳng sang tài khoản khác, không có `signedOut` xen giữa.
    // RN behavior: chỉ dọn khi `SIGNED_OUT` (`use-auth.tsx:112`) — người sau
    //   thừa hưởng dữ liệu trên máy của người trước nếu phiên bị thay thẳng.
    // Native behavior: đổi `userId` cũng là kết thúc phiên của người trước.
    // Reason: an toàn dữ liệu. Test: switchingAccountsRunsCleanup.
    let switched = previous != nil && session != nil && session?.userId != previous
    if ended || switched {
      await runCleanups()
    }
  }

  private func runCleanups() async {
    for c in cleanups { await c() }
  }

  public func signIn(email: String, password: String) async throws {
    try await api.signIn(email: email, password: password)
  }

  /// Kết quả đăng ký: dự án bật xác nhận email thì Supabase tạo tài khoản mà KHÔNG
  /// mở phiên — màn đăng ký phải nói "kiểm tra email", không im lặng (23/10, Kiệt:
  /// "phần sign up vẫn chưa hoạt động").
  public enum SignUpResult: Sendable, Hashable {
    case signedIn
    case confirmEmail
  }

  @discardableResult
  public func signUp(email: String, password: String, name: String) async throws -> SignUpResult {
    try await api.signUp(email: email, password: password, name: name)
    return (try? await api.currentSession()) == nil ? .confirmEmail : .signedIn
  }

  public func signInWithApple(identityToken: String, rawNonce: String) async throws {
    try await api.signInWithApple(identityToken: identityToken, rawNonce: rawNonce)
  }

  /// Đăng nhập bằng Google (OAuth của Supabase trong tấm web của hệ thống); tài
  /// khoản mới được tạo ở lần đầu, không cần xác nhận email.
  public func signInWithGoogle() async throws {
    try await api.signInWithGoogle()
  }

  public func resetPassword(email: String) async throws {
    try await api.resetPassword(email: email)
  }

  /// Link `ascnd://` vừa mở app. `false` khi không phải link auth (để bộ định
  /// tuyến route lo). Link đặt lại mật khẩu: mở phiên rồi `recoveryReady` —
  /// màn gốc hỏi mật khẩu mới. Phiên mở xong được áp ngay (qua cùng `apply`
  /// như một sự kiện, nên đổi tài khoản vẫn dọn dữ liệu người trước), không
  /// đợi sự kiện tới muộn.
  @discardableResult
  public func open(_ url: URL) async -> Bool {
    guard let link = AuthLink(url) else { return false }
    if let failure = link.failure {
      authLink = .failed(link.kind, failure)
      return true
    }
    authLink = .verifying(link.kind)
    do {
      try await api.session(from: url)
      if let s = try? await api.currentSession(), s != session {
        await apply(.signedIn, s)
      }
      authLink = link.kind == .recovery ? .recoveryReady : nil
    } catch let f as AuthLinkFailure {
      authLink = .failed(link.kind, f)
    } catch {
      authLink = .failed(link.kind, NetworkFailure.isOffline(error) ? .offline : .invalid)
    }
    return true
  }

  /// Người dùng đóng màn link (đã đặt mật khẩu, hay bỏ qua — phiên vẫn mở).
  public func dismissAuthLink() {
    authLink = nil
  }

  /// Đăng xuất và đợi dọn xong. Lỗi mạng khi báo server không giữ người dùng
  /// lại trong phiên: trên máy này họ đã đăng xuất.
  ///
  /// Báo server có TRẦN thời gian (16/10, chủ dự án: "app không đăng xuất được"):
  /// mạng chậm / treo làm lời gọi server chờ tới hết timeout mạng, và suốt lúc ấy
  /// màn hình đứng yên như nút không hoạt động. Quá `remoteTimeout` thì đăng xuất
  /// trên máy luôn.
  public func signOut(remoteTimeout: Duration = .seconds(4)) async {
    let previous = session?.userId
    let api = self.api
    await withTaskGroup(of: Void.self) { group in
      group.addTask { try? await api.signOut() }
      group.addTask { try? await Task.sleep(for: remoteTimeout) }
      await group.next()
      group.cancelAll()
    }
    // Phiên MỚI đã mở trong lúc chờ server (link email, đổi thẳng tài
    // khoản): không đè nó thành signedOut — `apply` đã chạy dọn dẹp của
    // người trước khi nhận phiên mới. Đè là UI về màn đăng nhập trong khi
    // backend đang có phiên của người mới.
    if let current = session?.userId, current != previous { return }
    phase = .signedOut
    await runCleanups()
  }
}
