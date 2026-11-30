// Bảng thời lượng token chuyển động của ASCND (MOTION_SYSTEM.md §2).
//
// File thuần — KHÔNG import SwiftUI/UIKit — để Linux CI kiểm được giá trị
// (`core-linux` đỏ nếu ai đưa UIKit/SwiftUI vào Core; DesignSystem giữ được
// build Linux nhờ `canImport`, nhưng giá trị token phải kiểm được ở mọi nơi).
// `DSMotion` (DSMotion.swift) giữ các giá trị `Animation` tương ứng, lấy thời
// lượng từ đây — một nguồn sự thật cho số giây, tránh lệch nhau.
//
// Mọi thời lượng tính bằng giây. `drag` không có thời lượng: tương tác theo
// ngón tay, lò xo chỉ lắng xuống khi thả.
public enum DSMotionTokens {
  /// Nhấn — thời lượng PHẢN HỒI (khoảng 0.10–0.14, mặc định 0.12). Dưới ~0.10
  /// thì nhấn như chết (không thấy đáp lại); trên ~0.14 thì thấy lag.
  public static let press: Double = 0.12
  /// Nhấn — thời gian LẮNG của lò xo scale (0.28, bounce 0.25). Dài hơn phản
  /// hồi là có chủ đích: ngón tay đã nhận đáp án rồi mới lắng.
  public static let pressSettle: Double = 0.28
  /// Chọn — segmented control, picker, tab, chọn trong danh sách (0.14–0.20).
  public static let selection: Double = 0.16
  /// Trạng thái nhanh — toggle, thích/đánh dấu, đổi số badge (0.16–0.22).
  public static let fastState: Double = 0.20
  /// Mặc định — mở/rút thẻ, hiện/ẩn mục, đổi nội dung (0.22–0.32).
  /// Bằng `DSMotion.transitionDuration` (0.25, giá trị cũ của codebase).
  public static let standard: Double = 0.25
  /// Sheet / full-screen cover — nội dung bên trong lắng xuống (0.25–0.40).
  public static let modal: Double = 0.32
  /// Nhấn mạnh — ăn mừng, khép vòng, mở thành tựu (0.35–0.50). Chỉ ở mốc
  /// xứng đáng, chơi một lần; không bao giờ dùng cho tác vụ thường xuyên.
  public static let emphasis: Double = 0.45
  /// Vào trang lần đầu — mờ + nhoè + nhích lên (≤ 0.55 tổng).
  public static let entrance: Double = 0.55
  /// Scrim / lớp phủ — mờ dần của dải trạng thái (giữ nguyên 0.18).
  public static let scrim: Double = 0.18
  /// Đếm số — XP, calo, streak (0.30–0.50). Đi với
  /// `.contentTransition(.numericText())`, xem `dsCount`.
  public static let count: Double = 0.40
  /// Tô vòng / thanh đo — lần hiện đầu tiên trong phiên (0.60–0.90).
  public static let ringFill: Double = 0.80

  /// Thu nhỏ khi nhấn — ba kiểu nhấn cũ dùng chung (TodayPressStyle,
  /// DSButtonPressStyle, DSPillButtonStyle). Xem `DSPressEffect`.
  public static let pressScale: Double = 0.97
  /// Độ mờ khi nhấn của kiểu nhấn chuẩn (TodayPressStyle).
  public static let pressedOpacity: Double = 0.85
  /// Độ mờ khi nhấn của nút viên (DSPillButtonStyle) — giữ riêng vì khác
  /// chuẩn (0.75, không đổi từ trước).
  public static let pillPressedOpacity: Double = 0.75

  /// Thời lượng của token, `nil` khi Giảm chuyển động bật — bản thuần của
  /// `DSMotion.animation(_:reduceMotion:)` (trả `nil` thay cho "không có
  /// animation"). Dùng cho test và cho code thuần cần tôn trọng Reduce Motion.
  public static func duration(_ duration: Double, reduceMotion: Bool) -> Double? {
    reduceMotion ? nil : duration
  }
}
