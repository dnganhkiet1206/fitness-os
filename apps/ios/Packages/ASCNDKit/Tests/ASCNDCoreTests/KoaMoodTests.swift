@testable import ASCNDCore
import Foundation
import Testing

/// Koa đợt 1 (19/10): nét mặt theo ngày thật.
struct KoaMoodTests {
  static func day(
    kcal: Double? = nil, workout: Bool = false, sleepMin: Double? = nil, waterMl: Double = 0, steps: Double? = nil
  ) -> DailySignals {
    DailySignals(
      kcal: kcal, workoutCount: workout ? 1 : 0, sleepMinutes: sleepMin, steps: steps, hasSleepRow: sleepMin != nil,
      waterMl: waterMl, waterTargetMl: 2000, stepsEverRecorded: steps != nil)
  }

  static func read(_ s: DailySignals?, hour: Int, streak: Int = 0, logged: Bool = true, target: Double? = 2000)
    -> KoaMood.Read
  {
    KoaMood.read(.init(signals: s, hour: hour, streak: streak, loggedToday: logged, kcalTarget: target))
  }

  @Test func unreadIsNeverASadFace() {
    #expect(Self.read(nil, hour: 20, streak: 9, logged: false) == .init(emotion: .idle, reason: .unread))
  }

  @Test func nightSleepsAndBirthdayWearsTheHat() {
    #expect(Self.read(Self.day(), hour: 23).emotion == .sleep)
    #expect(Self.read(Self.day(), hour: 5).emotion == .sleep)
    let bday = KoaMood.read(.init(signals: Self.day(), hour: 20, isBirthday: true))
    #expect(bday == .init(emotion: .hat, reason: .birthday))
    // 21/12: đêm ngày sinh nhật Koa vẫn ngủ (trước thức tới sáng)
    #expect(KoaMood.read(.init(signals: Self.day(), hour: 2, isBirthday: true)).reason == .night)
  }

  /// 21/12: giờ cuối trước giờ ngủ CỦA người này, Koa buồn ngủ dần. 22/12: kể cả khi việc đã xong hết.
  @Test func theHourBeforeBedIsDrowsy() {
    func at(_ h: Int, _ m: Int, _ s: DailySignals = Self.day(kcal: 900, workout: true)) -> KoaMood.Read {
      KoaMood.read(.init(signals: s, hour: h, minute: m, sleep: .init(bed: "23:30", wake: "07:00")!))
    }
    #expect(at(22, 29).reason == .trained)
    #expect(at(22, 30) == .init(emotion: .drowsy, reason: .windDown))
    #expect(at(23, 29).reason == .windDown)
    #expect(at(23, 30).reason == .night)
    #expect(at(23, 0, Self.day(kcal: 1800, workout: true, sleepMin: 450, waterMl: 2000)).reason == .windDown)
  }

  /// Một chỗ ghép mặt của ngày với lịch tập, cho cả Hôm nay lẫn phòng.
  @Test func scheduleLaysOverTheDay() {
    let calm = KoaMood.Read(emotion: .idle, reason: .calm)
    let recovery = DailyPlan.Result(action: .recovery, reason: .restDay)
    #expect(KoaMood.resolve(calm, phase: .waiting, plan: nil) == .init(emotion: .curl, reason: .waiting))
    #expect(KoaMood.resolve(calm, phase: .pump, plan: nil) == .init(emotion: .proud, reason: .pump))
    #expect(KoaMood.resolve(calm, phase: nil, plan: nil) == calm)
    #expect(KoaMood.resolve(calm, phase: .waiting, plan: recovery) == calm, "ngày nghỉ không cầm tạ")
    for r in [KoaMood.Reason.shortSleep, .birthday, .windDown, .recovery, .ill, .paused, .allDone, .doneEarlier, .unread] {
      let d = KoaMood.Read(emotion: .tired, reason: r)
      #expect(KoaMood.resolve(d, phase: .waiting, plan: nil) == d, "\(r)")
    }
  }

  static let chest = DailyPlan.Session(templateId: "t", name: "Chest", minutes: 30)

  /// 22/12: đang tập dở thì Koa nói buổi còn dở, không "đợi bạn vào tập"; vừa xong trên máy thì tính là đã tập ngay.
  @Test func theSessionOnThisPhoneCountsAtOnce() {
    let calm = KoaMood.Read(emotion: .idle, reason: .calm)
    let resume = DailyPlan.Result(action: .resume(Self.chest), reason: .none)
    #expect(KoaMood.resolve(calm, phase: .waiting, plan: resume).reason == .midSession)
    #expect(KoaMood.resolve(calm, phase: .pump, plan: resume).reason == .midSession, "buổi sáng xong, đang tập buổi hai")
    #expect(KoaMood.resolve(.init(emotion: .sleep, reason: .night), phase: nil, plan: resume).reason == .night)
    for done in [
      DailyPlan.Result(action: .postWorkoutMeal, reason: .proteinLeft(grams: 40)),
      .init(action: .progress, reason: .trainedToday), .init(action: .start(Self.chest), reason: .anotherSession),
    ] {
      #expect(KoaMood.planTrained(done))
      #expect(KoaMood.resolve(calm, phase: .waiting, plan: done) == calm)
      #expect(KoaMood.read(.init(signals: Self.day(), hour: 15, plan: done)).reason == .trained, "server chưa có hàng nào")
    }
    let planned = DailyPlan.Result(action: .start(Self.chest), reason: .planned)
    #expect(!KoaMood.planTrained(planned))
    #expect(!KoaMood.planTrained(nil))
  }

  /// 22/12: "xong hết" là một luật; ngày nghỉ không đòi buổi tập, và mắt sao chỉ một giờ.
  @Test func allDoneFollowsTheQuestsOfTheDay() {
    let rest = Self.day(kcal: 1800, sleepMin: 450, waterMl: 2000)
    func at(_ s: DailySignals, _ q: QuestDay, ago: Int? = nil) -> KoaMood.Reason {
      KoaMood.read(.init(signals: s, hour: 15, questDay: q, doneMinutes: ago)).reason
    }
    #expect(at(rest, .rest) == .allDone)
    #expect(at(rest, .extraSwap) == .allDone)
    #expect(at(rest, .training) != .allDone, "còn buổi tập")
    #expect(at(rest, .rest, ago: 59) == .allDone)
    #expect(at(rest, .rest, ago: 60) == .doneEarlier)
    #expect(!KoaMood.dayDone(nil, stepsGoal: 8000, questDay: .rest))
    #expect(!KoaMood.dayDone(Self.day(kcal: 1800, sleepMin: 450, waterMl: 250), stepsGoal: 8000, questDay: .rest))
  }

  /// 22/12: ngủ ít nhưng tập xong rồi thì thôi nói chuyện giấc ngủ.
  @Test func aShortNightIsForgottenAfterTraining() {
    #expect(Self.read(Self.day(workout: true, sleepMin: 300), hour: 9).reason == .trained)
  }

  /// 22/12: đi bộ được khen, không phải một buổi tập.
  @Test func aWalkIsPraisedButIsNotASession() {
    var s = Self.day()
    s.walks = 1
    #expect(Self.read(s, hour: 15) == .init(emotion: .happy, reason: .walked))
    s.workoutCount = 1
    #expect(Self.read(s, hour: 15).reason == .trained)
  }

  /// 22/12: mốc không đè lên đêm, nghỉ, ốm, ngủ ít, buổi đang dở.
  @Test func aMilestoneNeverCoversSomethingMoreUrgent() {
    for r in [KoaMood.Reason.night, .windDown, .ill, .paused, .recovery, .shortSleep, .midSession, .unread] {
      #expect(!KoaMood.milestoneMayLead(r), "\(r)")
    }
    for r in [KoaMood.Reason.calm, .fed, .trained, .pump, .doneEarlier] { #expect(KoaMood.milestoneMayLead(r), "\(r)") }
  }

  @Test func theDayIsEndingOnlyBeforeTheLastSleepOfTheDay() {
    let w = KoaMood.SleepWindow.standard
    #expect(!w.dayIsEnding(hour: 20, minute: 59))
    #expect(w.dayIsEnding(hour: 21))
    #expect(w.dayIsEnding(hour: 23, minute: 30))
    #expect(!w.dayIsEnding(hour: 0, minute: 30), "đã sang ngày mới: còn cả ngày để tập")
    let late = KoaMood.SleepWindow(bed: "01:00", wake: "09:00")!
    #expect(!late.dayIsEnding(hour: 0, minute: 10), "đã sang ngày mới")
  }

  /// 21/12: đêm không chờ số liệu trong ngày — trước đây chưa đọc được thì `idle`, Koa chào rồi mới đi ngủ.
  @Test func nightNeedsNoSignals() {
    #expect(Self.read(nil, hour: 1, streak: 0, logged: false) == .init(emotion: .sleep, reason: .night))
    #expect(Self.read(nil, hour: 14, streak: 0, logged: false).reason == .unread)
  }

  /// Koa Ecosystem V2 (02/11): Koa không lo vì chuỗi ngày, kể cả buổi tối còn trống (nhánh lo đã gỡ, KOA-T13).
  @Test func koaNeverWorriesAboutAStreak() {
    for hour in [18, 19, 21, 23] {
      #expect(Self.read(Self.day(), hour: hour, streak: 5, logged: false).emotion != .worry)
    }
  }

  @Test func allDoneCelebratesAndStepsCountOnlyWithASource() {
    let all = Self.day(kcal: 1800, workout: true, sleepMin: 450, waterMl: 2000)
    #expect(Self.read(all, hour: 15) == .init(emotion: .celebrate, reason: .allDone))
    let noSteps = Self.day(kcal: 1800, workout: true, sleepMin: 450, waterMl: 2000, steps: 2000)
    #expect(Self.read(noSteps, hour: 15).reason != .allDone, "có nguồn bước mà chưa đủ bước")
  }

  /// D9 / E2 (04/12): Koa never reacts to calories — eating over target is just "fed".
  @Test func caloriesNeverChangeKoasFace() {
    #expect(Self.read(Self.day(kcal: 2300), hour: 14) == .init(emotion: .happy, reason: .fed))
    #expect(Self.read(Self.day(kcal: 5000), hour: 14).emotion != .oops)
  }

  @Test func morningReadsLastNight() {
    #expect(Self.read(Self.day(sleepMin: 460), hour: 8) == .init(emotion: .rested, reason: .rested))
    #expect(Self.read(Self.day(sleepMin: 300), hour: 8) == .init(emotion: .tired, reason: .shortSleep))
    #expect(Self.read(Self.day(sleepMin: 390), hour: 8).reason == .calm)
    #expect(Self.read(Self.day(sleepMin: 460), hour: 13).reason != .rested, "chỉ buổi sáng")
  }

  @Test func theDayIsMirroredGently() {
    #expect(Self.read(Self.day(workout: true), hour: 17).emotion == .proud)
    #expect(Self.read(Self.day(kcal: 600), hour: 19).emotion == .happy, "đã ăn, tối chưa tập: không mệt")
    #expect(Self.read(Self.day(), hour: 14) == .init(emotion: .idle, reason: .calm), "chưa ghi bữa ≠ chưa ăn (E2)")
    #expect(Self.read(Self.day(), hour: 9).emotion == .idle)
  }

  /// Mọi cảm xúc Koa nói ra đều có hình đã vẽ.
  @Test func everyEmotionHasArt() {
    for e in [KoaEmotion.Emotion.idle, .sleep, .hat, .worry, .celebrate, .oops, .rested, .tired, .proud, .happy] {
      #expect(KoaEmotion.states[e] != nil, "\(e)")
    }
  }
}

/// Tự nhận thưởng nhiệm vụ (Koa đợt 1).
@MainActor
struct QuestAutoClaimTests {
  typealias Fake = MascotRoomControllerTests.FakeSource
  typealias Clock = QuestHabitProducerTests.Clock

  final class Got: @unchecked Sendable {
    let lock = NSLock()
    var all: [QuestObserver.Claimed] = []
    func add(_ c: QuestObserver.Claimed) { lock.withLock { all.append(c) } }
  }

  static func observer(_ s: Fake, _ e: MascotRoomControllerTests.FakeEconomy, clock: Clock, got: Got) -> QuestObserver {
    QuestObserver(
      userId: "u1", source: s, clock: clock, timeZone: TimeZone(identifier: "UTC")!, economy: e,
      onClaimed: { got.add($0) }, onQuestDone: { _, _ in })
  }

  static func settle(_ cond: () -> Bool) async {
    for _ in 0..<200 where !cond() { try? await Task.sleep(for: .milliseconds(5)) }
  }

  @Test func doneQuestsLandOnTheFirstReadingWithoutACelebration() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals(workout: true, meal: true)
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    let got = Got()
    let o = Self.observer(s, e, clock: Clock("2026-10-08T09:00:00Z"), got: got)
    await o.refresh()
    await Self.settle { got.all.count == 2 }
    #expect(Set(e.claims) == ["d:2026-10-08:meal", "d:2026-10-08:workout"])
    #expect(got.all.allSatisfy { !$0.seen }, "đã xong lúc app mở: nhận nhưng không ăn mừng")
    await o.refresh()
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e.claims.count == 2, "đã có trong sổ: không gửi lại")
  }

  @Test func aSeenTransitionIsClaimedAndCelebrated() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals()
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    let got = Got()
    let o = Self.observer(s, e, clock: Clock("2026-10-08T09:00:00Z"), got: got)
    await o.refresh()
    s.signals = QuestHabitProducerTests.signals(meal: true)
    await o.refresh()
    await Self.settle { got.all.count == 1 }
    #expect(got.all.map(\.quest) == [.meal])
    #expect(got.all.first?.seen == true)
    #expect(got.all.first?.allDone == false, "mới xong bữa, chưa xong hết")
    #expect(got.all.first?.amount == 25)
  }

  /// KOA-T01: nhiệm vụ đã nhận ở máy khác (server trả 0) → không báo "+xu", không gửi lại.
  @Test func aDuplicateClaimIsNotCelebrated() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals()
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    e.duplicate = true
    let got = Got()
    let o = Self.observer(s, e, clock: Clock("2026-10-08T09:00:00Z"), got: got)
    await o.refresh()
    s.signals = QuestHabitProducerTests.signals(meal: true)
    await o.refresh()
    await Self.settle { e.claims.count == 1 }
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e.claims == ["d:2026-10-08:meal"])
    #expect(got.all.isEmpty, "trùng: không ăn mừng")
  }

  /// KOA-T16: sổ xu đọc hỏng = chưa biết đã nhận gì → không gửi lệnh nhận nào.
  @Test func aFailedLedgerReadClaimsNothing() async {
    let s = Fake()
    s.ledgerError = URLError(.timedOut)
    s.signals = QuestHabitProducerTests.signals(workout: true, meal: true)
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    let got = Got()
    let o = Self.observer(s, e, clock: Clock("2026-10-08T09:00:00Z"), got: got)
    await o.refresh()
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e.claims.isEmpty)
    // Đọc được lại thì nhận như thường.
    s.ledgerError = nil
    s.ledgerRows = MascotRoomControllerTests.welcomed
    await o.refresh()
    await Self.settle { e.claims.count == 2 }
    #expect(Set(e.claims) == ["d:2026-10-08:meal", "d:2026-10-08:workout"])
  }

  /// KOA-T16: trần ngày → không gõ lại trong ngày; lỗi tạm thời → thử lại rồi được.
  @Test func ceilingWaitsForTomorrowAndTransientErrorsAreRetried() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals(meal: true)
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    e.claimError = MascotFailure.dailyCeiling
    let got = Got()
    let clock = Clock("2026-10-08T09:00:00Z")
    let o = Self.observer(s, e, clock: clock, got: got)
    await o.refresh()
    await Self.settle { e.claims.count == 1 }
    await o.refresh()
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e.claims.count == 1, "trần ngày: không gửi lại khoá ấy trong ngày")
    // Devin #964: khoá KHÁC (rẻ hơn, còn vừa trần) vẫn được gửi.
    e.claimError = nil
    s.signals = QuestHabitProducerTests.signals(workout: true, meal: true)
    await o.refresh()
    await Self.settle { e.claims.count == 2 }
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e.claims == ["d:2026-10-08:meal", "d:2026-10-08:workout"])
    // Lỗi tạm thời (Postgres hết giờ 57014) được thử lại ở lượt đọc sau.
    let s2 = Fake()
    s2.ledgerRows = MascotRoomControllerTests.welcomed
    s2.signals = QuestHabitProducerTests.signals(meal: true)
    let e2 = MascotRoomControllerTests.FakeEconomy(source: s2)
    e2.claimError = MascotFailure.server(code: "57014")
    let got2 = Got()
    let o2 = Self.observer(s2, e2, clock: Clock("2026-10-08T09:00:00Z"), got: got2)
    await o2.refresh()
    await Self.settle { e2.claims.count == 1 }
    // Lỗi về trong một `Task` riêng: chờ nhánh `catch` gỡ khoá khỏi `sent` rồi mới đọc lại (Linux CI chậm hơn —
    // đọc lại ngay thì khoá còn "đang gửi" và không được gửi lại, test đỏ chập chờn).
    try? await Task.sleep(for: .milliseconds(50))
    e2.claimError = nil
    await o2.refresh()
    await Self.settle { got2.all.count == 1 }
    #expect(e2.claims.count == 2)
    #expect(got2.all.map(\.quest) == [.meal])
    // Từ chối hẳn (khoá lạ): không thử lại.
    let s3 = Fake()
    s3.ledgerRows = MascotRoomControllerTests.welcomed
    s3.signals = QuestHabitProducerTests.signals(meal: true)
    let e3 = MascotRoomControllerTests.FakeEconomy(source: s3)
    e3.claimError = MascotFailure.unknownReward
    let o3 = Self.observer(s3, e3, clock: Clock("2026-10-08T09:00:00Z"), got: Got())
    await o3.refresh()
    await Self.settle { e3.claims.count == 1 }
    await o3.refresh()
    try? await Task.sleep(for: .milliseconds(30))
    #expect(e3.claims.count == 1)
  }

  @Test func aRefusedClaimIsRetriedOnTheNextReadingEvenAfterMidnight() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals(meal: true)
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    e.claimError = MascotFailure.offline
    let got = Got()
    let clock = Clock("2026-10-08T23:50:00Z")
    let o = Self.observer(s, e, clock: clock, got: got)
    await o.refresh()
    await Self.settle { e.claims.count == 1 }
    try? await Task.sleep(for: .milliseconds(20))
    #expect(got.all.isEmpty)
    e.claimError = nil
    clock.set("2026-10-09T00:10:00Z")
    s.signals = QuestHabitProducerTests.signals()
    await o.refresh()
    await Self.settle { got.all.count == 1 }
    #expect(got.all.map(\.refKey) == ["d:2026-10-08:meal"], "khoá hôm qua còn nợ vẫn được nhận")
  }

  @Test func closedObserverClaimsNothing() async {
    let s = Fake()
    s.ledgerRows = MascotRoomControllerTests.welcomed
    s.signals = QuestHabitProducerTests.signals(meal: true)
    let e = MascotRoomControllerTests.FakeEconomy(source: s)
    let o = Self.observer(s, e, clock: Clock("2026-10-08T09:00:00Z"), got: Got())
    o.close()
    await o.refresh()
    try? await Task.sleep(for: .milliseconds(20))
    #expect(e.claims.isEmpty)
  }
}

/// Koa ló lên ở mọi tab (đợt 2A): hạn mức "ít mà đáng".
struct KoaPeekTests {
  let day = LocalDate("2026-10-19")!

  @Test func firstPeekOfTheDayIsAllowed() {
    #expect(KoaPeek.allow(nil, nowMs: 0, day: day, allDone: false))
    let old = KoaPeek.Ledger(day: "2026-10-18", shown: 4, lastMs: 0)
    #expect(KoaPeek.allow(old, nowMs: 1, day: day, allDone: false), "sổ hôm qua không tính")
  }

  @Test func cooldownAndDailyCap() {
    var l = KoaPeek.record(nil, nowMs: 1_000, day: day)
    #expect(!KoaPeek.allow(l, nowMs: 60_000, day: day, allDone: false), "chưa đủ 90 giây")
    #expect(KoaPeek.allow(l, nowMs: 91_000, day: day, allDone: false))
    for i in 2...KoaPeek.dailyCap { l = KoaPeek.record(l, nowMs: Double(i) * 200_000, day: day) }
    #expect(l.shown == KoaPeek.dailyCap)
    #expect(!KoaPeek.allow(l, nowMs: 9_000_000, day: day, allDone: false), "đủ trần ngày")
    #expect(KoaPeek.allow(l, nowMs: 9_000_000, day: day, allDone: true), "xong hết luôn được hiện")
  }

  @Test func faceFitsTheQuest() {
    #expect(KoaPeek.emotion(.workout, allDone: false) == .proud)
    #expect(KoaPeek.emotion(.sleep, allDone: false) == .recover, "ghi một đêm ngủ ít thì không cười toe")
    #expect(KoaPeek.emotion(.meal, allDone: true) == .celebrate)
    #expect(KoaPeek.emotion(nil, allDone: false) == .celebrate)
  }
}

/// Widget Koa (đợt 2C): khi nào nói tâm trạng, khi nào Koa ngủ, khi nào mời mở app.
struct KoaWidgetDataTests {
  static let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    return c
  }()
  static func at(_ day: Int, _ hour: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour))!
  }
  let data = KoaWidgetData(
    day: "2026-10-19", line: "Ngủ 7 giờ 40 phút", next: "Ghi bữa ăn", done: 2, total: 4, streak: 12,
    nightLine: "Koa đi ngủ đây", imageVersion: 1)

  @Test func phaseFollowsTheClockAndTheDay() {
    #expect(data.phase(now: Self.at(19, 9), calendar: Self.cal) == .day)
    #expect(data.phase(now: Self.at(19, 22), calendar: Self.cal) == .night)
    #expect(data.phase(now: Self.at(19, 5), calendar: Self.cal) == .night)
    #expect(data.phase(now: Self.at(20, 2), calendar: Self.cal) == .night, "qua nửa đêm Koa vẫn ngủ (21/12)")
    #expect(data.phase(now: Self.at(21, 2), calendar: Self.cal) == .stale)
    #expect(data.phase(now: Self.at(20, 9), calendar: Self.cal) == .stale, "hôm sau: không nói tâm trạng cũ")
  }

  @Test func storeRoundTripsAndClears() {
    let suite = "koa-widget-test-\(UUID().uuidString)"
    let store = WidgetDataStore(suite: suite)
    store.writeKoa(data)
    #expect(store.koa() == data)
    store.clear()
    #expect(store.koa() == nil)
    UserDefaults().removePersistentDomain(forName: suite)
  }
}

/// Nút "+1 ly" trên widget (đợt 2C): ô Nước sáng ngay, chỉ cho ngày của dữ liệu.
struct KoaWidgetWaterTests {
  @Test func tapLightsTheWaterTubeOnlyAtTheGoal() {
    let suite = "koa-widget-water-\(UUID().uuidString)"
    let store = WidgetDataStore(suite: suite)
    var data = KoaWidgetData(
      day: "2026-10-20", line: "", next: nil, done: 1, total: 4, streak: 3, nightLine: "", imageVersion: 1,
      checks: ["done", "todo", "todo", "todo"])
    data.waterMl = 2000
    data.waterTargetMl = 2500
    store.writeKoa(data)
    let day = LocalDate("2026-10-20")!
    #expect(store.markKoaWaterLogged(today: day, addedMl: 250))
    #expect(store.koa()?.checks == ["done", "todo", "todo", "todo"], "chưa đủ mục tiêu thì chưa xong")
    #expect(store.koa()?.done == 1)
    #expect(store.markKoaWaterLogged(today: day, addedMl: 250))
    #expect(store.koa()?.checks == ["done", "todo", "done", "todo"])
    #expect(store.koa()?.done == 2)
    #expect(store.markKoaWaterLogged(today: day, addedMl: 250))
    #expect(store.koa()?.done == 2, "ly sau khi đủ không đếm lại việc")
    #expect(store.koa()?.waterTaps == 3)
    #expect(!store.markKoaWaterLogged(today: LocalDate("2026-10-21")!, addedMl: 250), "dữ liệu hôm qua: để nguyên")
    // Dữ liệu bản app cũ không biết mục tiêu: chỉ đếm ly.
    data.waterMl = nil
    store.writeKoa(data)
    #expect(store.markKoaWaterLogged(today: day, addedMl: 250))
    #expect(store.koa()?.done == 1)
    UserDefaults().removePersistentDomain(forName: suite)
  }

  @Test func oldPayloadDecodes() throws {
    let old = #"{"day":"2026-10-20","line":"x","done":1,"total":4,"streak":2,"nightLine":"n","imageVersion":1}"#
    let d = try JSONDecoder().decode(KoaWidgetData.self, from: Data(old.utf8))
    #expect(d.checks.isEmpty && d.waterTaps == 0 && d.short.isEmpty && d.nextQuest == nil)
  }
}

/// Koa ngủ theo giờ người dùng đặt trong hồ sơ (Kiệt 30/10).
@Suite struct KoaSleepWindowTests {
  typealias Window = KoaMood.SleepWindow

  @Test func dayFollowsTheWakeTime() {
    let night = Window(bed: "06:00", wake: "14:00")!
    func read(_ s: DailySignals, _ hour: Int, _ w: Window) -> KoaMood.Reason {
      KoaMood.read(.init(signals: s, hour: hour, sleep: w)).reason
    }
    let short = KoaMoodTests.day(sleepMin: 300), empty = KoaMoodTests.day()
    // chưa đặt giờ: như cũ
    #expect(read(short, 10, .standard) == .shortSleep)
    #expect(read(short, 11, .standard) != .shortSleep)
    #expect(read(empty, 11, .standard) == .calm)
    #expect(read(empty, 12, .standard) == .calm, "chưa ghi gì không làm Koa mệt (E2)")
    // ca đêm dậy 14 giờ: 15 giờ còn là buổi sáng, chưa ăn chưa phải là mệt
    #expect(read(short, 15, night) == .shortSleep)
    #expect(read(short, 19, night) != .shortSleep)
    #expect(read(empty, 15, night) == .calm)
    #expect(read(empty, 20, night) == .calm)
  }

  @Test func acrossMidnight() {
    let w = Window(bed: "23:30", wake: "07:15")!
    #expect(!w.contains(hour: 23, minute: 29))
    #expect(w.contains(hour: 23, minute: 30))
    #expect(w.contains(hour: 3))
    #expect(w.contains(hour: 7, minute: 14))
    #expect(!w.contains(hour: 7, minute: 15))
    #expect(!w.contains(hour: 12))
  }

  /// Người làm ca đêm ngủ ban ngày: Koa cũng ngủ ban ngày.
  @Test func daySleeper() {
    let w = Window(bed: "08:00:00", wake: "15:00:00")!
    #expect(w.contains(hour: 10))
    #expect(!w.contains(hour: 22))
    let r = KoaMood.read(.init(signals: DailySignals(), hour: 10, sleep: w))
    #expect(r.emotion == .sleep)
    #expect(KoaMood.read(.init(signals: DailySignals(), hour: 23, sleep: w)).reason != .night)
  }

  @Test func badTimesAreRejected() {
    #expect(Window(bed: "25:00", wake: "07:00") == nil)
    #expect(Window(bed: "abc", wake: "07:00") == nil)
    #expect(Window(bed: "07:00", wake: "07:00") == nil)
  }

  /// Giờ không có cờ `_set` là mặc định của DB, không phải giờ của người dùng.
  @Test func onlyTimesTheUserSet() throws {
    let row: JSONValue = .object([
      "user_id": .string("u"), "sleep_target_bedtime": .string("01:00:00"), "sleep_target_waketime": .string("09:00:00"),
      "sleep_target_bedtime_set": .bool(true), "sleep_target_waketime_set": .bool(true),
    ])
    var p = try #require(Profile(row: row))
    #expect(Window(profile: p) == Window(bed: "01:00", wake: "09:00"))
    p.sleepTargetWaketimeSet = false
    #expect(Window(profile: p) == .standard)
    #expect(Window(profile: nil) == .standard)
  }

  @Test func windsDownBeforeBed() {
    let w = Window(bed: "23:00", wake: "07:00")!
    #expect(w.winding(hour: 22, minute: 10))
    #expect(!w.winding(hour: 21, minute: 50))
    #expect(w.winding(hour: 2))
  }

  @Test func scheduleWaitsOutTheUsersNight() {
    let w = Window(bed: "20:00", wake: "05:00")!
    let phase = KoaSchedule.phase(
      gains: .zero, lastSessionAt: nil, now: EpochMillis(0), trainedToday: false, plannedToday: true, hour: 21,
      habitHour: 18, sleep: w)
    #expect(phase == nil)
  }

  @Test func widgetFollowsTheWindowAndReadsOldData() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let at = cal.date(from: DateComponents(year: 2026, month: 10, day: 30, hour: 23))!
    var data = KoaWidgetData(
      day: "2026-10-30", line: "", next: nil, done: 0, total: 4, streak: 0, nightLine: "", imageVersion: 1)
    #expect(data.phase(now: at, calendar: cal) == .night)
    data.sleep = Window(bed: "23:30", wake: "07:00")
    #expect(data.phase(now: at, calendar: cal) == .day)
    let back = try JSONDecoder().decode(KoaWidgetData.self, from: JSONEncoder().encode(data))
    #expect(back.sleep == data.sleep)
  }

  // MARK: - Cảm xúc tới được (KOA-T29, Kiệt 21/11)

  /// 21/12: tháng không đổi mặt hay đồ của Koa (Sài Gòn tháng 12 vẫn nóng, Koa mặc áo ấm mà không ai hiểu).
  @Test func theMonthNeverDressesKoa() {
    for m in 1...12 {
      #expect(KoaMood.read(.init(signals: KoaMoodTests.day(), hour: 7, month: m)) == .init(emotion: .idle, reason: .calm))
    }
  }

  /// Không cảm xúc nào tự đội / mặc đồ cho Koa.
  @Test func emotionsNeverPutOnClothes() {
    for e in KoaEmotion.Emotion.allCases { #expect(KoaEmotion.state(e).outfit.isEmpty, "\(e)") }
  }

  /// Chờ buổi tập (`curl`) là nét VUI ở mascot khác Koa, như `warmup` trước khi gộp (Devin #1003).
  @Test func waitingToTrainStaysHappyOnOtherMascots() {
    #expect(VectorMascot.Mood(.curl) == .happy)
      }

  /// Koa không giận người dùng: không cảm xúc, không câu thoại nào dẫn tới nét mặt cấm.
  @Test func noEmotionOrTalkReachesAForbiddenFace() {
    for e in KoaEmotion.Emotion.allCases {
      #expect(!KoaEmotion.neverForUser.contains(KoaEmotion.state(e).expression), "\(e)")
    }
    for t in KoaTalk.Topic.allCases {
      let f = KoaTalk.face(t)
      #expect(!KoaEmotion.neverForUser.contains(f.peak) && !KoaEmotion.neverForUser.contains(f.settle), "\(t)")
    }
  }

  /// Mỗi cảm xúc: có chỗ chọn trong app, hoặc nằm trong danh sách "không dùng có chủ đích". Danh sách dưới đây
  /// là nơi chọn của từng cảm xúc — thêm cảm xúc mới mà không có chỗ dùng thì test đỏ.
  @Test func everyEmotionIsReachableOrDeliberatelyUnused() {
    let reachedBy: [KoaEmotion.Emotion: String] = [
      .idle: "KoaMood.read (ngày yên)", .happy: "KoaMood.read (đã ăn)", .sad: "lỡ buổi (phòng / Hôm nay)",
      .tired: "KoaMood.read (ngủ ít, cuối ngày trống)", .sleep: "KoaMood.read (giờ ngủ)",
      .celebrate: "KoaMood.read (xong hết)", .curl: "đợi buổi tập theo lịch (KoaMood.resolve)",
      .proud: "KoaMood.read (đã tập)", .rested: "KoaMood.read (ngủ đủ)", .recover: "KoaMood.read (ngày nghỉ)",
      .hat: "KoaMood.read (sinh nhật)", .drowsy: "KoaMood.read (sắp tới giờ ngủ)",
      .breather: "màn nghỉ giữa set", .victory: "kỷ lục / tiến bộ", .ready: "chờ set sau", .pumped: "xong buổi",
    ]
    let deliberatelyUnused = KoaEmotion.retired  // KOA-T13: không lo vì chuỗi; 21/12: áo ấm, ối
    for e in KoaEmotion.Emotion.allCases {
      #expect(reachedBy[e] != nil || deliberatelyUnused.contains(e), "\(e): chưa có chỗ dùng")
    }
    #expect(Set(reachedBy.keys).isDisjoint(with: deliberatelyUnused))
  }
}

