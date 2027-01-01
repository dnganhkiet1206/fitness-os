import ASCNDCore
import CoreMotion
import Foundation

/// Bước chân từ cảm biến chuyển động của iPhone (18/10, chủ dự án: không bắt người
/// dùng dùng thêm Apple Health). Chỉ dùng khi KHÔNG kết nối Health; quyền "Chuyển
/// động & thể chất" hỏi khi người dùng bật ở Cài đặt, hoặc ở thẻ xin quyền đầu tiên khi Apple Health không có số bước.
final class PedometerSource: @unchecked Sendable {
  /// Tạo lúc đọc lần đầu, ở luồng nền: tạo nó phải hỏi dịch vụ hệ thống, trước 23/12 làm lúc mở app chậm thêm khoảng
  /// 25 ms cho cả người không đếm bước bằng iPhone. `CMPedometer` gọi được từ luồng bất kỳ.
  nonisolated(unsafe) private static let pedometer = CMPedometer()

  var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }
  var authorized: Bool { CMPedometer.authorizationStatus() == .authorized }
  var askable: Bool { CMPedometer.authorizationStatus() == .notDetermined }

  /// Bước từ nửa đêm hôm nay tới giờ; `nil` khi không đọc được (chưa có quyền…).
  /// Lần gọi đầu là lúc hệ thống hỏi quyền.
  func todaySteps() async -> Int? {
    await steps(from: Calendar.current.startOfDay(for: Date()), to: Date())
  }

  /// Bước của từng ngày đã xong mà cảm biến còn nhớ (iOS giữ 7 ngày); ngày không đọc được thì bỏ.
  func pastDays() async -> [LocalDate: Int] {
    let calendar = Calendar.current
    let midnight = calendar.startOfDay(for: Date())
    var out: [LocalDate: Int] = [:]
    for back in 1...HealthSync.phoneStepsHistoryDays {
      guard let start = calendar.date(byAdding: .day, value: -back, to: midnight),
        let end = calendar.date(byAdding: .day, value: 1, to: start),
        let count = await steps(from: start, to: end)
      else { continue }
      out[LocalDate(EpochMillis(start), in: .current)] = count
    }
    return out
  }

  private func steps(from start: Date, to end: Date) async -> Int? {
    guard isAvailable else { return nil }
    return await withCheckedContinuation { cont in
      Self.pedometer.queryPedometerData(from: start, to: end) { data, error in
        cont.resume(returning: error == nil ? data.map { $0.numberOfSteps.intValue } : nil)
      }
    }
  }
}
