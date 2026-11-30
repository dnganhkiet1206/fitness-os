import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Test thuộc tính cho `KoaGains` (Kiệt giao 29/11, #527): luật Gains chạy trên lịch sử ngẫu nhiên,
/// seed cố định (`SplitMix64`), nên tất định. Mỗi bất biến ứng với một luật đã chốt hay một bug đã sửa:
///
/// - **G1 (Kiệt 21/10) — nghỉ không bao giờ trừ Gains:** cùng lịch sử, Gains theo ngày không giảm;
///   `points == peak` (không còn đợt tụt mới nên "muscle memory" không bao giờ chạy).
/// - **G2 — nhân quả:** Gains tính tới hôm `t` không phụ thuộc buổi sau `t`.
/// - **G3 (02/11, chống gian lận) — một ngày tính một lần:** đảo thứ tự, ghi trùng buổi trong
///   ngày không đổi kết quả.
/// - **G4 — sổ khớp tổng:** `ledger` cộng dồn đúng `compute`, `breakdown` khớp `ledger`.
/// - **G5 (29/10) — nghỉ là một phần của tập:** ngày tập liền thứ 7 trở đi chỉ còn thưởng đủ tuần;
///   ngày nghỉ có kế hoạch +3, tối đa 2 ngày mỗi tuần và chỉ tuần có tập; đi bộ +3.
/// - **G6 — đủ tuần trả một lần mỗi tuần (T2 → CN).**
/// - **G7 (02/11) — chỉ buổi tạ ĐẦU TIÊN trong ngày có kỷ lục:** `firstSessionBonus` bất biến khi
///   chạy lại, giữ số buổi, chỉ buổi tạ sớm nhất (hay buổi không giờ) giữ cờ kỷ lục.
///
/// - **G8 (Kiệt 29/11) — ngày tập cũ không đổi:** phần Gains của một ngày tập nặng / cardio tính lúc
///   ấy giữ nguyên khi lịch sử dài thêm (thưởng đủ tuần khoá vào ngày đã nhận).
///
/// Phép thử ngược (mỗi bất biến bắt đúng bug của nó) ghi ở PR và #527.
@Suite struct KoaGainsPropertyTests {
  /// Thứ Hai.
  static let origin = LocalDate("2026-06-01")!

  struct History {
    var days: [KoaGains.Day]
    var week: KoaGains.Week
    var today: LocalDate
  }

  static func pick(_ r: inout SplitMix64, _ n: Int) -> Int { Int(r.next(below: UInt64(n))) }
  static func chance(_ r: inout SplitMix64, _ percent: Int) -> Bool { pick(&r, 100) < percent }

  static func history(_ r: inout SplitMix64, pauses: Bool = true) -> History {
    let span = 7 + pick(&r, 110)
    let start = origin.adding(days: pick(&r, 7))
    var days: [KoaGains.Day] = []
    for i in 0..<span {
      let date = start.adding(days: i)
      let sessions = chance(&r, 45) ? 0 : 1 + (chance(&r, 15) ? pick(&r, 3) : 0)
      for _ in 0..<sessions {
        let roll = pick(&r, 100)
        let kind: KoaGains.Kind = roll < 60 ? .heavy : roll < 80 ? .cardio : .walk
        let at = chance(&r, 85) ? EpochMillis(Int64(i) * 86_400_000 + Int64(pick(&r, 86_400_000))) : nil
        days.append(
          KoaGains.Day(
            date: date, personalRecord: kind == .heavy && chance(&r, 25),
            overload: kind == .heavy && chance(&r, 10), kind: kind, at: at))
      }
    }
    var planned: Set<Int> = [], rest: Set<Int> = []
    for i in 0..<7 {
      let roll = pick(&r, 100)
      if roll < 40 { planned.insert(i) } else if roll < 75 { rest.insert(i) }
    }
    var overrides: [LocalDate: DayOverride] = [:]
    for _ in 0..<pick(&r, 6) {
      let date = start.adding(days: pick(&r, span))
      overrides[date] = DayOverride(date: date, templateId: chance(&r, 50) ? "t" : nil, isRest: chance(&r, 50))
    }
    var spells: [KoaPause] = []
    if pauses {
      for _ in 0..<pick(&r, 3) {
        let s = start.adding(days: pick(&r, span))
        spells.append(KoaPause(start: s, last: s.adding(days: pick(&r, KoaPause.maxDays))))
      }
    }
    var week = KoaGains.Week(planned: planned, rest: rest, overrides: overrides, pauses: KoaPauseLog(spells))
    // Thí nghiệm `missed_bonus` bật ở một nửa số lịch sử, từ một ngày ngẫu nhiên (29/11).
    if chance(&r, 50) { week.comebackBonusFrom = start.adding(days: pick(&r, span)) }
    return History(days: days, week: week, today: start.adding(days: span - 1 + pick(&r, 10)))
  }

  static let seeds: [UInt64] = Array(1...40)

  // MARK: G1 + G2

  @Test(arguments: seeds) func gainsNeverDropAndIgnoreTheFuture(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let h = Self.history(&r)
    guard let first = h.days.map(\.date).min() else { return }
    var prev = 0
    var t = first.adding(days: -2)
    while t <= h.today {
      let s = KoaGains.compute(h.days, week: h.week, today: t)
      // ↳ G1: không giảm, không bao giờ "đang lấy lại".
      #expect(s.points >= prev, "G1: Gains giảm \(prev) → \(s.points) ngày \(t)")
      #expect(s.points == s.peak && !s.rebuilding, "G1: points \(s.points) ≠ peak \(s.peak)")
      // ↳ G2: bỏ mọi buổi sau t không đổi gì.
      let past = KoaGains.compute(h.days.filter { $0.date <= t }, week: h.week, today: t)
      #expect(past == s, "G2: buổi sau \(t) làm đổi Gains tới \(t)")
      prev = s.points
      t = t.adding(days: 1)
    }
  }

  // MARK: G3

  @Test(arguments: seeds) func orderAndDuplicatesDoNotMatter(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let h = Self.history(&r)
    let base = KoaGains.compute(h.days, week: h.week, today: h.today)
    var noisy = h.days
    for _ in 0..<(h.days.isEmpty ? 0 : 1 + Self.pick(&r, 10)) {
      let d = h.days[Self.pick(&r, h.days.count)]
      // Buổi trùng trong ngày, không kỷ lục: ghi thêm bao nhiêu lần cũng không thêm Gains.
      noisy.append(KoaGains.Day(date: d.date, personalRecord: false, kind: min(d.kind, .heavy), at: d.at))
      noisy.append(d)
    }
    noisy.shuffle(using: &r)
    // ↳ G3
    #expect(KoaGains.compute(noisy, week: h.week, today: h.today) == base, "G3: thứ tự / buổi trùng đổi Gains")
  }

  // MARK: G4 + G5 + G6

  @Test(arguments: seeds) func ledgerMatchesTheRules(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let h = Self.history(&r)
    let ledger = KoaGains.ledger(h.days, week: h.week, today: h.today)
    let state = KoaGains.compute(h.days, week: h.week, today: h.today)
    let sessionDays = Set(h.days.filter { $0.date <= h.today }.map(\.date))
    // ↳ G4: một dòng mỗi ngày có buổi, theo thứ tự.
    #expect(ledger.map(\.0) == sessionDays.sorted(), "G4: ledger thiếu / thừa ngày")
    var paidWeeks: Set<LocalDate> = []
    var last = 0
    for (date, b) in ledger {
      #expect(b.total >= last, "G4: tổng giảm ở \(date)")
      last = b.total
      let kinds = h.days.filter { $0.date == date }.map(\.kind)
      let active = kinds.contains { $0 != .walk }
      if active {
        let session: Int
        if b.streak > KoaGains.maxActiveStreak {
          session = 0
        } else if kinds.contains(.heavy) {
          session =
            (b.planned ? KoaGains.plannedSession : KoaGains.offPlanSession)
            + (b.personalRecord ? KoaGains.personalRecord : 0) + (b.overload ? KoaGains.overload : 0)
          #expect(b.planned == h.week.isPlanned(date), "G5: cờ trong lịch sai ở \(date)")
        } else {
          session = KoaGains.cardioSession
        }
        // ↳ G5: ngày liền thứ 7+ chỉ còn thưởng đủ tuần.
        #expect(
          b.points == session + (b.fullWeek ? KoaGains.fullWeek : 0) + (b.comeback ? KoaGains.comebackAfterMiss : 0),
          "G5: Gains ngày \(date) = \(b.points)")
        if b.streak > KoaGains.maxActiveStreak {
          #expect(!b.planned && !b.personalRecord && !b.overload, "G5: ngày liền thứ \(b.streak) vẫn có thưởng buổi")
        }
      } else {
        #expect(b.streak == 0 && !b.fullWeek, "G5: ngày đi bộ có chuỗi / đủ tuần")
        #expect(b.points == KoaGains.walkSession || b.points == KoaGains.walkSession + KoaGains.plannedRest)
      }
      if b.fullWeek {
        // ↳ G6
        #expect(paidWeeks.insert(date.weekStart).inserted, "G6: đủ tuần trả hai lần tuần \(date.weekStart)")
      }
    }
    // Ngày nghỉ sau buổi cuối vẫn có thể +3 (không có dòng ledger), nên so tại ngày của dòng cuối.
    if let tail = ledger.last {
      #expect(tail.1.total == KoaGains.compute(h.days, week: h.week, today: tail.0).points, "G4: ledger ≠ compute")
      #expect(state.points >= tail.1.total)
    }
    // ↳ G4: breakdown của một ngày tập khớp ledger, cả khi có Tạm nghỉ (thưởng đủ tuần đã khoá, 29/11).
    let trainingDays = ledger.filter { d in h.days.contains { $0.date == d.0 && $0.kind != .walk } }
    if !trainingDays.isEmpty {
      let (date, b) = trainingDays[Self.pick(&r, trainingDays.count)]
      #expect(KoaGains.breakdown(h.days, week: h.week, on: date) == b, "G4: breakdown ≠ ledger ở \(date)")
    }
  }

  /// G5: thưởng ngày nghỉ, đọc từ chênh lệch Gains giữa hai ngày liền (ngày không có buổi nặng / cardio).
  @Test(arguments: seeds) func restBonusIsCappedPerTrainedWeek(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let h = Self.history(&r)
    guard let first = h.days.map(\.date).min() else { return }
    let active = Set(h.days.filter { $0.kind != .walk }.map(\.date))
    let walks = Set(h.days.filter { $0.kind == .walk }.map(\.date))
    var restPaid: [LocalDate: Int] = [:]
    var prev = KoaGains.compute(h.days, week: h.week, today: first.adding(days: -1)).points
    var t = first
    while t <= h.today {
      let now = KoaGains.compute(h.days, week: h.week, today: t).points
      if !active.contains(t) {
        let rest = now - prev - (walks.contains(t) ? KoaGains.walkSession : 0)
        #expect(rest == 0 || rest == KoaGains.plannedRest, "G5: ngày nghỉ \(t) được \(rest)")
        if rest > 0 {
          #expect(h.week.isRest(t), "G5: \(t) không phải ngày nghỉ mà có thưởng nghỉ")
          let monday = t.weekStart
          #expect((0..<7).contains { active.contains(monday.adding(days: $0)) }, "G5: tuần không tập có thưởng nghỉ")
          restPaid[monday, default: 0] += 1
        }
      }
      prev = now
      t = t.adding(days: 1)
    }
    // ↳ G5: tối đa 2 ngày nghỉ có thưởng mỗi tuần.
    #expect(restPaid.values.allSatisfy { $0 <= KoaGains.restPerWeek }, "G5: \(restPaid)")
  }

  // MARK: G7

  @Test(arguments: seeds) func onlyTheFirstHeavySessionKeepsTheRecord(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let days = Self.history(&r).days
    let out = KoaGains.firstSessionBonus(days)
    #expect(out.count == days.count)
    #expect(KoaGains.firstSessionBonus(out) == out, "G7: chạy lại đổi kết quả")
    for (a, b) in zip(days, out) {
      #expect(a.date == b.date && a.kind == b.kind && a.at == b.at && a.overload == b.overload)
      #expect(!b.personalRecord || a.personalRecord, "G7: thêm cờ kỷ lục")
    }
    for date in Set(days.map(\.date)) {
      let timed = days.filter { $0.date == date && $0.kind == .heavy }.compactMap(\.at)
      guard let earliest = timed.min() else { continue }
      for d in out where d.date == date && d.kind == .heavy && d.personalRecord {
        // ↳ G7: chỉ buổi sớm nhất, hay buổi không có giờ, còn kỷ lục.
        #expect(d.at == nil || d.at == earliest, "G7: buổi sau buổi đầu ngày \(date) giữ kỷ lục")
        if let at = d.at {
          #expect(!KoaGains.hasEarlierSession(days, on: date, before: at), "G7: hasEarlierSession lệch firstSessionBonus")
        }
      }
    }
  }

  // MARK: G8 — dòng hành trình của ngày tập cũ không đổi khi lịch sử dài thêm

  /// G8 (Kiệt 29/11, "khoá vào ngày đã nhận"; phát hiện #1031): phần Gains của một ngày tập nặng /
  /// cardio tính tại hôm ấy giữ nguyên khi người dùng tập tiếp. Ngày nghỉ / đi bộ được loại trừ có chủ
  /// ý: thưởng ngày nghỉ (+3) chỉ trả khi tuần có buổi tập, nên ngày nghỉ trước buổi đầu tuần được cộng
  /// muộn — luật 29/10, không phải lỗi.
  @Test(arguments: seeds) func pastTrainingDaysNeverChange(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let h = Self.history(&r)
    guard let first = h.days.map(\.date).min() else { return }
    let active = Set(h.days.filter { $0.kind != .walk }.map(\.date))
    let final = Dictionary(KoaGains.ledger(h.days, week: h.week, today: h.today).map { ($0.0, $0.1) }, uniquingKeysWith: { a, _ in a })
    var t = first
    while t <= h.today {
      // Lịch sử như lúc người dùng ở ngày t.
      let then = KoaGains.ledger(h.days.filter { $0.date <= t }, week: h.week, today: t)
      for (date, b) in then where active.contains(date) {
        var x = b, y = final[date]!
        // Tổng cộng dồn có thể khác vì thưởng ngày nghỉ được cộng muộn; phần CỦA NGÀY ẤY thì không.
        x.total = 0
        y.total = 0
        #expect(x == y, "G8: ngày \(date) xem lúc \(t): \(b) ≠ về sau \(final[date]!)")
      }
      t = t.adding(days: 1)
    }
  }

  /// KOA-T20 sau khi khoá (Kiệt 29/11): đã đủ tuần rồi mà tập thêm vào ngày Tạm nghỉ thì thưởng đủ
  /// tuần vẫn ở ngày đã nhận. Tổng như trước (ghim cũ: thưởng dời sang ngày mới, dòng ngày cũ mất
  /// "tuần đủ buổi").
  @Test func pauseFullWeekStaysOnTheDayItWasEarned() {
    let mon = Self.origin
    // Lịch T2 + T4; Tạm nghỉ trọn tuần.
    let week = KoaGains.Week(
      planned: [0, 2], rest: [], pauses: KoaPauseLog([KoaPause(start: mon, last: mon.adding(days: 6))]))
    let monday = KoaGains.Day(date: mon, personalRecord: false, kind: .heavy)
    let wednesday = KoaGains.Day(date: mon.adding(days: 2), personalRecord: false, kind: .heavy)
    // Thứ Hai: đích 2 − 1 (T4 Tạm nghỉ, chưa tập) = 1 → đủ tuần ngay.
    let before = KoaGains.compute([monday], week: week, today: mon)
    #expect(before.points == KoaGains.plannedSession + KoaGains.fullWeek)
    // Tập T4 trong lúc Tạm nghỉ: tổng như trước.
    let after = KoaGains.compute([monday, wednesday], week: week, today: mon.adding(days: 2))
    #expect(after.points == 2 * KoaGains.plannedSession + KoaGains.fullWeek)
    // Và thứ Hai, xem lại, vẫn giữ "tuần đủ buổi".
    let ledger = KoaGains.ledger([monday, wednesday], week: week, today: mon.adding(days: 2))
    #expect(ledger[0].1.fullWeek && ledger[0].1.points == KoaGains.plannedSession + KoaGains.fullWeek)
    #expect(!ledger[1].1.fullWeek && ledger[1].1.points == KoaGains.plannedSession)
  }

  // MARK: G9 — thí nghiệm `missed_bonus` (29/11, tắt mặc định)

  /// G9: thưởng quay lại chỉ ở ngày tập nặng trong lịch, từ ngày bật, tối đa một lần mỗi tuần, và đúng khi
  /// buổi trong lịch liền trước bị lỡ còn buổi trước nữa đã tập (Tạm nghỉ không tính). Bật lên không đổi
  /// Gains của những ngày trước ngày bật; tắt (`nil`) thì không ai được thưởng.
  @Test(arguments: seeds) func comebackBonusFollowsTheExperimentRule(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    var h = Self.history(&r)
    let from = h.week.comebackBonusFrom ?? Self.origin.adding(days: 30)
    h.week.comebackBonusFrom = from
    let active = Set(h.days.filter { $0.kind != .walk && $0.date <= h.today }.map(\.date))
    let heavy = Set(h.days.filter { $0.kind == .heavy }.map(\.date))
    var paid: Set<LocalDate> = []
    for (date, b) in KoaGains.ledger(h.days, week: h.week, today: h.today) where b.comeback {
      // Cách tính độc lập: hai ngày trong lịch (không Tạm nghỉ) gần nhất trước `date`.
      let prior = (1...14).map { date.adding(days: -$0) }.filter { h.week.isPlanned($0) && !h.week.pauses.contains($0) }
      #expect(date >= from && b.planned && heavy.contains(date) && b.streak <= KoaGains.maxActiveStreak, "G9: \(date) \(b)")
      #expect(prior.count >= 2 && !active.contains(prior[0]) && active.contains(prior[1]), "G9: \(date) không phải sau đúng một lần lỡ")
      #expect(paid.insert(date.weekStart).inserted, "G9: thưởng hai lần tuần \(date.weekStart)")
    }
    // Trước ngày bật: như khi tắt.
    var off = h.week
    off.comebackBonusFrom = nil
    let before = from.adding(days: -1)
    #expect(KoaGains.compute(h.days, week: h.week, today: before) == KoaGains.compute(h.days, week: off, today: before), "G9: đổi Gains quá khứ")
    #expect(KoaGains.ledger(h.days, week: off, today: h.today).allSatisfy { !$0.1.comeback }, "G9: tắt mà vẫn thưởng")
  }

  /// Ví dụ: lịch T2 / T4 / T6; tập T2, lỡ T4, tập T6 → T6 được +3. Tập tiếp T2 tuần sau (không lỡ) → không thưởng.
  @Test func comebackBonusExample() {
    let mon = Self.origin
    var week = KoaGains.Week(planned: [0, 2, 4], rest: [])
    week.comebackBonusFrom = mon
    let days = [0, 4, 7].map { KoaGains.Day(date: mon.adding(days: $0), personalRecord: false, kind: .heavy) }
    let ledger = KoaGains.ledger(days, week: week, today: mon.adding(days: 7))
    #expect(ledger.map(\.1.comeback) == [false, true, false])
    #expect(ledger[1].1.points == KoaGains.plannedSession + KoaGains.comebackAfterMiss)
  }
}
