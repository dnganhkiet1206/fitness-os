import Foundation
import Testing

@testable import ASCNDCore

@Suite struct KoaTalkTests {
  private func facts(_ mood: KoaMood.Reason = .calm, trained: Bool = false, record: Bool = false) -> KoaCompanion.Facts {
    KoaCompanion.Facts(day: "2026-11-01", trainedToday: trained, recordToday: record, mood: mood)
  }

  @Test func saysOnlyWhatReallyHappened() {
    let log = KoaTalk.Log(day: "2026-11-01")
    #expect(KoaTalk.pick(facts(), log: log, greeting: false) == .calm)
    #expect(KoaTalk.pick(facts(trained: true, record: true), log: log, greeting: false) == .record)
    #expect(KoaTalk.pick(facts(trained: true), log: log, greeting: false) == .trained)
    #expect(KoaTalk.pick(facts(.shortSleep), log: log, greeting: false) == .shortSleep)
    #expect(KoaTalk.pick(facts(), log: log, greeting: true) == .greet)
  }

  /// Kiệt 21/12: Koa không bao giờ hiện mặt khác thường mà không nói gì. Mọi lý do dẫn tới mặt khác nụ cười
  /// thường ngày đều có câu giải thích, và câu ấy mở lời MỖI lần ghé — kể cả đã nói sáng nay.
  @Test func anUnusualFaceAlwaysOpensWithItsReason() {
    let reasons: [KoaMood.Reason] = [
      .birthday, .allDone, .shortSleep, .rested, .recovery, .welcomeBack, .waiting, .pump, .windDown,
      .ill, .paused, .midSession,
    ]
    for r in reasons {
      let why = KoaTalk.explains(facts(r))
      #expect(why != nil, "\(r)")
      var log = KoaTalk.Log(day: "2026-11-01")
      #expect(KoaTalk.pick(facts(r), log: log, greeting: true) == why, "\(r)")
      log.said = KoaTalk.Topic.allCases
      #expect(KoaTalk.pick(facts(r), log: log, greeting: true) == why, "\(r) lần ghé sau")
      #expect(KoaTalk.pick(facts(r), log: log, greeting: false, opening: true) == why, "\(r) mở lại sau một phút")
      #expect(KoaTalk.pick(facts(r), log: log, greeting: false) == nil, "\(r) không nhắc lại giữa chừng")
    }
    for r in [KoaMood.Reason.unread, .calm, .fed, .trained, .walked, .doneEarlier] { #expect(KoaTalk.explains(facts(r)) == nil, "\(r)") }
  }

  /// Koa mệt / buồn ngủ / đang nghỉ thì không nói "mình sẵn sàng rồi".
  @Test func lowEnergyNeverSaysReady() {
    for r in [KoaMood.Reason.shortSleep, .recovery, .windDown, .ill, .paused, .midSession] {
      var log = KoaTalk.Log(day: "2026-11-01")
      while let t = KoaTalk.pick(facts(r), log: log, greeting: false) {
        #expect(t != .calm, "\(r)")
        log.said.append(t)
      }
    }
  }

  /// Mọi câu Koa nói trong một ngày, theo đúng thứ tự.
  private func story(_ f: KoaCompanion.Facts) -> [KoaTalk.Topic] {
    var log = KoaTalk.Log(day: f.day)
    while let t = KoaTalk.pick(f, log: log, greeting: log.said.isEmpty) { log.said.append(t) }
    return log.said
  }

  /// 22/12: kỷ lục của hôm nay và mốc kỷ lục là một chuyện, chỉ kể một lần.
  @Test func oneRecordIsToldOnce() {
    var f = facts(.pump, trained: true, record: true)
    f.milestone = true
    f.milestoneIsRecord = true
    let said = story(f)
    #expect(said.filter { [.record, .milestone].contains($0) }.count == 1, "\(said)")
    f.milestoneIsRecord = false
    #expect(Set(story(f)).isSuperset(of: [.record, .milestone]), "mốc khác thì vẫn kể cả hai")
  }

  /// 22/12: "Mình nhớ bạn" chỉ khi vắng app từ ba ngày, không phải vì chưa tập.
  @Test func missedYouNeedsARealAbsence() {
    var f = facts()
    f.comebackKey = "2026-10-20"
    #expect(!story(f).contains(.missedYou))
    #expect(story(f).contains(.comeback))
    f.awayDays = 2
    #expect(!story(f).contains(.missedYou))
    f.awayDays = 3
    #expect(story(f).first == .missedYou)
    #expect(story(f).filter { $0 == .missedYou }.count == 1)
  }

  /// 22/12: ốm hay tạm nghỉ thì không chuyện cơ bắp, làm lại, dọn phòng.
  @Test func theUnwellAreLeftInPeace() {
    for r in [KoaMood.Reason.ill, .paused] {
      var f = facts(r)
      f.restDay = true
      f.comebackKey = "2026-10-20"
      f.dust = 2
      #expect(Set(story(f)).isDisjoint(with: [.restDay, .comeback, .dusty, .calm]), "\(r) \(story(f))")
    }
  }

  @Test func aWalkHasItsOwnLine() {
    var f = facts(.walked)
    f.walkedToday = true
    #expect(story(f).contains(.walked))
    #expect(!story(f).contains(.trained))
  }

  /// Thiếu số liệu cho câu giải thích (`skip`) thì nói câu khác, không kẹt.
  @Test func missingNumbersFallThrough() {
    let log = KoaTalk.Log(day: "2026-11-01")
    #expect(KoaTalk.pick(facts(.shortSleep), log: log, greeting: true, skip: [.shortSleep]) == .greet)
  }

  @Test func greetingFollowsThePersonsClock() {
    let late = KoaMood.SleepWindow(bed: "02:00", wake: "10:00")!
    #expect(KoaTalk.part(hour: 8) == .morning)
    #expect(KoaTalk.part(hour: 14) == .day)
    #expect(KoaTalk.part(hour: 19) == .evening)
    #expect(KoaTalk.part(hour: 10, minute: 30, sleep: late) == .morning)
    #expect(KoaTalk.part(hour: 12, minute: 30, sleep: late) == .day, "trưa thì không chào buổi sáng")
  }

  @Test func aNewFaceMidVisitIsExplainedSoon() {
    var s = KoaTalk.Schedule(openedAt: 100)
    for _ in 0..<KoaTalk.Schedule.maxPerVisit { s.spoke(at: 110, seconds: 3) }
    #expect(!s.due(at: 10_000))
    s.hurry(at: 200)
    #expect(!s.due(at: 200) && s.due(at: 200 + KoaTalk.Schedule.first))
  }

  @Test func neverRepeatsAStoryTheSameDay() {
    var log = KoaTalk.Log(day: "2026-11-01")
    var heard: [KoaTalk.Topic] = []
    while let t = KoaTalk.pick(facts(.fed, trained: true), log: log, greeting: true) {
      heard.append(t)
      log.said.append(t)
    }
    #expect(heard == [.greet, .trained, .fed, .calm])
    #expect(log.today("2026-11-02").said.isEmpty)
  }

  /// 22/12, 4.2: câu có sự thật nói trước, không lặp câu vừa nói, kể cả qua ngày mới.
  @Test func factsComeFirstAndNothingRepeats() throws {
    var g = SystemRandomNumberGenerator()
    for t in KoaTalk.Topic.allCases {
      let order = KoaTalk.order(t, last: 0, using: &g)
      #expect(order.sorted() == Array(0..<KoaTalk.variants(t)))
      if order.count > 1 { #expect(order.last == 0, "\(t)") }
    }
    #expect(Set(KoaTalk.order(.restDay, last: nil, using: &g).prefix(2)) == [3, 4])
    var log = KoaTalk.Log(day: "2026-12-22", userId: "u")
    log.used(.restDay, variant: 1)
    #expect(log.today("2026-12-23").last(.restDay) == 1 && log.today("2026-12-23").userId == "u")
    // sổ của bản cũ không có trường này vẫn đọc được
    let old = try JSONDecoder().decode(KoaTalk.Log.self, from: Data(#"{"day":"2026-12-22","said":["greet"],"userId":"u"}"#.utf8))
    #expect(old.last(.greet) == nil && old.said == [.greet])
  }

  /// Xoa đầu: qua lại chậm. Vuốt một chiều, gãi quá nhanh, hay qua lại ở bụng thì không.
  @Test func pettingIsASlowRubOnTheHead() {
    func pets(_ xs: [Double], every dt: Double, zone: KoaTap.Zone = .head) -> Int {
      var s = KoaTap.Stroke(), n = 0
      for (i, x) in xs.enumerated() where s.move(x: x, zone: zone, at: Double(i) * dt) { n += 1 }
      return n
    }
    let rub = [100.0, 120, 140, 120, 100, 120, 140, 120, 100, 120, 140, 120, 100]
    #expect(pets(rub, every: 0.1) == 1, "một lượt đặt tay chỉ tính một lần")
    #expect(pets(rub, every: 0.01) == 0)
    #expect(pets(rub, every: 0.1, zone: .belly) == 0)
    #expect(pets(Array(stride(from: 40.0, to: 200, by: 10)), every: 0.1) == 0)
    #expect(pets([100, 103, 100, 104, 101, 103, 100], every: 0.2) == 0, "tay run không phải xoa")
  }

  @Test func everyFaceMatchesItsMood() {
    for t in KoaTalk.Topic.allCases {
      let f = KoaTalk.face(t)
      #expect(KoaTalk.variants(t) >= 1)
      // không chủ đề nào khép lại bằng mặt cười lớn đứng yên, trừ lúc bị chọc (rất ngắn)
      if t != .poke { #expect(f.settle != .grin && f.settle != .delighted, "\(t)") }
      #expect(KoaTalk.Beat(topic: t, variant: 0, line: "Xin chào").mouth.count > 1, "có câu là miệng cử động: \(t)")
    }
    #expect(![.sad, .angry].contains(KoaTalk.face(.emptyLate).peak), "không trách người dùng")
    // mặt ngái ngủ: miệng vẫn nói, mắt vẫn lim dim (miệng tách khỏi mặt — `mouth(at:)`)
    let sleepy = KoaTalk.Beat(topic: .shortSleep, variant: 0, line: "Ngủ thêm chút nha")
    #expect(sleepy.face(at: KoaTalk.mouthStart + 0.2) == .sleepy)
    #expect(sleepy.mouth(at: KoaTalk.mouthStart + 0.01) != nil)
  }

  @Test func speechPeaksThenTalksThenSettles() {
    let beat = KoaTalk.Beat(topic: .trained, variant: 0, line: "Hôm nay tập tốt lắm, mai tiếp nhé")
    #expect(beat.expression(at: 0.2) == .grin)
    let mid = Set(stride(from: 0.8, to: 2.6, by: 0.05).map(beat.expression(at:)))
    #expect(mid.contains(.say1) && mid.contains(.say2) && mid.contains(.say3) && mid.contains(.content))
    #expect(beat.expression(at: 3.5) == .content)
  }

  @Test func speaksRarely() {
    var s = KoaTalk.Schedule(openedAt: 100)
    #expect(!s.due(at: 101))
    #expect(s.due(at: 102))
    s.spoke(at: 102, seconds: 3.6)
    #expect(!s.due(at: 120))
    #expect(s.due(at: 132))
    s.spoke(at: 132, seconds: 3.6)
    s.spoke(at: 170, seconds: 3.6)
    #expect(!s.due(at: 10_000))
  }

  @Test func bigSmileNeverStaysLikeASticker() {
    var r = KoaTalk.Rest()
    var last: KoaFlags.Expression?
    for _ in 0..<(6 * 30) { last = r.step(1.0 / 30, raw: .grin, day: .happy) }
    #expect(last == .content)
  }

  /// Koa đứng yên năm phút: không tự nhắm mắt cười (Kiệt 21/12: "spam biểu cảm này nhiều quá").
  @Test func nothingSmilesOnATimer() {
    for day in [KoaFlags.Expression.happy, .grin, .delighted, .surprised] {
      var r = KoaTalk.Rest()
      var seen: Set<KoaFlags.Expression?> = []
      for _ in 0..<(300 * 30) { seen.insert(r.step(1.0 / 30, raw: nil, day: day)) }
      #expect(seen == [.content], "\(day)")
    }
  }

  /// The whole room, not only the resting face: Koa is greeted, then left alone for ten minutes with free roaming on.
  /// Closed-eye smiles may only come from the greeting.
  @Test(arguments: [UInt64(3), 11, 42]) func anIdleRoomKeepsItsEyesOpen(_ seed: UInt64) {
    var d = KoaDirector.Director(seed: seed), r = KoaTalk.Rest()
    let ctx = KoaDirector.Context()
    d.request(.greet)
    var closed = 0.0, changes = 0, shown = 0.0
    var last: KoaFlags.Expression?
    for i in 0..<(600 * 30) {
      let f = d.step(1.0 / 30, ctx: ctx)
      // cảnh diễn có cớ của nó (nhảy, hắt hơi, thở): mặt đi theo việc; ở đây chỉ xét lúc Koa đứng không
      if f.scene != nil, f.play != nil {
        r.speaking(1.0 / 30, raw: f.expression, face: f.expression ?? .content)
        if i > 15 * 30 { shown += 1.0 / 30 }
        last = nil
        continue
      }
      let face = r.step(1.0 / 30, raw: f.expression, day: .happy)
      guard i > 15 * 30 else { continue }
      if KoaFlags.eyesClosed(face) { closed += 1.0 / 30 }
      if face != last { changes += 1; last = face }
    }
    #expect(closed == 0, "\(closed) s with closed eyes and no cause")
    #expect(changes <= 40, "\(changes) face changes in ten minutes")
    #expect(shown > 20 && shown < 240, "\(shown) s of scenes in ten minutes")
  }

  /// Câu nói xong thì mắt mở lại: không chủ đề nào kết bằng mặt nhắm mắt cười, trừ lúc bị chọc nhiều lần.
  @Test func linesSettleWithOpenEyes() {
    for t in KoaTalk.Topic.allCases where t != .poke {
      #expect(!KoaFlags.eyesClosed(KoaTalk.face(t).settle), "\(t)")
    }
  }

  @Test func openEyedFacesBlinkBetweenChanges() {
    var s = KoaTalk.Rest()
    _ = s.step(0.1, raw: .surprised, day: .happy)
    _ = s.step(KoaTalk.Rest.minHold + 0.1, raw: .confident, day: .happy)
    #expect(s.blinkDue, "hai mặt mở mắt thì vẫn chớp để giấu bước đổi")
  }

  @Test func tiredFaceOfTheDayStaysItsOwn() {
    var r = KoaTalk.Rest()
    #expect(r.step(0.1, raw: nil, day: .meditate) == nil)
    #expect(r.step(KoaTalk.Rest.minHold + 0.1, raw: nil, day: .surprised) == .content)
  }

  /// Hành vi đổi mặt dồn dập thì mặt đang hiện vẫn ở lại đủ lâu để đọc.
  @Test func facesStayLongEnoughToRead() {
    var r = KoaTalk.Rest()
    #expect(r.step(0.1, raw: .surprised, day: .happy) == .surprised)
    #expect(r.step(0.5, raw: .confident, day: .happy) == .surprised)
    #expect(r.step(0.5, raw: .happy, day: .happy) == .surprised)
    #expect(r.step(1, raw: .happy, day: .happy) == .happy)
  }

  /// Nói xong không quay lại mặt đỉnh cũ: đồng hồ vẫn chạy trong lúc nói.
  @Test func oldPeakDoesNotReturnAfterSpeech() {
    var r = KoaTalk.Rest()
    _ = r.step(0.1, raw: .delighted, day: .happy)
    r.speaking(KoaTalk.Rest.softHold, raw: .delighted, face: .content)
    #expect(r.step(0.1, raw: .delighted, day: .happy) == .content)
  }

  @Test func newFacesChangeOnlyWhatTheyShould() {
    let f = KoaFlags.flags(.say2, .idle)
    #expect(f["mouthSay2"]?.truthy == true && f["mouthSmile"]?.truthy == false)
    #expect(KoaFlags.flags(.happy, .idle)["mouthSoft"] == nil, "bộ cờ của nét mặt cũ giữ nguyên")
    #expect(KoaPaint.plan(KoaRender.figure(.init())).count > 0)
  }
}

@Suite struct KoaMotesTests {
  /// Bụi không có hướng chung: như tuyết là lỗi 02/11.
  @Test func dustDriftsEveryWay() {
    var quadrants = Set<Int>(), meanY = 0.0, n = 0.0
    var field = KoaMotes(count: 48, x: 0...390, y: -160...470)
    for f in 0..<600 {
      let t = Double(f) / 30
      let before = field.motes
      field.step(1.0 / 30, t: t)
      for (a, b) in zip(before, field.motes) where abs(b.x - a.x) < 2 && abs(b.y - a.y) < 2 {
        quadrants.insert((b.x > a.x ? 1 : 0) + (b.y > a.y ? 2 : 0))
        meanY += b.y - a.y
        n += 1
      }
      #expect(field.motes.allSatisfy { (0...390).contains($0.x) })
    }
    #expect(quadrants.count == 4, "đủ bốn hướng")
    #expect(abs(meanY / n) * 30 < 3, "trung bình không trôi một chiều")
  }

  @Test func dustFadesInAndOut() {
    var field = KoaMotes(count: 8, x: 0...390, y: 0...400)
    for _ in 0..<3000 { field.step(1.0 / 30, t: 0) }
    #expect(field.motes.count == 8 && field.motes.allSatisfy { (0...1).contains($0.fade) })
    field.resize(0)
    #expect(field.motes.isEmpty)
  }

  @Test func roomFollowsTheClock() {
    func day(_ zone: String, _ month: Int, _ hour: Int, _ minute: Int = 0) -> Bool {
      var c = Calendar(identifier: .gregorian)
      c.timeZone = TimeZone(identifier: zone)!
      let date = c.date(from: DateComponents(year: 2026, month: month, day: 21, hour: hour, minute: minute))!
      return KoaDaylight.isDay(at: date, calendar: c)
    }
    func sun(_ zone: String, _ month: Int) -> KoaDaylight.Sun? {
      var c = Calendar(identifier: .gregorian)
      c.timeZone = TimeZone(identifier: zone)!
      return KoaDaylight.sun(on: c.date(from: DateComponents(year: 2026, month: month, day: 21, hour: 12))!, calendar: c)
    }
    // sau nửa đêm vẫn là đêm, ở mọi mùa (Kiệt 22/12)
    for zone in ["Asia/Ho_Chi_Minh", "America/Chicago", "Australia/Sydney"] {
      for month in 1...12 {
        for hour in [0, 1, 2, 3, 22, 23] { #expect(!day(zone, month, hour), "\(zone) \(month) \(hour)") }
        #expect(day(zone, month, 12))
      }
    }
    // giờ mọc, lặn thật (lệch vài phút là được): Sài Gòn hè 5:33, đông 6:07; Chicago hè 5:16, đông 7:15 và 16:23
    #expect(abs(sun("Asia/Ho_Chi_Minh", 6)!.rise - (5 * 60 + 33)) <= 8)
    #expect(abs(sun("Asia/Ho_Chi_Minh", 12)!.rise - (6 * 60 + 7)) <= 8)
    #expect(abs(sun("America/Chicago", 6)!.rise - (5 * 60 + 16)) <= 8)
    #expect(abs(sun("America/Chicago", 12)!.rise - (7 * 60 + 15)) <= 8)
    #expect(abs(sun("America/Chicago", 12)!.set - (16 * 60 + 23)) <= 8)
    #expect(sun("Asia/Saigon", 6) == sun("Asia/Ho_Chi_Minh", 6), "iOS còn trả tên múi giờ cũ")
    // vùng cực: hè không tối, đông không sáng
    #expect(day("Arctic/Longyearbyen", 6, 0) && !day("Arctic/Longyearbyen", 12, 12))
    #expect(sun("Arctic/Longyearbyen", 6) == nil)
    // múi giờ không có trong bảng: gần đúng 6 giờ tới 18 giờ
    #expect(day("GMT+0700", 6, 7) && !day("GMT+0700", 6, 5) && !day("GMT+0700", 6, 19))
  }
}

@Suite struct GainsBreakdownTests {
  private func d(_ t: String) -> LocalDate { LocalDate(t)! }

  /// Màn tổng kết đọc phần cộng từ chính phép tính: ngày đổi lịch được tính là buổi trong lịch.
  @Test func breakdownMatchesComputeAndHonoursOverrides() {
    let mon = d("2026-11-02")
    let override = DayOverride(date: mon, templateId: "t", isRest: false)
    let week = KoaGains.Week(planned: [], rest: [], overrides: [mon: override])
    let days = [KoaGains.Day(date: mon, personalRecord: true)]
    let b = KoaGains.breakdown(days, week: week, on: mon)
    #expect(b?.planned == true && b?.personalRecord == true)
    #expect(b?.points == KoaGains.compute(days, week: week, today: mon).points)
    #expect(KoaGains.breakdown(days, week: week, on: d("2026-11-03")) == nil)
  }

  @Test func fullWeekBonusIsReportedOnTheDayItLands() {
    let week = KoaGains.Week(planned: [0, 2, 4], rest: [])
    let days = ["2026-11-02", "2026-11-04", "2026-11-06"].map { KoaGains.Day(date: d($0), personalRecord: false) }
    #expect(KoaGains.breakdown(days, week: week, on: d("2026-11-04"))?.fullWeek == false)
    #expect(KoaGains.breakdown(days, week: week, on: d("2026-11-06"))?.fullWeek == true)
  }
}

@Suite struct FirstSessionGainsTests {
  private let day = LocalDate("2026-11-02")!

  @Test func secondSessionRecordEarnsNothing() {
    let morning = KoaGains.Day(date: day, personalRecord: false, at: EpochMillis(1000))
    let evening = KoaGains.Day(date: day, personalRecord: true, at: EpochMillis(9000))
    let days = KoaGains.firstSessionBonus([evening, morning])
    #expect(days.allSatisfy { !$0.personalRecord })
    let one = KoaGains.compute([morning], week: .none, today: day)
    let two = KoaGains.compute(days, week: .none, today: day)
    #expect(two.points == one.points)
  }

  @Test func firstSessionKeepsItsRecord() {
    let morning = KoaGains.Day(date: day, personalRecord: true, at: EpochMillis(1000))
    let evening = KoaGains.Day(date: day, personalRecord: false, at: EpochMillis(9000))
    #expect(KoaGains.firstSessionBonus([evening, morning]).contains { $0.personalRecord })
  }

  @Test func morningWalkDoesNotTakeTheLiftersSlot() {
    let walk = KoaGains.Day(date: day, personalRecord: false, kind: .walk, at: EpochMillis(1000))
    let lift = KoaGains.Day(date: day, personalRecord: true, at: EpochMillis(9000))
    #expect(KoaGains.firstSessionBonus([walk, lift]).contains { $0.personalRecord })
    #expect(!KoaGains.hasEarlierSession([walk, lift], on: day, before: EpochMillis(9000)))
    #expect(KoaGains.hasEarlierSession([walk, lift], on: day, before: EpochMillis(9001)))
  }
}

@Suite struct KoaSquashTests {
  @Test func stretchesInTheAirSquashesOnLandingThenSettles() {
    var s = KoaSquash()
    for _ in 0..<20 { s.step(1.0 / 60, hop: 12) }
    #expect(s.y > 1.05 && s.x < 1)
    s.step(1.0 / 60, hop: 0)
    #expect(s.y < 0.92 && s.x > 1.05, "bẹp xuống lúc chạm đất")
    for _ in 0..<90 { s.step(1.0 / 60, hop: 0) }
    #expect(abs(s.y - 1) < 0.005)
  }
}

@Suite struct KoaCameraTests {
  @Test func cameraStaysStillWhileKoaStandsStill() {
    var c = KoaParallax.Camera()
    var pans: [Double] = []
    for _ in 0..<(60 * 20) {
      c.step(1.0 / 60, koaX: StudioScene.stageMark.x)
      pans.append(c.shot().pan)
    }
    #expect((pans.max() ?? 0) - (pans.min() ?? 0) < 0.001, "Koa đứng yên thì máy không tự lắc")
  }

  @Test func revealSweepsInFromTheSide() {
    var c = KoaParallax.Camera()
    c.step(1.0 / 60, koaX: StudioScene.stageMark.x)
    c.reveal()
    c.step(1.0 / 60, koaX: StudioScene.stageMark.x)
    #expect(c.shot().pan < -0.8)
    for _ in 0..<(60 * 4) { c.step(1.0 / 60, koaX: StudioScene.stageMark.x) }
    #expect(abs(c.shot().pan) < 0.02)
  }
}
