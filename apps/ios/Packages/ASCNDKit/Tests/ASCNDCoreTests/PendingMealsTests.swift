@testable import ASCNDCore
import Foundation
import Testing

/// Bữa `meal` còn trong outbox hiện ở Nhật ký / "Có trong hôm nay" (#527, chỉ
/// thị 6091878507 · A2). Chỉ ĐỌC hàng đợi: không đổi Outbox / SyncWorker /
/// RemoteWriter. Test viết tay (luật native — RN không hiện bữa chưa gửi).
struct PendingMealsRuleTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let day = DailyLog.dayRange(LocalDate("2026-10-09")!, in: utc)

  static func entry(_ id: String, user: String = "u1", at: String, kcal: Double = 450.4) -> OutboxEntry {
    MealLog.entry(
      id: id, itemIds: ["\(id)-a", "\(id)-b"], userId: user, mealType: "lunch", dateTime: at,
      items: [
        MealLog.Item(
          id: "x", foodItemId: "f1", name: "Phở", servings: 2, kcal: kcal, protein: 20, carbs: 60, fat: 12,
          fiber: 3),
        MealLog.Item(id: "y", foodItemId: nil, name: "Trà đá", kcal: 0, protein: 0, carbs: 0, fat: 0),
      ],
      createdAt: EpochMillis(0))
  }

  /// Dựng đúng hai hàng server sẽ nhận rồi đi qua `MealDiary.meals`: số trùng số sau khi gửi.
  @Test func pendingMealMatchesWhatTheServerWillShow() throws {
    let e = Self.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let m = try #require(MealLog.pendingMeals([e], userId: "u1", window: Self.day).first)
    let server = MealDiary.meals(entries: [MealLog.entryRow(e.payload)], items: MealLog.itemRows(e.payload))
    #expect(m.id == "m1")
    #expect(m.pending)
    #expect(m.items.allSatisfy { $0.pending })
    #expect(m.kcal == server[0].kcal)
    #expect(m.kcal == 901)
    #expect(m.items.map { $0.foodName } == ["Phở", "Trà đá"])
    #expect(m.items.map { $0.kcal } == server[0].items.map { $0.kcal })
    #expect(m.items.first?.servings == 2)
  }

  /// Chỉ kind `meal`, chỉ của `userId` (cả `entry.userId` lẫn `user_id` của hàng), chỉ trong cửa sổ `[start, end)`.
  @Test func filtersKindUserAndWindow() {
    let other = OutboxEntry(id: "w", userId: "u1", kind: Water.addKind, payload: .object([:]), createdAt: EpochMillis(0))
    let entries = [
      Self.entry("in", at: "2026-10-09T00:00:00.000Z"),
      Self.entry("end", at: "2026-10-10T00:00:00.000Z"),
      Self.entry("before", at: "2026-10-08T23:59:59.999Z"),
      Self.entry("someoneElse", user: "u2", at: "2026-10-09T05:00:00.000Z"),
      other,
    ]
    #expect(MealLog.pendingMeals(entries, userId: "u1", window: Self.day).map { $0.id } == ["in"])
  }

  /// Chất xơ của bữa chờ vào tổng hôm nay ngay (trước đây ô xơ đứng
  /// yên tới khi gửi xong): 3 g × 2 khẩu phần = 6 g.
  @Test func pendingFiberCountsInTodayTotals() throws {
    let e = Self.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let pending = MealLog.pendingTotals([e], userId: "u1", window: Self.day)
    #expect(pending.first?.fiber == 6)
    #expect(pending.first?.items.first?.fiber == 6)
    let totals = NutritionToday.adding(
      NutritionToday.Totals(kcal: 100, protein: 10, carbs: 10, fat: 5, fiber: 4), pending: pending)
    #expect(totals.fiber == 10)
    #expect(totals.kcal == 1001)
  }

  /// Hàng đã gửi mà outbox chưa kịp bỏ: server đã có cùng id → hiện một lần, bản server.
  @Test func mergeKeepsServerCopy() {
    let e = Self.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let pending = MealLog.pendingMeals([e, Self.entry("m2", at: "2026-10-09T06:00:00.000Z")], userId: "u1", window: Self.day)
    let server = [MealDiary.Meal(id: "m1", type: "lunch", kcal: 901, protein: 0, carbs: 0, fat: 0, items: [])]
    let merged = MealDiary.merge(server: server, pending: pending)
    #expect(merged.map { $0.id } == ["m1", "m2"])
    #expect(merged.map { $0.pending } == [false, true])
  }
}

@MainActor
struct PendingMealsBookTests {
  actor Queue: PendingWrites {
    var entries: [OutboxEntry]
    var fail = false
    init(_ entries: [OutboxEntry]) { self.entries = entries }
    func pending(userId: String) async throws -> [OutboxEntry] {
      if fail { throw URLError(.cannotOpenFile) }
      return entries.filter { $0.userId == userId }
    }
    func setFail() { fail = true }
    func set(_ entries: [OutboxEntry]) { self.entries = entries }
  }

  /// Nhật ký: server ⊕ outbox; món đang chờ không sửa / xoá được và không chạm server.
  @Test func diaryShowsQueuedMealsReadOnly() async throws {
    let s = MealDiaryBookTests.FakeSource(), store = MealDiaryBookTests.FakeStore()
    s.entryRows = [MealDiaryRuleTests.entry("e1", type: "breakfast", kcal: 100)]
    let q = Queue([PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")])
    let b = MealDiaryBook(
      userId: "u1", source: s, store: store, pending: q, clock: MealDiaryBookTests.Clock(at: MealDiaryBookTests.noon),
      timeZone: MealDiaryBookTests.utc)
    await b.load()
    #expect(b.meals.map { $0.id } == ["e1", "m1"])
    let queued = try #require(b.meals.last?.items.first)
    #expect(queued.pending)
    #expect(await b.delete([queued], online: true) == .pendingSync)
    #expect(await b.setServings(queued, to: 3, online: true) == .pendingSync)
    #expect(s.calls.isEmpty)
    // Đọc hàng đợi hỏng: vẫn hiện phần server.
    await q.setFail()
    await b.load()
    #expect(b.meals.map { $0.id } == ["e1"])
  }

  /// 22/12: mất mạng, bữa vừa ghi vẫn có trong nhật ký, dù chưa đọc được server lần nào.
  @Test func diaryShowsMealsLoggedOffline() async {
    let s = MealDiaryBookTests.FakeSource(), store = MealDiaryBookTests.FakeStore()
    s.fail = true
    let q = Queue([PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")])
    let b = MealDiaryBook(
      userId: "u1", source: s, store: store, pending: q, clock: MealDiaryBookTests.Clock(at: MealDiaryBookTests.noon),
      timeZone: MealDiaryBookTests.utc)
    await b.load()
    #expect(b.meals.map { $0.id } == ["m1"])
    // gửi xong mà lượt đọc còn hỏng: bữa không biến mất
    await q.set([PendingMealsRuleTests.entry("m2", at: "2026-10-09T06:00:00.000Z")])
    await b.load()
    #expect(b.meals.map { $0.id } == ["m1", "m2"])
  }

  /// 23/12: bữa vừa ghi hiện trong nhật ký trước khi server trả lời.
  @Test func diaryShowsQueuedMealBeforeTheServerAnswers() async {
    let s = PeekSource(), q = Queue([])
    let b = MealDiaryBook(
      userId: "u1", source: s, store: MealDiaryBookTests.FakeStore(), pending: q,
      clock: MealDiaryBookTests.Clock(at: MealDiaryBookTests.noon), timeZone: MealDiaryBookTests.utc)
    var seen: [[String]] = []
    s.onRead = { seen.append(b.meals.map { $0.id }) }
    await b.load()
    await q.set([PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")])
    await b.load()
    #expect(seen == [[], ["m1"]])
    #expect(b.meals.map { $0.id } == ["m1"])
  }

  @MainActor
  private final class PeekSource: MealDiarySource {
    var onRead: () -> Void = {}
    func entries(userId: String, start: String, end: String) async throws -> [JSONValue] {
      onRead()
      return []
    }
    func items(entryIds: [String]) async throws -> [JSONValue] { [] }
    func item(id: String) async throws -> JSONValue? { nil }
    func entry(id: String, userId: String) async throws -> JSONValue? { nil }
    func deleteItem(id: String) async throws -> Int { 0 }
    func updateItem(id: String, _ row: [String: JSONValue]) async throws -> Int { 0 }
    func remainingItems(entryId: String) async throws -> [JSONValue] { [] }
    func deleteEntry(id: String) async throws -> Int { 0 }
    func updateEntry(id: String, _ row: [String: JSONValue]) async throws -> Int { 0 }
    func restore(entry: JSONValue) async throws {  }
    func restore(item: JSONValue) async throws {  }
  }

  /// Kế hoạch ăn: "Ghi vào hôm nay" lúc mất mạng → ngay lập tức "Có trong hôm nay";
  /// đọc lại khi server chưa có / server hỏng vẫn thấy qua outbox.
  @Test func plannedMealCountsOnceQueued() async {
    let s = MealPlansBookTests.FakeSource(), o = MealPlansBookTests.Outbox()
    let b = MealPlansBookTests.book(s, o)
    await b.load()
    #expect(!b.isLoggedToday("lunch", day: 0))
    #expect(await b.eat(meal: "lunch", day: 0, online: false) == .queued(online: false))
    #expect(b.isLoggedToday("lunch", day: 0))
    await b.load()
    #expect(b.isLoggedToday("lunch", day: 0))
    s.failToday = true
    await b.load()
    #expect(b.isLoggedToday("lunch", day: 0))
  }

  /// Đổi loại bữa sau khi lưu (Kiệt 22/10): lệnh còn chờ áp lên bữa còn chờ; lệnh sau cùng thắng.
  @Test func pendingRetypeChangesThePendingMeal() {
    let e = PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let r1 = MealLog.retype(mealId: "m1", userId: "u1", mealType: "dinner", at: EpochMillis(1))
    let r2 = MealLog.retype(mealId: "m1", userId: "u1", mealType: "snack", at: EpochMillis(2))
    #expect(MealLog.isRetypeRow(r1))
    #expect(r1.id == "m1@type-1")
    #expect(MealLog.pendingMeals([e, r1], userId: "u1", window: PendingMealsRuleTests.day).first?.type == "dinner")
    #expect(MealLog.pendingMeals([e, r1, r2], userId: "u1", window: PendingMealsRuleTests.day).first?.type == "snack")
    // Lệnh của người khác không chạm bữa của mình; loại lạ không phải lệnh hợp lệ.
    let foreign = MealLog.retype(mealId: "m1", userId: "u2", mealType: "dinner", at: EpochMillis(3))
    #expect(MealLog.pendingMeals([e, foreign], userId: "u1", window: PendingMealsRuleTests.day).first?.type == "lunch")
    #expect(!MealLog.isRetypeRow(MealLog.retype(mealId: "m1", userId: "u1", mealType: "brunch", at: EpochMillis(4))))
  }
}
