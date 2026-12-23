import ASCNDDesignSystem
import SwiftUI

/// A button that spans the width of a card or sheet. `.wideFilled` is the one main action, `.wideTinted` the main
/// action painted in the colour of its area, `.wideOutline` the quiet alternative next to or under them,
/// `.wideSoft` a side action washed in the colour of its area, and
/// `.wideAdd` the dashed "add one more" row at the end of a list, and `.wideRemove` the red words that delete what the
/// page shows, never louder than the action above it. For a small button inside a row use `.dsPill` /
/// `.dsPillSecondary`.
///
/// Nút hết bề ngang thẻ hay tấm (23/12: trước đó hơn hai mươi nơi tự vẽ, cao 48, 50, 52, 54, viền đậm nhạt khác nhau,
/// nút "thêm" lúc là viên thuốc lúc là ô chữ nhật).
struct WideButtonStyle: ButtonStyle {
  enum Look {
    case filled(Color, ink: Color)
    case outline
    case soft(Color)
    case add(Color)
    case remove
  }

  let look: Look
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .labelStyle(WideLabelStyle())
      .font(isRemove ? DS.TextStyle.footnote.weight(.semibold) : DS.TextStyle.headline)
      .foregroundStyle(ink)
      .multilineTextAlignment(.center)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background {
        switch look {
        case .filled(let color, _): Capsule().fill(color)
        case .soft(let color): Capsule().fill(color.opacity(0.12))
        case .outline: Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.18), lineWidth: 1)
        case .add(let color):
          Capsule().strokeBorder(color.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        case .remove: EmptyView()
        }
      }
      .contentShape(Capsule())
      .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
      .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: configuration.isPressed)
  }

  private var isRemove: Bool { if case .remove = look { true } else { false } }

  private var ink: Color {
    switch look {
    case .filled(_, let ink): ink
    case .outline: DS.Color.foreground.swiftUI
    case .soft(let color), .add(let color): color
    case .remove: DS.Color.destructive.swiftUI
    }
  }
}

/// Inside a `List` the system label keeps a wide column for its icon, so the same button looked different there.
///
/// The icon steps aside when the words would otherwise wrap, so two buttons side by side keep one height.
///
/// Biểu tượng luôn cách chữ một khoảng như nhau, kể cả khi nút nằm trong `List`; thiếu chỗ thì bỏ biểu tượng trước
/// khi phải xuống dòng.
private struct WideLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Spacing.sm) {
        configuration.icon
        configuration.title
      }
      configuration.title
    }
  }
}

extension ButtonStyle where Self == WideButtonStyle {
  static var wideFilled: WideButtonStyle {
    WideButtonStyle(look: .filled(DS.Color.foreground.swiftUI, ink: DS.Color.background.swiftUI))
  }
  static var wideOutline: WideButtonStyle { WideButtonStyle(look: .outline) }
  static func wideTinted(_ color: Color) -> WideButtonStyle { WideButtonStyle(look: .filled(color, ink: .white)) }
  static func wideSoft(_ color: Color) -> WideButtonStyle { WideButtonStyle(look: .soft(color)) }
  static var wideRemove: WideButtonStyle { WideButtonStyle(look: .remove) }
  static func wideAdd(_ color: Color) -> WideButtonStyle { WideButtonStyle(look: .add(color)) }
}
