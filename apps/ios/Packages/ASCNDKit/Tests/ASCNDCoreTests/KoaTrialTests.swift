@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// E1 (30/11): thí nghiệm có chủ đích. T1 lịch cân bằng + tất định. T2 chưa hết kỳ thì không kết luận. T3 làm sai lịch
/// nhiều thì không kết luận. T4 [Mô phỏng] sức mạnh và dương tính giả theo độ dài thí nghiệm — số đo ghi vào sổ.
@Suite struct KoaTrialTests {
  static let start = LocalDate("2026-11-02")!

  @Test func schedulesAreBalancedAndDeterministic() {
    for seed in UInt64(1)...200 {
      let p = KoaTrial.plan(.proteinReadiness, start: Self.start, seed: seed)
      #expect(p.schedule.count == KoaTrial.defaultDays && p.schedule.filter { $0 }.count == KoaTrial.defaultDays / 2, "seed \(seed)")
      for k in stride(from: 0, to: KoaTrial.defaultDays, by: 2) { #expect(p.schedule[k] != p.schedule[k + 1], "khối \(k)") }
      #expect(p == KoaTrial.plan(.proteinReadiness, start: Self.start, seed: seed))
    }
    let distinct = Set((UInt64(1)...50).map { KoaTrial.plan(.proteinReadiness, start: Self.start, seed: $0).schedule })
    #expect(distinct.count > 20, "lịch không đủ ngẫu nhiên: \(distinct.count)")
  }

  @Test func noVerdictBeforeTheLastOutcomeArrives() {
    let p = KoaTrial.plan(.proteinReadiness, start: Self.start, days: 14, seed: 1)
    #expect(KoaTrial.verdict(p, did: [:], outcomes: [:], today: Self.start.adding(days: 5)) == .running(day: 5))
    #expect(KoaTrial.verdict(p, did: [:], outcomes: [:], today: p.end) == .running(day: 14))
  }

  @Test func poorAdherenceGivesNoConclusion() {
    let p = KoaTrial.plan(.proteinReadiness, start: Self.start, days: 14, seed: 1)
    var did: [LocalDate: Bool] = [:], y: [LocalDate: Double] = [:]
    for i in 0..<14 {
      let d = Self.start.adding(days: i)
      did[d] = i < 7 ? p.schedule[i] : !p.schedule[i]  // nửa sau làm ngược lịch
      y[d.adding(days: 1)] = (did[d]! ? 80 : 60)
    }
    #expect(KoaTrial.verdict(p, did: did, outcomes: y, today: p.end.adding(days: 1)) == .notEnough(adherence: 0.5))
  }

  /// E3 (04/12): missing days are missing, not "did not follow" — and too few days with data gives no verdict.
  @Test func missingDaysAreNotNonAdherence() {
    let p = KoaTrial.plan(.proteinReadiness, start: Self.start, days: 14, seed: 1)
    var did: [LocalDate: Bool] = [:], y: [LocalDate: Double] = [:]
    for i in 0..<14 where i != 3 && i != 9 {  // two days with no data at all
      let d = Self.start.adding(days: i)
      did[d] = p.schedule[i]
      y[d.adding(days: 1)] = did[d]! ? 80 + Double(i % 3) : 60 + Double(i % 3)
    }
    let v = KoaTrial.verdict(p, did: did, outcomes: y, today: p.end.adding(days: 1))
    if case .effect = v {} else { Issue.record("12/14 days with data, all followed: expected an effect, got \(v)") }
    // only 6 of 14 days with data → coverage too low → no conclusion even though every known day followed
    var few: [LocalDate: Bool] = [:]
    for i in 0..<6 { few[Self.start.adding(days: i)] = p.schedule[i] }
    #expect(KoaTrial.verdict(p, did: few, outcomes: y, today: p.end.adding(days: 1)) == .notEnough(adherence: 1))
  }

  /// D8: the app may not invite new trials until the owner re-approves Koa Lab.
  @Test func invitationIsOff() {
    #expect(!KoaTrial.offerEnabled)
  }

  /// M8 safe suppression: a trial already running when the daily check-in was hidden gets few or no answers. Whatever
  /// the outcomes look like, it must never conclude "effect" (no claim without enough known days).
  @Test func suppressedTrialNeverClaimsAnEffect() {
    let p = KoaTrial.plan(.proteinReadiness, start: Self.start, days: 14, seed: 7)
    var y: [LocalDate: Double] = [:]
    for i in 0..<15 { y[Self.start.adding(days: i)] = i % 2 == 0 ? 90 : 50 }
    for answered in 0..<10 {  // check-in hidden after `answered` days (< 70 % of 14)
      var did: [LocalDate: Bool] = [:]
      for i in 0..<answered { did[Self.start.adding(days: i)] = p.schedule[i] }
      let v = KoaTrial.verdict(p, did: did, outcomes: y, today: p.end.adding(days: 1))
      if case .effect = v { Issue.record("\(answered) answers → \(v)") }
    }
  }

  /// Một người mô phỏng làm đúng lịch với xác suất `adherence`, kết quả hôm sau = 65·(1 + nhiễu)·(1 + hiệu ứng nếu A).
  static func simulate(effect: Double, days: Int, seed: UInt64, noise: Double = 0.08, adherence: Double = 0.85) -> KoaTrial.Verdict {
    var r = SplitMix64(seed: seed)
    func u() -> Double { Double(r.next() >> 11) / Double(1 << 53) }
    let p = KoaTrial.plan(.proteinReadiness, start: Self.start, days: days, seed: seed)
    var did: [LocalDate: Bool] = [:], y: [LocalDate: Double] = [:]
    for (i, a) in p.schedule.enumerated() {
      let d = Self.start.adding(days: i)
      let actual = u() < adherence ? a : !a
      did[d] = actual
      let g = (u() + u() + u() + u() - 2) * 1.7320508
      y[d.adding(days: 1)] = 65 * (1 + noise * g) * (actual ? 1 + effect : 1)
    }
    return KoaTrial.verdict(p, did: did, outcomes: y, today: p.end.adding(days: 1))
  }

  @Test func simulatedPowerAndFalsePositives() {
    func rate(_ effect: Double, _ days: Int) -> Int {
      (UInt64(1)...200).filter { if case .effect = Self.simulate(effect: effect, days: days, seed: $0) { true } else { false } }.count
    }
    let fp14 = rate(0, 14), fp28 = rate(0, 28)
    let p6x14 = rate(0.06, 14), p6x28 = rate(0.06, 28), p10x14 = rate(0.10, 14), p10x28 = rate(0.10, 28)
    print("[Mô phỏng] KoaTrial /200 — dương tính giả: 14 ngày \(fp14), 28 ngày \(fp28) · hiệu ứng 6 %: 14 ngày \(p6x14), 28 ngày \(p6x28) · hiệu ứng 10 %: 14 ngày \(p10x14), 28 ngày \(p10x28)")
    // 30/11 đo được: 11 / 10 · 38 / 64 · 77 / ?. Nhiễu 8 %/ngày làm thí nghiệm 2 tuần chỉ bắt chắc hiệu ứng lớn — kết
    // quả hay gặp nhất là "chưa thấy khác biệt rõ", và giao diện phải nói điều đó cho tử tế. Chặn để không trôi.
    #expect(fp14 <= 20 && fp28 <= 20, "dương tính giả > 10 %")
    #expect(p6x28 > p6x14 && p10x28 > p10x14, "thí nghiệm dài hơn mà không mạnh hơn")
    #expect(p10x14 >= 60, "hiệu ứng 10 %, 14 ngày: độ nhạy dưới 30 %")
  }
}
