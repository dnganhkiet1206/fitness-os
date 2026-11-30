import ASCNDCore
import UIKit

/// Phát rung của kịch bản Koa (KOA-T15). Bộ tạo rung dựng MỘT lần (không tạo mỗi khung —
/// `fire()` chạy theo dòng thời gian). Rung của Koa mềm (`.soft`, cường độ thấp); "thành công"
/// chỉ ở mốc hiếm đã duyệt (xong set, kỷ lục, lượt mình, xong buổi).
///
/// KHÔNG DI CHUYỂN KHỎI `init(style:)` / `init()` KHÔNG-VIEW (đánh giá 30/11/2026,
/// Phase 4 — xem `MOTION_SYSTEM.md`, changelog Phase 4): Apple docs liệt
/// `UIImpactFeedbackGenerator.init(style:)` và `UIFeedbackGenerator.init()` vào
/// Deprecated ở iOS 27, thay bằng `init(style:view:)` / `init(view:)` (iOS 17.5+).
/// Nhưng di chuyển sẽ PHÁ hành vi hiện tại, đã kiểm bằng đọc code:
/// - `init(style:view:)` cần một `UIView`. Player này là enum tĩnh không-view;
///   hai chỗ gọi `play()` là view SwiftUI (không có `UIView` để đưa), còn
///   `restFinished()` gọi từ `ASCNDApp` (không có view nào cả). Muốn dùng
///   init có view phải tách player chung thành từng instance theo view.
/// - Tách ra sẽ phá bộ chống rung đôi 5 giây (`lastRestGo`): nó chỉ đúng vì
///   MỘT player chung thấy cả nhịp "LƯỢT MÌNH!" của màn nghỉ (`restGo`) lẫn
///   rung "hết giờ" toàn cục (`restFinished()`).
/// - `sensoryFeedback` cũng không thay được: `restFinished()` không có view /
///   trigger (gọi mệnh lệnh từ App); `.soft` / `.rigid` không có tương đương
///   trong `SensoryFeedback` (chỉ light / medium / heavy — `.soft` khác
///   `.light` về vật lý); và `sensoryFeedback` do hệ thống tự làm mềm khi
///   Giảm chuyển động, trong khi rung Koa phải TẮT HẲN (`KoaHaptics.allowed`).
/// - Deprecated chưa phải bị gỡ: init cũ vẫn biên dịch và chạy. Việc tiếp theo
///   (chưa làm): khi nào Apple gỡ init cũ hoặc đường hết-giờ-nghỉ chuyển sang
///   trigger của view thì mới di chuyển; cần Xcode 27 để xác nhận cảnh báo
///   biên dịch. KHÔNG chạm đường hết-giờ-nghỉ để đuổi theo việc này.
@MainActor
enum KoaHapticPlayer {
  private static let soft = UIImpactFeedbackGenerator(style: .soft)
  private static let heavy = UIImpactFeedbackGenerator(style: .rigid)
  private static let notify = UINotificationFeedbackGenerator()

  /// Lần cuối màn nghỉ rung nhịp "LƯỢT MÌNH!" — rung "hết giờ" toàn cục (`onRestFinished`)
  /// bỏ qua nếu vừa rung, để không rung đôi.
  private(set) static var lastRestGo: Date?

  static func play(_ h: KoaReaction.Haptic, restGo: Bool = false) {
    switch h {
    case .none: return
    case .soft: soft.impactOccurred(intensity: 0.6)
    case .heavy: heavy.impactOccurred(intensity: 0.8)
    case .success: notify.notificationOccurred(.success)
    }
    if restGo { lastRestGo = Date() }
  }

  /// Rung "hết giờ nghỉ" toàn cục: bỏ qua khi màn nghỉ vừa rung nhịp đi (trong 5 giây).
  static func restFinished() {
    if let last = lastRestGo, Date().timeIntervalSince(last) < 5 { return }
    notify.notificationOccurred(.success)
  }
}
