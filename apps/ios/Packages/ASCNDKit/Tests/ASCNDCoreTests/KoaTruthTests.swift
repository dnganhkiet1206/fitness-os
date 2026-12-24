@testable import ASCNDCore
import Foundation
import Testing

/// Đợt 1 và 2 của `docs/koa-v2/KOA_PROPOSAL_2026-12-21.md` (Kiệt duyệt 22/12): Koa không nói sai ngày của người dùng,
/// và Koa với app cùng một ý.
struct KoaTruthTests {
  static let today = LocalDate("2026-12-22")!
  static let chest = DailyPlan.Session(templateId: "t-chest", name: "Chest day", minutes: 35)
  static func clock(_ h: Int, _ m: Int = 0) -> ReminderClock { ReminderClock(hour: h, minute: m) }

  // MARK: - 2.3 Một đồng hồ tập

  @Test func oneTrainingClockInOneOrder() {
    let habit = UserRhythm.Habit(hour: 21, strength: 0.9, spread: 2.5)
    #expect(TrainingClock.clock() == Self.clock(18))
    #expect(TrainingClock.clock(habit: habit) == Self.clock(21), "giờ quen, không phải mép muộn quấn qua nửa đêm")
    #expect(TrainingClock.clock(weekday: 6.5, habit: habit) == Self.clock(6, 30))
    #expect(TrainingClock.clock(cue: Self.clock(12), weekday: 6.5, habit: habit) == Self.clock(12))
    #expect(TrainingClock.clock(planned: 7.25, cue: Self.clock(12), weekday: 6.5, habit: habit) == Self.clock(7, 15))
    #expect(TrainingClock.clock(planned: .nan, habit: habit) == Self.clock(21))
    #expect(TrainingClock.clock(planned: 24) == Self.clock(0))
  }

  @Test func aHabitNudgeNeverSlipsPastMidnight() {
    #expect(TrainingClock.nudge(nil) == nil)
    #expect(TrainingClock.nudge(.init(hour: 21, strength: 0.9, spread: 2.5)) == Self.clock(21))
    let early = UserRhythm.Habit(hour: 7, strength: 0.9, spread: 1)
    #expect(TrainingClock.nudge(early) == UserRhythm.lateClock(early))
  }

  @Test func koaWaitsThreeHoursThenLetsItGo() {
    func at(_ h: Int, _ m: Int = 0) -> KoaSchedule.Phase? {
      KoaSchedule.phase(
        gains: KoaScheduleTests.state(), lastSessionAt: nil, now: EpochMillis(0), trainedToday: false, plannedToday: true,
        hour: h, habitHour: 7, minute: m, habitMinute: 30)
    }
    #expect(at(7, 29) == nil)
    #expect(at(7, 30) == .waiting)
    #expect(at(10, 29) == .waiting)
    #expect(at(10, 30) == nil, "ba giờ rồi thì thôi, không nhắc cả ngày")
    #expect(at(19) == nil)
  }

  // MARK: - 1.2 Việc kế tiếp

  static func asks(
    _ plan: DailyPlan.Result?, _ q: QuestDay = .training, hour: Int = 18, minute: Int = 0, mood: KoaMood.Reason? = nil
  ) -> Bool {
    let s = DailySignals(kcal: 900, sleepMinutes: 450, hasSleepRow: true, waterMl: 2500)
    return TodayDay.line(s, plan: plan, questDay: q, clock: clock(18), hour: hour, minute: minute, mood: mood).gap == .workout
  }

  @Test func aWorkoutIsAskedForOnlyWhenItIsReallyTime() {
    let planned = DailyPlan.Result(action: .start(Self.chest), reason: .planned)
    #expect(Self.asks(planned))
    #expect(Self.asks(nil, .unscheduled), "tập tự do vẫn được mời")
    #expect(!Self.asks(planned, hour: 17))
    #expect(!Self.asks(planned, hour: 21), "cùng lúc Koa thôi đợi")
    // Biến có tên: `#expect(!f(.init(…)))` không tính biểu thức mà báo đỏ (lỗi macro của Swift Testing).
    let quiet: [(DailyPlan.Result, String)] = [
      (.init(action: .recovery, reason: .restDay), "ngày nghỉ"),
      (.init(action: .recovery, reason: .ill), "ốm vào ngày có lịch tập"),
      (.init(action: .recovery, reason: .paused(until: Self.today)), "tạm nghỉ"),
      (.init(action: .resume(Self.chest), reason: .none), "đang tập dở"),
      (.init(action: .progress, reason: .trainedToday), "vừa xong, server chưa biết"),
    ]
    for (plan, why) in quiet { #expect(!Self.asks(plan), "\(why)") }
    #expect(!Self.asks(planned, .extraSwap))
    #expect(!Self.asks(planned, mood: .shortSleep), "Koa đang khuyên nhẹ")
    #expect(!Self.asks(planned, mood: .windDown))
  }

  /// Bỏ một việc khỏi câu hỏi thì việc khác vẫn được hỏi, và việc ấy lỡ làm rồi vẫn được khen.
  @Test func skippingKeepsTheRestOfTheDay() {
    var day = MascotLine.Day(sleepMin: 400, meals: 0, waterPct: 80, workouts: 0, hour: 18)
    #expect(MascotLine.line(day).gap == .workout)
    #expect(MascotLine.line(day, skip: [.workout]).gap == .meal)
    day.workouts = 1
    #expect(MascotLine.line(day, skip: [.workout]) == .notice(win: .workout, gap: .meal))
  }

  // MARK: - 2.1 · 2.2 Nút khớp với lời Koa

  static func input(sleptShort: Bool = false, done: [String?] = [], daysOff: Int = 0) -> DailyPlan.Input {
    .init(
      date: today, loaded: true, hasSchedule: true, today: .planned([chest]), doneToday: done, daysOff: daysOff,
      canReschedule: true, postponeTo: today.adding(days: 1), sleptShort: sleptShort)
  }

  @Test func aShortNightOffersTheLighterVersion() {
    let r = DailyPlan.decide(Self.input(sleptShort: true))
    #expect(r.action == .start(Self.chest) && r.reason == .planned, "việc chính không đổi")
    #expect(DailyPlan.promoted(r, dayEnding: false) == .lighter)
    #expect(DailyPlan.promoted(r, dayEnding: false, lighterOn: true) == nil)
    #expect(DailyPlan.promoted(DailyPlan.decide(Self.input()), dayEnding: false) == nil)
  }

  @Test func bedtimeOffersTomorrow() {
    let tomorrow = Self.today.adding(days: 1)
    let r = DailyPlan.decide(Self.input(sleptShort: true))
    #expect(DailyPlan.promoted(r, dayEnding: true) == .postpone(to: tomorrow))
    let back = DailyPlan.decide(Self.input(daysOff: 6))
    guard case .comeback = back.action else { Issue.record("\(back)"); return }
    #expect(DailyPlan.promoted(back, dayEnding: true, postponeTo: tomorrow) == .postpone(to: tomorrow))
    #expect(DailyPlan.promoted(back, dayEnding: true) == nil, "không dời được thì không mời")
    let resting = DailyPlan.Result(action: .recovery, reason: .restDay, alternatives: [.logFree])
    #expect(DailyPlan.promoted(resting, dayEnding: true, postponeTo: tomorrow) == nil)
  }

  // MARK: - 1.8 Đồ hỏng

  typealias B = KoaBreakage

  /// Tập đủ lịch mà không ghi nước, bữa, ngủ: không bao giờ hỏng.
  @Test func aTrainedWeekNeverBreaksAnything() {
    let plannedDays: Set<LocalDate> = [-6, -4, -2].reduce(into: []) { $0.insert(Self.today.adding(days: $1)) }
    var h: [LocalDate: Set<B.Habit>] = [Self.today.adding(days: -20): [.water, .meal, .sleep]]
    // tập lệch một ngày vẫn là đủ buổi
    for d in [-6, -3, -2] { h[Self.today.adding(days: d)] = [.workout] }
    func broken(_ history: [LocalDate: Set<B.Habit>]) -> Int {
      (0..<60).filter { u in
        if case .broken = B.decide(
          userId: "u\(u)", today: Self.today, history: history, trainingDay: plannedDays.contains, current: nil,
          lastEvent: nil, lastItem: nil, asleep: false) { return true }
        return false
      }.count
    }
    #expect(broken(h) == 0)
    h[Self.today.adding(days: -2)] = nil
    #expect(broken(h) > 0, "thiếu một buổi và không ghi gì thì vẫn có thể hỏng")
  }

  @Test func pausedAndSickDaysBreakNothingAndFixNothing() {
    let h = KoaBreakageTests.history(7, from: Self.today) { $0 == 7 ? [.water, .meal] : [] }
    let b = B.Broken(item: .neon, day: Self.today.adding(days: -1), habit: .water)
    for u in 0..<40 {
      #expect(B.decide(
        userId: "u\(u)", today: Self.today, history: h, trainingDay: { _ in true }, current: nil, lastEvent: nil,
        lastItem: nil, asleep: false, excused: { _ in true }) == .fine)
    }
    #expect(B.decide(
      userId: "u", today: Self.today, history: h, trainingDay: { _ in true }, current: b, lastEvent: b.day, lastItem: .neon,
      asleep: false, excused: { $0 == Self.today }) == .broken(b), "tạm nghỉ không sửa đồ miễn phí")
    // cả đợt nghỉ dài cũng không tính vào ba ngày chờ
    let old = B.Broken(item: .neon, day: Self.today.adding(days: -9), habit: .water)
    #expect(B.decide(
      userId: "u", today: Self.today, history: [:], trainingDay: { _ in true }, current: old, lastEvent: old.day,
      lastItem: .neon, asleep: false, excused: { $0 > old.day }) == .broken(old))
  }

  /// Koa nhờ tập mà hôm nay nghỉ (tạm nghỉ, hay vừa đổi thành ngày nghỉ): đổi sang việc nhẹ, làm xong là sửa.
  @Test func aRestDayGetsALighterAskInsteadOfAFreeRepair() {
    let y = Self.today.adding(days: -1)
    let b = B.Broken(item: .floor, day: y, habit: .workout)
    var h = KoaBreakageTests.history(7, from: Self.today) { $0 <= 3 ? [.water] : [.water, .meal] }
    func ask(_ current: B.Broken, rest: Bool, paused: Bool = false) -> B.Outcome {
      B.decide(
        userId: "u", today: Self.today, history: h, trainingDay: { _ in !rest }, current: current, lastEvent: y,
        lastItem: .floor, asleep: false, excused: { paused && $0 == Self.today })
    }
    let light = B.Broken(item: .floor, day: y, habit: .meal, swapped: Self.today)
    #expect(ask(b, rest: true) == .broken(light), "bữa ăn thiếu nhiều hơn nước")
    #expect(ask(b, rest: false, paused: true) == .broken(light))
    #expect(ask(light, rest: true) == .broken(light), "hỏi lại vẫn một lời nhờ")
    // việc đã ghi trước lúc đổi không tính, và không được nhờ lại
    h[Self.today] = [.meal]
    #expect(ask(b, rest: true) == .broken(.init(item: .floor, day: y, habit: .water, already: [.meal], swapped: Self.today)))
    #expect(ask(light, rest: true) == .fixed(light))
    // đổi ý đi tập thì vẫn sửa được
    h[Self.today] = [.workout]
    #expect(ask(light, rest: true) == .fixed(light))
    // hôm nay ghi đủ hết rồi thì coi như đã giúp
    h[Self.today] = [.water, .meal]
    #expect(ask(b, rest: true) == .fixed(b))
    // chưa dùng thói quen ghi nào: nhờ một ly nước
    h = [Self.today.adding(days: -4): [.workout]]
    #expect(ask(b, rest: true) == .broken(.init(item: .floor, day: y, habit: .water, swapped: Self.today)))
  }

  /// Trạng thái lưu từ bản cũ (chưa có `swapped`) vẫn đọc được.
  @Test func anOldMemoStillReads() throws {
    let b = B.Broken(item: .neon, day: Self.today, habit: .workout)
    let data = try JSONEncoder().encode(B.Memo(current: b, lastEvent: b.day, lastItem: .neon))
    #expect(!String(decoding: data, as: UTF8.self).contains("swapped"))
    #expect(try JSONDecoder().decode(B.Memo.self, from: data).current == b)
  }

  @Test func koaRepairsItHimselfAfterThreeDays() {
    let h = KoaBreakageTests.history(7, from: Self.today) { _ in [.meal] }
    func after(_ days: Int, habit: B.Habit = .water, training: Bool = true) -> B.Outcome {
      let b = B.Broken(item: .stage, day: Self.today.adding(days: -days), habit: habit)
      return B.decide(
        userId: "u", today: Self.today, history: h, trainingDay: { _ in training }, current: b, lastEvent: b.day,
        lastItem: .stage, asleep: false)
    }
    #expect(after(2) == .broken(.init(item: .stage, day: Self.today.adding(days: -2), habit: .water)))
    guard case .selfRepaired(let b, let on) = after(3) else { Issue.record("phải tự sửa"); return }
    #expect(on == Self.today)
    // không bao giờ nhờ "tập một buổi" vào ngày không có lịch
    guard case .broken(let light) = after(1, habit: .workout, training: false) else { Issue.record("phải đổi việc nhẹ"); return }
    #expect(light.habit == .meal && light.swapped == Self.today)
    #expect(after(1, habit: .workout) == .broken(.init(item: .stage, day: Self.today.adding(days: -1), habit: .workout)))
    // khoảng cách tới lần hỏng sau tính từ hôm Koa sửa
    let memo = B.step(.init(current: b, lastEvent: b.day, lastItem: .stage), .selfRepaired(b, on: on))
    #expect(memo == .init(current: nil, lastEvent: Self.today, lastItem: .stage))
  }

  @Test func neverAsksForAWorkoutOnARestDay() {
    let lazy = KoaBreakageTests.history(7, from: Self.today) { _ in [.water, .meal] }
    let missing = B.missing(history: lazy, trainingDay: { $0 != Self.today }, today: Self.today)
    #expect(missing != .workout)
    #expect(missing != .sleep, "chưa từng ghi giấc ngủ thì không nhờ")
  }

  @Test func sickDaysComeFromTheUsersOwnLog() {
    let utc = TimeZone(identifier: "UTC")!
    let rows: [JSONValue] = [.object(["date_time": .string("2026-12-20T08:00:00Z")]), .object([:])]
    #expect(B.illDays(rows, in: utc) == [LocalDate("2026-12-20")!])
  }

  // MARK: - 1.9 Vắng thật

  @Test func onlyARealAbsenceIsARealReturn() {
    var v = KoaVisits()
    v.opened(on: Self.today)
    #expect(v.away(on: Self.today) == 0, "lần đầu mở app không phải là quay lại")
    v.opened(on: Self.today.adding(days: 1))
    v.opened(on: Self.today.adding(days: 3))
    #expect(v.away(on: Self.today.adding(days: 3)) == 0, "cách hai ngày")
    let back = Self.today.adding(days: 6)
    v.opened(on: back)
    v.opened(on: back)
    #expect(v.away(on: back) == 3, "mở lại lần hai trong ngày vẫn nhớ")
    #expect(v.away(on: back.adding(days: 1)) == 0)
    v.opened(on: Self.today)
    #expect(v.lastOpen == back, "đồng hồ lùi thì không quên")
  }

  // MARK: - 1.10 Đi bộ

  static func row(_ at: String, source: String? = nil, name: String? = nil) -> JSONValue {
    var o: [String: JSONValue] = ["date_time": .string(at)]
    if let source { o["source"] = .string(source) }
    if let name { o["template_name"] = .string(name) }
    return .object(o)
  }

  @Test func aWalkIsNotAPumpNorASession() throws {
    let walkName = try #require(["Walking", "Đi bộ", "Outdoor Walk"].first { HealthData.activityType(fromTitle: $0) != nil })
    let walk = Self.row("2026-12-22T09:00:00Z", source: HealthData.appleSource, name: walkName)
    let lift = Self.row("2026-12-22T07:00:00Z", name: "Chest")
    #expect(KoaGainsSync.count([walk, lift]) == (1, 1))
    #expect(KoaGainsSync.count([]) == (0, 0))
    #expect(KoaGainsSync.lastSessionAt([walk]) == nil)
    #expect(KoaGainsSync.lastSessionAt([walk, lift]) == EpochMillis(iso8601: "2026-12-22T07:00:00Z"))
    let days = [KoaGains.Day(date: Self.today, personalRecord: false, kind: .walk)]
    let f = KoaCompanion.Facts(gains: KoaGains.compute(days, week: .none, today: Self.today), today: Self.today, mood: .walked)
    #expect(f.walkedToday && !f.trainedToday)
  }

  /// Đi bộ trưa thứ Ba không kéo giờ tập 18 giờ của thứ Ba về giữa chiều.
  @Test func walksDoNotMoveTheTrainingHour() throws {
    let walkName = try #require(["Walking", "Đi bộ", "Outdoor Walk"].first { HealthData.activityType(fromTitle: $0) != nil })
    let utc = TimeZone(identifier: "UTC")!
    let rows = ["2026-12-15", "2026-12-08"].flatMap {
      [Self.row("\($0)T18:00:00Z", name: "Chest"), Self.row("\($0)T12:30:00Z", source: HealthData.appleSource, name: walkName)]
    }
    let hour = try #require(DayTileOrder.workoutHour(sessions: rows, on: Self.today, in: utc))
    #expect(abs(hour - 18) < 0.01)
    let query = DayTileOrder.workoutHistoryQuery(userId: "u", today: Self.today, in: utc)
    #expect(query.columns.contains("source") && query.columns.contains("template_name"))
  }

  // MARK: - Soi chéo 22/12

  /// Buổi bù nằm ở ngày cũ trong lịch: hôm nay không có gì để dời, nên không mời "Dời sang mai".
  @Test func aMakeUpSessionIsNeverMovedFromToday() {
    let r = DailyPlan.Result(
      action: .start(Self.chest), reason: .makeUp(from: Self.today.adding(days: -1)), alternatives: [.keepPlan])
    #expect(DailyPlan.promoted(r, dayEnding: true, postponeTo: Self.today.adding(days: 1)) == nil)
  }

  @Test func aShortNightKeepsEveryOtherChoice() {
    let r = DailyPlan.decide(Self.input(sleptShort: true))
    #expect(r.alternatives == [.lighter, .postpone(to: Self.today.adding(days: 1)), .makeRest])
    #expect(DailyPlan.decide(Self.input()).alternatives.count == DailyPlan.maxAlternatives)
    let back = DailyPlan.decide(Self.input(sleptShort: true, daysOff: 4))
    #expect(DailyPlan.promoted(back, dayEnding: false, sleptShort: true) == .lighter)
    #expect(DailyPlan.promoted(back, dayEnding: false) == nil, "ngủ đủ thì thẻ quay lại như cũ")
  }

  /// "Đã tập hôm nay" không suy từ việc kế tiếp: chưa lên lịch tuần hay còn buổi thứ hai thì vẫn là đã tập.
  @Test func thePlanSaysTrainedWhateverComesNext() {
    var free = Self.input(done: [nil])
    free.hasSchedule = false
    let noSchedule = DailyPlan.decide(free)
    #expect(noSchedule.action == .setUpWeek && KoaMood.planTrained(noSchedule))
    var tired = Self.input(done: [nil])
    tired.recovery = .init(
      date: Self.today, level: .low, confident: true,
      signals: [.shortSleep(minutes: 300, target: 480), .lowHRV(percentBelow: 20)])
    #expect(KoaMood.planTrained(DailyPlan.decide(tired)))
    #expect(!KoaMood.planTrained(DailyPlan.decide(Self.input())))
  }

  /// Buổi vừa chốt trên máy tính vào "xong hết" ngay, như các thẻ.
  @Test func finishingOnThisPhoneCompletesTheDay() {
    let s = DailySignals(kcal: 1900, sleepMinutes: 450, hasSleepRow: true, waterMl: 2600, waterTargetMl: 2500)
    let trained = DailyPlan.Result(action: .progress, reason: .trainedToday)
    #expect(!KoaMood.dayDone(s, stepsGoal: 8000, questDay: .training))
    #expect(KoaMood.dayDone(s, stepsGoal: 8000, questDay: .training, plan: trained))
    let r = KoaMood.read(.init(signals: s, hour: 15, plan: trained, questDay: .training))
    #expect(r.reason == .allDone)
  }

  /// Người chỉ tập, không ghi gì khác: không có gì công bằng để nhờ thì không hỏng.
  @Test func nothingBreaksWhenThereIsNothingFairToAsk() {
    let history: [LocalDate: Set<B.Habit>] = [Self.today.adding(days: -3): [.workout], Self.today.adding(days: -9): [.workout]]
    let planned: (LocalDate) -> Bool = { [-1, -3].contains($0.daysSinceEpoch - Self.today.daysSinceEpoch) }
    #expect(B.missing(history: history, trainingDay: planned, today: Self.today) == nil)
    for u in 0..<40 {
      #expect(B.decide(
        userId: "u\(u)", today: Self.today, history: history, trainingDay: planned, current: nil, lastEvent: nil,
        lastItem: nil, asleep: false) == .fine)
    }
  }

  /// Vào app thứ Năm, tập đủ từ đó: buổi thứ Hai trước khi vào không tính là lỡ.
  @Test func daysBeforeJoiningAreNotMissed() {
    let d = { (n: Int) in Self.today.adding(days: n) }
    let history: [LocalDate: Set<B.Habit>] = [d(-4): [.workout, .meal], d(-2): [.workout]]
    let planned: Set<LocalDate> = [d(-7), d(-4), d(-2)]
    #expect(B.trainedAsPlanned(history: history, trainingDay: planned.contains, today: Self.today))
    #expect(!B.trainedAsPlanned(history: [:], trainingDay: planned.contains, today: Self.today))
  }

  /// Widget tự thôi "Tới giờ tập!" khi hết khung giờ, dù app không mở.
  @Test func theWidgetStopsAskingOnItsOwn() {
    #expect(KoaSchedule.askEnds(Self.clock(7, 30)) == 10 * 60 + 30)
    #expect(KoaSchedule.askEnds(Self.clock(20)) == 21 * 60, "giờ ngủ 22: thôi hỏi từ 21")
    #expect(KoaSchedule.askEnds(Self.clock(23), sleep: .init(bed: "02:00", wake: "10:00")!) == 1440)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    var data = KoaWidgetData(
      day: "2026-12-22", line: "Tới giờ tập rồi!", next: "Tập", done: 2, total: 4, streak: 0, nightLine: "",
      imageVersion: 1, nextQuest: "workout")
    data.short = "Tới giờ tập!"
    data.askUntil = 21 * 60
    data.calmLine = "Koa ở đây"
    data.calmShort = "Tiếp nhé 2/4"
    func at(_ day: Int, _ h: Int) -> KoaWidgetData {
      data.at(cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h))!, calendar: cal)
    }
    #expect(at(22, 20) == data)
    let after = at(22, 21)
    #expect(after.line == "Koa ở đây" && after.short == "Tiếp nhé 2/4" && after.next == nil && after.nextQuest == nil)
    #expect(at(23, 22) == data, "hôm sau là dữ liệu cũ, `phase` lo")
  }

  // MARK: - Lời trong phòng

  /// Sắp ngủ hay sinh nhật thì nét mặt nói chuyện khác, nhưng người ốm vẫn không nghe chuyện cơ bắp, làm lại, dọn phòng.
  @Test func aSickUserNeverHearsTrainingTalk() {
    for mood: KoaMood.Reason in [.ill, .windDown, .birthday] {
      var f = KoaCompanion.Facts(day: "d", restDay: true, comebackKey: "k", mood: mood)
      f.planRests = true
      f.unwell = true
      f.dust = 2
      f.milestone = true
      let said = Set(Self.story(f))
      #expect(said.isDisjoint(with: [.comeback, .restDay, .dusty, .milestone]), "\(mood): \(said)")
    }
  }

  /// "Bạn đang ốm" không bao giờ đi cùng mặt cười.
  @Test func illnessIsNotSaidWithAGrin() {
    let f = KoaTalk.face(.ill)
    #expect(f.peak == .content && f.settle == .content)
  }

  /// 1 giờ đêm không ai nói "Chào buổi sáng", kể cả người ghi giờ dậy là nửa đêm.
  @Test func afterMidnightIsNotMorning() {
    let shift = KoaMood.SleepWindow(bed: "16:00", wake: "00:30")!
    for hour in 0..<4 {
      #expect(KoaTalk.part(hour: hour, sleep: shift) == .evening)
      #expect(KoaTalk.part(hour: hour, sleep: .init(bed: "02:00", wake: "10:00")!) == .evening)
    }
    #expect(KoaTalk.part(hour: 7) == .morning)
    #expect(KoaTalk.part(hour: 11) == .day)
  }

  @Test func aMilestoneWaitsForAGoodMoment() {
    for mood in KoaMood.Reason.allCases {
      var f = KoaCompanion.Facts(day: "d", mood: mood)
      f.milestone = true
      let told = Self.story(f).contains(.milestone)
      let mayTell = KoaMood.milestoneMayLead(mood) || [.birthday, .allDone].contains(mood)
      #expect(told == mayTell, "\(mood)")
    }
  }

  /// Kể kỷ lục rồi thì không kể lại dưới tên kia, kể cả sau khi app vào nền và mốc đã rời danh sách.
  @Test func aRecordToldAsAMilestoneIsNotToldAgain() {
    var log = KoaTalk.Log(day: "d")
    log.note(.milestone, milestoneIsRecord: true)
    #expect(Set(log.said) == [.milestone, .record])
    let f = KoaCompanion.Facts(day: "d", trainedToday: true, recordToday: true, mood: .trained)
    #expect(KoaTalk.pick(f, log: log, greeting: false) != .record)
    var other = KoaTalk.Log(day: "d")
    other.note(.milestone, milestoneIsRecord: false)
    #expect(other.said == [.milestone])
  }

  /// Mọi chủ đề Koa kể trong một lần ghé, theo thứ tự.
  static func story(_ f: KoaCompanion.Facts) -> [KoaTalk.Topic] {
    var log = KoaTalk.Log(day: f.day)
    var out: [KoaTalk.Topic] = []
    while out.count < 20, let t = KoaTalk.pick(f, log: log, greeting: out.isEmpty) {
      out.append(t)
      log.note(t, milestoneIsRecord: f.milestoneIsRecord)
    }
    return out
  }
}
