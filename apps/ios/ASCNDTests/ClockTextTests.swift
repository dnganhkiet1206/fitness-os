import Foundation
import Testing

@testable import ASCND

struct ClockTextTests {
  @Test func theClockFollowsTheLocale() {
    let vi = Locale(identifier: "vi_VN"), us = Locale(identifier: "en_US")
    #expect(ClockText.text(hour: 22, minute: 30, locale: vi) == "22:30")
    #expect(ClockText.text(hour: 6, minute: 5, locale: vi) == "6:05")
    let pm = ClockText.text(hour: 22, minute: 30, locale: us)
    #expect(pm.hasPrefix("10:30") && pm.hasSuffix("PM"))
    // Thói quen tập sát nửa đêm làm tròn thành 24:00.
    #expect(ClockText.text(hour: 24, minute: 0, locale: vi) == "0:00")
  }

  @Test func storedClocksAreRead() {
    #expect(ClockText.text(stored: "23:30:00") == ClockText.text(hour: 23, minute: 30))
    #expect(ClockText.text(stored: "?") == "?")
  }
}
