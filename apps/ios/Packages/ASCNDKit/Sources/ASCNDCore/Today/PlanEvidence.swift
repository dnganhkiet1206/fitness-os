/// The evidence behind a DailyPlan decision, for the "Vì sao?" sheet: only what the rule actually used.
///
/// Evidence-Based Planning §5 (04/12/2026). Every line is traceable to a field of `DailyPlan.Input` and to the rule
/// that consumed it; nothing is added because a recommendation exists. Reasons that used no data (a planned session on
/// an ordinary day, a rest day the user set, "next session on…") have NO evidence, and the app shows no sheet.
///
/// Bằng chứng của một quyết định Daily Plan — chỉ những gì luật đã dùng; không có thì không có sheet "Vì sao?".
public enum PlanEvidence {
  /// How the value is known. Nguồn của con số.
  public enum Kind: Sendable, Hashable {
    /// Measured today by a device or the user's own entry of a measurement (sleep, HRV, resting heart rate).
    case measured
    /// The user told the app (illness, soreness).
    case selfReported
    /// From the user's own training history (missed days, last session).
    case history
    /// Computed from logged entries (protein left = target − logged meals).
    case derived
  }

  public enum Fact: Sendable, Hashable {
    case sleep(minutes: Int, target: Int)
    case hrvBelow(percent: Int)
    case restingHRAbove(bpm: Int)
    case ill
    case daysOff(Int)
    case missedYesterday
    case missedSession(from: LocalDate)
    case proteinLeft(grams: Int)
    case soreness(score: Int)
    case pauseEnded
    case landmark(DailyPlan.Landmark)
  }

  /// Which rule turned the facts into the plan. Luật đã dùng các con số.
  public enum Rule: Sendable, Hashable {
    /// Low recovery needs a confident score for today AND at least `DailyPlan.Recovery.minSignals` signals.
    case lighterNeedsTwoSignals
    /// High self-reported soreness directly triggers lighter intensity, not the two-signal recovery rule.
    case sorenessCaution
    case illMeansRest
    /// `DailyPlan.comebackStep(daysOff:)` — 3–6 days as before, 7–27 lighter, ≥ 28 short.
    case comeback(DailyPlan.ComebackStep)
    case freshStart
    case dontMissTwice
    case makeUpSameWeek
    case proteinAfterTraining(threshold: Int)
  }

  public struct Line: Sendable, Hashable {
    public let fact: Fact
    public let kind: Kind
    /// The fact was observed on this day (always the plan's day for measurements: older data is never used).
    public let day: LocalDate?
  }

  public struct Explanation: Sendable, Hashable {
    public let lines: [Line]
    public let rule: Rule
  }

  /// `nil` when the decision used no data — no "Vì sao?".
  public static func explain(_ result: DailyPlan.Result, input i: DailyPlan.Input) -> Explanation? {
    switch result.reason {
    case .lowRecovery(let signals):
      guard !signals.isEmpty else { return nil }
      let hasSoreness = signals.contains { signal in
        if case .highSoreness = signal { return true }
        return false
      }
      return Explanation(
        lines: signals.map { s in
          let (fact, kind): (Fact, Kind) =
            switch s {
            case .shortSleep(let m, let t): (.sleep(minutes: m, target: t), .measured)
            case .lowHRV(let p): (.hrvBelow(percent: p), .measured)
            case .highRestingHR(let b): (.restingHRAbove(bpm: b), .measured)
            case .highSoreness(let score): (.soreness(score: score), .selfReported)
          }
          return Line(fact: fact, kind: kind, day: i.date)
        }, rule: hasSoreness ? .sorenessCaution : .lighterNeedsTwoSignals)
    case .ill:
      return Explanation(lines: [Line(fact: .ill, kind: .selfReported, day: i.date)], rule: .illMeansRest)
    case .returning(let d):
      return Explanation(
        lines: [Line(fact: .daysOff(d), kind: .history, day: nil)], rule: .comeback(DailyPlan.comebackStep(daysOff: d)))
    case .freshStart(let mark, let d):
      var lines = [Line(fact: .landmark(mark), kind: .history, day: i.date)]
      if mark != .pauseEnded { lines.append(Line(fact: .daysOff(d), kind: .history, day: nil)) }
      return Explanation(lines: lines, rule: .freshStart)
    case .missedOnce:
      return Explanation(
        lines: [Line(fact: .missedYesterday, kind: .history, day: i.date.adding(days: -1))], rule: .dontMissTwice)
    case .makeUp(let from):
      return Explanation(lines: [Line(fact: .missedSession(from: from), kind: .history, day: from)], rule: .makeUpSameWeek)
    case .proteinLeft(let g):
      return Explanation(
        lines: [Line(fact: .proteinLeft(grams: g), kind: .derived, day: i.date)],
        rule: .proteinAfterTraining(threshold: DailyPlan.proteinNudgeG))
    case .none, .planned, .anotherSession, .trainedToday, .restDay, .paused, .noSchedule, .nextOn:
      return nil
    }
  }
}
