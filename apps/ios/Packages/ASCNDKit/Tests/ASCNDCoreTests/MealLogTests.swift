@testable import ASCNDCore
import Foundation
import Testing

/// Ghi bữa ăn (#527 Phase 3 · 3.2) — luật của `log-meal.tsx` /
/// `offline-write.ts` `case 'meal'` / `useRecentFoods` @ fac9ac2, viết tay theo mã RN.
struct MealLogRuleTests {
  static let hanoi = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  @Test func mealTypeFromRouteOrLunch() {
    #expect(MealLog.mealType("dinner") == "dinner")
    #expect(MealLog.mealType("brunch") == "lunch")
    #expect(MealLog.mealType(nil) == "lunch")
    // 19/10: không chỉ định bữa → theo giờ.
    #expect(MealLog.mealType(nil, hour: 7) == "breakfast")
    #expect(MealLog.mealType(nil, hour: 12) == "lunch")
    #expect(MealLog.mealType(nil, hour: 16) == "snack")
    #expect(MealLog.mealType(nil, hour: 19) == "dinner")
    #expect(MealLog.mealType(nil, hour: 23) == "snack")
    #expect(MealLog.mealType("lunch", hour: 19) == "lunch", "bữa được chỉ định thắng giờ")
  }

  /// `diaryStampAt`: hôm nay đúng giờ; ngày đã qua 12:00 ĐỊA PHƯƠNG.
  @Test func stampIsNowTodayAndLocalNoonInThePast() throws {
    // 2026-10-09T03:00:00Z = 10:00 ở Hà Nội.
    let now = EpochMillis(1_791_514_800_000)
    let today = try #require(LocalDate("2026-10-09"))
    #expect(MealLog.stamp(today, now: now, in: Self.hanoi) == "2026-10-09T03:00:00.000Z")
    #expect(MealLog.stamp(today.adding(days: -1), now: now, in: Self.hanoi) == "2026-10-08T05:00:00.000Z")
  }

  /// "Lưu thành bữa" (10/12): tên gợi ý nối tên món; dài quá thì giữ hai món đầu.
  @Test func comboNameJoinsOrShortens() {
    func it(_ n: String) -> MealLog.Item { MealLog.Item(id: n, foodItemId: nil, name: n, kcal: 0, protein: 0, carbs: 0, fat: 0) }
    #expect(MealLog.comboName([it("Phở"), it(" Trứng "), it("Trà đá")]) == "Phở + Trứng + Trà đá")
    let long = [it("Greek Yogurt"), it("Salmon Bowl"), it("Chicken & Rice"), it("Oatmeal")]
    #expect(MealLog.comboName(long) == "Greek Yogurt + Salmon Bowl + …")
    #expect(MealLog.comboName([]) == "")
  }

  /// Khay thành MỘT món: tổng đã nhân khẩu phần, làm tròn; 0 → ô trống; quá dải → không lưu được.
  @Test func comboFormSumsServings() {
    let items = [
      MealLog.Item(id: "a", foodItemId: nil, name: "Sữa chua", servings: 0.5, kcal: 150, protein: 15, carbs: 8, fat: 4),
      MealLog.Item(id: "b", foodItemId: nil, name: "Cá hồi", servings: 2, kcal: 720.4, protein: 42, carbs: 60, fat: 18, fiber: 3),
    ]
    let f = MealLog.comboForm(name: "Bữa trưa", items: items)
    #expect(f.name == "Bữa trưa")
    #expect(f.kcal == "1516")
    #expect(f.protein == "92")
    #expect(f.carbs == "124")
    #expect(f.fat == "38")
    #expect(f.fiber == "6")
    #expect(f.canSave)
    let huge = [MealLog.Item(id: "x", foodItemId: nil, name: "Tiệc", servings: 20, kcal: 900, protein: 0, carbs: 0, fat: 0)]
    #expect(!MealLog.comboForm(name: "Tiệc", items: huge).canSave)
  }

  /// Món mẫu chung bị ẩn khi người đã có món riêng cùng tên (không phân biệt hoa thường).
  @Test func seedShadowsAreHidden() {
    let rows: [JSONValue] = [
      .object(["id": .string("s1"), "user_id": .null, "name": .string("Phở bò")]),
      .object(["id": .string("m1"), "user_id": .string("u1"), "name": .string("phở BÒ")]),
      .object(["id": .string("s2"), "user_id": .null, "name": .string("Cơm tấm")]),
    ]
    #expect(MealLog.dedupeSeedShadows(rows).compactMap { $0["id"]?.stringValue } == ["m1", "s2"])
  }

  /// `useRecentFoods`: bỏ tên trùng, chia về một khẩu phần, khẩu phần 0 → 1.
  @Test func recentFoodsDedupeAndDivide() {
    let rows: [JSONValue] = [
      .object(["food_name": .string("Phở"), "servings": .number(2), "kcal": .number(901), "protein_g": .number(41),
               "carbs_g": .number(120), "fat_g": .number(20), "fiber_g": .null]),
      .object(["food_name": .string("Phở"), "servings": .number(1), "kcal": .number(450)]),
      .object(["food_name": .string("Trứng"), "servings": .number(0), "kcal": .number(78), "food_item_id": .string("f9")]),
    ]
    let r = MealLog.recentFoods(rows)
    #expect(r.map(\.name) == ["Phở", "Trứng"])
    #expect(r[0].kcal == 451)
    #expect(r[0].protein == 21)
    #expect(r[0].fiber == 0)
    #expect(r[1].kcal == 78)
    #expect(r[1].foodItemId == "f9")
  }

  /// Món nhập tay: trống là 0; sai dạng / ngoài dải khoá; kcal trống thì tính từ macro.
  @Test func customItemRules() throws {
    #expect(MealLog.customItem(id: "a", name: " ", kcal: "200", protein: "", carbs: "", fat: "") == nil)
    #expect(MealLog.customItem(id: "a", name: "Cơm", kcal: "", protein: "", carbs: "", fat: "") == nil)
    #expect(MealLog.customItem(id: "a", name: "Cơm", kcal: "50000", protein: "", carbs: "", fat: "") == nil)
    #expect(MealLog.customItem(id: "a", name: "Cơm", kcal: "0x10", protein: "", carbs: "", fat: "") == nil)
    #expect(MealLog.customBad(kcal: "", protein: "2001", carbs: "", fat: ""))
    let it = try #require(MealLog.customItem(id: "a", name: " Cơm gà ", kcal: "", protein: "10", carbs: "20.5", fat: "5"))
    #expect(it.name == "Cơm gà")
    #expect(it.kcal == 167)
    #expect(it.carbs == 20.5)
    let k = try #require(MealLog.customItem(id: "b", name: "Bún", kcal: "350", protein: "", carbs: "", fat: ""))
    #expect(k.kcal == 350)
  }

  /// Bản ghi `meal`: số mỗi món đã nhân khẩu phần và làm tròn; tổng là tổng các
  /// món đã làm tròn — bằng tổng các số đã hiện, không phải số làm tròn trên tổng thô.
  @Test func entryRoundsPerItemAndOnTheTotal() throws {
    let items = [
      MealLog.Item(id: "x", foodItemId: "f1", name: "Phở", servings: 1.5, kcal: 301, protein: 10.3, carbs: 0, fat: 0),
      MealLog.Item(id: "y", foodItemId: nil, name: "Trà", servings: 1, kcal: 0.4, protein: 0.4, carbs: 0, fat: 0),
    ]
    let e = MealLog.entry(
      id: "M1", itemIds: ["I1", "I2"], userId: "u1", mealType: "dinner", dateTime: "2026-10-09T05:00:00.000Z",
      items: items, createdAt: EpochMillis(0))
    #expect(e.id == "m1")
    #expect(e.kind == MealLog.kind)
    #expect(e.payload["total_kcal"] == .number(452))
    #expect(e.payload["total_protein_g"] == .number(15))
    let rows = MealLog.itemRows(e.payload)
    #expect(rows.count == 2)
    #expect(rows[0]["id"] == .string("i1"))
    #expect(rows[0]["meal_entry_id"] == .string("m1"))
    #expect(rows[0]["kcal"] == .number(452))
    #expect(rows[0]["protein_g"] == .number(15))
    #expect(rows[1]["food_item_id"] == .null)
    #expect(MealLog.entryRow(e.payload)["items"] == nil)
    #expect(MealLog.entryRow(e.payload)["meal_type"] == .string("dinner"))
    #expect(MealLog.isRow(e))
  }

  /// R2-ECO-08: 3 × 100.4 — mỗi món hiện 100 thì tổng hiện 300, không phải 301
  /// (làm tròn trên tổng thô). Một quy tắc cho cả năm chất, như `entryTotals`.
  @Test func entryTotalsAreTheSumOfRoundedItems() throws {
    let items = (0..<3).map {
      MealLog.Item(
        id: "m\($0)", foodItemId: nil, name: "Món \($0)", kcal: 100.4, protein: 100.4, carbs: 100.4, fat: 100.4,
        fiber: 100.4)
    }
    let e = MealLog.entry(
      id: "M1", itemIds: ["I1", "I2", "I3"], userId: "u1", mealType: "lunch", dateTime: "2026-10-09T05:00:00.000Z",
      items: items, createdAt: EpochMillis(0))
    let rows = MealLog.itemRows(e.payload)
    #expect(rows.count == 3)
    for (col, total) in [
      ("kcal", "total_kcal"), ("protein_g", "total_protein_g"), ("carbs_g", "total_carbs_g"),
      ("fat_g", "total_fat_g"), ("fiber_g", "total_fiber_g"),
    ] {
      #expect(rows.allSatisfy { $0[col] == .number(100) })
      let sum = rows.reduce(0.0) { $0 + MealDiary.num($1[col]) }
      #expect(e.payload[total] == .number(300))
      #expect(e.payload[total] == .number(sum))
    }
  }

  /// `foldRecentMeals`: bỏ bữa rỗng, bỏ bữa trùng chữ ký (tập tên, không phân
  /// biệt thứ tự / hoa thường / khoảng trắng / trùng lặp), về 1 khẩu phần, tối đa 6.
  @Test func recentMealsFoldLikeRN() throws {
    func item(_ n: String, _ s: Double, _ k: Double) -> JSONValue {
      .object(["food_name": .string(n), "servings": .number(s), "kcal": .number(k), "protein_g": .number(10)])
    }
    let entries: [JSONValue] = [
      .object(["id": .string("e1"), "meal_type": .string("breakfast"), "date_time": .string("2026-10-09T01:00:00.000Z"),
               "meal_entry_items": .array([item("Trứng", 2, 156), item("Bánh mì", 1, 250)])]),
      .object(["id": .string("e2"), "meal_type": .string("breakfast"), "date_time": .string("2026-10-08T01:00:00.000Z"),
               "meal_entry_items": .array([item(" bánh MÌ ", 1, 240), item("trứng", 1, 78), item("Trứng", 1, 78)])]),
      .object(["id": .string("e3"), "meal_type": .string("lunch"), "meal_entry_items": .array([])]),
      .object(["id": .string("e4"), "meal_type": .string("lunch"), "date_time": .string("2026-10-07T05:00:00.000Z"),
               "meal_entry_items": .array([item("Phở", 0, 450)])]),
    ]
    let m = MealLog.recentMeals(entries)
    #expect(m.map(\.id) == ["e1", "e4"])
    let first = try #require(m.first)
    #expect(first.foods.map { $0.food.kcal } == [78, 250])
    #expect(first.foods.map { $0.servings } == [2, 1])
    #expect(first.kcal == 406)
    #expect(m[1].foods.first?.servings == 1)
    #expect(MealLog.mealSignature("lunch", ["B", " a ", "b", nil, ""]) == "lunch|a,b")
    let many = (0..<10).map { i in
      JSONValue.object(["id": .string("m\(i)"), "meal_type": .string("dinner"),
                        "meal_entry_items": .array([item("Món \(i)", 1, 100)])])
    }
    #expect(MealLog.recentMeals(many).count == 6)
  }

  /// "Thêm nhanh": yêu thích trước rồi gần đây, tối đa 14.
  @Test func quickAddsFavoritesFirstCappedAt14() {
    func food(_ i: Int) -> MealLog.Food {
      MealLog.Food(id: "f\(i)", foodItemId: "f\(i)", name: "Món \(i)", kcal: 1, protein: 0, carbs: 0, fat: 0, fiber: 0)
    }
    let q = MealLog.quickAdds(favorites: (0..<3).map(food), recents: (10..<30).map(food))
    #expect(q.count == 14)
    #expect(q.prefix(3).allSatisfy { $0.favorite })
    #expect(q[0].id == "fav-f0")
    #expect(q[3].id == "rec-0")
  }

  /// (10/12) "Thêm nhanh" không lặp: món gần đây trùng tên món yêu thích hiện một lần; món đã có
  /// trong khay (cùng id thư viện, hay cùng tên + kcal) không hiện.
  @Test func quickAddsSkipDuplicatesAndTray() {
    let fav = MealLog.Food(id: "f1", foodItemId: "f1", name: "Sữa chua", kcal: 100, protein: 0, carbs: 0, fat: 0, fiber: 0)
    let recents = [
      MealLog.Food(id: "rec-0", foodItemId: nil, name: "sữa  CHUA", kcal: 100, protein: 0, carbs: 0, fat: 0, fiber: 0),
      MealLog.Food(id: "rec-1", foodItemId: nil, name: "Phở", kcal: 450, protein: 0, carbs: 0, fat: 0, fiber: 0),
      MealLog.Food(id: "rec-2", foodItemId: nil, name: "Trứng", kcal: 78, protein: 0, carbs: 0, fat: 0, fiber: 0),
    ]
    #expect(MealLog.quickAdds(favorites: [fav], recents: recents).map(\.food.name) == ["Sữa chua", "Phở", "Trứng"])
    let tray = [
      MealLog.Item(id: "a", foodItemId: "f1", name: "Sữa chua", kcal: 100, protein: 0, carbs: 0, fat: 0),
      MealLog.Item(id: "b", foodItemId: nil, name: "phở", kcal: 450, protein: 0, carbs: 0, fat: 0),
      // Trứng đã sửa kcal: là món khác — vẫn hiện để thêm.
      MealLog.Item(id: "c", foodItemId: nil, name: "Trứng", kcal: 90, protein: 0, carbs: 0, fat: 0),
    ]
    #expect(MealLog.quickAdds(favorites: [fav], recents: recents, inTray: tray).map(\.food.name) == ["Trứng"])
  }

  /// (10/12) Món gần đây: món từng ăn ở bữa đang ghi lên trước, trong nhóm vẫn mới trước.
  @Test func recentFoodsFavourTheMealBeingLogged() {
    let rows: [JSONValue] = [
      .object(["food_name": .string("Cơm gà"), "kcal": .number(600), "meal_type": .string("lunch")]),
      .object(["food_name": .string("Bánh mì"), "kcal": .number(400), "meal_type": .string("breakfast")]),
      .object(["food_name": .string("Phở"), "kcal": .number(450), "meal_type": .string("dinner")]),
      .object(["food_name": .string("Phở"), "kcal": .number(450), "meal_type": .string("breakfast")]),
    ]
    #expect(MealLog.recentFoods(rows).map(\.name) == ["Cơm gà", "Bánh mì", "Phở"])
    #expect(MealLog.recentFoods(rows, mealType: "breakfast").map(\.name) == ["Bánh mì", "Phở", "Cơm gà"])
    #expect(MealLog.recentFoods(rows, mealType: "breakfast").map(\.id) == ["rec-0", "rec-1", "rec-2"])
  }

  /// `applyEdit`: ô trống = 0; ngoài dải thì không sửa; giữ khẩu phần + chất xơ.
  @Test func editKeepsServingsAndChecksBounds() throws {
    let it = MealLog.Item(id: "a", foodItemId: "f", name: "Cơm", servings: 2, kcal: 200, protein: 4, carbs: 45, fat: 1, fiber: 3)
    #expect(MealLog.edited(it, kcal: "50000", protein: "", carbs: "", fat: "") == nil)
    let e = try #require(MealLog.edited(it, kcal: "180", protein: "", carbs: "40", fat: "0.5"))
    #expect(e.kcal == 180)
    #expect(e.protein == 0)
    #expect(e.fat == 0.5)
    #expect(e.servings == 2)
    #expect(e.fiber == 3)
    #expect(MealLog.draftText(0) == "")
    #expect(MealLog.draftText(12.5) == "12.5")
    #expect(MealLog.draftText(200) == "200")
  }

  @Test func daysAgoByLocalCalendar() throws {
    let today = try #require(LocalDate("2026-10-09"))
    // 2026-10-08T18:00Z = 01:00 ngày 09 ở Hà Nội → hôm nay.
    #expect(MealLog.daysAgo(EpochMillis(iso8601: "2026-10-08T18:00:00.000Z"), today: today, in: Self.hanoi) == 0)
    #expect(MealLog.daysAgo(EpochMillis(iso8601: "2026-10-08T05:00:00.000Z"), today: today, in: Self.hanoi) == 1)
    #expect(MealLog.daysAgo(nil, today: today, in: Self.hanoi) == 0)
  }

  /// Sau khi server nhận: dựng lại CHỈ ngày ăn (không phải hôm nay).
  @Test func rebuildsTheDayEatenOnly() throws {
    let e = MealLog.entry(
      id: "m1", itemIds: ["i1"], userId: "u1", mealType: "lunch", dateTime: "2026-10-07T05:00:00.000Z",
      items: [MealLog.Item(id: "x", foodItemId: nil, name: "Phở", kcal: 450, protein: 0, carbs: 0, fat: 0)],
      createdAt: EpochMillis(0))
    let today = try #require(LocalDate("2026-10-09"))
    #expect(DailyLog.rebuildDays(after: e, today: today, in: Self.hanoi) == [LocalDate("2026-10-07")!])
  }
}

@MainActor
struct MealLoggerTests {
  struct Clock: WallClock {
    func now() -> Date { Date(timeIntervalSince1970: 1_791_514_800) }
  }

  final class FakeFoods: MealFoodSource, @unchecked Sendable {
    let lock = NSLock()
    var queries: [String] = []
    var rows: [JSONValue] = [.object(["id": .string("f1"), "user_id": .null, "name": .string("Phở bò"),
                                      "kcal": .number(450.4), "protein_g": .number(20), "carbs_g": .number(60),
                                      "fat_g": .number(12)])]
    var fail = false
    func search(_ text: String, limit: Int) async throws -> [JSONValue] {
      lock.withLock { queries.append("\(text)|\(limit)") }
      if fail { throw URLError(.notConnectedToInternet) }
      return rows
    }
    func recentItems(userId: String, limit: Int) async throws -> [JSONValue] { [] }
    var favoriteRows: [JSONValue] = []
    var mealRows: [JSONValue] = []
    func favorites(userId: String, limit: Int) async throws -> [JSONValue] {
      lock.withLock { queries.append("fav|\(limit)") }
      return favoriteRows
    }
    func recentMeals(userId: String, limit: Int) async throws -> [JSONValue] {
      lock.withLock { queries.append("meals|\(limit)") }
      return mealRows
    }
  }

  actor MealOutbox: PlanWriteStore {
    var entries: [OutboxEntry] = []
    func enqueue(_ es: [OutboxEntry]) async throws {
      for e in es where !entries.contains(where: { $0.id == e.id }) { entries.append(e) }
    }
    func pending(userId: String) async throws -> [OutboxEntry] { entries.filter { $0.userId == userId } }
  }

  final class Ids: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func next() -> String { lock.withLock { n += 1; return "id-\(n)" } }
  }

  static func logger(_ foods: FakeFoods, _ outbox: MealOutbox, date: LocalDate? = nil, meal: String? = nil) -> MealLogger {
    let ids = Ids()
    return MealLogger(
      userId: "u1", source: foods, store: outbox, date: date, mealType: meal, clock: Clock(),
      timeZone: MealLogRuleTests.hanoi, makeId: { ids.next() })
  }

  /// Dưới 2 ký tự không tìm; tìm thì 8 kết quả, số làm tròn.
  @Test func searchNeedsTwoCharacters() async throws {
    let f = FakeFoods()
    let l = Self.logger(f, MealOutbox())
    await l.search(" p ")
    #expect(f.queries.isEmpty)
    #expect(l.results == nil)
    await l.search("phở")
    #expect(f.queries == ["phở|20"])
    let food = try #require(l.results?.first)
    #expect(food.kcal == 450)
    f.fail = true
    await l.search("bún")
    #expect(l.searchFailed)
    #expect(l.results == [])
  }

  /// Kiệt 14/12 (vuốt thẻ "như Apple Music"): ghim hiện ngay như món có sao; bỏ món có sao thì
  /// mất sao VÀ không quay lại thành món gần đây; bỏ món gần đây thì ẩn; ghim lại thì hiện lại.
  @Test func swipePinsAndRemovesQuickAdds() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    let pho = MealLog.Food(id: "p", foodItemId: nil, name: "Phở bò", kcal: 450, protein: 0, carbs: 0, fat: 0, fiber: 0)
    l.pinQuick(pho)
    #expect(l.quickAdds.map(\.food.name) == ["Phở bò"])
    #expect(l.quickAdds.first?.favorite == true)
    l.pinQuick(pho)
    #expect(l.favorites.count == 1, "ghim hai lần không nhân đôi")
    l.removeQuick(l.quickAdds[0])
    #expect(l.quickAdds.isEmpty)
    #expect(l.hiddenQuick == [FoodSearch.nameKey("Phở bò")])
    l.pinQuick(pho)
    #expect(l.hiddenQuick.isEmpty)
    #expect(l.quickAdds.count == 1)
    l.unpinQuick(pho)
    #expect(l.quickAdds.isEmpty)
    // Món gần đây bị ẩn theo tên (bỏ dấu, hoa thường).
    l.restoreHidden([FoodSearch.nameKey("TRỨNG")])
    let egg = MealLog.Food(id: "rec-0", foodItemId: nil, name: "Trứng", kcal: 78, protein: 0, carbs: 0, fat: 0, fiber: 0)
    #expect(MealLog.quickAdds(favorites: [], recents: [egg], hidden: l.hiddenQuick).isEmpty)
  }

  /// Tương lai kẹp về hôm nay; bữa lạ → bữa theo giờ (19/10; RN luôn "lunch").
  /// Đồng hồ thử: 10:00 Hà Nội → bữa sáng.
  @Test func dateAndMealAreClamped() {
    let l = Self.logger(FakeFoods(), MealOutbox(), date: LocalDate("2026-12-01"), meal: "brunch")
    #expect(l.date.description == "2026-10-09")
    #expect(l.mealType == "breakfast")
  }

  /// Lưu đúng một lần, vào hàng đợi, đóng dấu giữa trưa cho ngày đã qua.
  @Test func saveEnqueuesOnce() async throws {
    let f = FakeFoods(), o = MealOutbox()
    let l = Self.logger(f, o, date: LocalDate("2026-10-08"), meal: "dinner")
    #expect(await l.save(online: true) == .unavailable)
    await l.search("phở")
    l.add(try #require(l.results?.first))
    l.setServings("id-1", 2)
    l.setServings("id-1", 50)
    #expect(l.items.first?.servings == 2)
    #expect(await l.save(online: false) == .queued(online: false))
    #expect(await l.save(online: true) == .unavailable)
    let entries = await o.entries
    #expect(entries.count == 1)
    let e = try #require(entries.first)
    #expect(e.payload["date_time"] == .string("2026-10-08T05:00:00.000Z"))
    #expect(e.payload["meal_type"] == .string("dinner"))
    #expect(e.payload["total_kcal"] == .number(900))
    #expect(MealLog.isRow(e))
  }

  /// (10/12) Thêm lại món đã có trong khay: tăng khẩu phần dòng ấy, không thêm dòng trùng.
  @Test func addingTheSameFoodBumpsServings() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    let yogurt = MealLog.Food(id: "f1", foodItemId: "f1", name: "Sữa chua", kcal: 100, protein: 0, carbs: 0, fat: 0, fiber: 0)
    l.add(yogurt)
    l.add(yogurt)
    l.add(MealLog.Food(id: "x", foodItemId: nil, name: "Phở", kcal: 450, protein: 0, carbs: 0, fat: 0, fiber: 0))
    #expect(l.items.map(\.name) == ["Sữa chua", "Phở"])
    #expect(l.items.first?.servings == 2)
  }

  /// Chọn bữa SAU khi lưu (Kiệt 22/10): chỉ khi đã lưu; một lệnh riêng xếp sau bữa.
  @Test func retypeAfterSaveOnly() async throws {
    let f = FakeFoods(), o = MealOutbox()
    let l = Self.logger(f, o, meal: "snack")
    #expect(await l.retype("dinner") == false)
    await l.search("phở")
    l.add(try #require(l.results?.first))
    #expect(await l.save(online: true) == .queued(online: true))
    #expect(await l.retype("snack") == false)
    #expect(await l.retype("dinner"))
    #expect(l.mealType == "dinner")
    let entries = await o.entries
    #expect(entries.map(\.kind) == [MealLog.kind, MealLog.retypeKind])
    #expect(entries[1].payload["id"] == .string(entries[0].id))
    #expect(entries[1].payload["meal_type"] == .string("dinner"))
    #expect(MealLog.isRetypeRow(entries[1]))
  }

  /// "Ăn lại": chỉ khi chưa có món; điền loại bữa + món + khẩu phần.
  @Test func repeatFillsAnEmptyMealOnly() async throws {
    let f = FakeFoods()
    f.mealRows = [.object([
      "id": .string("e1"), "meal_type": .string("dinner"), "date_time": .string("2026-10-08T12:00:00.000Z"),
      "meal_entry_items": .array([.object(["food_name": .string("Cá kho"), "servings": .number(1.5), "kcal": .number(300)])]),
    ])]
    f.favoriteRows = [.object(["id": .string("fv"), "user_id": .string("u1"), "name": .string("Sữa chua"), "kcal": .number(100)])]
    let l = Self.logger(f, MealOutbox(), meal: "lunch")
    await l.loadRecents()
    #expect(l.favorites.map(\.name) == ["Sữa chua"])
    #expect(l.quickAdds.first?.favorite == true)
    #expect(f.queries.contains("fav|50"))
    #expect(f.queries.contains("meals|40"))
    let meal = try #require(l.recentMeals.first)
    #expect(l.showsRepeat)
    l.repeatMeal(meal)
    // Kiệt 28/10: ăn lại bữa tối lúc trưa thì lưu vào bữa trưa.
    #expect(meal.mealType == "dinner")
    #expect(l.mealType == "lunch")
    #expect(l.items.count == 1)
    #expect(l.items[0].servings == 1.5)
    #expect(l.items[0].kcal == 200)
    #expect(!l.showsRepeat)
    l.repeatMeal(meal)
    #expect(l.items.count == 1)
    #expect(l.edit(l.items[0].id, kcal: "250", protein: "", carbs: "", fat: ""))
    #expect(l.totals.kcal == 375)
    #expect(!l.edit(l.items[0].id, kcal: "-1", protein: "", carbs: "", fat: ""))
  }

  /// Kiệt 04/12: hàng "Ghi nhanh bữa quen" ghi rõ tên bữa, nên chạm là lưu đúng bữa ấy — trước
  /// đây mọi hàng đều vào bữa theo giờ (tối thì vào bữa tối).
  @Test func repeatKeepingTypeSavesIntoTheRowsMeal() async throws {
    let f = FakeFoods()
    f.mealRows = [.object([
      "id": .string("e1"), "meal_type": .string("breakfast"), "date_time": .string("2026-10-08T01:00:00.000Z"),
      "meal_entry_items": .array([.object(["food_name": .string("Phở"), "servings": .number(1), "kcal": .number(450)])]),
    ])]
    let o = MealOutbox()
    let l = Self.logger(f, o, meal: "dinner")
    await l.loadRecents()
    let meal = try #require(l.recentMeals.first)
    l.repeatMeal(meal, keepingType: true)
    #expect(l.mealType == "breakfast")
    #expect(await l.save(online: true) == .queued(online: true))
    #expect(await o.entries.first?.payload["meal_type"] == .string("breakfast"))
  }

  /// "Ăn như hôm qua" (17/10): bữa của HÔM QUA (giờ Hà Nội), cũ → mới, không gộp
  /// bữa trùng; bỏ bữa 0 kcal; hôm nay đã ghi thì không đề nghị.
  @Test func yesterdayMealsOnlyWhenTodayIsEmpty() {
    func meal(_ id: String, _ type: String, _ at: String, _ kcal: Double) -> JSONValue {
      .object([
        "id": .string(id), "meal_type": .string(type), "date_time": .string(at),
        "meal_entry_items": .array([.object(["food_name": .string("Cơm"), "servings": .number(1), "kcal": .number(kcal)])]),
      ])
    }
    let today = LocalDate("2026-10-09")!
    let rows: [JSONValue] = [
      meal("dinner", "dinner", "2026-10-08T12:00:00.000Z", 600),  // 19:00 ngày 08 ở Hà Nội
      meal("water", "snack", "2026-10-08T09:00:00.000Z", 0),
      meal("lunch2", "lunch", "2026-10-08T06:00:00.000Z", 300),
      meal("lunch1", "lunch", "2026-10-08T05:00:00.000Z", 300),  // cùng chữ ký, vẫn giữ
      meal("old", "breakfast", "2026-10-07T16:00:00.000Z", 400),  // 23:00 ngày 07
      meal("before", "breakfast", "2026-10-06T01:00:00.000Z", 400),
    ]
    let y = MealLog.yesterdayMeals(rows, today: today, in: MealLogRuleTests.hanoi)
    #expect(y.map(\.id) == ["lunch1", "lunch2", "dinner"])
    #expect(y.map(\.mealType) == ["lunch", "lunch", "dinner"])
    let withToday = [meal("now", "breakfast", "2026-10-09T01:00:00.000Z", 350)] + rows
    #expect(MealLog.yesterdayMeals(withToday, today: today, in: MealLogRuleTests.hanoi).isEmpty)
  }

  /// Chép: mỗi bữa hôm qua thành một bữa hôm nay (loại bữa, món, khẩu phần),
  /// vào hàng đợi một lần; chạm lần hai không chép đôi.
  /// "Ăn lại" nhiều bữa liền (04/12): sau "Ăn như hôm qua" hay một bữa, `startNext` cho ghi tiếp.
  @Test func startNextAllowsAnotherRepeat() async throws {
    let f = FakeFoods()
    f.mealRows = [
      .object([
        "id": .string("d"), "meal_type": .string("dinner"), "date_time": .string("2026-10-08T12:00:00.000Z"),
        "meal_entry_items": .array([.object(["food_name": .string("Cá kho"), "servings": .number(1), "kcal": .number(300)])]),
      ]),
      .object([
        "id": .string("b"), "meal_type": .string("breakfast"), "date_time": .string("2026-10-08T01:00:00.000Z"),
        "meal_entry_items": .array([.object(["food_name": .string("Phở"), "servings": .number(1), "kcal": .number(450)])]),
      ]),
    ]
    let o = MealOutbox()
    let l = Self.logger(f, o)
    await l.loadRecents()
    let meals = l.recentMeals
    #expect(meals.count == 2)
    #expect(await l.copyYesterday(online: true) == .queued(online: true))
    // Trước 04/12: sổ đã lưu nên hàng "Ăn lại" không ghi được gì.
    l.repeatMeal(meals[0])
    #expect(l.items.isEmpty)
    l.startNext()
    l.repeatMeal(meals[0])
    #expect(await l.save(online: true) == .queued(online: true))
    l.startNext()
    l.repeatMeal(meals[1])
    #expect(await l.save(online: true) == .queued(online: true))
    #expect(await o.entries.count == 4)
  }

  /// Bấm lại để hoàn tác (Kiệt 04/12): huỷ một bữa "Ăn lại", và huỷ cả lần "Ăn như hôm qua" thì
  /// hàng ấy quay lại. Id sổ không ghi thì bỏ qua.
  @Test func undoQueuesOneUndoPerMeal() async throws {
    let f = FakeFoods()
    f.mealRows = [
      .object([
        "id": .string("d"), "meal_type": .string("dinner"), "date_time": .string("2026-10-08T12:00:00.000Z"),
        "meal_entry_items": .array([.object(["food_name": .string("Cá kho"), "servings": .number(1), "kcal": .number(300)])]),
      ])
    ]
    let o = MealOutbox()
    let l = Self.logger(f, o)
    await l.loadRecents()
    let yesterday = l.yesterdayMeals
    #expect(await l.undo(["nope"], online: true) == .unavailable)
    #expect(await l.copyYesterday(online: true) == .queued(online: true))
    let copied = l.copiedIds
    #expect(copied.count == yesterday.count)
    l.startNext()
    l.repeatMeal(l.recentMeals[0])
    #expect(await l.save(online: true) == .queued(online: true))
    let meal = try #require(l.savedId)
    l.startNext()
    #expect(await l.undo([meal], online: true) == .queued(online: true))
    #expect(await l.undo([meal], online: true) == .unavailable)
    #expect(l.yesterdayMeals.isEmpty)
    #expect(await l.undo(copied, online: true) == .queued(online: true))
    #expect(l.yesterdayMeals == yesterday)
    #expect(l.copiedIds.isEmpty)
    let entries = await o.entries
    #expect(entries.filter { $0.kind == MealLog.undoKind }.compactMap { $0.payload["id"]?.stringValue } == [meal] + copied)
    #expect(entries.filter { $0.kind == MealLog.undoKind }.allSatisfy(MealLog.isUndoRow))
  }

  @Test func copyYesterdayEnqueuesEachMealOnce() async throws {
    let f = FakeFoods()
    f.mealRows = [
      .object([
        "id": .string("d"), "meal_type": .string("dinner"), "date_time": .string("2026-10-08T12:00:00.000Z"),
        "meal_entry_items": .array([
          .object(["food_name": .string("Cá kho"), "food_item_id": .string("fi-1"), "servings": .number(1.5), "kcal": .number(300)]),
          .object(["food_name": .string("Cơm"), "servings": .number(1), "kcal": .number(200)]),
        ]),
      ]),
      .object([
        "id": .string("b"), "meal_type": .string("breakfast"), "date_time": .string("2026-10-08T01:00:00.000Z"),
        "meal_entry_items": .array([.object(["food_name": .string("Phở"), "servings": .number(1), "kcal": .number(450)])]),
      ]),
    ]
    let o = MealOutbox()
    let l = Self.logger(f, o)
    await l.loadRecents()
    #expect(l.yesterdayMeals.map(\.id) == ["b", "d"])
    #expect(await l.copyYesterday(online: true) == .queued(online: true))
    #expect(l.yesterdayMeals.isEmpty)
    #expect(await l.copyYesterday(online: true) == .unavailable)
    let entries = await o.entries
    #expect(entries.count == 2)
    #expect(entries.map { $0.payload["meal_type"] } == [.string("breakfast"), .string("dinner")])
    #expect(entries.map { $0.payload["total_kcal"] } == [.number(450), .number(500)])
    let stamp = MealLog.stamp(LocalDate("2026-10-09")!, now: Clock().nowMillis(), in: MealLogRuleTests.hanoi)
    #expect(entries.allSatisfy { $0.payload["date_time"] == .string(stamp) && MealLog.isRow($0) })
    guard case .array(let dinnerItems)? = entries[1].payload["items"] else {
      Issue.record("thiếu món")
      return
    }
    #expect(dinnerItems[0]["servings"] == .number(1.5))
    #expect(dinnerItems[0]["food_item_id"] == .string("fi-1"))
    #expect(Set(entries.map(\.id)).count == 2)
    // Bữa vừa chép còn chờ gửi (server chưa thấy): sổ mới không đề nghị chép lại.
    let again = Self.logger(f, o)
    await again.loadRecents()
    #expect(again.yesterdayMeals.isEmpty)
  }

  /// NUT-02: a barcode add undoes exactly — new row removed, merged row
  /// back to its previous servings, refused add changes nothing.
  @Test func barcodeAddUndoesExactly() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    let bar = MealLog.Food(
      id: "scan-1", foodItemId: nil, name: "Protein Bar", brand: "Acme",
      kcal: 210, protein: 20, carbs: 22, fat: 7, fiber: 3, missing: [.fiber])
    let first = l.addReversible(bar)
    #expect(l.items.count == 1 && l.items[0].missing == [.fiber])
    let second = l.addReversible(bar)
    #expect(l.items.count == 1 && l.items[0].servings == 2)
    l.undoAdd(second)
    #expect(l.items.count == 1 && l.items[0].servings == 1)
    l.undoAdd(first)
    #expect(l.items.isEmpty)
    l.undoAdd(.refused)
    #expect(l.items.isEmpty)
  }

  /// Undo never clobbers the person's own servings edit after the add:
  /// once the row no longer holds the post-add servings, undo is a no-op
  /// for both a merged row and a freshly added row.
  @Test func undoAfterManualServingsEditIsNoOp() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    let bar = MealLog.Food(
      id: "scan-1", foodItemId: nil, name: "Protein Bar", brand: "Acme",
      kcal: 210, protein: 20, carbs: 22, fat: 7, fiber: 3)
    let first = l.addReversible(bar)
    let second = l.addReversible(bar)
    #expect(l.items[0].servings == 2)
    // Person steps it to 3 themselves; undo of the merge must not reset.
    l.setServings(l.items[0].id, 3)
    l.undoAdd(second)
    #expect(l.items.count == 1 && l.items[0].servings == 3)
    l.undoAdd(first)
    #expect(l.items.count == 1 && l.items[0].servings == 3)
    // Fresh row edited before undo also survives.
    let l2 = Self.logger(FakeFoods(), MealOutbox())
    let added = l2.addReversible(bar)
    l2.setServings(l2.items[0].id, 1.5)
    l2.undoAdd(added)
    #expect(l2.items.count == 1 && l2.items[0].servings == 1.5)
  }

  /// Numbers typed in the edit panel reach the tray at once (22/12); typing then clearing a
  /// nutrient the source never reported leaves it unknown, and servings changed meanwhile stay.
  @Test func editsApplyWhileTyping() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    l.add(MealLog.Food(id: "f", foodItemId: nil, name: "Bún", kcal: 400, protein: 0, carbs: 60, fat: 8, fiber: 0, missing: [.protein]))
    let base = l.items[0]
    #expect(l.edit(base.id, kcal: "400", protein: "2", carbs: "60", fat: "8", from: base))
    #expect(l.items[0].protein == 2 && !l.items[0].missing.contains(.protein))
    l.setServings(base.id, 2)
    #expect(l.edit(base.id, kcal: "450", protein: "", carbs: "60", fat: "8", from: base))
    #expect(l.items[0].kcal == 450 && l.items[0].servings == 2 && l.items[0].missing.contains(.protein))
    #expect(!l.edit(base.id, kcal: "99999", protein: "", carbs: "60", fat: "8", from: base))
    #expect(l.items[0].kcal == 450)
  }

  /// Editing a tray row keeps missing flags except for nutrients the
  /// person just typed; fiber/serving flags always survive the edit.
  @Test func editedKeepsMissingExceptTypedNutrients() throws {
    let it = MealLog.Item(
      id: "i1", foodItemId: nil, name: "Sauce", kcal: 120, protein: 0, carbs: 20, fat: 0,
      fiber: 0, missing: [.protein, .fat, .fiber, .serving])
    // Types protein only; carbs/fat left blank in the form.
    let edited = try #require(MealLog.edited(it, kcal: "120", protein: "5", carbs: "20", fat: ""))
    #expect(edited.protein == 5)
    #expect(edited.missing == [.fat, .fiber, .serving])
    // Nothing typed: every flag survives, blanks stay unknown not zero.
    let untouched = try #require(MealLog.edited(it, kcal: "120", protein: "", carbs: "", fat: ""))
    #expect(untouched.missing == [.protein, .fat, .fiber, .serving])
  }

  @Test func removeAndCustom() {
    let l = Self.logger(FakeFoods(), MealOutbox())
    #expect(!l.addCustom(name: "", kcal: "100", protein: "", carbs: "", fat: ""))
    #expect(l.addCustom(name: "Bánh mì", kcal: "300", protein: "", carbs: "", fat: ""))
    #expect(l.items.count == 1)
    l.remove(l.items[0].id)
    #expect(l.items.isEmpty)
    #expect(!l.canSave)
  }
}
