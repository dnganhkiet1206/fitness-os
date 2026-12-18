@testable import ASCNDCore
import Foundation
import Testing

/// Kiệt 18/12: nhắc nhẹ khi nhiều ngày ăn dưới sàn an toàn; cảnh báo (vẫn cho lưu) khi tự nhập mục tiêu dưới sàn.
struct LowIntakeTests {
  let today = LocalDate("2026-12-18")!

  func rows(_ kcal: [Double?]) -> [JSONValue] {
    // kcal[0] là hôm qua, kcal[1] hôm kia…
    kcal.enumerated().compactMap { i, k in
      guard let k else { return nil }
      return .object(["date": .string(today.adding(days: -(i + 1)).description), "kcal": .number(k)])
    }
  }

  @Test func fiveLowDaysInTheWindowTriggers() throws {
    let low = try #require(LowIntake.check(daily: rows([900, 1000, 1100, 800, 1150, 2000, nil]), sex: .female, today: today))
    #expect(low.lowDays == 5 && low.loggedDays == 6 && low.floor == 1200)
  }

  @Test func fourLowDaysIsQuiet() {
    #expect(LowIntake.check(daily: rows([900, 1000, 1100, 800, 2000, 2000, 2000]), sex: .female, today: today) == nil)
  }

  @Test func floorFollowsSex() {
    let r = rows([1300, 1300, 1300, 1300, 1300])
    #expect(LowIntake.check(daily: r, sex: .female, today: today) == nil, "1.300 trên sàn nữ 1.200")
    #expect(LowIntake.check(daily: r, sex: .male, today: today)?.floor == 1500)
    #expect(LowIntake.check(daily: r, sex: .other, today: today)?.floor == 1500)
  }

  @Test func todayAndOlderDaysAndUnloggedDaysDoNotCount() {
    var r = rows([900, 900, 900, 900, 0, 0, 0])
    r.append(.object(["date": .string(today.description), "kcal": .number(500)]))
    r.append(.object(["date": .string(today.adding(days: -9).description), "kcal": .number(500)]))
    #expect(LowIntake.check(daily: r, sex: .female, today: today) == nil, "hôm nay, ngày ngoài khung và ngày 0 kcal không tính")
  }

  @Test func dismissHidesForAWeek() throws {
    let m = CalorieAdviceMemory(userId: "u1", store: CalorieAdviceTests.Defaults())
    let low = try #require(LowIntake.check(daily: rows([900, 900, 900, 900, 900]), sex: .female, today: today))
    #expect(m.showsLowIntake(low, today: today))
    #expect(!m.showsLowIntake(nil, today: today))
    m.dismissLowIntake(today)
    #expect(!m.showsLowIntake(low, today: today.adding(days: 6)))
    #expect(m.showsLowIntake(low, today: today.adding(days: 7)))
  }

  @Test func manualTargetBelowFloorWarns() {
    var f = ProfileForm()
    f.sex = "female"
    f.tdeeTargetKcal = "1100"
    #expect(f.calorieBelowFloor == 1200)
    f.tdeeTargetKcal = "1200"
    #expect(f.calorieBelowFloor == nil)
    f.sex = "male"
    #expect(f.calorieBelowFloor == 1500)
    f.tdeeTargetKcal = ""
    #expect(f.calorieBelowFloor == nil, "trống = chưa đặt")
    f.tdeeTargetKcal = "0"
    #expect(f.calorieBelowFloor == nil)
  }
}
