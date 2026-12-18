@testable import ASCNDCore
import Foundation
import Testing

/// "Ngủ như hôm qua" và lịch ngủ người dùng tự đặt (Kiệt 16/12).
struct SleepLikeYesterdayTests {
  static let hcm = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  static func night(_ bed: String, _ wake: String) -> JSONValue {
    .object(["bedtime": .string(bed), "waketime": .string(wake)])
  }

  @Test func previousNightIsTheLongestSleepEndingBeforeToday() throws {
    // HCM: hôm nay 21/12. Đêm qua (dậy 21/12) bị bỏ; hôm qua (20/12) có giấc chính 01:30→09:10
    // và một giấc trưa 13:00→13:40 — lấy giấc chính.
    let rows = [
      Self.night("2026-12-20T17:00:00.000Z", "2026-12-21T01:00:00.000Z"),
      Self.night("2026-12-20T06:00:00.000Z", "2026-12-20T06:40:00.000Z"),
      Self.night("2026-12-19T18:30:00.000Z", "2026-12-20T02:10:00.000Z"),
      Self.night("2026-12-18T16:00:00.000Z", "2026-12-19T00:00:00.000Z"),
    ]
    let today = try #require(LocalDate("2026-12-21"))
    let p = try #require(SleepLog.previousNight(rows, before: today, in: Self.hcm))
    #expect(p.bed == SleepLog.Clock(hour: 1, minute: 30))
    #expect(p.wake == SleepLog.Clock(hour: 9, minute: 10))
  }

  @Test func previousNightSkipsBadRowsAndCanBeMissing() throws {
    let today = try #require(LocalDate("2026-12-21"))
    #expect(SleepLog.previousNight([], before: today, in: Self.hcm) == nil)
    // Chỉ có đêm qua (dậy hôm nay) và hàng hỏng → không có "hôm qua".
    let rows = [
      Self.night("2026-12-20T17:00:00.000Z", "2026-12-21T01:00:00.000Z"),
      Self.night("x", "y"),
      Self.night("2026-12-10T00:00:00.000Z", "2026-12-12T00:00:00.000Z"),
    ]
    #expect(SleepLog.previousNight(rows, before: today, in: Self.hcm) == nil)
  }

  @Test func scheduleNeedsTheUserToHaveSetIt() {
    var p = Profile(userId: "u")
    p.sleepTargetBedtime = "00:30:00"
    p.sleepTargetWaketime = "08:15"
    #expect(SleepLog.schedule(p) == nil)
    p.sleepTargetBedtimeSet = true
    let s = SleepLog.schedule(p)
    #expect(s?.bed == SleepLog.Clock(hour: 0, minute: 30))
    #expect(s?.wake == SleepLog.Clock(hour: 8, minute: 15))
    p.sleepTargetWaketime = "25:00"
    #expect(SleepLog.schedule(p) == nil)
    #expect(SleepLog.schedule(nil) == nil)
  }
}
