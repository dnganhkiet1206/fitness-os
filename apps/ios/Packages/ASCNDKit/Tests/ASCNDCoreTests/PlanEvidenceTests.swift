import Foundation
import Testing

@testable import ASCNDCore

/// Evidence-Based Planning M5 (04/12/2026): the "Why?" sheet shows only facts the rule used, each traceable to the
/// input; decisions that used no data have no sheet. (Chỉ bằng chứng luật đã dùng; không có thì không có sheet.)
@Suite struct PlanEvidenceTests {
  static let today = LocalDate("2026-12-04")!
  static let chest = DailyPlan.Session(templateId: "chest", name: "Chest", minutes: 40)
  static let lowTwo: [DailyPlan.Signal] = [.shortSleep(minutes: 300, target: 480), .lowHRV(percentBelow: 20)]

  static func input(
    today day: DailyPlan.Day = .planned([chest]), done: [String?] = [], daysOff: Int = 0,
    recovery: DailyPlan.Recovery? = nil, protein: Int? = nil, ill: Bool = false, missedYesterday: Bool = false
  ) -> DailyPlan.Input {
    DailyPlan.Input(
      date: today, loaded: true, hasSchedule: true, today: day, doneToday: done, daysOff: daysOff,
      recovery: recovery, proteinLeftG: protein, canReschedule: true, postponeTo: today.adding(days: 1),
      missedYesterday: missedYesterday, ill: ill)
  }

  @Test func lowRecoveryShowsOnlyTodaysMeasurements() throws {
    let i = Self.input(recovery: DailyPlan.Recovery(date: Self.today, level: .low, confident: true, signals: Self.lowTwo))
    let e = try #require(PlanEvidence.explain(DailyPlan.decide(i), input: i))
    #expect(e.rule == .lighterNeedsTwoSignals)
    #expect(e.lines.map(\.fact) == [.sleep(minutes: 300, target: 480), .hrvBelow(percent: 20)])
    #expect(e.lines.allSatisfy { $0.kind == .measured && $0.day == Self.today })
  }

  @Test func highSorenessIsSelfReportedAndUsesItsOwnCautionRule() throws {
    let recovery = DailyPlan.Recovery(
      date: Self.today, level: .normal, confident: false, signals: [.highSoreness(score: 8)])
    let i = Self.input(recovery: recovery)
    let e = try #require(PlanEvidence.explain(DailyPlan.decide(i), input: i))
    #expect(e.rule == .sorenessCaution)
    #expect(e.lines.map(\.fact) == [.soreness(score: 8)])
    #expect(e.lines.map(\.kind) == [.selfReported])
    #expect(e.lines.first?.day == Self.today)
  }

  @Test func illnessIsSelfReported() throws {
    let i = Self.input(ill: true)
    let e = try #require(PlanEvidence.explain(DailyPlan.decide(i), input: i))
    #expect(e.rule == .illMeansRest && e.lines.map(\.kind) == [.selfReported])
  }

  @Test func ordinaryPlannedDayHasNoWhy() {
    for i in [Self.input(), Self.input(today: .rest)] {
      #expect(PlanEvidence.explain(DailyPlan.decide(i), input: i) == nil)
    }
  }

  /// Property: over a grid of inputs every explained fact equals a value of the input — nothing invented.
  @Test func everyFactIsGroundedInTheInput() {
    let recoveries: [DailyPlan.Recovery?] = [
      nil, DailyPlan.Recovery(date: Self.today, level: .low, confident: true, signals: Self.lowTwo),
      DailyPlan.Recovery(date: Self.today, level: .low, confident: false, signals: Self.lowTwo),
      DailyPlan.Recovery(date: Self.today.adding(days: -1), level: .low, confident: true, signals: Self.lowTwo),
    ]
    var explained = 0
    for day in [DailyPlan.Day.planned([Self.chest]), .rest, .empty] {
      for done in [[], ["chest"]] as [[String?]] {
        for daysOff in [0, 1, 4, 10, 40] {
          for rec in recoveries {
            for protein in [nil, 10, 60] as [Int?] {
              for ill in [false, true] {
                for missed in [false, true] {
                  let i = Self.input(
                    today: day, done: done, daysOff: daysOff, recovery: rec, protein: protein, ill: ill,
                    missedYesterday: missed)
                  guard let e = PlanEvidence.explain(DailyPlan.decide(i), input: i) else { continue }
                  explained += 1
                  #expect(!e.lines.isEmpty)
                  for l in e.lines {
                    switch l.fact {
                    case .ill: #expect(ill)
                    case .daysOff(let d): #expect(d == daysOff)
                    case .proteinLeft(let g): #expect(g == protein)
                    case .sleep, .hrvBelow, .restingHRAbove:
                      #expect(rec?.date == Self.today && rec?.confident == true && l.day == Self.today)
                    case .soreness(let score):
                      #expect(rec?.date == Self.today && rec?.signals.contains(.highSoreness(score: score)) == true)
                      #expect(l.kind == .selfReported && l.day == Self.today)
                    case .missedYesterday: #expect(missed)
                    case .missedSession, .pauseEnded, .landmark: break
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
    #expect(explained > 0)
  }
}
