import ASCNDDesignSystem
import SwiftUI

/// A button that spans the width of a card or sheet. `.wideFilled` is the one main action, `.wideTinted` the main
/// action painted in the colour of its area, `.wideOutline` the quiet alternative next to or under them, and
/// `.wideAdd` the dashed "add one more" row at the end of a list. For a small button inside a row use `.dsPill` /
/// `.dsPillSecondary`.
///
/// Nút hết bề ngang thẻ hay tấm (23/12: trước đó hơn hai mươi nơi tự vẽ, cao 48, 50, 52, 54, viền đậm nhạt khác nhau,
/// nút "thêm" lúc là viên thuốc lúc là ô chữ nhật).
struct WideButtonStyle: ButtonStyle {
  enum Look {
    case filled(Color, ink: Color)
    case outline
    case add(Color)
  }

  let look: Look
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(DS.TextStyle.headline)
      .foregroundStyle(ink)
      .multilineTextAlignment(.center)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background {
        switch look {
        case .filled(let color, _): Capsule().fill(color)
        case .outline: Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.18), lineWidth: 1)
        case .add(let color):
          Capsule().strokeBorder(color.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        }
      }
      .contentShape(Capsule())
      .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: configuration.isPressed)
  }

  private var ink: Color {
    switch look {
    case .filled(_, let ink): ink
    case .outline: DS.Color.foreground.swiftUI
    case .add(let color): color
    }
  }
}

extension ButtonStyle where Self == WideButtonStyle {
  static var wideFilled: WideButtonStyle {
    WideButtonStyle(look: .filled(DS.Color.foreground.swiftUI, ink: DS.Color.background.swiftUI))
  }
  static var wideOutline: WideButtonStyle { WideButtonStyle(look: .outline) }
  static func wideTinted(_ color: Color) -> WideButtonStyle { WideButtonStyle(look: .filled(color, ink: .white)) }
  static func wideAdd(_ color: Color) -> WideButtonStyle { WideButtonStyle(look: .add(color)) }
}
