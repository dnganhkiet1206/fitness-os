@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// Test thuộc tính cho Daily Plan Engine (#527 GĐ1; Kiệt duyệt có điều kiện 21/10), trên đầu vào
/// ngẫu nhiên, seed cố định (`SplitMix64`). Mỗi bất biến là một luật hay điều kiện đã duyệt:
///
/// - **P1 (luật 0):** chưa đọc xong → `loading`, không phương án; đọc xong thì không bao giờ `loading`.
/// - **P2 (luật 1):** có buổi đang dở → tiếp tục ĐÚNG buổi ấy.
/// - **P3:** tối đa `maxAlternatives` phương án, không trùng.
/// - **P4 (luật 3, điều kiện 01):** bắt đầu / quay lại chỉ với buổi ĐẦU TIÊN còn lại của lịch hôm nay;
///   ngày nghỉ / ngày trống / hết buổi thì không bao giờ gợi một buổi trong lịch.
/// - **P5 — lý do chỉ dựng từ số liệu có thật:** mọi con số trong lý do và phương án lấy đúng từ đầu vào.
/// - **P6 (điều kiện 02):** "tập nhẹ hơn" vì phục hồi chỉ khi điểm thấp, đủ tin cậy, của ĐÚNG hôm nay,
///   và ít nhất hai chỉ số cùng lệch.
/// - **P7 (điều kiện 03):** dời / đổi thành nghỉ chỉ khi ghi được đổi lịch.
/// - **P8 (#796):** đang Tạm nghỉ mà không còn buổi trong lịch và chưa tập → hồi phục, nói ngày tập lại.
/// - **P9:** bước quay lại không giảm khi số ngày nghỉ tăng, đúng các ngưỡng 7 / 28.
/// - **P11 (29/11, "Đừng lỡ hai lần"):** trong luật 3, quay lại thắng phục hồi thấp, phục hồi thấp thắng
///   "lỡ một lần", và "lỡ một lần" chỉ khi hôm qua lỡ buổi trong lịch.
/// - **P12 (29/11, "Khởi đầu mới"):** quay lại sau ≥ 7 ngày vào thứ Hai / mùng 1, hay ngày hết Tạm nghỉ →
///   lý do `freshStart` với đúng mốc của hôm nay; ngoài mốc thì không bao giờ.
/// - **P13 (29/11, "Dời lịch thông minh"):** buổi bù chỉ khi hôm nay trống, chưa tập, không Tạm nghỉ, có đề xuất;
///   khi ấy luôn là buổi bù, nút chính mở ĐÚNG buổi được dời, phương án duy nhất "Giữ lịch như cũ".
/// - **P14 (04/12, Evidence-Based Planning D3):** ốm hôm nay và chưa tập → hồi phục với lý do `ill`, không bao giờ
///   bắt đầu / quay lại / buổi bù; ốm mà đã tập → không gợi buổi thứ hai. Không ốm thì lý do `ill` không bao giờ xuất hiện.
/// - **P10:** `remaining` giữ thứ tự lịch, mỗi buổi đã ghi trả cho đúng một buổi, buổi tự do không trả.
@Suite struct DailyPlanPropertyTests {
  typealias S = DailyPlan.Session
  static let today = LocalDate("2026-11-30")!
  /// Hôm nay ngẫu nhiên quanh `today` để gặp đủ thứ Hai, mùng 1 và ngày thường.
  static let days = (-10...10).map { today.adding(days: $0) }
  static let pool = ["push", "pull", "legs"]

  static func pick(_ r: inout SplitMix64, _ n: Int) -> Int { Int(r.next(below: UInt64(n))) }
  static func chance(_ r: inout SplitMix64, _ p: Int) -> Bool { pick(&r, 100) < p }
  static func session(_ r: inout SplitMix64) -> S {
    let id = pool[pick(&r, pool.count)]
    return S(templateId: id, name: id.capitalized, minutes: 30 + 5 * pick(&r, 10))
  }

  static func input(_ r: inout SplitMix64) -> DailyPlan.Input {
    let date = days[pick(&r, days.count)]
    let dayRoll = pick(&r, 10)
    let today: DailyPlan.Day =
      dayRoll < 6 ? .planned((0..<(1 + pick(&r, 3))).map { _ in session(&r) }) : dayRoll < 8 ? .rest : .empty
    let done: [String?] = (0..<pick(&r, 3)).map { _ in chance(&r, 25) ? nil : pool[pick(&r, pool.count)] }
    let signals: [DailyPlan.Signal] = (0..<pick(&r, 4)).map { _ in
      switch pick(&r, 3) {
      case 0: .shortSleep(minutes: 200 + pick(&r, 200), target: 480)
      case 1: .lowHRV(percentBelow: 5 + pick(&r, 30))
      default: .highRestingHR(bpmAbove: 2 + pick(&r, 10))
      }
    }
    let recovery: DailyPlan.Recovery? =
      chance(&r, 60)
      ? DailyPlan.Recovery(
        date: chance(&r, 75) ? date : date.adding(days: -1 - pick(&r, 3)),
        level: [.low, .normal, .high][pick(&r, 3)], confident: chance(&r, 70), signals: signals)
      : nil
    let canReschedule = chance(&r, 60)
    let paused = chance(&r, 15)
    return DailyPlan.Input(
      date: date, loaded: chance(&r, 92), inProgress: chance(&r, 10) ? session(&r) : nil,
      hasSchedule: chance(&r, 85), today: today, doneToday: done,
      daysOff: [0, 0, 1, 2, 3, 5, 7, 12, 27, 28, 40][pick(&r, 11)], recovery: recovery,
      proteinLeftG: chance(&r, 70) ? pick(&r, 60) : nil,
      next: chance(&r, 70) ? DailyPlan.Upcoming(date: date.adding(days: 1 + pick(&r, 6)), session: session(&r)) : nil,
      canReschedule: canReschedule,
      postponeTo: chance(&r, 70) ? date.adding(days: 1 + pick(&r, 5)) : nil,
      pausedUntil: paused ? date.adding(days: 1 + pick(&r, 10)) : nil,
      missedYesterday: chance(&r, 30), pauseEndedToday: !paused && chance(&r, 12),
      makeUp: chance(&r, 30) ? DailyPlan.MakeUp(from: date.adding(days: -1), session: session(&r)) : nil,
      ill: chance(&r, 12))
  }

  @Test(arguments: Array(UInt64(1)...60))
  func decisionsFollowTheApprovedRules(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    for step in 0..<300 {
      let i = Self.input(&r)
      let out = DailyPlan.decide(i)
      let at = "seed \(seed) bước \(step): \(out.action) / \(out.reason) / \(out.alternatives)"
      #expect(DailyPlan.decide(i) == out, "tất định: \(at)")

      // P1
      if !i.loaded {
        #expect(out.action == .loading && out.alternatives.isEmpty && out.reason == .none, "P1: \(at)")
        continue
      }
      #expect(out.action != .loading, "P1: \(at)")
      // P2
      if let s = i.inProgress {
        #expect(out.action == .resume(s), "P2: \(at)")
        continue
      }
      // P3
      #expect(out.alternatives.count <= DailyPlan.maxAlternatives, "P3: \(at)")
      #expect(Set(out.alternatives).count == out.alternatives.count, "P3 trùng: \(at)")

      // P14 — ốm: không gợi tập ở đâu cả.
      let trained = !i.doneToday.isEmpty
      if i.ill, i.hasSchedule {
        if !trained { #expect(out.action == .recovery && out.reason == .ill, "P14 ốm → hồi phục: \(at)") }
        #expect(out.action.session == nil && out.reason != .makeUp(from: i.makeUp?.from ?? i.date), "P14 không tập: \(at)")
        if case .nextSession = out.action { Issue.record("P14: \(at)") }
        continue
      }
      #expect(out.reason != .ill, "P14 lý do ốm không có căn cứ: \(at)")
      // P4
      let left: [S] = if case .planned(let ss) = i.today { DailyPlan.remaining(ss, done: i.doneToday) } else { [] }
      switch out.action {
      case .start(let s) where out.reason == .makeUp(from: i.makeUp?.from ?? i.date):
        #expect(left.isEmpty && s == i.makeUp?.session, "P13: \(at)")
      case .start(let s), .comeback(let s):
        #expect(i.hasSchedule && s == left.first, "P4: buổi \(s.templateId) không phải buổi đầu còn lại: \(at)")
      default:
        if i.hasSchedule { #expect(left.isEmpty, "P4: còn buổi trong lịch mà không gợi: \(at)") }
      }
      if !i.hasSchedule {
        if let back = i.pausedUntil {
          #expect(out.action == (trained ? .progress : .recovery), "luật 2 tạm nghỉ: \(at)")
          #expect(out.reason == (trained ? .trainedToday : .paused(until: back)), "luật 2 tạm nghỉ: \(at)")
        } else {
          #expect(out.action == .setUpWeek && out.reason == .noSchedule, "luật 2: \(at)")
        }
      }

      // P5 — lý do chỉ dựng từ số liệu có thật.
      switch out.reason {
      case .returning(let d):
        #expect(d == i.daysOff && d >= DailyPlan.comebackDays && !trained, "P5 quay lại: \(at)")
        if case .comeback = out.action {} else { Issue.record("P5: lý do quay lại mà không phải hành động quay lại: \(at)") }
      case .proteinLeft(let g):
        #expect(g == i.proteinLeftG && g >= DailyPlan.proteinNudgeG && trained, "P5 đạm: \(at)")
      case .lowRecovery(let sig):
        // ↳ P6
        #expect(i.recovery?.suggestsLighter(today: i.date) == true && sig == i.recovery?.signals, "P6: \(at)")
        #expect((i.recovery?.signals.count ?? 0) >= DailyPlan.Recovery.minSignals && i.recovery?.date == i.date, "P6: \(at)")
      case .paused(let until):
        #expect(until == i.pausedUntil && !trained, "P5 tạm nghỉ: \(at)")
      case .nextOn(let d):
        #expect(d == i.next?.date && out.action == .nextSession(date: d, session: i.next!.session), "P5 buổi kế: \(at)")
      case .trainedToday, .anotherSession:
        #expect(trained, "P5 đã tập: \(at)")
      case .planned:
        #expect(!trained && !i.missedYesterday && !i.pauseEndedToday, "P5: \(at)")
      case .freshStart(let mark, let d):
        // ↳ P12
        #expect(d == i.daysOff && !trained && mark == DailyPlan.landmark(i.date, pauseEnded: i.pauseEndedToday), "P12 mốc: \(at)")
        #expect(mark == .pauseEnded || d >= DailyPlan.freshStartDays, "P12 nghỉ đủ lâu: \(at)")
        if mark == .pauseEnded { #expect(i.pauseEndedToday, "P12: \(at)") }
      case .missedOnce:
        #expect(i.missedYesterday && !trained && i.daysOff < DailyPlan.comebackDays, "P5 lỡ một lần: \(at)")
        if case .start = out.action {} else { Issue.record("P5: lỡ một lần mà không phải bắt đầu buổi: \(at)") }
      case .makeUp(let from):
        // ↳ P13
        #expect(i.today == .empty && !trained && i.pausedUntil == nil && from == i.makeUp?.from, "P13: \(at)")
        #expect(out.alternatives == [.keepPlan], "P13 phương án: \(at)")
      case .restDay:
        #expect(i.today == .rest && !trained, "P5 ngày nghỉ: \(at)")
      case .ill:
        #expect(i.ill && !trained, "P14: \(at)")
      case .none, .noSchedule:
        break
      }
      // ↳ P6: "nhẹ hơn" ngoài quay lại chỉ đi với phục hồi thấp đủ chắc.
      if out.alternatives.contains(.lighter) {
        let comebackAsBefore: Bool
        if case .comeback = out.action { comebackAsBefore = DailyPlan.comebackStep(daysOff: i.daysOff) == .asBefore } else { comebackAsBefore = false }
        #expect(comebackAsBefore || i.recovery?.suggestsLighter(today: i.date) == true, "P6: gợi nhẹ hơn không có căn cứ: \(at)")
      }
      if out.alternatives.contains(.fullSession) {
        #expect(out.action.session != nil && DailyPlan.comebackStep(daysOff: i.daysOff) != .asBefore, "P9: \(at)")
      }
      // ↳ P7
      for alt in out.alternatives {
        switch alt {
        case .postpone(let to): #expect(i.canReschedule && to == i.postponeTo, "P7: \(at)")
        case .makeRest: #expect(i.canReschedule, "P7: \(at)")
        default: break
        }
      }
      // ↳ P11 (29/11): thứ tự ưu tiên trong luật 3 — quay lại, rồi phục hồi thấp, rồi "đừng lỡ hai lần".
      if i.hasSchedule, !left.isEmpty, !trained {
        let mark = DailyPlan.landmark(i.date, pauseEnded: i.pauseEndedToday)
        if i.daysOff >= DailyPlan.comebackDays {
          let fresh = mark.map { $0 == .pauseEnded || i.daysOff >= DailyPlan.freshStartDays } ?? false
          #expect(out.reason == (fresh ? .freshStart(mark!, daysOff: i.daysOff) : .returning(daysOff: i.daysOff)), "P11/P12 quay lại thắng: \(at)")
          #expect(out.reason.returningDays == i.daysOff, "P12: bước quay lại giữ số ngày: \(at)")
        } else if i.recovery?.suggestsLighter(today: i.date) == true {
          if case .lowRecovery = out.reason {} else { Issue.record("P11 phục hồi thấp thắng: \(at)") }
        } else if i.pauseEndedToday {
          #expect(out.reason == .freshStart(.pauseEnded, daysOff: i.daysOff), "P12 hết tạm nghỉ: \(at)")
        } else {
          #expect(out.reason == (i.missedYesterday ? .missedOnce : .planned), "P11 lỡ một lần: \(at)")
        }
      }
      // ↳ P13 đủ thì có
      if i.hasSchedule, i.today == .empty, !trained, i.pausedUntil == nil, let m = i.makeUp {
        #expect(out.action == .start(m.session) && out.reason == .makeUp(from: m.from), "P13 im lặng: \(at)")
      }
      if out.alternatives.contains(.keepPlan) {
        if case .makeUp = out.reason {} else { Issue.record("P13: giữ lịch mà không có buổi bù: \(at)") }
      }
      // ↳ P8
      if i.hasSchedule, left.isEmpty, !trained, let back = i.pausedUntil {
        #expect(out.action == .recovery && out.reason == .paused(until: back), "P8: \(at)")
      }
    }
  }

  @Test func comebackStepNeverGoesDown() {
    var prev = DailyPlan.ComebackStep.asBefore
    func rank(_ s: DailyPlan.ComebackStep) -> Int { s == .asBefore ? 0 : s == .lighter ? 1 : 2 }
    for d in 0...400 {
      let s = DailyPlan.comebackStep(daysOff: d)
      // ↳ P9
      #expect(rank(s) >= rank(prev), "P9: \(d) ngày → \(s) sau \(prev)")
      #expect(
        (d >= DailyPlan.shortFromDays) == (s == .short) && (d >= DailyPlan.lighterFromDays) == (s != .asBefore),
        "P9: ngưỡng 7 / 28 sai ở \(d) ngày → \(s)")
      prev = s
    }
  }

  @Test(arguments: Array(UInt64(1)...200))
  func remainingPaysEachLoggedSessionOnce(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    let planned = (0..<Self.pick(&r, 5)).map { _ in Self.session(&r) }
    let done: [String?] = (0..<Self.pick(&r, 5)).map { _ in Self.chance(&r, 30) ? nil : Self.pool[Self.pick(&r, 3)] }
    let left = DailyPlan.remaining(planned, done: done)
    // ↳ P10: dãy con của lịch, đúng thứ tự.
    var it = planned.makeIterator()
    #expect(left.allSatisfy { l in while let p = it.next() { if p == l { return true } }; return false }, "P10 thứ tự")
    // ↳ P10: mỗi template, số buổi được trả = min(số trong lịch, số đã ghi theo mẫu ấy); buổi tự do không trả.
    for id in Self.pool {
      let inPlan = planned.filter { $0.templateId == id }.count
      let logged = done.filter { $0 == id }.count
      #expect(left.filter { $0.templateId == id }.count == inPlan - min(inPlan, logged), "P10 \(id)")
    }
    #expect(DailyPlan.remaining(planned, done: done.map { _ in nil }) == planned, "P10: buổi tự do không trả")
  }
}
