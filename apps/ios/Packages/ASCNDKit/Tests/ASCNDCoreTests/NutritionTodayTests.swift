@testable import ASCNDCore
import Foundation
import Testing

/// Thẻ Dinh dưỡng hôm nay (#527). Golden: `macro-targets.ts` @ fac9ac2 biên dịch
/// + phép tính của `NutritionCard` / `MacroSwap` chép nguyên văn
/// (`gen-nutrition-card.mjs`).
struct NutritionTodayGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "nutrition-card-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  /// Hồ sơ của ca (các cột số của `profiles`; `null` là chưa đặt).
  static func profile(_ v: JSONValue?) -> Profile? {
    guard case .object? = v else { return nil }
    var p = Profile(userId: "u1")
    p.tdeeTargetKcal = v?["tdee_target_kcal"]?.doubleValue
    p.macroProteinG = v?["macro_protein_g"]?.doubleValue
    p.macroCarbsG = v?["macro_carbs_g"]?.doubleValue
    p.macroFatG = v?["macro_fat_g"]?.doubleValue
    p.macroFiberG = v?["macro_fiber_g"]?.doubleValue
    return p
  }

  @Test func cardMatchesRN() throws {
    let g = try Self.golden()
    #expect(g["surplusAllowance"]?.doubleValue == NutritionToday.surplusAllowance)
    let days = Self.array(g["days"])
    #expect(days.count == 400)
    var bands = Set<String>()
    for d in days {
      let row: JSONValue? = d["row"] == .null ? nil : d["row"]
      let t = NutritionToday.totals(row)
      #expect(t.kcal == d["kcal"]?.doubleValue, "\(d)")
      let p = Self.profile(d["profile"])
      let target = NutritionToday.calorieTarget(p)
      #expect(target == d["calorieTarget"]?.doubleValue, "\(d)")

      let r = NutritionToday.ring(kcal: t.kcal, target: target)
      let gr = d["ring"]
      #expect(r.fill == gr?["calPct"]?.doubleValue, "\(d)")
      #expect(r.percentOfTarget == gr?["pctOfTarget"]?.doubleValue, "\(d)")
      #expect(r.overFill == gr?["overPct"]?.doubleValue, "\(d)")
      let band: NutritionToday.Band =
        gr?["overBudget"] == .bool(true) ? .over : gr?["inBand"] == .bool(true) ? .inBand : .under
      #expect(r.band == band, "\(d)")
      bands.insert("\(band)")
      let delta = gr?["delta"]?.doubleValue ?? .nan
      if gr?["onTarget"] == .bool(true) {
        #expect(r.line == .onTarget, "\(d)")
      } else if gr?["over"] == .bool(true) {
        #expect(r.line == .surplus(delta), "\(d)")
      } else {
        #expect(r.line == .remaining(-delta), "\(d)")
      }

      let tiles = NutritionToday.tiles(t, targets: NutritionToday.macroTargets(p))
      let want = Self.array(d["tiles"])
      #expect(tiles.count == want.count)
      for (tile, w) in zip(tiles, want) {
        #expect(tile.current == w["current"]?.doubleValue, "\(d)")
        #expect(tile.target == w["target"]?.doubleValue, "\(d)")
        #expect(tile.fill == w["pct"]?.doubleValue, "\(d)")
        #expect(tile.eaten == w["eatenNow"]?.doubleValue, "\(d)")
        #expect(tile.left == w["left"]?.doubleValue, "\(d)")
        #expect(tile.over == (w["over"] == .bool(true)), "\(d)")
        #expect("\(tile.word)" == w["leftWord"]?.stringValue, "\(d)")
        #expect(tile.leftText == w["leftNum"]?.stringValue, "\(d)")
        #expect(tile.overHard == (w["overHard"] == .bool(true)), "\(d)")
      }
    }
    #expect(bands.count == 3)
  }
}

/// Kho giả: trả `rows`, hoặc ném khi `fail`.
private final class TodayRows: RowStore, @unchecked Sendable {
  private let lock = NSLock()
  private var _rows: [JSONValue]
  private var _fail = false
  private var _queries: [RowQuery] = []
  init(_ rows: [JSONValue]) { _rows = rows }
  var queries: [RowQuery] { lock.withLock { _queries } }
  func set(rows: [JSONValue]? = nil, fail: Bool) {
    lock.withLock {
      if let rows { _rows = rows }
      _fail = fail
    }
  }
  func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    let (rows, fail) = lock.withLock { () -> ([JSONValue], Bool) in
      _queries.append(q)
      return (_rows, _fail)
    }
    if fail { throw RowStoreError(code: "500", message: "boom") }
    return rows
  }
  func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
  func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
    -> Int
  { 0 }
  func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {}
}

/// Kho giả có cửa: lượt `select` đầu chờ tới khi `open()`; các lượt sau trả ngay.
/// Gọi `onSelect` khi server đang "trả lời", để xem lúc ấy trang hiện gì.
@MainActor
private final class PeekRows: RowStore {
  private let rows: [JSONValue]
  var onSelect: () -> Void = {}
  init(_ rows: [JSONValue]) { self.rows = rows }
  func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    onSelect()
    return rows
  }
  func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
  func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
    -> Int
  { 0 }
  func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {}
  func delete(_ table: String, where filters: [RowQuery.Filter]) async throws(RowStoreError) {}
}

private final class GatedRows: RowStore, @unchecked Sendable {
  private let lock = NSLock()
  private var _rows: [JSONValue]
  private var _selects = 0
  private var gate: CheckedContinuation<Void, Never>?
  private var opened = false
  private var started: CheckedContinuation<Void, Never>?
  private var didStart = false
  init(_ rows: [JSONValue]) { _rows = rows }
  var selects: Int { lock.withLock { _selects } }
  func set(_ rows: [JSONValue]) { lock.withLock { _rows = rows } }
  func waitForFirstSelect() async {
    await withCheckedContinuation { c in
      let now = lock.withLock { () -> Bool in
        if didStart { return true }
        started = c
        return false
      }
      if now { c.resume() }
    }
  }
  func open() {
    let g = lock.withLock { () -> CheckedContinuation<Void, Never>? in
      opened = true
      defer { gate = nil }
      return gate
    }
    g?.resume()
  }
  func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    let n = lock.withLock { () -> Int in
      _selects += 1
      return _selects
    }
    if n == 1 {
      await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
        let (s, isOpen) = lock.withLock { () -> (CheckedContinuation<Void, Never>?, Bool) in
          didStart = true
          if !opened { gate = c }
          defer { started = nil }
          return (started, opened)
        }
        s?.resume()
        if isOpen { c.resume() }
      }
      // Lượt đầu đọc số cũ (lúc nó bắt đầu), như máy chủ trả trước khi bữa thứ hai vào.
      return [.object(["kcal": .number(500)])]
    }
    return lock.withLock { _rows }
  }
  func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
  func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
    -> Int
  { 0 }
  func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {}
}

/// 2026-10-11 12:00 giờ Hà Nội.
private struct TodayClock: WallClock {
  func now() -> Date { Date(timeIntervalSince1970: 1_791_694_800) }
}

@MainActor
struct NutritionTodayBookTests {
  fileprivate static func book(_ rows: TodayRows) -> NutritionTodayBook {
    NutritionTodayBook(
      userId: "u1", store: rows, clock: TodayClock(), timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh")!)
  }

  /// Đang tải ≠ ngày chưa ăn; xong thì đúng số; hàng của đúng người, đúng ngày local.
  @Test func loadsTodayForThisUser() async {
    let rows = TodayRows([.object(["kcal": .number(1234.6), "protein_g": .string("80")])])
    let b = Self.book(rows)
    #expect(b.phase == .loading)
    await b.load()
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 1235, protein: 80, carbs: 0, fat: 0, fiber: 0)))
    let q = rows.queries.first
    #expect(q?.table == "daily_logs")
    #expect(q?.filters == [.eq("user_id", .string("u1")), .eq("date", .string("2026-10-11"))])
  }

  /// 12/11: bữa ghi lúc ngoại tuyến (còn trong hàng đợi) vào vòng calo ngay, như danh sách bữa;
  /// bữa hôm qua và của người khác thì không.
  @Test func queuedMealsCountTowardToday() async {
    let rows = TodayRows([.object(["kcal": .number(500), "protein_g": .number(30)])])
    let q = PendingMealsBookTests.Queue([
      PendingMealsRuleTests.entry("m1", at: "2026-10-11T03:00:00.000Z"),
      PendingMealsRuleTests.entry("m0", at: "2026-10-10T03:00:00.000Z"),
      PendingMealsRuleTests.entry("m2", user: "u2", at: "2026-10-11T03:00:00.000Z"),
    ])
    let b = NutritionTodayBook(
      userId: "u1", store: rows, pending: q, clock: TodayClock(), timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh")!)
    await b.load()
    // Chất xơ của bữa chờ (3 g × 2) cũng vào tổng ngay, không đợi sync.
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 1401, protein: 70, carbs: 120, fat: 24, fiber: 6)))
    // hàng đợi đọc hỏng: vẫn là số của server
    await q.setFail()
    await b.load()
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 500, protein: 30, carbs: 0, fat: 0, fiber: 0)))
  }

  /// 22/12: mất mạng vẫn cộng bữa vừa ghi, như thẻ ở Hôm nay; kể cả khi chưa đọc được server lần nào.
  @Test func mealsLoggedOfflineCountToo() async {
    let rows = TodayRows([.object(["kcal": .number(500), "protein_g": .number(30)])])
    let meal = PendingMealsRuleTests.entry("m1", at: "2026-10-11T03:00:00.000Z")
    let hanoi = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    let q = PendingMealsBookTests.Queue([])
    let b = NutritionTodayBook(userId: "u1", store: rows, pending: q, clock: TodayClock(), timeZone: hanoi)
    await b.load()
    rows.set(fail: true)
    await q.set([meal])
    await b.load()
    let withMeal = NutritionToday.Totals(kcal: 1401, protein: 70, carbs: 120, fat: 24, fiber: 6)
    #expect(b.phase == .ready(withMeal))
    // gửi xong mà lượt đọc còn hỏng: tổng không tụt
    await q.set([])
    await b.load()
    #expect(b.phase == .ready(withMeal))
    let fresh = NutritionTodayBook(
      userId: "u1", store: rows, pending: PendingMealsBookTests.Queue([meal]), clock: TodayClock(), timeZone: hanoi)
    await fresh.load()
    guard case .ready(let t) = fresh.phase else { Issue.record("\(fresh.phase)"); return }
    #expect(t.kcal == 901)
  }

  /// 23/12: mạng yếu, lượt đọc server chờ vài giây: bữa vừa ghi đã có trong tổng TRƯỚC khi server trả lời, không đếm hai lần.
  @Test func queuedMealShowsBeforeTheServerAnswers() async {
    let rows = PeekRows([.object(["kcal": .number(500)])])
    let q = PendingMealsBookTests.Queue([])
    let b = NutritionTodayBook(
      userId: "u1", store: rows, pending: q, clock: TodayClock(), timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh")!)
    var seen: [Double] = []
    rows.onSelect = { if case .ready(let t) = b.phase { seen.append(t.kcal) } }
    await b.load()
    await q.set([PendingMealsRuleTests.entry("m1", at: "2026-10-11T03:00:00.000Z")])
    await b.load()
    await b.load()
    #expect(seen == [1401, 1401])
    guard case .ready(let t) = b.phase else { Issue.record("\(b.phase)"); return }
    #expect(t.kcal == 1401)
  }

  /// Chưa có hàng hôm nay: một ngày chưa ăn, không phải lỗi.
  @Test func noRowIsAnEmptyDay() async {
    let b = Self.book(TodayRows([]))
    await b.load()
    #expect(b.phase == .ready(.zero))
  }

  /// Đọc hỏng lần đầu: lỗi; hỏng khi đã có số: giữ số.
  @Test func failureNeverDrawsAZero() async {
    let rows = TodayRows([])
    rows.set(fail: true)
    let b = Self.book(rows)
    await b.load()
    guard case .failed = b.phase else {
      Issue.record("\(b.phase)")
      return
    }
    rows.set(rows: [.object(["kcal": .number(500)])], fail: false)
    await b.load()
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 500, protein: 0, carbs: 0, fat: 0, fiber: 0)))
    rows.set(fail: true)
    await b.load()
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 500, protein: 0, carbs: 0, fat: 0, fiber: 0)))
  }

  /// Bấm nhanh hai bữa (Kiệt 11/12): lượt đọc thứ hai gọi khi lượt đầu chưa xong không bị bỏ —
  /// chạy lại ngay sau, thẻ tổng có cả bữa thứ hai.
  @Test func loadDuringLoadRunsAgain() async {
    let rows = GatedRows([.object(["kcal": .number(500)])])
    let b = NutritionTodayBook(
      userId: "u1", store: rows, clock: TodayClock(), timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh")!)
    let first = Task { await b.load() }
    await rows.waitForFirstSelect()
    // Bữa thứ hai vào giữa lượt đọc đầu; lượt đọc thứ hai được gọi rồi về ngay.
    rows.set([.object(["kcal": .number(1200)])])
    await b.load()
    rows.open()
    await first.value
    #expect(b.phase == .ready(NutritionToday.Totals(kcal: 1200, protein: 0, carbs: 0, fat: 0, fiber: 0)))
    #expect(rows.selects == 2)
  }

  /// Đóng rồi thì lượt đọc về muộn không đổi gì.
  @Test func closedBookIgnoresLateReads() async {
    let b = Self.book(TodayRows([.object(["kcal": .number(900)])]))
    b.close()
    await b.load()
    #expect(b.phase == .loading)
  }
}
