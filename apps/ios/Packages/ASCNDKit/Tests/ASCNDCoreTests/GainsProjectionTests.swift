@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// Mô phỏng hành trình Gains (29/11, lõi thuần; giao diện chờ Kiệt duyệt mock bản 2).
///
/// - **J1 — không có thì không hiện:** chưa có lịch, dưới 2 tuần dữ liệu, hay nhịp về 0 → `nil`.
/// - **J2 — khớp Gains thật:** `remaining` = mốc − `KoaGains.compute` hôm nay; tuần 0 của đường cong là Gains hôm nay.
/// - **J3 — đường cong không đi xuống** (Gains không bao giờ bị trừ, 21/10) và cắt mốc đúng ở `weeks`.
/// - **J4 — mốc:** hạng kế tiếp, hay bậc kế tiếp khi hạng quá `rankHorizonWeeks`; luôn cao hơn Gains hôm nay.
/// - **J5 — "+1 buổi":** chỉ có khi sớm hơn ít nhất `minWeeksSaved` tuần, và cũng cắt mốc. (Không đòi đường cong
///   thêm buổi luôn cao hơn từng tuần: luật 6 ngày liền có thể đẩy một buổi trong lịch sang ngày ngoài lịch.)
@Suite struct GainsProjectionTests {
  static let today = LocalDate("2026-11-29")!  // chủ nhật
  /// T2 / T4 / T6 tập, T7 / CN nghỉ.
  static let mwf = KoaGains.Week(planned: [0, 2, 4], rest: [5, 6])

  static func history(weeks: Int, weekdays: [Int], until: LocalDate = today) -> [KoaGains.Day] {
    let start = until.weekStart.adding(days: -7 * (weeks - 1))
    return (0..<(7 * weeks)).map { start.adding(days: $0) }.filter { weekdays.contains($0.mondayIndex) && $0 <= until }
      .map { KoaGains.Day(date: $0, personalRecord: false) }
  }

  @Test func nothingToShowWithoutAPlanOrEnoughData() {
    let days = Self.history(weeks: 4, weekdays: [0, 2, 4])
    #expect(GainsProjection.project(days, week: .none, today: Self.today) == nil, "chưa có lịch")
    #expect(GainsProjection.project(Self.history(weeks: 1, weekdays: [0, 2, 4]), week: Self.mwf, today: Self.today) == nil, "1 tuần")
    #expect(GainsProjection.project([], week: Self.mwf, today: Self.today) == nil)
    // tập đều từ lâu nhưng 4 tuần nay chỉ 1 buổi → nhịp làm tròn về 0
    let old = Self.history(weeks: 4, weekdays: [0, 2, 4], until: Self.today.adding(days: -40))
      + [KoaGains.Day(date: Self.today.adding(days: -3), personalRecord: false)]
    #expect(GainsProjection.project(old, week: Self.mwf, today: Self.today) == nil)
  }

  @Test func threeSessionsAWeekMatchesTheWeeklyReference() throws {
    let days = Self.history(weeks: 4, weekdays: [0, 2, 4])
    let p = try #require(GainsProjection.project(days, week: Self.mwf, today: Self.today))
    let now = KoaGains.compute(days, week: Self.mwf, today: Self.today).points
    #expect(p.pace == 3)
    #expect(p.goal == .rank(KoaGains.rank(now) + 1) || { if case .tier = p.goal { true } else { false } }())
    // giữ nhịp đủ lịch: mỗi tuần đúng `weeklyReference` (3 × 10 + 15 + 2 × 3)
    #expect(zip(p.curve, p.curve.dropFirst()).allSatisfy { $1 - $0 == KoaGains.weeklyReference }, "\(p.curve)")
    #expect(p.weeks == (p.remaining + KoaGains.weeklyReference - 1) / KoaGains.weeklyReference)
  }

  @Test(arguments: Array(UInt64(1)...40))
  func projectionsFollowTheRules(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    var shown = 0
    for step in 0..<25 {
      let planned = Set((0..<7).filter { _ in r.next(below: 100) < 45 })
      let rest = Set((0..<7).filter { !planned.contains($0) && r.next(below: 100) < 50 })
      let week = KoaGains.Week(planned: planned, rest: rest)
      let span = 5 + Int(r.next(below: 200))
      let p = Int(r.next(below: 90))
      let days = (0..<span).map { Self.today.adding(days: -$0) }.filter { _ in Int(r.next(below: 100)) < p }
        .map { KoaGains.Day(date: $0, personalRecord: r.next(below: 10) == 0, kind: r.next(below: 8) == 0 ? .walk : .heavy) }
      let at = "seed \(seed) bước \(step): lịch \(planned.sorted()) / \(days.count) ngày"
      guard let out = GainsProjection.project(days, week: week, today: Self.today) else {
        // J1: thiếu lịch / dữ liệu thì im lặng là đúng; đủ thì chỉ im khi mốc quá tầm hay nhịp về 0
        continue
      }
      shown += 1
      #expect(!planned.isEmpty, "J1: \(at)")
      let first = days.map(\.date).min()!
      #expect(Self.today.daysSinceEpoch - first.daysSinceEpoch + 1 >= GainsProjection.minDataDays, "J1: \(at)")
      // J2
      let now = KoaGains.compute(days, week: week, today: Self.today).points
      #expect(out.remaining == out.target - now && out.curve.first == now, "J2: \(at)")
      // J3
      #expect(zip(out.curve, out.curve.dropFirst()).allSatisfy { $0 <= $1 }, "J3 đi xuống: \(at)")
      #expect(out.curve.count == out.weeks + 1 && out.curve.last! >= out.target, "J3 cắt mốc: \(at)")
      #expect(out.curve.dropLast().allSatisfy { $0 < out.target }, "J3 cắt sớm hơn: \(at)")
      // J4
      #expect(out.target > now, "J4: \(at)")
      switch out.goal {
      case .rank(let rank):
        #expect(rank == KoaGains.rank(now) + 1 && out.target == KoaGains.thresholds[rank], "J4 hạng: \(at)")
      case .tier(let rank, let tier):
        let t = KoaGains.tier(now)
        #expect(rank == t.next.rank && tier == t.next.tier && out.target == t.ceiling, "J4 bậc: \(at)")
      }
      // J5
      if let faster = out.weeksWithOneMore {
        #expect(out.weeks - faster >= GainsProjection.minWeeksSaved, "J5: \(at)")
        #expect(out.curveWithOneMore.count == faster + 1 && out.curveWithOneMore.last! >= out.target, "J5 cắt: \(at)")
      }
    }
    #expect(shown > 0, "seed \(seed): không đầu vào nào ra dự đoán")
  }

  @Test func simulatedWeeksNeverTrainMoreThanSixDaysInARow() {
    let week = KoaGains.Week(planned: Set(0..<7), rest: [])
    let days = Self.history(weeks: 4, weekdays: Array(0..<6))
    var all = days
    _ = GainsProjection.simulate(days, week: week, today: Self.today, perWeek: 7, until: 5000) { all.append($0) }
    #expect(all.count > days.count + 20)
    let longest = all.map { KoaGains.activeStreak(all, through: $0.date) }.max() ?? 0
    #expect(longest <= KoaGains.maxActiveStreak)
  }
}
