import ASCNDCore
import Foundation
import Testing

@testable import ASCND

/// Ngày lịch của app không đi qua `Calendar.current` (22/12): iPhone đặt lịch Phật giáo từng lưu ngày sinh năm 2538.
struct LocalDateCalendarTests {
  @Test func bridgesThroughTheGregorianCalendar() throws {
    #expect(LocalDate.gregorian.identifier == .gregorian)
    for text in ["1995-06-15", "2026-12-31", "2027-01-01", "2028-02-29"] {
      let d = try #require(LocalDate(text))
      #expect(LocalDate(calendarDate: d.calendarDate) == d)
      var buddhist = Calendar(identifier: .buddhist)
      buddhist.timeZone = .current
      #expect(buddhist.component(.year, from: d.calendarDate) == d.year + 543)
    }
  }

  @Test func onlyFarDatesOfAnotherYearShowTheYear() throws {
    let newYear = try #require(LocalDate("2027-01-03"))
    #expect(try !#require(LocalDate("2026-12-28")).needsYear(today: newYear))
    #expect(try #require(LocalDate("2026-01-05")).needsYear(today: newYear))
    #expect(try !#require(LocalDate("2027-01-01")).needsYear(today: newYear))
    #expect(try !#require(LocalDate("2026-01-05")).needsYear(today: #require(LocalDate("2026-12-22"))))
    #expect(try #require(LocalDate("2026-01-05")).dayMonth(today: newYear).contains("2026"))
  }
}
