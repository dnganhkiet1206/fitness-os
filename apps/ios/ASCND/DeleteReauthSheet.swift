import ASCNDCore
import ASCNDDesignSystem
import AuthenticationServices
import CryptoKit
import SwiftUI

/// Đăng nhập lại ngay trước khi xoá tài khoản (Master Audit 28/11, SEC-06).
///
/// Server (`delete-account`) chỉ xoá khi token có một lần đăng nhập mạnh trong
/// 10 phút vừa qua, nên tấm này hỏi lại bằng ĐÚNG cách tài khoản dùng: mật khẩu
/// cho tài khoản email, Apple cho Apple, Google cho Google. Xong thì gọi
/// `onConfirmed` — kèm mã ủy quyền Apple nếu có, để server thu hồi quyền
/// Sign in with Apple (App Store 5.1.1(v)).
struct DeleteReauthSheet: View {
  let session: SessionStore
  /// Đóng tấm (nút Huỷ). Truyền vào, không dùng `\.dismiss`: tấm được trình bày bằng
  /// UIKit (`present(services:onConfirmed:)`).
  let close: @MainActor () -> Void
  let onConfirmed: @MainActor (_ appleAuthorizationCode: String?) -> Void

  @State private var password = ""
  @State private var busy = false
  @State private var errorText: String?
  @State private var appleNonces = AppleSignInNonces()
  @State private var appleSignIn = AppleSignInLauncher()

  private var provider: AuthProvider { session.session?.provider ?? .other }
  private var email: String? { session.session?.email }

  var body: some View {
    NavigationStack {
      PaperForm {
        Section {
          Text(String(localized: "settings.delete.reauth.message"))
            .font(DS.TextStyle.body)
        }
        Section {
          switch provider {
          case .apple: appleButton
          case .google: googleButton
          case .email, .other: passwordField
          }
        } footer: {
          if let errorText {
            Text(errorText)
              .foregroundStyle(DS.Color.destructive.swiftUI)
              .accessibilityIdentifier("settings.delete.reauth.error")
          }
        }
      }
      .navigationTitle(String(localized: "settings.delete.reauth.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "settings.cancel")) { close() }
            .disabled(busy)
            .accessibilityIdentifier("settings.delete.reauth.cancel")
        }
      }
      .interactiveDismissDisabled(busy)
    }
  }

  /// Trình bày tấm bằng UIKit, trên cùng màn đang hiện, sau khi hộp "Xoá vĩnh viễn?" đã
  /// đóng hẳn.
  ///
  /// Không qua `.sheet` của `SettingsView`: trang Cài đặt bị dựng lại mỗi khi nó trình bày
  /// một thứ gì (đo trên simulator 28/11 — state của nó về mặc định ngay sau khi hộp hiện),
  /// nên một `.sheet` / `.alert` gắn ở đó mở lên rồi bị gỡ, không thấy gì. Tấm UIKit không
  /// thuộc cây view ấy. Xong thì đóng tấm TRƯỚC rồi mới gọi `onConfirmed`.
  @MainActor
  static func present(services: AppServices, onConfirmed: @escaping @MainActor (String?) -> Void, tries: Int = 0) {
    // Hộp UIKit vừa bấm vẫn đang đóng: `present` lúc này bị UIKit bỏ qua lặng lẽ.
    let top = ConfirmAlert.topMost()
    let busy = tries == 0 || top?.presentedViewController != nil || top?.transitionCoordinator != nil
      || top is UIAlertController
    if busy, tries < 20 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        MainActor.assumeIsolated { present(services: services, onConfirmed: onConfirmed, tries: tries + 1) }
      }
      return
    }
    guard let top else { return }
    weak var hostRef: UIViewController?
    let sheet = DeleteReauthSheet(
      session: services.session,
      close: { hostRef?.dismiss(animated: true) },
      onConfirmed: { code in
        if let host = hostRef {
          host.dismiss(animated: true) { MainActor.assumeIsolated { onConfirmed(code) } }
        } else {
          onConfirmed(code)
        }
      })
    let host = UIHostingController(rootView: sheet.environment(services))
    hostRef = host
    if let sheetController = host.sheetPresentationController {
      sheetController.detents = [.medium(), .large()]
      sheetController.prefersGrabberVisible = true
    }
    host.preferredContentSize = SheetSize.half
    top.present(host, animated: true)
  }

  // MARK: - Mật khẩu

  @ViewBuilder private var passwordField: some View {
    if let email {
      LabeledContent(String(localized: "settings.delete.reauth.email"), value: email)
    }
    SecureField(String(localized: "settings.delete.reauth.password"), text: $password)
      .textContentType(.password)
      .submitLabel(.done)
      .onSubmit(confirmPassword)
      .accessibilityIdentifier("settings.delete.reauth.password")
    Button(role: .destructive, action: confirmPassword) {
      HStack {
        if busy { ProgressView().controlSize(.small) }
        Text(String(localized: "settings.delete.reauth.confirm"))
      }
    }
    .disabled(busy || password.isEmpty || email == nil)
    .accessibilityIdentifier("settings.delete.reauth.confirm")
  }

  private func confirmPassword() {
    guard !busy, !password.isEmpty else { return }
    busy = true
    errorText = nil
    Task {
      defer { busy = false }
      do throws(ReauthFailure) {
        try await session.reauthenticate(password: password)
        onConfirmed(nil)
      } catch {
        errorText = Self.text(error)
      }
    }
  }

  // MARK: - Apple

  private var appleButton: some View {
    Button {
      errorText = nil
      appleSignIn.start(configure: configureApple, completion: handleApple)
    } label: {
      Label(String(localized: "auth.continueApple"), systemImage: "apple.logo")
    }
    .disabled(busy)
  }

  private func configureApple(_ request: ASAuthorizationAppleIDRequest) {
    let nonce = Self.randomNonce()
    let state = Self.randomNonce()
    appleNonces.register(state: state, rawNonce: nonce)
    request.requestedScopes = []
    request.state = state
    request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private func handleApple(_ result: Result<ASAuthorization, Error>) {
    Task {
      busy = true
      defer { busy = false }
      switch result {
      case .success(let auth):
        guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }),
              let rawNonce = appleNonces.take(state: credential.state)
        else {
          errorText = String(localized: "settings.delete.reauth.failed")
          return
        }
        let code = credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
        do throws(ReauthFailure) {
          try await session.reauthenticateWithApple(identityToken: token, rawNonce: rawNonce)
          onConfirmed(code)
        } catch {
          errorText = Self.text(error)
        }
      case .failure(let error):
        if (error as? ASAuthorizationError)?.code == .canceled { return }
        errorText = String(localized: "settings.delete.reauth.failed")
      }
    }
  }

  // MARK: - Google

  private var googleButton: some View {
    Button {
      busy = true
      errorText = nil
      Task {
        defer { busy = false }
        do {
          try await session.reauthenticateWithGoogle()
          onConfirmed(nil)
        } catch let f as ReauthFailure {
          errorText = Self.text(f)
        } catch {
          // Đóng tấm Google: không phải lỗi.
          if error is CancellationError { return }
          if (error as NSError).domain == "com.apple.AuthenticationServices.WebAuthenticationSession" { return }
          errorText = NetworkFailure.isOffline(error)
            ? String(localized: "settings.delete.offline")
            : String(localized: "settings.delete.reauth.failed")
        }
      }
    } label: {
      Label(String(localized: "auth.google"), systemImage: "g.circle")
    }
    .disabled(busy)
  }

  // MARK: -

  static func text(_ f: ReauthFailure) -> String {
    switch f {
    case .rejected, .notSignedIn: String(localized: "settings.delete.reauth.failed")
    case .differentAccount: String(localized: "settings.delete.reauth.otherAccount")
    case .offline: String(localized: "settings.delete.offline")
    }
  }

  /// Nonce từ CSPRNG hệ thống (cùng cách `AuthView`).
  private static func randomNonce(length: Int = 32) -> String {
    let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
    var rng = SystemRandomNumberGenerator()
    return String((0..<length).map { _ in chars.randomElement(using: &rng)! })
  }
}
