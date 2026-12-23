import ASCNDDesignSystem
import SwiftUI

/// A button that spans the width of a card or sheet. `.wideFilled` is the one main action; `.wideOutline` is the quiet
/// alternative next to or under it. For a small button inside a row use `.dsPill` / `.dsPillSecondary`.
///
/// Nút hết bề ngang thẻ (23/12: trước đó bảy nơi tự vẽ, cao 48, 50, 52 và viền đậm nhạt khác nhau).
struct WideButtonStyle: ButtonStyle {
  let filled: Bool
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DS.TextStyle.headline)
      .foregroundStyle(filled ? DS.Color.background.swiftUI : DS.Color.foreground.swiftUI)
      .multilineTextAlignment(.center)
      .padding(.horizontal, DS.Spacing.md)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background {
        if filled {
          Capsule().fill(DS.Color.foreground.swiftUI)
        } else {
          Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.18), lineWidth: 1)
        }
      }
      .contentShape(Capsule())
      .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: configuration.isPressed)
  }
}

extension ButtonStyle where Self == WideButtonStyle {
  static var wideOutline: WideButtonStyle { WideButtonStyle(filled: false) }
  static var wideFilled: WideButtonStyle { WideButtonStyle(filled: true) }
}
