import SwiftUI
import UIKit

/// Giữ màn hình sáng khi đang tập (22/12): điện thoại nằm cạnh ghế, trước đây tự khoá sau 30 giây nên mỗi set phải mở
/// khoá lại. `token` đổi (tick set, đổi quãng nghỉ) là tính lại từ đầu; quá `idle` không ai động tới thì thôi, để màn
/// tập bỏ quên không làm cạn pin.
struct KeepAwake<Token: Hashable>: ViewModifier {
  let active: Bool
  let token: Token
  var idle = Duration.seconds(600)

  private struct Key: Hashable {
    let active: Bool
    let token: Token
  }

  func body(content: Content) -> some View {
    content
      .task(id: Key(active: active, token: token)) {
        UIApplication.shared.isIdleTimerDisabled = active
        guard active, (try? await Task.sleep(for: idle)) != nil else { return }
        UIApplication.shared.isIdleTimerDisabled = false
      }
      .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
  }
}
