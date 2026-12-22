import Testing
import UIKit

@testable import ASCND

/// Chạm vào ô số thì chọn sẵn số cũ (22/12): gõ "6" khi ô đang có 5 phải ra 6, không phải 65.
@MainActor
struct NumberFieldSelectionTests {
  private func selected(_ type: UIKeyboardType) async throws -> String? {
    NumberFieldSelection.start()
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    let field = UITextField(frame: CGRect(x: 0, y: 0, width: 200, height: 44))
    field.keyboardType = type
    field.text = "80"
    window.addSubview(field)
    window.makeKeyAndVisible()
    defer {
      field.resignFirstResponder()
      window.isHidden = true
    }
    #expect(field.becomeFirstResponder())
    try await Task.sleep(for: .milliseconds(200))
    return field.selectedTextRange.flatMap { field.text(in: $0) }
  }

  @Test func numberFieldsSelectTheOldNumber() async throws {
    #expect(try await selected(.decimalPad) == "80")
    #expect(try await selected(.numbersAndPunctuation) == "80")
  }

  @Test func textFieldsKeepTheCursor() async throws {
    #expect(try await selected(.default) == "")
  }
}
