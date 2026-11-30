// Ngữ nghĩa rung của ASCND (MOTION_SYSTEM.md §3) — BẢN ĐỒ THUẦN, KHÔNG PHÁT RUNG.
//
// Phase 0 đếm được 103 chỗ `sensoryFeedback` chọn loại rung tùy ý tại chỗ:
// `.success` rung cả cho trạng thái trung gian (`lookingUp`, `shown`),
// `.selection` với `.impact(.light)` dùng lẫn cho cùng một cử chỉ, và không
// có rung lỗi / cảnh báo nào. File này là MỘT bảng duy nhất: sự kiện người
// dùng → loại rung. Code phát rung chỉ dùng bảng này (qua `dsHaptic`), không
// chọn loại rung inline nữa.
//
// File thuần — KHÔNG import SwiftUI / UIKit / CoreHaptics — nên test được
// trên Linux và dùng được ở mọi layer. Việc phát rung thật nằm ở
// `DSHapticModifier.swift` (SwiftUI `.sensoryFeedback`); rung mệnh lệnh của
// Koa vẫn ở `KoaHapticPlayer` (UIKit, có bộ chống rung đôi riêng) — hai hệ
// không chồng lên nhau, xem ghi chú ở `restCompleted` và `workoutCompleted`.
//
// QUY TẮC (MOTION_SYSTEM.md §3):
// - Một rung đi kèm một thay đổi nhìn thấy; không bao giờ là tín hiệu duy nhất.
// - Không rung khi cuộn, khi item xuất hiện, khi vào màn, hay mỗi khung hình.
// - Không rung `.success` trước khi hành động thật sự thành công: call site
//   chỉ trigger trên trạng thái SAU thành công (vd `successTick` tăng sau
//   `controller.finish()`), không trigger trên nút bấm.
// - Hai mốc hoàn thành cùng lúc (mục tiêu xong TRONG buổi tập) chỉ rung MỘT
//   lần — dùng `coalescedFeedbacks(for:)`.
// - Không custom AHAP / Core Haptics ở phase này (§3.1: chỉ khi user testing
//   cho thấy `.success` không phân biệt được workout-completed với
//   goal-completed thì mới viết pattern riêng, và cần máy thật để kiểm).
public enum DSHapticEvent: String, Sendable, Hashable, CaseIterable {
  /// Nhấn nút / thẻ / hàng.
  case button
  /// Picker, segmented control, chọn trong danh sách.
  case selection
  /// Đổi tab (cũng là chọn, không phải impact).
  case tab
  /// Bật / tắt switch.
  case toggle
  /// Kéo tới điểm dừng (rest-timer scrub, sheet detent, slider snap).
  case snap
  /// Buổi tập bắt đầu.
  case workoutStarted
  /// Xong một set (chưa phải xong buổi — không dùng `.success`).
  case setCompleted
  /// Hết giờ nghỉ (tín hiệu "đi").
  case restCompleted
  /// Buổi tập hoàn thành.
  case workoutCompleted
  /// Mục tiêu đạt 100%.
  case goalCompleted
  /// Nhận XP / xu (không phải xong việc — không dùng `.success`).
  case xpCoin
  /// Mở khóa thành tựu (khoảnh khắc lớn nhất: success + animation emphasis).
  case achievement
  /// Lỗi nhập liệu (đi với rung lắc + thông báo, một lần mỗi lỗi).
  case validationError
  /// Xác nhận hành động hủy hoại (rung TRƯỚC khi kết quả tới, không rung thêm sau).
  case destructive
}

/// Độ mạnh của impact — chỉ những mức dùng trong bảng §3.
public enum DSHapticImpactWeight: String, Sendable, Hashable {
  case light
  case medium
  case heavy
}

/// Loại rung — giá trị thuần, tương ứng với `SensoryFeedback`
/// (xem `DSHapticModifier.swift`). Không chứa hardware, không phát gì.
/// Không có `.start`: `SensoryFeedback.start` chỉ phát trên watchOS, trên
/// iPhone im lặng — sự kiện bắt đầu dùng impact nặng thay thế (xem
/// `DSHaptics.feedback(for:)`).
public enum DSHapticFeedback: Sendable, Hashable {
  case selection
  case impact(weight: DSHapticImpactWeight, intensity: Double)
  case success
  case error
  case warning
  case alignment
}

/// Bảng sự kiện → rung (MOTION_SYSTEM.md §3).
public enum DSHaptics {
  /// Rung chính của một sự kiện.
  public static func feedback(for event: DSHapticEvent) -> DSHapticFeedback {
    switch event {
    case .button: .impact(weight: .light, intensity: 0.5)
    case .selection: .selection
    case .tab: .selection
    case .toggle: .impact(weight: .light, intensity: 0.6)
    case .snap: .alignment
    // LỆCH KHỎI MOTION_SYSTEM.md §3 (ghi lại, cần Kiệt / Phase 3 xác nhận
    // trên máy thật): §3 ghi `.start` cho workoutStarted, nhưng `.start`
    // của `SensoryFeedback` chỉ phát trên watchOS — trên iPhone nó biên dịch
    // được mà im lặng (Apple docs: start/stop = watchOS only). Một mapping
    // im lặng là bug, nên sự kiện bắt đầu dùng impact nặng rõ rệt (0.9),
    // khác hẳn nhấn nút (nhẹ 0.5) và xong set (vừa 0.7). Nếu §3 sửa thì sửa
    // một chỗ ở đây.
    case .workoutStarted: .impact(weight: .heavy, intensity: 0.9)
    case .setCompleted: .impact(weight: .medium, intensity: 0.7)
    case .restCompleted: .impact(weight: .medium, intensity: 0.8)
    case .workoutCompleted: .success
    case .goalCompleted: .success
    case .xpCoin: .impact(weight: .light, intensity: 0.4)
    case .achievement: .success
    case .validationError: .error
    case .destructive: .warning
    }
  }

  /// Rung thêm sau `restCompleted` CHỈ khi set kế tự động bắt đầu (bảng §3:
  /// "optional `.success` if the next set auto-starts"). Không tự động:
  /// chỉ có impact 0.8. Tách riêng để call site phải quyết có chủ đích.
  public static let restCompletedAutoStartExtra: DSHapticFeedback = .success

  /// Rung cho Koa ló lên (`KoaPeekHost`): xong hết việc của ngày là mốc
  /// mục tiêu (`.success`); còn không chỉ là xu về (tick nhẹ `.xpCoin`).
  /// Không dùng `.success` cho lần nhận xu thường — đó là trạng thái trung
  /// gian, không phải hoàn thành (quét Phase 3: chỉ ba mốc hoàn thành thật
  /// được rung `.success`).
  public static func peekFeedback(allDone: Bool) -> DSHapticFeedback {
    feedback(for: allDone ? .goalCompleted : .xpCoin)
  }

  /// Gộp nhiều sự kiện cùng lúc thành dãy rung không trùng loại: giữ thứ tự,
  /// mỗi loại rung chỉ phát một lần. Dùng khi hai mốc hoàn thành cùng tới
  /// (vd mục tiêu xong trong buổi tập: `.success` một lần, không hai lần).
  /// Hai impact khác cường độ (0.7 vs 0.8) là hai loại khác nhau nên giữ cả hai.
  public static func coalescedFeedbacks(for events: [DSHapticEvent]) -> [DSHapticFeedback] {
    var seen: [DSHapticFeedback] = []
    for event in events {
      let feedback = feedback(for: event)
      if !seen.contains(feedback) { seen.append(feedback) }
    }
    return seen
  }
}
