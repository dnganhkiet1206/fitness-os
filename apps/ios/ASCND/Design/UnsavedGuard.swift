import SwiftUI

/// Màn nhập còn thứ chưa lưu (22/12): vuốt xuống không đóng, nút Huỷ hỏi lại một lần. Trước đây lỡ tay vuốt là mất cả
/// buổi tập đang dựng hay bữa ăn vừa chọn năm món.
///
/// Hỏi bằng `ConfirmAlert`, không phải `.alert`: Thông tin cá nhân là sheet chồng trên sheet, ở đó nút trong `.alert`
/// không gọi hành động (xem `ConfirmAlert`).
extension View {
  func keepsUnsaved(_ dirty: Bool) -> some View { interactiveDismissDisabled(dirty) }
}

@MainActor
enum UnsavedInput {
  /// Đóng màn; còn thứ chưa lưu thì hỏi trước.
  static func close(dirty: Bool, _ dismiss: @escaping () -> Void) {
    guard dirty else { return dismiss() }
    ConfirmAlert.present(
      title: String(localized: "form.discard.title"), message: String(localized: "form.discard.body"),
      confirm: String(localized: "form.discard.confirm"), cancel: String(localized: "form.discard.keep"),
      action: dismiss)
  }
}
