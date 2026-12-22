import UIKit

/// Ô số: chạm vào là chọn sẵn cả con số cũ, gõ là thay luôn (22/12). Trước đây con trỏ chỉ đứng cạnh số cũ, nên giữa
/// buổi tập gõ "6" vào ô đang có 5 ra 65 reps.
///
/// Một chỗ cho cả app: nghe ô nào bắt đầu nhập mà bàn phím là bàn phím số. Ô chữ (tên, ghi chú, tìm kiếm) giữ con trỏ
/// như iOS. Chạm lần nữa vào ô đang nhập thì đặt được con trỏ vào giữa số.
@MainActor
final class NumberFieldSelection: NSObject {
  private static var shared: NumberFieldSelection?

  static func start() {
    guard shared == nil else { return }
    let watcher = NumberFieldSelection()
    NotificationCenter.default.addObserver(
      watcher, selector: #selector(began(_:)), name: UITextField.textDidBeginEditingNotification, object: nil)
    shared = watcher
  }

  @objc private func began(_ note: Notification) {
    guard let field = note.object as? UITextField, Self.isNumeric(field.keyboardType) else { return }
    // Vòng kế tiếp: iOS đặt con trỏ theo chỗ chạm SAU khi báo bắt đầu nhập.
    Task { @MainActor in
      guard field.isFirstResponder, field.hasText else { return }
      field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: field.endOfDocument)
    }
  }

  static func isNumeric(_ type: UIKeyboardType) -> Bool {
    switch type {
    case .decimalPad, .numberPad, .asciiCapableNumberPad, .numbersAndPunctuation: true
    default: false
    }
  }
}
