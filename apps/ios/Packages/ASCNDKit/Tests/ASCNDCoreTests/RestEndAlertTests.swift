import Testing

@testable import ASCNDCore

/// 22/12: hết giờ nghỉ lúc khoá máy thì điện thoại phải kêu.
@Suite struct RestEndAlertTests {
  private let now = EpochMillis(1_000_000)
  private let squat = RestTarget(exerciseName: "Squat", setNumber: 2, totalSets: 4)

  @Test func alertsExactlyWhenTheRestEnds() throws {
    let t = try #require(RestTimer.start(seconds: 90, at: now))
    let a = try #require(RestEndAlert(timer: t, target: squat, now: now))
    #expect(a.at == now + 90_000 && a.target == squat)
    let longer = t.adjusted(by: 15, at: now + 10_000)
    #expect(RestEndAlert(timer: longer, target: squat, now: now + 10_000)?.at == longer.endsAt, "±15 dời cả lời báo")
  }

  @Test func aPausedOrFinishedRestHasNothingToSay() throws {
    let t = try #require(RestTimer.start(seconds: 60, at: now))
    #expect(RestEndAlert(timer: t.paused(at: now + 5_000), target: nil, now: now + 5_000) == nil)
    #expect(RestEndAlert(timer: t, target: nil, now: now + 60_000) == nil)
    let resumed = t.paused(at: now + 5_000).resumed(at: now + 30_000)
    #expect(RestEndAlert(timer: resumed, target: nil, now: now + 30_000)?.at == now + 85_000)
  }

  @Test func aTappedReminderOpensTheScreenItAskedFor() {
    #expect(ReminderKey.meal.opens == .screen(.logMeal(date: nil, meal: nil)))
    #expect(ReminderKey.koaTraining.opens == .tab(.today))
    for k in ReminderKey.timed where k != .bedtime { #expect(k.opens != nil, "\(k) không dẫn tới đâu") }
  }
}
