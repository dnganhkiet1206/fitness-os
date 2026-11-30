@testable import ASCNDCore
import ASCNDTestSupport
import Testing

/// Phòng thí nghiệm của Koa (29/11, lõi thuần; giao diện chờ Kiệt duyệt mock bản 2).
///
/// - **L1 — chỉ nói khi đủ chắc:** có phát hiện ⇒ mỗi nhóm ≥ 5 ngày trong 28 ngày, |chênh trung vị| ≥ 3%, Mann–Whitney
///   |z| ≥ `minZ`, cặp không bị ẩn.
/// - **L2 — số thật:** số ngày và % khớp đếm lại từ đầu vào (chỉ ngày trong cửa sổ, mỗi ngày một lần).
/// - **L3 — một dòng:** phát hiện trái kỳ vọng (E3) được chọn trước; trong cùng nhóm, chênh nhiều nhất.
/// - **L4 — đủ thì nói:** có cặp đủ điều kiện ⇒ có phát hiện.
@Suite struct KoaLabTests {
  static let today = LocalDate("2026-11-29")!

  static func days(_ with: [Double], _ without: [Double]) -> [KoaLab.Sample] {
    with.enumerated().map { KoaLab.Sample(date: today.adding(days: -1 - $0.offset), condition: true, outcome: $0.element) }
      + without.enumerated().map {
        KoaLab.Sample(date: today.adding(days: -1 - with.count - $0.offset), condition: false, outcome: $0.element)
      }
  }

  @Test func theMockExample() throws {
    // 7 đêm ngủ sớm, 6 đêm ngủ muộn; khối lượng hôm sau: trung vị 5400 so với 5000 → +8%
    let data: [KoaLab.Pair: [KoaLab.Sample]] = [
      .earlySleepVolume: Self.days([5400, 5300, 5500, 5400, 5600, 5200, 5400], [5000, 4900, 5100, 5000, 4800, 5200])
    ]
    let f = try #require(KoaLab.finding(data, today: Self.today))
    #expect(f == .init(pair: .earlySleepVolume, daysWith: 7, daysWithout: 6, percent: 8))
    // ẩn 28 ngày, rồi nói lại
    #expect(KoaLab.finding(data, today: Self.today, hidden: [.earlySleepVolume: Self.today.adding(days: -27)]) == nil)
    #expect(KoaLab.finding(data, today: Self.today, hidden: [.earlySleepVolume: Self.today.adding(days: -28)]) == f)
  }

  @Test func staysQuietWhenNotSure() {
    // 4 ngày một bên → chưa đủ
    #expect(KoaLab.finding([.proteinReadiness: Self.days([80, 82, 85, 81], [70, 71, 72, 73, 74])], today: Self.today) == nil)
    // chênh 2% → không nói
    #expect(KoaLab.finding([.proteinReadiness: Self.days([102, 102, 102, 102, 102], [100, 100, 100, 100, 100])], today: Self.today) == nil)
    // ngày ngoài cửa sổ không tính
    let old = Self.days([90, 90, 90, 90, 90], [60, 60, 60, 60, 60]).map {
      KoaLab.Sample(date: $0.date.adding(days: -30), condition: $0.condition, outcome: $0.outcome)
    }
    #expect(KoaLab.finding([.restWalkHRV: old], today: Self.today) == nil)
    #expect(KoaLab.finding([:], today: Self.today) == nil)
  }

  @Test func pairsConditionsWithTheNextDay() {
    let d = Self.today.adding(days: -3)
    let s = KoaLab.samples(conditions: [d: true, d.adding(days: 1): false], outcomes: [d.adding(days: 1): 50, d: 10])
    #expect(s == [KoaLab.Sample(date: d, condition: true, outcome: 50)], "ngày thiếu kết quả hôm sau không vào nhóm nào")
  }

  @Test func aSurprisingFindingBeatsABiggerExpectedOne() throws {
    // ngủ sớm → tập nhiều hơn 20 % (ai cũng đoán), đủ đạm → sẵn sàng THẤP hơn 8 % (không ai đoán)
    let sleep = Self.days([120, 121, 122, 119, 120, 123], [100, 99, 101, 100, 98, 102])
    let protein = Self.days([60, 61, 59, 60, 62, 60], [65, 66, 64, 65, 67, 65])
    let f = try #require(KoaLab.finding([.earlySleepVolume: sleep, .proteinReadiness: protein], today: Self.today))
    #expect(f.pair == .proteinReadiness && f.percent < 0 && KoaLab.surprising(f))
    // chỉ còn phát hiện cùng chiều thì vẫn nói
    #expect(KoaLab.finding([.earlySleepVolume: sleep], today: Self.today)?.pair == .earlySleepVolume)
  }

  @Test func mannWhitneyMatchesAHandComputedValue() {
    // U = 0, trung bình 12,5, phương sai 5·5·11/12 → z = −12,5 / 4,787 ≈ −2,611
    #expect(abs(KoaLab.mannWhitneyZ([1, 2, 3, 4, 5], [6, 7, 8, 9, 10]) + 2.611) < 0.001)
    #expect(abs(KoaLab.mannWhitneyZ([6, 7, 8, 9, 10], [1, 2, 3, 4, 5]) - 2.611) < 0.001)
    #expect(KoaLab.mannWhitneyZ([3, 3, 3], [3, 3, 3]) == 0, "toàn hạng trùng: không có chênh")
  }

  @Test func medianOfEvenAndOdd() {
    #expect(KoaLab.median([3, 1, 2]) == 2)
    #expect(KoaLab.median([4, 1, 3, 2]) == 2.5)
  }

  @Test(arguments: Array(UInt64(1)...60))
  func findingsFollowTheRules(seed: UInt64) {
    var r = SplitMix64(seed: seed)
    var shown = 0
    for step in 0..<200 {
      var data: [KoaLab.Pair: [KoaLab.Sample]] = [:]
      for pair in KoaLab.Pair.allCases where r.next(below: 10) < 8 {
        let n = Int(r.next(below: 40))
        let lift = Double(Int(r.next(below: 30)) - 10) / 100
        data[pair] = (0..<n).map { _ in
          let c = r.next(below: 2) == 0
          let v = 100 + Double(r.next(below: 20)) + (c ? 100 * lift : 0)
          return KoaLab.Sample(date: Self.today.adding(days: -Int(r.next(below: 40))), condition: c, outcome: v)
        }
      }
      var hidden: [KoaLab.Pair: LocalDate] = [:]
      for pair in KoaLab.Pair.allCases where r.next(below: 10) == 0 { hidden[pair] = Self.today.adding(days: -Int(r.next(below: 40))) }
      let out = KoaLab.finding(data, today: Self.today, hidden: hidden)
      let at = "seed \(seed) bước \(step): \(String(describing: out))"

      // đếm lại từ đầu, độc lập
      func recount(_ pair: KoaLab.Pair) -> KoaLab.Finding? {
        if let h = hidden[pair], Self.today.daysSinceEpoch - h.daysSinceEpoch < KoaLab.hideDays { return nil }
        var last: [LocalDate: KoaLab.Sample] = [:]
        for s in data[pair] ?? [] where s.date >= Self.today.adding(days: -KoaLab.windowDays) && s.date < Self.today { last[s.date] = s }
        let w = last.values.filter(\.condition).map(\.outcome), o = last.values.filter { !$0.condition }.map(\.outcome)
        guard w.count >= 5, o.count >= 5 else { return nil }
        let p = Int(((KoaLab.median(w) - KoaLab.median(o)) / KoaLab.median(o) * 100).rounded())
        guard abs(KoaLab.mannWhitneyZ(w, o)) >= KoaLab.minZ else { return nil }
        return abs(p) >= 3 ? KoaLab.Finding(pair: pair, daysWith: w.count, daysWithout: o.count, percent: p) : nil
      }
      let eligible = KoaLab.Pair.allCases.compactMap(recount)
      guard let f = out else {
        #expect(eligible.isEmpty, "L4: \(at) — đủ điều kiện: \(eligible)")
        continue
      }
      shown += 1
      // L1 + L2
      #expect(eligible.contains(f), "L1/L2: \(at) — đếm lại: \(eligible)")
      #expect(f.daysWith >= KoaLab.minDaysPerGroup && f.daysWithout >= KoaLab.minDaysPerGroup && abs(f.percent) >= KoaLab.minPercent, "L1: \(at)")
      // L3 (E3 30/11): trái kỳ vọng trước, rồi chênh lớn nhất
      if !KoaLab.surprising(f) { #expect(!eligible.contains(where: KoaLab.surprising), "L3 bất ngờ trước: \(at)") }
      #expect(eligible.filter { KoaLab.surprising($0) == KoaLab.surprising(f) }.allSatisfy { abs($0.percent) <= abs(f.percent) }, "L3: \(at)")
    }
    #expect(shown > 0)
  }
}
