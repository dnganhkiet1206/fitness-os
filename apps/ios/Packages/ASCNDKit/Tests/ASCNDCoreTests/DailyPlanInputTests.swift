@testable import ASCNDCore
import Testing

/// Dựng đầu vào Daily Plan từ kế hoạch thật (#527 GĐ1).
struct DailyPlanInputTests {
  static let wed = LocalDate("2026-10-21")!
  static let chest = WorkoutTemplate(id: "t-chest", name: "Chest day", exercises: [
    TemplateExercise(exerciseName: "Bench Press", sets: 3, reps: 8, weightKg: 60)
  ])
  static func library(_ routine: [RoutineDay], supported: Bool = true) -> TemplateSnapshot {
    TemplateSnapshot(routine: routine, templates: [chest], overridesSupported: supported, fetchedAt: EpochMillis(1))
  }
  static let wedChest = [RoutineDay(dayOfWeek: 2, isRest: false, templateId: "t-chest"), RoutineDay(dayOfWeek: 3, isRest: true, templateId: nil)]

  @Test func notLoadedYet() {
    let i = DailyPlan.input(date: Self.wed, library: nil, active: nil, doneToday: [], daysOff: nil, recovery: nil, proteinLeftG: nil)
    #expect(!i.loaded && DailyPlan.decide(i).action == .loading)
  }

  @Test func plannedDayWithRescheduleOnlyWhenTheServerHasTheTable() {
    let on = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil)
    #expect(on.today == .planned([DailyPlan.session(Self.chest)]) && on.hasSchedule)
    #expect(on.canReschedule && on.postponeTo == Self.wed.adding(days: 2), "T5 nghỉ đặt → T6 trống")
    let off = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest, supported: false), active: nil, doneToday: [], daysOff: 0,
      recovery: nil, proteinLeftG: nil)
    #expect(!off.canReschedule && off.postponeTo == nil)
    #expect(DailyPlan.decide(off).alternatives.isEmpty, "migration chưa deploy → không có nút dời / nghỉ")
  }

  @Test func restAndEmptyDaysFindTheNextSession() {
    let thu = Self.wed.adding(days: 1)
    let rest = DailyPlan.input(
      date: thu, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: nil, recovery: nil,
      proteinLeftG: nil)
    #expect(rest.today == .rest && rest.next?.date == Self.wed.adding(days: 7))
    let none = DailyPlan.input(
      date: Self.wed, library: Self.library([]), active: nil, doneToday: [], daysOff: nil, recovery: nil, proteinLeftG: nil)
    #expect(!none.hasSchedule && DailyPlan.decide(none).action == .setUpWeek)
  }

  /// Tạm nghỉ (#796): việc chính nói rõ là đang tạm nghỉ và ngày tập lại, không gợi buổi trong lịch.
  @Test func pauseSaysPausedAndWhenYouAreBack() {
    let pause = KoaPause(from: Self.wed, days: 3)
    let i = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: 9, recovery: nil,
      proteinLeftG: nil, pause: pause)
    #expect(i.today == .rest && i.daysOff == 0 && i.pausedUntil == Self.wed.adding(days: 3))
    let r = DailyPlan.decide(i)
    #expect(r.action == .recovery && r.reason == .paused(until: Self.wed.adding(days: 3)) && r.alternatives == [.logFree])
  }

  @Test func aPauseThatHasNotStartedOrIsOverDoesNothing() {
    let later = KoaPause(from: Self.wed.adding(days: 1), days: 2)
    let i = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil, pause: later)
    #expect(i.pausedUntil == nil && i.today == .planned([DailyPlan.session(Self.chest)]))
    let over = KoaPause(from: Self.wed.adding(days: -3), days: 2)
    let j = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil, pause: over)
    #expect(j.pausedUntil == nil)
  }

  @Test func activeSessionIsResumed() {
    let i = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: Self.chest, doneToday: [], daysOff: 0,
      recovery: nil, proteinLeftG: nil)
    #expect(DailyPlan.decide(i).action == .resume(DailyPlan.session(Self.chest)))
  }

  /// Lời nhắc đọc CÙNG lịch đã áp (đổi thành nghỉ → không nhắc hôm ấy).
  @Test func remindersReadTheAppliedPlan() {
    let lib = TemplateSnapshot(
      routine: Self.wedChest, templates: [Self.chest],
      overrides: [DayOverride(date: Self.wed, templateId: nil, isRest: true)], overridesSupported: true,
      fetchedAt: EpochMillis(1))
    let ctx = ReminderContext.today(
      Self.wed, trained: [], routine: lib.routine, waterTotalMl: nil, waterTargetMl: nil, supplements: nil, library: lib)
    #expect(ctx.trainingDays == [2], "lịch mẫu vẫn có thứ Tư")
    #expect(ctx.plannedByOffset?[0] == false, "thứ Tư này đổi thành nghỉ")
    #expect(ctx.plannedByOffset?[6] == false && ctx.plannedByOffset?.count == 7)
  }

  /// Widget nói câu của Daily Plan khi có, câu mặc định khi không.
  @Test func widgetUsesTheDailyPlanStatus() {
    let copy = HomeWidgets.Copy(done: "done", restDay: "rest", noWorkout: "none", untitled: "w", notStarted: "not started")
    let plan = TodayPlan(date: Self.wed, status: .todo, template: Self.chest, isDeload: false)
    #expect(HomeWidgets.todayWorkout(sessions: [], copy: copy, plan: plan).statusText == "not started")
    #expect(HomeWidgets.todayWorkout(sessions: [], copy: copy, plan: plan, planStatus: "Welcome back").statusText == "Welcome back")
  }

  // MARK: Đừng lỡ hai lần (29/11)

  /// T3 có buổi; T4 (hôm nay) có buổi. Buổi gần nhất là T2 → hôm qua lỡ → "lỡ một lần".
  static let tueWedChest = [
    RoutineDay(dayOfWeek: 1, isRest: false, templateId: "t-chest"), RoutineDay(dayOfWeek: 2, isRest: false, templateId: "t-chest"),
  ]

  @Test func missedYesterdaysPlannedSessionSaysOneMissIsFine() {
    let i = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.tueWedChest), active: nil, doneToday: [], daysOff: 1, recovery: nil,
      proteinLeftG: nil, lastSession: Self.wed.adding(days: -2))
    #expect(i.missedYesterday)
    let r = DailyPlan.decide(i)
    #expect(r.action == .start(DailyPlan.session(Self.chest)) && r.reason == .missedOnce)
  }

  @Test func trainedYesterdayOrNoPlanYesterdayIsNotAMiss() {
    let trained = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.tueWedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil, lastSession: Self.wed.adding(days: -1))
    #expect(!trained.missedYesterday && DailyPlan.decide(trained).reason == .planned)
    // Chỉ T4 có buổi: hôm qua (T3) không có gì để lỡ.
    let free = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.wedChest), active: nil, doneToday: [], daysOff: 1, recovery: nil,
      proteinLeftG: nil, lastSession: Self.wed.adding(days: -5))
    #expect(!free.missedYesterday)
  }

  @Test func newUsersAndPausedYesterdayAreNeverMissed() {
    // Chưa từng tập: không có nhịp nào để giữ.
    let new = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.tueWedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil, lastSession: nil)
    #expect(!new.missedYesterday)
    // Hôm qua đang Tạm nghỉ (đợt kết thúc hôm qua): nghỉ có chủ ý, không phải lỡ.
    let pause = KoaPause(start: Self.wed.adding(days: -3), last: Self.wed.adding(days: -1))
    let paused = DailyPlan.input(
      date: Self.wed, library: Self.library(Self.tueWedChest), active: nil, doneToday: [], daysOff: 0, recovery: nil,
      proteinLeftG: nil, pause: pause, lastSession: Self.wed.adding(days: -6))
    #expect(!paused.missedYesterday && paused.pauseEndedToday)
    // …và hôm nay là ngày tập lại: "khởi đầu mới" thay cho "theo lịch" (29/11).
    #expect(DailyPlan.decide(paused).reason == .freshStart(.pauseEnded, daysOff: 0))
    #expect(DailyPlan.decide(paused).action == .start(DailyPlan.session(Self.chest)))
  }

  // MARK: - Khởi đầu mới (29/11)

  static let everyDay = (0...6).map { RoutineDay(dayOfWeek: $0, isRest: false, templateId: "t-chest") }

  static func back(on date: LocalDate, daysOff: Int) -> DailyPlan.Result {
    DailyPlan.decide(
      DailyPlan.input(
        date: date, library: library(everyDay), active: nil, doneToday: [], daysOff: daysOff, recovery: nil,
        proteinLeftG: nil, lastSession: date.adding(days: -daysOff - 1)))
  }

  @Test func landmarksAreMondayTheFirstAndTheEndOfAPause() {
    let monday = LocalDate("2026-11-02")!, first = LocalDate("2026-12-01")!, thursday = LocalDate("2026-11-05")!
    #expect(monday.mondayIndex == 0 && first.mondayIndex != 0)
    #expect(DailyPlan.landmark(monday, pauseEnded: false) == .weekStart)
    #expect(DailyPlan.landmark(first, pauseEnded: false) == .monthStart)
    #expect(DailyPlan.landmark(LocalDate("2027-02-01")!, pauseEnded: false) == .monthStart, "mùng 1 là thứ Hai: tháng thắng")
    #expect(DailyPlan.landmark(monday, pauseEnded: true) == .pauseEnded)
    #expect(DailyPlan.landmark(thursday, pauseEnded: false) == nil)
  }

  @Test func aMissedSessionYesterdayBecomesTodaysMakeUp() {
    // T3 có buổi, lỡ; T4 (hôm nay) trống → buổi bù của T3.
    let tue = [RoutineDay(dayOfWeek: 1, isRest: false, templateId: "t-chest")]
    let lib = TemplateSnapshot(routine: tue, templates: [Self.chest], overridesSupported: true, fetchedAt: EpochMillis(1))
    let proposal = Reflow.proposal(today: Self.wed, snapshot: lib, trained: [])
    #expect(proposal?.from == Self.wed.adding(days: -1))
    let i = DailyPlan.input(
      date: Self.wed, library: lib, active: nil, doneToday: [], daysOff: 1, recovery: nil, proteinLeftG: nil,
      lastSession: Self.wed.adding(days: -5), reflow: proposal)
    let r = DailyPlan.decide(i)
    #expect(r == .init(action: .start(DailyPlan.session(Self.chest)), reason: .makeUp(from: Self.wed.adding(days: -1)), alternatives: [.keepPlan]))
    // đề xuất của ngày khác, hay mẫu đã xoá → không nhận
    let stale = DailyPlan.input(
      date: Self.wed.adding(days: 1), library: lib, active: nil, doneToday: [], daysOff: 1, recovery: nil, proteinLeftG: nil,
      reflow: proposal)
    #expect(stale.makeUp == nil)
  }

  @Test func comingBackOnALandmarkAfterAWeekIsAFreshStart() {
    let monday = LocalDate("2026-11-02")!, first = LocalDate("2026-12-01")!, thursday = LocalDate("2026-11-05")!
    #expect(Self.back(on: monday, daysOff: 9).reason == .freshStart(.weekStart, daysOff: 9))
    #expect(Self.back(on: first, daysOff: 30).reason == .freshStart(.monthStart, daysOff: 30))
    // ngày thường, hay chưa nghỉ đủ một tuần → vẫn là "quay lại"
    #expect(Self.back(on: thursday, daysOff: 9).reason == .returning(daysOff: 9))
    #expect(Self.back(on: monday, daysOff: 4).reason == .returning(daysOff: 4))
    // bước quay lại vẫn theo số ngày nghỉ
    let fresh = Self.back(on: monday, daysOff: 30)
    #expect(fresh.reason.returningDays == 30 && fresh.alternatives == [.fullSession, .viewPlan])
    if case .comeback = fresh.action {} else { Issue.record("khởi đầu mới vẫn là hành động quay lại") }
  }
}
