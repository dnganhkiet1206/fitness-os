@testable import ASCNDCore
import Foundation
import Testing

/// Trạng thái thí nghiệm E1 trên máy (30/11).
struct KoaTrialStateTests {
  static let today = LocalDate("2026-11-30")!

  @Test func startsTomorrowAndCountsDays() {
    let s = KoaTrialState.begin(.proteinReadiness, today: Self.today, seed: 9)
    #expect(s.start == Self.today.adding(days: 1) && s.days == 28)
    #expect(s.dayNumber(Self.today) == nil && s.dayNumber(s.start) == 1 && s.dayNumber(s.start.adding(days: 27)) == 28)
    #expect(s.dayNumber(s.start.adding(days: 28)) == nil)
  }

  @Test func asksOnlyAboutYesterdayWhenNothingKnowsIt() {
    var s = KoaTrialState.begin(.proteinReadiness, today: Self.today, seed: 9)
    let d2 = s.start.adding(days: 1)
    #expect(s.needsAnswer(today: d2, known: [:]) == s.start)
    #expect(s.needsAnswer(today: d2, known: [s.start: true]) == nil, "dữ liệu tự đọc đã biết thì không hỏi")
    s.answers[s.start] = false
    #expect(s.needsAnswer(today: d2, known: [:]) == nil)
    #expect(s.needsAnswer(today: s.start, known: [:]) == nil, "hôm qua chưa thuộc kỳ")
  }

  @Test func answersWinOverAutoDataAndRoundTripJSON() throws {
    var s = KoaTrialState(pair: .proteinReadiness, start: Self.today, days: 14, seed: 3)
    var known: [LocalDate: Bool] = [:], samples: [KoaLab.Sample] = []
    for (i, a) in s.plan.schedule.enumerated() {
      let d = Self.today.adding(days: i)
      known[d] = !a  // dữ liệu tự đọc nói ngược lịch…
      s.answers[d] = a  // …nhưng người dùng trả lời đúng lịch
      samples.append(.init(date: d, condition: a, outcome: a ? 80 : 60))
    }
    let v = s.verdict(samples: samples, known: known, today: Self.today.adding(days: 15))
    if case .effect(let p, _, _) = v { #expect(p == 33) } else { Issue.record("\(v)") }
    let back = try JSONDecoder().decode(KoaTrialState.self, from: JSONEncoder().encode(s))
    #expect(back == s)
  }
}
