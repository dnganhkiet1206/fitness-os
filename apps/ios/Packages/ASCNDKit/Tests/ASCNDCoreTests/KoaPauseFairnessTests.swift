@testable import ASCNDCore
import Testing

/// Tạm nghỉ không biến một buổi tập thành "đủ tuần", tuần nào cũng vậy (Kiệt 23/12); người ốm hay đi xa không mất gì.
struct KoaPauseFairnessTests {
  /// Thứ Hai đầu tiên áp dụng luật; lịch T2, T3, T5, T7.
  static let w0 = KoaGains.pauseRuleFrom
  static func week(_ spells: [KoaPause]) -> KoaGains.Week {
    KoaGains.Week(planned: [0, 1, 3, 5], rest: [2, 4, 6], pauses: KoaPauseLog(spells))
  }
  /// Tập thứ Hai rồi tạm nghỉ tới Chủ nhật.
  static func cheat(_ n: Int) -> KoaPause {
    KoaPause(start: w0.adding(days: 7 * n + 1), last: w0.adding(days: 7 * n + 6))
  }
  static func target(_ w: KoaGains.Week, _ n: Int, trained: [LocalDate] = []) -> Int {
    w.target(week: w0.adding(days: 7 * n), active: trained.contains)
  }

  @Test func ruleStartsOnAMonday() { #expect(Self.w0.weekStart == Self.w0) }

  @Test func oneSessionThenPauseIsNotAFullWeek() {
    let w = Self.week([Self.cheat(0)])
    #expect(Self.target(w, 0) == 2, "4 buổi, nghỉ 3: vẫn cần nửa số buổi")
    let one = KoaGains.breakdown([.init(date: Self.w0, personalRecord: false)], week: w, on: Self.w0)
    #expect(one?.fullWeek == false)
  }

  @Test func thirdPartlyPausedWeekInARowKeepsTheWholeGoal() {
    let w = Self.week((0..<4).map(Self.cheat))
    #expect((0..<4).map { Self.target(w, $0) } == [2, 2, 4, 4])
  }

  @Test func aBreakOfOneNormalWeekResetsIt() {
    let w = Self.week([Self.cheat(0), Self.cheat(1), Self.cheat(3)])
    #expect(Self.target(w, 2) == 4)
    #expect(Self.target(w, 3) == 2)
  }

  @Test func illForTwoWeeksThenBackMidWeekIsStillExcused() {
    // Ốm từ thứ Năm tuần 0 tới hết thứ Hai tuần 2: tuần 1 nghỉ trọn, nên tuần 2 vẫn được hạ đích.
    let w = Self.week([KoaPause(stored: Self.w0.adding(days: 3), last: Self.w0.adding(days: 14))!])
    #expect(Self.target(w, 0) == 2)
    #expect(Self.target(w, 1) == 0, "nghỉ trọn tuần: không có đích, không mất gì")
    #expect(Self.target(w, 2) == 3)
  }

  @Test func weeksBeforeTheRuleKeepWhatTheyEarned() {
    let old = Self.w0.adding(days: -7)
    let w = Self.week([KoaPause(start: old.adding(days: 1), last: old.adding(days: 6))])
    #expect(w.target(week: old, active: { _ in false }) == 1)
  }
}
