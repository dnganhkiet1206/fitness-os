@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// Chế độ bóng (E2, 30/11). S1: chỉ nhìn quá khứ. S2: nằm trong (0, 1). S3 [Mô phỏng]: trên người dùng mô phỏng, mô hình
/// có tốt hơn "cứ theo lịch" không — số đo ghi vào sổ, chặn lỏng để không ai lặng lẽ làm hỏng.
@Suite struct KoaShadowTests {
  static let today = LocalDate("2026-11-30")!
  static let mwf = KoaGains.Week(planned: [0, 2, 4], rest: [5, 6])

  @Test func predictionsOnlyLookAtThePast() {
    let d = LocalDate("2026-11-18")!
    let past: Set<LocalDate> = [d.adding(days: -7), d.adding(days: -14)]
    let a = KoaShadow.probability(on: d, trained: past, week: Self.mwf)
    let b = KoaShadow.probability(on: d, trained: past.union([d, d.adding(days: 1), d.adding(days: 30)]), week: Self.mwf)
    #expect(a == b, "biết trước tương lai")
    #expect(a > 0 && a < 1)
  }

  @Test func aRegularWeekdayIsPredictedHigherThanASkippedOne() {
    // 8 tuần: luôn tập T2, không bao giờ tập T4 (cả hai đều có lịch)
    let mon = LocalDate("2026-11-30")!
    let trained = Set((1...8).map { mon.adding(days: -7 * $0) })
    let pMon = KoaShadow.probability(on: mon, trained: trained, week: Self.mwf)
    let pWed = KoaShadow.probability(on: mon.adding(days: 2), trained: trained, week: Self.mwf)
    #expect(pMon > 0.7 && pWed < 0.3, "\(pMon) / \(pWed)")
  }

  @Test func slippingLowersTheOdds() {
    let mon = LocalDate("2026-11-30")!
    // tập mỗi thứ Hai 6 tuần, rồi bỏ 3 tuần (khoảng nghỉ 21 ngày ≫ nhịp 7 ngày) → đang trượt
    let slipping = Set((3...8).map { mon.adding(days: -7 * $0) })
    let onRhythm = slipping.union([mon.adding(days: -7), mon.adding(days: -14)])
    #expect(KoaShadow.probability(on: mon, trained: slipping, week: Self.mwf) < KoaShadow.probability(on: mon, trained: onRhythm, week: Self.mwf))
  }

  @Test func slippingHalvesTheOddsWhenNothingElseDiffers() {
    // Cùng số buổi theo từng thứ và theo nhóm có lịch; chỉ khác buổi T4 / T6 nằm ở tuần trước (đang đều) hay 5 tuần
    // trước (khoảng nghỉ 28 ngày ≫ nhịp 7 ngày → đang trượt).
    let mon = LocalDate("2026-11-30")!
    let oldMondays = Set((4...8).map { mon.adding(days: -7 * $0) })
    let recent = oldMondays.union([mon.adding(days: -5), mon.adding(days: -3)])
    let stale = oldMondays.union([mon.adding(days: -33), mon.adding(days: -31)])
    let a = KoaShadow.probability(on: mon, trained: recent, week: Self.mwf)
    let b = KoaShadow.probability(on: mon, trained: stale, week: Self.mwf)
    #expect(abs(b - a * KoaShadow.slipFactor) < 1e-9, "\(a) / \(b)")
  }

  @Test func simulatedUsersScore() {
    var lines: [String] = []
    var trust = 0, worse = 0, total = 0
    var chaoticBetter = 0
    for p in SyntheticUsers.all {
      for seed in UInt64(1)...40 {
        let h = SyntheticUsers.history(p, seed: seed, today: Self.today)
        let trained = Set(h.days.filter { $0.kind.active }.map(\.date))
        let s = KoaShadow.backtest(trained: trained, week: h.week, from: Self.today.adding(days: -60), to: Self.today)
        #expect(s.days == 60 && s.model >= 0 && s.model <= 1)
        total += 1
        if s.earnsTrust { trust += 1 }
        if s.model > s.naive { worse += 1 }
        if p.name == "chaotic", s.model < s.naive { chaoticBetter += 1 }
        // người tập đều: "theo lịch" đã gần tối ưu; mô hình không được kém quá xa, và không được tự cho mình đủ tin
        if p.name == "steady" || p.name == "null" {
          #expect(s.model <= s.naive + 0.03, "\(p.name) seed \(seed): \(s)")
        }
        if seed == 1 {
          lines.append("\(p.name): Brier \(String(format: "%.3f", s.model)) vs theo lịch \(String(format: "%.3f", s.naive)), đúng \(Int(s.accuracy * 100)) %")
        }
      }
    }
    print("[Mô phỏng] KoaShadow: \(lines.joined(separator: " · ")); đủ tin \(trust)/\(total); tệ hơn theo lịch \(worse)/\(total)")
    // 30/11: người lịch đảo lộn (chaotic) là nơi mô hình có giá trị — phải thắng "theo lịch" gần như mọi lần.
    #expect(chaoticBetter >= 36, "chaotic: mô hình chỉ thắng \(chaoticBetter)/40")
  }
}
