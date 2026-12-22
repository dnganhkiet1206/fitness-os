@testable import ASCNDCore
import Foundation
import Testing

/// Vận động = biểu thức của `steps.tsx` + `setStepsGoal` @ fac9ac2
/// (`Fixtures/steps-golden.json`, `gen-steps.mjs`).
struct StepsGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "steps-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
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
    let g = try Self.golden()
    let todayText = try #require(g["today"]?.stringValue)
    let today = try #require(LocalDate(todayText))
    let cases = Self.array(g["cases"])
    #expect(cases.count == 200)
    for c in cases {
      let h = Steps.history(Self.array(c["rows"]))
      let goal = Int(try #require(Self.num(c["goal"])))
      let s = Steps.stats(h, today: today)
      #expect(s.today == Self.num(c["today"]), "\(c)")
      // `avg` lệch RN có chủ đích (Kiệt 27/10): `AverageWindow` — xem `StepsAverageTests`.
      #expect(s.last7.map(\.date.description) == Self.array(c["last7"]).compactMap(\.stringValue))
      // Xu hướng lệch RN có chủ đích (22/12) khi có hàng của hôm nay: ngày chưa xong không vào so sánh.
      if !h.contains(where: { $0.date >= today }) {
        let trend = try #require(Self.num(c["trend"]))
        #expect(abs(s.trend - trend) < 1e-9, "\(c)")
        #expect(JS.round(s.trend) == Self.num(c["trendRounded"]))
      }
      let pct = Steps.percent(today: s.today, goal: goal)
      let wantPct = try #require(Self.num(c["pct"]))
      #expect(abs(pct - wantPct) < 1e-9)
      #expect(JS.round(pct) == Self.num(c["pctRounded"]))
      #expect(Steps.maxWeek(s.last7, goal: goal) == Self.num(c["maxWeek"]))
    }
  }

  @Test func goalClampLikeSetStepsGoal() throws {
    let rows = Self.array(try Self.golden()["goals"])
    #expect(rows.count == 9)
    for r in rows {
      let v = try #require(Self.num(r["value"]))
      #expect(Double(Steps.clampGoal(v)) == Self.num(r["goal"]), "\(v)")
    }
  }
}

/// Mục tiêu bước theo tài khoản + sổ.
@MainActor
struct StepsBookTests {
  final class Defaults: KeyValueStore, @unchecked Sendable {
    let lock = NSLock()
    var map: [String: String] = [:]
    func string(forKey key: String) -> String? { lock.withLock { map[key] } }
    func set(_ value: String, forKey key: String) { lock.withLock { map[key] = value } }
    func remove(_ key: String) { lock.withLock { _ = map.removeValue(forKey: key) } }
  }

  final class Rows: RowStore, @unchecked Sendable {
    var rows: [JSONValue] = []
    var fail = false
    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      if fail { throw RowStoreError(code: nil, message: "down") }
      return rows
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
      -> Int
    { 0 }
  }

  @Test func goalIsPerAccountAndClamped() {
    let d = Defaults()
    let a = StepsGoalStore(store: d, userId: "a")
    let b = StepsGoalStore(store: d, userId: "b")
    #expect(a.goal == 10_000)
    a.set(500)
    #expect(a.goal == 1000)
    #expect(b.goal == 10_000)  // người sau không thừa hưởng mục tiêu người trước
    d.set("0", forKey: "ascnd-steps-goal.b")
    #expect(b.goal == 10_000)  // 0 không phải mục tiêu
  }

  @Test func bookStepsTheGoalAndReadsHistory() async {
    let rows = Rows()
    rows.rows = [.object(["date": .string("2026-10-09"), "steps": .number(4200)])]
    let book = StepsBook(
      userId: "u", today: LocalDate("2026-10-09")!, store: rows, goals: StepsGoalStore(store: Defaults(), userId: "u"))
    await book.load()
    #expect(book.stats?.today == 4200)
    book.adjustGoal(by: 500)
    #expect(book.goal == 10_500)
    rows.fail = true
    await book.load()
    #expect(book.stats?.today == 4200)  // đọc lại hỏng: giữ số
  }

  @Test func queryLikeTheHook() {
    let q = Steps.query(userId: "u", today: LocalDate("2026-10-09")!)
    #expect(q.columns == "date, steps")
    #expect(q.filters.contains(.gte("date", .string("2026-09-25"))))
  }
}

/// Kiệt 27/10: trung bình bước là bảy ngày TRƯỚC hôm nay, chia cho ngày có bước — cùng
/// khung với Tiến bộ và Insight.
struct StepsAverageTests {
  @Test func averageSkipsTodayAndEmptyDays() throws {
    let today = try #require(LocalDate("2026-10-27"))
    let h: [Steps.Day] = [
      .init(date: LocalDate("2026-10-19")!, steps: 99_999),  // ngoài khung (hôm nay − 8)
      .init(date: LocalDate("2026-10-20")!, steps: 8000),
      .init(date: LocalDate("2026-10-22")!, steps: 0),
      .init(date: LocalDate("2026-10-26")!, steps: 10_000),
      .init(date: today, steps: 300),  // buổi sáng — không kéo trung bình xuống
    ]
    let s = Steps.stats(h, today: today)
    #expect(s.avg == 9000)
    #expect(s.today == 300)
  }

  /// 22/12: đi đều mỗi ngày thì sáng sớm không báo "giảm" chỉ vì hôm nay mới đi 300 bước.
  @Test func trendIgnoresTheUnfinishedDay() throws {
    let today = try #require(LocalDate("2026-10-27"))
    let h = (1...6).reversed().map { Steps.Day(date: today.adding(days: -$0), steps: 8000) } + [.init(date: today, steps: 300)]
    #expect(Steps.stats(h, today: today).trend == 0)
  }
}
