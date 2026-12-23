import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Đổi mật khẩu (#527 Phase 8) — `app/change-password.tsx` @ fac9ac2, trên
/// `PasswordChangeController` (#441). Mở từ Cài đặt (`settings.tsx:658`).
///
/// Như RN: hai ô bảo mật (mới, nhập lại), lỗi "tối thiểu 6" khi đã gõ mà chưa
/// đủ, lỗi "không khớp" khi ô nhập lại có chữ mà khác, nút tắt khi chưa lưu
/// được và tắt LUÔN sau khi xong; xong thì quay lại và báo "đã đổi". Không hỏi
/// mật khẩu cũ, không đăng xuất.
///
/// Khác RN (có chủ đích): lỗi được gọi đúng tên (`PasswordChangeFailure`)
/// thay vì chuỗi thô của server; chuỗi "tối thiểu 6" đi qua xcstrings thay vì
/// ternary `vi ? … : …` (RN ra tiếng Anh cho `es`).
struct ChangePasswordView: View {
  @State private var controller: PasswordChangeController
  /// Báo cho Cài đặt rằng đã đổi — app chưa có toast (RN `toast.success`).
  var onChanged: () -> Void

  @Environment(\.dismiss) private var dismiss
  @FocusState private var focus: Field?

  enum Field: Hashable { case new, confirm }

  init(controller: PasswordChangeController, onChanged: @escaping () -> Void = {}) {
    _controller = State(initialValue: controller)
    self.onChanged = onChanged
  }

  var body: some View {
    PaperForm {
      // Chữ mờ trong ô đã nói ô nào là gì; hai ô một thẻ, lỗi ngay dưới thẻ (23/12: nhãn, chữ mờ và nút lặp cùng một câu).
      Section {
        field("settings.newPassword", text: $controller.newPassword, focus: .new)
          .submitLabel(.next)
          .onSubmit { focus = .confirm }
        field("settings.confirmPassword", text: $controller.confirmation, focus: .confirm)
          .submitLabel(.done)
          .onSubmit { Task { await submit() } }
      } footer: {
        if controller.tooShort {
          Text(String(localized: "auth.error.passwordShort")).foregroundStyle(DS.Color.destructive.swiftUI)
        } else if controller.mismatch {
          Text(String(localized: "settings.passwordMismatch")).foregroundStyle(DS.Color.destructive.swiftUI)
        }
      }
    }
    .formBar(error: controller.failure.map(Self.message)) {
      DSButton(String(localized: "settings.changePassword")) { Task { await submit() } }
        .disabled(!controller.canSave)
        .opacity(controller.saving ? 0 : 1)
        .overlay { if controller.saving { ProgressView() } }
    }
    .navigationTitle(Text(String(localized: "settings.changePassword")))
    .ascndPage()
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: controller.failure) { _, failure in
      if let failure {
        AccessibilityNotification.Announcement(Self.message(failure)).post()
      }
    }
  }

  private func field(_ key: String.LocalizationValue, text: Binding<String>, focus which: Field) -> some View {
    SecureField(String(localized: key), text: text)
      .textContentType(.newPassword)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .focused($focus, equals: which)
      .rowTap()
      .accessibilityLabel(Text(String(localized: key)))
  }

  private func submit() async {
    focus = nil
    guard await controller.submit() else { return }
    AccessibilityNotification.Announcement(String(localized: "settings.passwordChanged")).post()
    onChanged()
    dismiss()
  }

  /// Lời theo thứ người dùng làm được; mã thô của server không bao giờ ra màn.
  static func message(_ f: PasswordChangeFailure) -> String {
    switch f {
    case .offline: String(localized: "auth.error.network")
    case .samePassword: String(localized: "settings.password.error.same")
    case .weakPassword: String(localized: "settings.password.error.weak")
    case .reauthenticationNeeded: String(localized: "settings.password.error.reauth")
    case .signedOut: String(localized: "settings.password.error.signedOut")
    case .rateLimited: String(localized: "settings.password.error.rateLimited")
    case .server: String(localized: "auth.error.generic")
    }
  }
}
