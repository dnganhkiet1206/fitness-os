import Foundation
import Testing

@testable import ASCNDCore

/// Evidence-Based Planning M2 (D3, 04/12/2026): one shared interpretation; illness blocks training everywhere;
/// unknown is never "safe". (Diễn giải chung; ốm thì không nơi nào gợi tập.)
@Suite struct TrainingCautionTests {
  static let today = LocalDate("2026-12-04")!  // thứ Sáu
  static let lowTwo: [DailyPlan.Signal] = [.shortSleep(minutes: 300, target: 480), .lowHRV(percentBelow: 20)]

  static func recovery(_ level: DailyPlan.Recovery.Level, confident: Bool = true, date: LocalDate = today, signals: [DailyPlan.Signal] = [])
    -> DailyPlan.Recovery
  {
    DailyPlan.Recovery(date: date, level: level, confident: confident, signals: signals)
  }

  @Test func illnessWinsOverEverything() {
    #expect(TrainingCaution.assess(recovery: Self.recovery(.high), ill: true, today: Self.today) == .rest(.ill))
    #expect(TrainingCaution.assess(recovery: nil, ill: true, today: Self.today) == .rest(.ill), "ill with no readiness data")
  }

  @Test func unknownIsNotSafe() {
    #expect(TrainingCaution.assess(recovery: nil, ill: false, today: Self.today) == .unknown)
    #expect(TrainingCaution.assess(recovery: Self.recovery(.high, confident: false), ill: false, today: Self.today) == .unknown)
    let stale = Self.recovery(.low, date: Self.today.adding(days: -1), signals: Self.lowTwo)
    #expect(TrainingCaution.assess(recovery: stale, ill: false, today: Self.today) == .unknown, "yesterday's data is stale")
    #expect(!TrainingCaution.unknown.blocksTraining)
  }

  @Test func highSorenessLowersIntensityEvenWithLowScoreConfidence() {
    let r = Self.recovery(.normal, confident: false, signals: [.highSoreness(score: 9)])
    #expect(TrainingCaution.assess(recovery: r, ill: false, today: Self.today) == .lighter([.highSoreness(score: 9)]))
  }

  @Test func lighterNeedsTwoSignalsAndConfidence() {
    #expect(TrainingCaution.assess(recovery: Self.recovery(.low, signals: Self.lowTwo), ill: false, today: Self.today) == .lighter(Self.lowTwo))
    let one = Self.recovery(.low, signals: [.lowHRV(percentBelow: 30)])
    #expect(TrainingCaution.assess(recovery: one, ill: false, today: Self.today) == .none)
    #expect(TrainingCaution.assess(recovery: Self.recovery(.normal), ill: false, today: Self.today) == .none)
  }

  static let chest = DailyPlan.Session(templateId: "chest", name: "Chest", minutes: 40)

  @Test func dailyPlanRestsWhenIll() {
    let i = DailyPlan.Input(
      date: Self.today, loaded: true, hasSchedule: true, today: .planned([Self.chest]), daysOff: 5,
      canReschedule: true, postponeTo: Self.today.adding(days: 1), ill: true)
    let r = DailyPlan.decide(i)
    #expect(r.action == .recovery && r.reason == .ill)
    #expect(r.alternatives == [.postpone(to: Self.today.adding(days: 1)), .makeRest])
  }

  @Test func illAfterTrainingGetsNoSecondSession() {
    let i = DailyPlan.Input(
      date: Self.today, loaded: true, hasSchedule: true, today: .planned([Self.chest, DailyPlan.Session(templateId: "back", name: "Back", minutes: 30)]),
      doneToday: ["chest"], ill: true)
    #expect(DailyPlan.decide(i).action.session == nil)
  }

  @Test func illBlocksMakeUpSession() {
    let i = DailyPlan.Input(
      date: Self.today, loaded: true, hasSchedule: true, today: .empty,
      makeUp: DailyPlan.MakeUp(from: Self.today.adding(days: -1), session: Self.chest), ill: true)
    #expect(DailyPlan.decide(i).reason == .ill)
  }

  @Test func reflowProposesNothingWhenIll() {
    let thu = Self.today.adding(days: -1)
    let routine = (0..<7).map { d in RoutineDay(dayOfWeek: d, isRest: false, templateId: d == thu.mondayIndex ? "chest" : nil) }
    let snap = TemplateSnapshot(
      routine: routine, templates: [WorkoutTemplate(id: "chest", name: "Chest", exercises: [])], overridesSupported: true,
      fetchedAt: EpochMillis(1))
    #expect(Reflow.proposal(today: Self.today, snapshot: snap, trained: [], caution: nil) != nil, "precondition: a make-up exists")
    #expect(Reflow.proposal(today: Self.today, snapshot: snap, trained: [], caution: .rest(.ill)) == nil)
  }

  @Test func remindersSkipWorkoutWhenIll() {
    var ctx = ReminderContext()
    ctx.plannedByOffset = [0: true, 1: true, 2: true]
    let ill = ctx.caution(.rest(.ill))
    #expect(ill.plannedByOffset?[0] == false && ill.plannedByOffset?[1] == false && ill.plannedByOffset?[2] == true)
    #expect(ctx.caution(.unknown) == ctx && ctx.caution(nil) == ctx)
  }

  @Test func weekCoachNeverPushesVolumeWhenIll() {
    let full = KoaWeekCoach.LastWeek(planned: 3, done: 3)
    #expect(KoaWeekCoach.decide(lastWeek: full, daysOff: 0, targets: [], caution: .rest(.ill)) == .light(loadFactor: 1))
  }

  @Test func daysOffDefinitionsLiveInOnePlace() {
    let s = KoaGains.State(points: 0, peak: 0, missedDays: 4, lastSession: Self.today.adding(days: -9))
    #expect(s.daysOffBeforeToday(trainedToday: false, restToday: false) == 3)
    #expect(s.daysOffBeforeToday(trainedToday: false, restToday: true) == 4)
    #expect(s.calendarDaysOff(today: Self.today) == 8)
    #expect(KoaGains.State.zero.calendarDaysOff(today: Self.today) == 0)
  }

  /// Đi bộ/cardio sau buổi tạ không reset thời gian mất tập sức mạnh:
  /// `lastSession` theo hoạt động, `calendarDaysOff` theo buổi tạ gần nhất.
  @Test func walkingDoesNotResetStrengthDetraining() {
    let days = [
      KoaGains.Day(date: Self.today.adding(days: -30), personalRecord: false, kind: .heavy),
      KoaGains.Day(date: Self.today.adding(days: -1), personalRecord: false, kind: .walk),
      KoaGains.Day(date: Self.today, personalRecord: false, kind: .cardio),
    ]
    let s = KoaGains.compute(days, week: .none, today: Self.today)
    #expect(s.lastSession == Self.today)
    #expect(s.lastStrengthSession == Self.today.adding(days: -30))
    #expect(s.calendarDaysOff(today: Self.today) == 29)
    #expect(KoaWeekCoach.loadFactor(daysOff: s.calendarDaysOff(today: Self.today)) == 0.9)
  }

  /// Chưa từng tập tạ (chỉ đi bộ/cardio, state tính từ lịch sử): không có
  /// detraining — không fallback sang buổi đi bộ gần nhất. State legacy
  /// dựng tay không biết lịch sử tạ thì vẫn fallback `lastSession`.
  @Test func neverStrengthIsNotDetrainingButLegacyFallsBack() {
    let walkOnly = [
      KoaGains.Day(date: Self.today.adding(days: -40), personalRecord: false, kind: .walk),
      KoaGains.Day(date: Self.today.adding(days: -20), personalRecord: false, kind: .cardio),
    ]
    let computed = KoaGains.compute(walkOnly, week: .none, today: Self.today)
    #expect(computed.lastStrengthSession == nil)
    #expect(computed.strengthHistoryKnown)
    #expect(computed.calendarDaysOff(today: Self.today) == 0)
    let legacy = KoaGains.State(points: 0, peak: 0, missedDays: 4, lastSession: Self.today.adding(days: -9))
    #expect(!legacy.strengthHistoryKnown)
    #expect(legacy.calendarDaysOff(today: Self.today) == 8)
  }

  // MARK: - M4: Koa is the face of the plan (D5)

  static func koa(_ plan: DailyPlan.Result?, workout: Bool = false, hour: Int = 15) -> KoaMood.Read {
    var s = DailySignals()
    s.workoutCount = workout ? 1 : 0
    s.kcal = 900
    return KoaMood.read(.init(signals: s, hour: hour, plan: plan))
  }

  @Test func koaRestsWhenThePlanRests() {
    // 22/12: ba kiểu nghỉ, ba lý do, cùng một dáng nghỉ
    let kinds: [(DailyPlan.Reason, KoaMood.Reason)] = [
      (.ill, .ill), (.restDay, .recovery), (.paused(until: Self.today.adding(days: 2)), .paused),
    ]
    for (reason, mood) in kinds {
      let r = Self.koa(.init(action: .recovery, reason: reason))
      #expect(r.reason == mood && r.emotion == .recover, "\(reason)")
      #expect(KoaMood.planRests(.init(action: .recovery, reason: reason)))
    }
  }

  @Test func koaWelcomesBackWithoutGuilt() {
    let r = Self.koa(.init(action: .comeback(Self.chest), reason: .returning(daysOff: 9)))
    #expect(r == .init(emotion: .happy, reason: .welcomeBack))
    #expect(![.sad, .tired, .worry, .oops].contains(r.emotion))
    #expect(Self.koa(.init(action: .comeback(Self.chest), reason: .returning(daysOff: 9)), workout: true).reason == .trained)
  }

  /// Property: whatever the day, Koa never shows a training face (`curl`, `pumped`, `ready`) when the plan says recover.
  @Test func koaNeverContradictsARecoveryPlan() {
    for hour in 0..<24 {
      for workout in [false, true] {
        let r = Self.koa(.init(action: .recovery, reason: .ill), workout: workout, hour: hour)
        #expect(![.curl, .pumped, .ready, .victory].contains(r.emotion), "\(hour) \(workout)")
      }
    }
  }
}
