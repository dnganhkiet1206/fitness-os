@testable import ASCNDCore
import Foundation
import Testing

/// Giấc ngủ = biểu thức của `sleep-insights.tsx` @ fac9ac2
/// (`Fixtures/sleep-golden.json`, `gen-sleep.mjs`). So với biến thể `fixed*`
/// (CHÍNH mã RN, nợ ngủ trên số đêm đã ghi); với đúng 7 đêm hai bản trùng nhau.
struct SleepInsightsGoldenTests {
  static func cases() throws -> [JSONValue] {
    let url = try #require(Bundle.module.url(forResource: "sleep-golden", withExtension: "json", subdirectory: "Fixtures"))
    let root = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    guard case .array(let a) = root else { return [] }
    return a
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  static func num(_ v: JSONValue?) -> Double? {
    if case .number(let n)? = v { return n }
    return nil
  }

  @Test func everyCaseMatchesRN() throws {
    let all = try Self.cases()
    #expect(all.count == 160)
    var sevenNightCases = 0
    for c in all {
      let logs = Self.array(c["logs"])
      let nights = logs.compactMap(SleepInsights.night)
      #expect(nights.count == logs.count)
      let target = SleepInsights.targetHours(c["profile"] == .null ? nil : c["profile"])
      let vi = try #require(c["fixedVi"])
      let en = try #require(c["fixedEn"])
      #expect(JSONValue.number(target) == vi["targetHours"], "\(c)")
      // Từng đêm: độ dài, tầng, chất lượng.
      for (g, w) in zip(nights, Self.array(vi["nights"])) {
        #expect(abs(g.totalH - (Self.num(w["total_h"]) ?? -1)) < 1e-9)
        #expect(abs(g.deepH - (Self.num(w["deep_h"]) ?? -1)) < 1e-9)
        #expect(g.stagesKnown == (w["stagesKnown"] == .bool(true)))
        #expect(g.quality == Self.num(w["quality"]))
      }
      #expect(nights.reversed().map { SleepInsights.duration($0.minutes) } == Self.array(vi["rows"]).compactMap(\.stringValue))
      #expect(abs(SleepInsights.maxH(nights, targetHours: target) - (Self.num(vi["maxH"]) ?? -1)) < 1e-9)
      guard let s = SleepInsights.stats(nights, targetHours: target) else {
        #expect(vi["stats"] == .null)
        #expect(Self.array(vi["insights"]).isEmpty)
        continue
      }
      #expect(abs(s.avgTotal - (Self.num(vi["stats"]?["avgTotal"]) ?? -1)) < 1e-9)
      #expect(abs(s.debt - (Self.num(vi["stats"]?["debt"]) ?? -1)) < 1e-9, "\(c)")
      let ins = SleepInsights.insights(s, targetHours: target)
      // Phẩy thập phân cho vi (20/12) — RN in dấu chấm; mọi số trong các câu này có dạng "d.d".
      let viComma = { (x: String) in x.replacingOccurrences(of: #"(\d)\.(\d)"#, with: "$1,$2", options: .regularExpression) }
      // Lời khen chất lượng (20/12) theo luật riêng: đêm đã chấm ≥ 7 VÀ không ngủ thiếu. Bỏ câu khen
      // của RN rồi thêm lại theo luật mới; mọi câu khác vẫn đúng như RN.
      let praise = (s.avgRated ?? 0) >= 7 && s.avgTotal >= target - 0.5
      let rn = { (lang: String, key: JSONValue?) -> [String] in
        let good = lang == "vi" ? "Chất lượng giấc ngủ tốt! Giữ vững thói quen." : "Sleep quality is good! Keep it up."
        let base = Self.array(key).compactMap(\.stringValue).filter { $0 != good }
        return base + (praise ? [good] : [])
      }
      // Giờ viết "7h26" thay cho "7.4h" (22/12): so SỐ câu với RN, chữ kiểm riêng ở `hoursReadOneWay`.
      #expect(ins.count == rn("vi", vi["insights"]).count, "\(c)")
      #expect(ins.count == rn("en", en["insights"]).count, "\(c)")
      #expect(!ins.contains { $0.es.isEmpty })
      let cap = SleepInsights.caption(s, targetHours: target)
      if s.avgTotal >= target {
        #expect(cap.vi == vi["caption"]?.stringValue.map(viComma))
        #expect(cap.en == en["caption"]?.stringValue)
      } else {
        #expect(cap.vi.hasPrefix("Thiếu ") && cap.en.contains(" short of "))
      }
      let m = SleepInsights.metrics(s)
      #expect(m.quality == vi["metrics"]?["avgQuality"]?.stringValue)
      #expect(m.deep == vi["metrics"]?["avgDeep"]?.stringValue)
      #expect(m.debt == vi["metrics"]?["debt"]?.stringValue)
      if logs.count == 7 {
        sevenNightCases += 1
        #expect(c["vi"] == c["fixedVi"])  // 7 đêm: nợ ngủ như RN
      }
    }
    #expect(sevenNightCases > 0)
  }

  /// Every sleep number on the screen is written the same way ("7h26", "34 phút"), never "7,4h".
  @Test func hoursReadOneWay() throws {
    let s = SleepInsights.Stats(avgTotal: 7.4286, avgQuality: 0, avgRated: nil, avgDeep: nil, avgRem: nil, debt: 5.25)
    #expect(SleepInsights.clock(s.avgTotal) == "7h26")
    #expect([8, 7.5, 7.25].map(SleepInsights.goal) == ["8h", "7h30", "7h15"], "mục tiêu lẻ không bị làm tròn")
    #expect(SleepInsights.caption(s, targetHours: 8).vi == "Thiếu 34 phút so với mục tiêu 8h")
    #expect(SleepInsights.caption(s, targetHours: 8).en == "34 min short of your 8h target")
    let tips = SleepInsights.insights(s, targetHours: 8).map(\.vi)
    #expect(tips.contains("Bạn ngủ trung bình 7h26, thiếu 34 phút so với mục tiêu."))
    #expect(tips.contains("Nợ giấc ngủ tuần: 5h15. Cân nhắc ngủ bù cuối tuần."))
    // Thiếu hơn một giờ thì nói bằng giờ; thiếu vài giây không bao giờ là "0 phút".
    let far = SleepInsights.Stats(avgTotal: 6.5, avgQuality: 0, avgRated: nil, avgDeep: nil, avgRem: nil, debt: 0)
    #expect(SleepInsights.caption(far, targetHours: 8).vi == "Thiếu 1h30 so với mục tiêu 8h")
    let near = SleepInsights.Stats(avgTotal: 7.999, avgQuality: 0, avgRated: nil, avgDeep: nil, avgRem: nil, debt: 0)
    #expect(SleepInsights.caption(near, targetHours: 8).vi == "Thiếu 1 phút so với mục tiêu 8h")
  }
}

/// Xoá một đêm → dựng lại ngày đó + hôm nay.
@MainActor
struct SleepInsightsBookTests {
  struct Clock: WallClock {
    let at: EpochMillis
    func now() -> Date { Date(timeIntervalSince1970: TimeInterval(at.millis) / 1000) }
  }

  final class Rows: RowStore, @unchecked Sendable {
    let lock = NSLock()
    var nights: [JSONValue] = []
    var failNights = false
    private var log: [String] = []
    var tables: [String] { lock.withLock { log } }
    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      let (nights, fail) = lock.withLock { () -> ([JSONValue], Bool) in
        log.append(q.table)
        return (self.nights, failNights)
      }
      if q.table == "sleep_logs" {
        if fail { throw RowStoreError(code: nil, message: "down") }
        return nights
      }
      if q.table == "profiles" { return [.object(["sleep_target_hours": .string("7.5")])] }
      return []
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
      -> Int
    { 1 }
    func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {}
  }

  final class Remover: SleepLogRemover, @unchecked Sendable {
    var touched = 1
    func deleteNight(id: String, userId: String) async throws(RowStoreError) -> Int { touched }
  }

  static let now = EpochMillis(Int64(1_791_500_000_000))  // 2026-10-08 22:53 UTC = 05:53 ngày 9 ở VN
  static let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  /// 22/12: giấc trưa không phải một đêm: mỗi ngày thức dậy tính giấc dài nhất, danh sách vẫn đủ.
  @Test func napsAreNotNights() {
    let utc = TimeZone(identifier: "UTC")!
    func night(_ id: String, _ wake: String, _ minutes: Double) -> SleepInsights.Night {
      SleepInsights.Night(
        id: id, bedtime: nil, waketime: EpochMillis(iso8601: wake), minutes: minutes, deepH: 0, remH: 0, lightH: 0,
        stagesKnown: false, quality: 7)
    }
    let all = [
      night("a", "2026-10-20T06:00:00.000Z", 480), night("nap", "2026-10-20T14:00:00.000Z", 30),
      night("b", "2026-10-21T06:00:00.000Z", 420),
    ]
    let main = SleepInsights.mainNights(all, in: utc)
    #expect(main.map(\.id) == ["a", "b"])
    #expect(SleepInsights.stats(main, targetHours: 8)?.debt == 1)
  }

  @Test func failedReadIsNotAnEmptyHistory() async {
    let rows = Rows()
    rows.failNights = true
    let book = SleepInsightsBook(userId: "u", store: rows, remover: Remover(), clock: Clock(at: Self.now), timeZone: Self.tz)
    await book.load()
    #expect(book.phase == .failed)
  }

  @Test func targetFromProfileAndDeleteRebuilds() async {
    let rows = Rows()
    rows.nights = [
      .object([
        "id": .string("a"), "bedtime": .string("2026-10-06T15:00:00Z"), "waketime": .string("2026-10-06T23:00:00Z"),
        "deep_min": .number(0), "rem_min": .number(0), "light_min": .number(0),
      ])
    ]
    let remover = Remover()
    let book = SleepInsightsBook(userId: "u", store: rows, remover: remover, clock: Clock(at: Self.now), timeZone: Self.tz)
    await book.load()
    guard case .ready(let nights, let target) = book.phase else {
      Issue.record("chưa đọc được")
      return
    }
    #expect(target == 7.5)
    #expect(nights.first?.minutes == 480)
    #expect(nights.first?.stagesKnown == false)
    #expect(SleepInsights.rebuildDays(waketime: EpochMillis(Int64(1_791_327_600_000)), now: Self.now, in: Self.tz).count == 2)
    let outcome = await book.delete(nights[0])
    #expect(outcome == .deleted || outcome == .rebuildFailed)
    remover.touched = 0
    #expect(await book.delete(nights[0]) == .nothingWritten)
  }
}
