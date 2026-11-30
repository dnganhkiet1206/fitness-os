// Kiểu nhấn thống nhất của ASCND (MOTION_SYSTEM.md §2 `press`, §5 Press).
//
// Phase 0 đếm được ba kiểu nhấn song song với cùng scale 0.97 nhưng thời
// lượng / đường cong / cách xử lý Reduce Motion khác nhau:
//   - TodayPressStyle (app, 93 chỗ dùng): scale 0.97 + opacity 0.85,
//     lò xo 0.28 / bounce 0.25; Reduce Motion: chỉ đổi opacity.
//   - DSButtonPressStyle (DSButton): scale 0.97, easeInOut 0.1 qua
//     `DSMotion.animation` (Reduce Motion: animation = nil nên scale nhảy tức thì).
//   - DSPillButtonStyle (DSPillButton): scale 0.97 + opacity 0.75,
//     easeOut 0.12 qua `DSMotion.animation`.
// Cả ba nay chạy trên cùng một hiệu ứng (`DSPressEffect`) — chỉ khác tham số,
// hành vi nhìn thấy trên màn cũ KHÔNG đổi (đã đối chiếu từng tham số, xem
// ghi chú ở mỗi chỗ dùng). Kiểu nhấn thứ tư, `SegmentPressStyle`
// (ProgressHero, scale 0.95 có anchor, không đổi opacity), đã chuyển sang
// `DSPressEffect` ở Phase 3; Phase 5 gộp luôn vào `DSPressStyle` (cùng tham
// số, chỉ một chỗ dùng — struct riêng đã xoá, xem `ProgressHero`).
//
// Cách dùng mới: `.buttonStyle(.dsPress)` (mặc định = TodayPressStyle) hoặc
// `.dsPress()` trên view chứa nút. Không tự ý đổi tham số ở màn cũ — tham số
// mặc định chính là hành vi chuẩn của app.
#if canImport(SwiftUI)
public import SwiftUI

/// Hiệu ứng nhấn: thu nhẹ + mờ đi khi chạm, lò xo lắng xuống khi thả.
/// Một implementation duy nhất cho mọi kiểu nhấn của app.
public struct DSPressEffect: ViewModifier {
  public var isPressed: Bool
  /// Thu nhỏ khi nhấn (chuẩn 0.97 — `DSMotionTokens.pressScale`).
  public var scale: CGFloat
  /// Độ mờ khi nhấn (chuẩn 0.85; nút viên 0.75; nút DS 1.0 = không mờ).
  public var pressedOpacity: CGFloat
  /// Animation của hiệu ứng. Mặc định là lò xo nhấn của token `press`
  /// (`DSMotion.press`). Nút DS truyền animation đã qua
  /// `DSMotion.animation(..., reduceMotion:)` — giữ nguyên cách xử lý
  /// Reduce Motion cũ của từng kiểu (xem `gateScaleOnReduceMotion`).
  public var animation: Animation?
  /// `true`: Reduce Motion tắt hẳn scale (TodayPressStyle). `false`: scale
  /// vẫn áp dụng, chỉ animation bị tắt (DSButton / DSPill — scale nhảy tức
  /// thì thay vì biến mất). Khác nhau này là hành vi cũ, giữ nguyên.
  public var gateScaleOnReduceMotion: Bool
  /// Tâm thu nhỏ (chuẩn `.center`; SegmentPressStyle dùng anchor riêng).
  public var anchor: UnitPoint
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(
    isPressed: Bool,
    scale: CGFloat = 0.97,
    pressedOpacity: CGFloat = 0.85,
    animation: Animation? = DSMotion.press,
    gateScaleOnReduceMotion: Bool = true,
    anchor: UnitPoint = .center
  ) {
    self.isPressed = isPressed
    self.scale = scale
    self.pressedOpacity = pressedOpacity
    self.animation = animation
    self.gateScaleOnReduceMotion = gateScaleOnReduceMotion
    self.anchor = anchor
  }

  public func body(content: Content) -> some View {
    content
      .scaleEffect(isPressed && (!reduceMotion || !gateScaleOnReduceMotion) ? scale : 1, anchor: anchor)
      .opacity(isPressed ? pressedOpacity : 1)
      .animation(animation, value: isPressed)
  }
}

/// Kiểu nhấn thống nhất cho `Button` / thẻ / hàng. Mặc định = TodayPressStyle
/// (scale 0.97 + opacity 0.85, lò xo token `press`).
public struct DSPressStyle: ButtonStyle {
  public var scale: CGFloat
  public var pressedOpacity: CGFloat
  public var animation: Animation?
  public var gateScaleOnReduceMotion: Bool
  public var anchor: UnitPoint

  public init(
    scale: CGFloat = 0.97,
    pressedOpacity: CGFloat = 0.85,
    animation: Animation? = DSMotion.press,
    gateScaleOnReduceMotion: Bool = true,
    anchor: UnitPoint = .center
  ) {
    self.scale = scale
    self.pressedOpacity = pressedOpacity
    self.animation = animation
    self.gateScaleOnReduceMotion = gateScaleOnReduceMotion
    self.anchor = anchor
  }

  public func makeBody(configuration: Configuration) -> some View {
    configuration.label.modifier(DSPressEffect(
      isPressed: configuration.isPressed,
      scale: scale,
      pressedOpacity: pressedOpacity,
      animation: animation,
      gateScaleOnReduceMotion: gateScaleOnReduceMotion,
      anchor: anchor
    ))
  }
}

extension ButtonStyle where Self == DSPressStyle {
  /// Kiểu nhấn chuẩn của app (như TodayPressStyle).
  public static var dsPress: DSPressStyle { DSPressStyle() }
}

extension View {
  /// Áp kiểu nhấn chuẩn cho các nút bên trong view này.
  /// Dùng cho thẻ / hàng bấm được; nút đơn lẻ dùng `.buttonStyle(.dsPress)`.
  public func dsPress(
    scale: CGFloat = 0.97,
    pressedOpacity: CGFloat = 0.85
  ) -> some View {
    buttonStyle(DSPressStyle(scale: scale, pressedOpacity: pressedOpacity))
  }
}
#endif
