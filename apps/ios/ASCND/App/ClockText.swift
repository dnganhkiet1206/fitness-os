import ASCNDCore
import Foundation

/// Giờ trong ngày viết theo thói quen của máy: "22:30" ở Việt Nam, "10:30 PM" ở Mỹ — cùng kiểu với bánh xe chọn giờ
/// nằm ngay cạnh (22/12: trước đó bản tiếng Anh hiện "22:30" bên bánh xe ghi "10:30 PM").
enum ClockText {
  static func text(hour: Int, minute: Int, locale: Locale = .app) -> String {
    // Một ngày cố định, giờ UTC: đổi giờ mùa hè không làm lệch chữ.
    let seconds = ((hour * 60 + minute) % 1440 + 1440) % 1440 * 60
    var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
    style.timeZone = .gmt
    return Date(timeIntervalSince1970: Double(seconds)).formatted(style)
  }

  static func text(_ c: ReminderClock) -> String { text(hour: c.hour, minute: c.minute) }
  static func text(_ c: SleepLog.Clock) -> String { text(hour: c.hour, minute: c.minute) }

  /// "23:30" / "23:30:00" như hồ sơ lưu; không đọc được thì trả nguyên chữ.
  static func text(stored: String) -> String {
    let p = stored.split(separator: ":").compactMap { Int($0) }
    guard p.count >= 2 else { return stored }
    return text(hour: p[0], minute: p[1])
  }
}
