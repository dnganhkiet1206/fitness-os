/// Shared interpretation of today's training state: is it sensible to train as planned, and what real evidence says so?
///
/// Evidence-Based Planning (`docs/EVIDENCE_BASED_PLANNING.md` §2, decision D3, 04/12/2026). One pure function read by
/// every consumer — `DailyPlan`, `Reflow`, `ReminderPlan`, `KoaWeekCoach`, Koa — so no consumer re-interprets illness or
/// recovery on its own. It never produces copy, never ranks actions and never changes the plan: DailyPlan maps it to the
/// single primary action.
///
/// - `rest`: the user logged illness today (self-report wins over any score).
/// - `lighter`: recovery for TODAY is low, the score is confident, and at least two signals agree
///   (`DailyPlan.Recovery.suggestsLighter`, unchanged rule "điều kiện 02").
/// - `none`: recovery for today was assessed with confidence and nothing is off.
/// - `unknown`: no usable recovery data for today (missing, stale, or low confidence). Unknown is NOT safe and NOT
///   unsafe — consumers must not present it as either.
///
/// Diễn giải chung trạng thái tập hôm nay. Thiếu dữ liệu là `unknown`, không bao giờ âm thầm thành "ổn".
public enum TrainingCaution: Sendable, Hashable {
  case none
  case lighter([DailyPlan.Signal])
  case rest(Rest)
  case unknown

  /// Why rest is advised. Only self-reported illness today, for now.
  public enum Rest: Sendable, Hashable {
    case ill
  }

  /// - Parameters:
  ///   - recovery: today's recovery read from the same inputs as the readiness score; `nil` = could not assess.
  ///   - ill: the user logged illness today (newest manual entry, `DailyLog.selfReport`).
  ///   - today: the plan's date; recovery for another day is stale and ignored.
  public static func assess(recovery: DailyPlan.Recovery?, ill: Bool, today: LocalDate) -> TrainingCaution {
    if ill { return .rest(.ill) }
    guard let r = recovery, r.date == today else { return .unknown }
    // A high soreness report directly lowers today's intensity even when the
    // broader readiness score lacks enough data for confidence.
    if r.signals.contains(where: {
      if case .highSoreness = $0 { return true }
      return false
    }) { return .lighter(r.signals) }
    guard r.confident else { return .unknown }
    if r.suggestsLighter(today: today) { return .lighter(r.signals) }
    return .none
  }

  /// Training (or a make-up session) must not be suggested today.
  public var blocksTraining: Bool {
    if case .rest = self { return true }
    return false
  }

  /// The evidence this caution was built from (empty for `none` / `unknown`): what "Vì sao?" may show.
  public var signals: [DailyPlan.Signal] {
    if case .lighter(let s) = self { return s }
    return []
  }
}

extension ReminderContext {
  /// No workout reminder (user's or Koa's) today and tomorrow when training is blocked (illness logged today):
  /// the app must not nudge a sick person to train. Tomorrow is included because the plan is only re-read when the
  /// app opens; the next read lifts it if the user is well again.
  /// Ốm hôm nay: không nhắc tập hôm nay và ngày mai (D3).
  public func caution(_ caution: TrainingCaution?) -> ReminderContext {
    guard caution?.blocksTraining == true else { return self }
    var ctx = self
    var planned = ctx.plannedByOffset ?? [:]
    planned[0] = false
    planned[1] = false
    ctx.plannedByOffset = planned
    return ctx
  }
}

extension KoaGains.State {
  /// "Returning after a break", habit view: planned days missed BEFORE today (rest days excluded). Drives DailyPlan's
  /// welcome-back reason and comeback step. `missedDays` counts today when today is a planned day not yet trained.
  ///
  /// The second view, `calendarDaysOff(today:)`, is detraining time (calendar days since the last session) and drives
  /// KoaWeekCoach's load factor, whose thresholds come from detraining research measured in calendar weeks. Both live
  /// here so no consumer computes its own (D3, 04/12/2026).
  /// Hai định nghĩa có chủ đích, một chỗ: ngày lỡ lịch (thói quen) và ngày lịch (mất tập).
  public func daysOffBeforeToday(trainedToday: Bool, restToday: Bool) -> Int {
    let todayCounted = !trainedToday && !restToday
    return max(0, missedDays - (todayCounted ? 1 : 0))
  }

  /// Calendar days between the last STRENGTH session and today, not counting
  /// either; 0 when never strength-trained. Walking/cardio do not reset
  /// detraining time — resistance consistency is not app-activity
  /// consistency. A computed state (`strengthHistoryKnown`) with no strength
  /// session means never trained, so it must NOT fall back to the last walk;
  /// only legacy/hand-built states without that knowledge fall back to
  /// `lastSession`.
  public func calendarDaysOff(today: LocalDate) -> Int {
    let anchor = strengthHistoryKnown ? lastStrengthSession : (lastStrengthSession ?? lastSession)
    return anchor.map { max(0, today.daysSinceEpoch - $0.daysSinceEpoch - 1) } ?? 0
  }
}
