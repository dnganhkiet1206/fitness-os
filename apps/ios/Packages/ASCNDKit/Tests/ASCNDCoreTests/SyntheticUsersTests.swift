@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Người dùng mô phỏng (30/11) + phép đo [Mô phỏng] cho Phòng thí nghiệm của Koa: nó tìm lại hiệu ứng thật bao nhiêu
/// lần (độ nhạy) và bịa hiệu ứng trên người không có hiệu ứng bao nhiêu lần (dương tính giả).
@Suite struct SyntheticUsersTests {
  static let today = LocalDate("2026-11-30")!
  static let utc = TimeZone(identifier: "UTC")!

  @Test func historiesAreDeterministicPerSeed() {
    for p in SyntheticUsers.all {
      let a = SyntheticUsers.history(p, seed: 7, today: Self.today), b = SyntheticUsers.history(p, seed: 7, today: Self.today)
      #expect(a.days == b.days && a.rows.dailyLogs == b.rows.dailyLogs && a.rows.sleeps == b.rows.sleeps, "\(p.name)")
      #expect(a.days.allSatisfy { $0.date < Self.today }, "\(p.name): không có ngày tương lai")
    }
  }

  @Test func lapsesReallyLapse() {
    let h = SyntheticUsers.history(SyntheticUsers.relapser, seed: 3, today: Self.today)
    let start = Self.today.adding(days: -120 + 50)
    let inLapse = h.days.filter { $0.kind == .heavy && $0.date >= start && $0.date < start.adding(days: 21) }.count
    #expect(inLapse <= 3, "đợt bỏ 21 ngày chỉ còn vài buổi: \(inLapse)")
  }

  /// Tỷ lệ một persona ra phát hiện cho từng cặp trên `n` seed.
  static func rates(_ p: SyntheticUsers.Persona, n: Int) -> [KoaLab.Pair: Int] {
    var hits: [KoaLab.Pair: Int] = [:]
    for seed in 1...UInt64(n) {
      let h = SyntheticUsers.history(p, seed: seed, today: Self.today)
      let data = KoaLabData.samples(h.rows, gains: h.days, week: h.week, proteinTargetG: h.proteinTargetG, in: Self.utc)
      if let f = KoaLab.finding(data, today: Self.today) { hits[f.pair, default: 0] += 1 }
    }
    return hits
  }

  /// [Mô phỏng] Đo, không phải luật sản phẩm: in ra để ghi vào báo cáo, chỉ chặn khi lệch quá xa.
  @Test func koaLabSensitivityAndFalsePositivesOnSimulatedUsers() {
    let n = 200
    let null = Self.rates(SyntheticUsers.null, n: n)
    let steady = Self.rates(SyntheticUsers.steady, n: n)
    let fp = null.values.reduce(0, +)
    print("[Mô phỏng] KoaLab null: \(fp)/\(n) có phát hiện (dương tính giả) \(null)")
    print("[Mô phỏng] KoaLab steady: \(steady) /\(n)")
    // 30/11: chỉ luật 5 / 5 + 3 % thì null ra 175/200 (87,5 %). Thêm Mann–Whitney (`minZ`) → 3/200 (1,5 %), đổi lại
    // độ nhạy trên steady (hiệu ứng thật 5–8 %, nhiễu 8 %) còn 50/200 trong cửa sổ 28 ngày. Chặn để không ai lặng lẽ
    // nới ngưỡng quay về dương tính giả cao, và để mô phỏng không hỏng thành "không bao giờ thấy gì".
    #expect(fp <= n / 20, "dương tính giả > 5 % trên người không có hiệu ứng")
    #expect(steady.values.reduce(0, +) >= n / 10, "độ nhạy < 10 % trên người có hiệu ứng thật")
  }
}
