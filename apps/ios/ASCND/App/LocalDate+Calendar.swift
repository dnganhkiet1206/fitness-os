import ASCNDCore
import Foundation

/// Ngày lịch ↔ `Date` cho `DatePicker` và chữ ngày: không giờ, không múi — một ngày sinh không có múi giờ.
///
/// Luôn lịch Gregory theo múi giờ của máy (22/12), KHÔNG `Calendar.current`: iPhone đặt lịch Phật giáo (mặc định
/// ở Thái Lan) hay lịch Nhật trả năm 2569 / 8, và ngày sinh từng lưu thành "2538-06-15".
extension LocalDate {
  static var gregorian: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = .current
    return c
  }

  var calendarDate: Date {
    Self.gregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
  }

  /// `nil` chỉ khi lịch trả về một ngày không đọc được.
  init?(calendarDate date: Date) {
    let c = Self.gregorian.dateComponents([.year, .month, .day], from: date)
    self.init(String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1))
  }

  /// Ngày này ở năm khác VÀ đã xa (hơn nửa năm): chữ phải có năm. "28 thg 12" đọc hôm 3/1 thì ai cũng hiểu;
  /// "5 thg 1" cho lần cân đầu tiên một năm trước thì không.
  func needsYear(today: LocalDate) -> Bool { year != today.year && daysSinceEpoch < today.daysSinceEpoch - 180 }

  /// "28 thg 12", "T2, 28 thg 12", thêm năm khi `needsYear`.
  func dayMonth(weekday: Bool = false, today: LocalDate = LocalDate(calendarDate: Date()) ?? LocalDate("2026-01-01")!) -> String {
    var style = Date.FormatStyle().day().month(.abbreviated).locale(.app)
    if weekday { style = style.weekday(.abbreviated) }
    if needsYear(today: today) { style = style.year() }
    return calendarDate.formatted(style)
  }
}
