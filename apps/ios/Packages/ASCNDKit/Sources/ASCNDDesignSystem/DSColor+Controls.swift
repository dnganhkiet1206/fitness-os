#if canImport(SwiftUI)
public extension DS.Color {
  /// Outline of a control that has no other shape while it is off (an empty tick circle, an unselected radio).
  /// At least 3:1 against cards in both appearances (WCAG 1.4.11); `border` is a hairline for cards and is
  /// nearly invisible there in the dark (#2b2b31 on #29292a).
  ///
  /// Viền của ô tick / vòng chọn khi CHƯA chọn (22/12): viền là thứ duy nhất cho thấy có chỗ để chạm.
  static let controlOutline = DSColor(light: DSColorRGB(138, 130, 114), dark: DSColorRGB(120, 120, 128)) // #8a8272 / #787880
}
#endif
