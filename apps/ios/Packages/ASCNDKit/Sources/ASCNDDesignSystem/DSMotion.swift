// Motion helper — C (#386).
//
// Helper nhất quán cho Reduce Motion:
// - DSMotion.animation(_:) trả về nil khi Reduce Motion bật
// - Dùng cho mọi animation/transition trong app.
#if canImport(SwiftUI)
public import SwiftUI

/// Policy animation của ASCND.
public enum DSMotion {
  /// Animation có tôn trọng Reduce Motion.
  /// - Parameter animation: animation muốn dùng
  /// - Parameter reduceMotion: từ @Environment(\.accessibilityReduceMotion)
  /// - Returns: nil nếu reduceMotion=true, ngược lại animation
  public static func animation(
    _ animation: Animation,
    reduceMotion: Bool
  ) -> Animation? {
    reduceMotion ? nil : animation
  }

  /// Duration chuẩn cho transitions — nay là token `standard`
  /// (MOTION_SYSTEM.md §2: khoảng 0.22–0.32, mặc định 0.25).
  public static let transitionDuration: Double = 0.25

  /// Duration chuẩn cho press states — đầu dưới của khoảng token `press`
  /// (0.10–0.14, mặc định 0.12 — xem `DSMotionTokens.press`). Giữ 0.1 để
  /// không đổi hành vi của `DSButtonPressStyle`.
  public static let pressDuration: Double = 0.1

  // MARK: - Token (MOTION_SYSTEM.md §2)
  //
  // Mỗi token là MỘT giá trị `Animation` có tên, lấy thời lượng từ
  // `DSMotionTokens` (bản thuần, kiểm được trên Linux). Mọi animation mới
  // dùng token này thay vì `.spring` / `.smooth` / `.snappy` viết tay —
  // Phase 0 đếm được ~25 bộ tham số spring khác nhau, không token nào.
  // Tất cả đều đi qua `animation(_:reduceMotion:)` ở call site (không có
  // animation nào tự tôn trọng Reduce Motion).

  /// Nhấn: lò xo lắng xuống sau khi chạm. Thời lượng phản hồi 0.10–0.14
  /// (mặc định 0.12); lò xo 0.28 là thời gian *lắng*, dài hơn phản hồi là có
  /// chủ đích — ngón tay đã nhận đáp án. Scale 0.97, opacity 0.85.
  public static let press: Animation = .spring(duration: DSMotionTokens.pressSettle, bounce: 0.25)
  /// Chọn: segmented control, picker, tab, chọn trong danh sách.
  /// Không scale — chỉ opacity / vị trí.
  public static let selection: Animation = .smooth(duration: DSMotionTokens.selection)
  /// Trạng thái nhanh: toggle, thích / đánh dấu, đổi số badge.
  public static let fastState: Animation = .smooth(duration: DSMotionTokens.fastState)
  /// Mặc định: mở / rút thẻ, hiện / ẩn mục, đổi nội dung.
  public static let standard: Animation = .smooth(duration: DSMotionTokens.standard)
  /// Sheet / full-screen cover: phần nội dung bên trong lắng xuống
  /// (hệ thống lái chính sheet).
  public static let modal: Animation = .smooth(duration: DSMotionTokens.modal)
  /// Nhấn mạnh: ăn mừng, khép vòng, mở thành tựu. Chỉ ở mốc xứng đáng,
  /// chơi một lần, không bao giờ dùng cho tác vụ thường xuyên.
  public static let emphasis: Animation = .spring(duration: DSMotionTokens.emphasis, bounce: 0.3)
  /// Vào trang lần đầu: mờ + nhoè + nhích lên (TodayEntrance).
  /// Không phát lại khi quay về màn.
  public static let entrance: Animation = .smooth(duration: DSMotionTokens.entrance)
  /// Scrim / lớp phủ: mờ dần của dải trạng thái (giữ nguyên 0.18).
  public static let scrim: Animation = .easeOut(duration: DSMotionTokens.scrim)
  /// Đếm số: XP, calo, streak — đi với `.contentTransition(.numericText())`.
  public static let count: Animation = .smooth(duration: DSMotionTokens.count)
  /// Tô vòng / thanh đo: lần hiện đầu tiên trong phiên (sau đó chỉ tô phần
  /// chênh — xem `dsFillDelta`).
  public static let ringFill: Animation = .smooth(duration: DSMotionTokens.ringFill)
  /// Kéo: theo ngón tay; lò xo tương tác lắng xuống khi thả (không có thời
  /// lượng cố định — `DSMotionTokens` không có số cho token này).
  public static let drag: Animation = .interactiveSpring()
}

// MARK: - View extension

extension View {
  /// Animation có tôn trọng Reduce Motion.
  public func dsAnimation(
    _ animation: Animation,
    value: some Equatable,
    reduceMotion: Bool
  ) -> some View {
    self.animation(
      DSMotion.animation(animation, reduceMotion: reduceMotion),
      value: value
    )
  }
}
#endif
