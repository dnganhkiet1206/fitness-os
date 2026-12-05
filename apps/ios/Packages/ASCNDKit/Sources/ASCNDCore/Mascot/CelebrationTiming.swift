/// Timing rules for self-presenting celebration surfaces.
///
/// Luật thời gian cho bề mặt ăn mừng tự hiện: chạm nền/toàn màn chỉ đóng sau
/// một khoảng arm-delay ngắn để tap-through không nuốt mất thành tựu; nút
/// đóng có nhãn và VoiceOver vẫn đóng ngay. Tự đóng nới dài khi VoiceOver bật
/// để người dùng nghe kịp nội dung.
public enum CelebrationTiming {
  /// Input grace after a celebration appears, in milliseconds.
  public static let armDelayMilliseconds = 350

  /// Auto-dismiss hold used when VoiceOver is running, in milliseconds.
  public static let voiceOverHoldMilliseconds = 30_000

  /// Whether a dismissal attempt should take effect now.
  ///
  /// - Parameters:
  ///   - elapsedMilliseconds: time since the surface appeared.
  ///   - viaCloseButton: true for an explicit labelled close control or
  ///     VoiceOver activation/escape, which bypasses the arm-delay.
  public static func shouldDismiss(elapsedMilliseconds: Int, viaCloseButton: Bool) -> Bool {
    viaCloseButton || elapsedMilliseconds >= armDelayMilliseconds
  }

  /// Auto-dismiss delay for a surface whose standard hold is known.
  public static func autoDismissMilliseconds(standard: Int, voiceOver: Bool) -> Int {
    voiceOver ? voiceOverHoldMilliseconds : standard
  }
}
