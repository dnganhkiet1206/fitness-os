public import Foundation
public import Observation

/// Meal diary of one day.
///
/// Nhật ký bữa ăn của một ngày (#527 Phase 3 · 3.10) — `app/diary.tsx` +
/// `DayMeals` (`components/ascnd/today-meals.tsx`) + `useTodayLog(date)` /
/// `useDeleteMealItem` / `useRestoreMealItem` / `useUpdateMealItemServings` /
/// `resyncMealEntry` (`hooks/use-nutrition.ts`).
///
/// RN behavior (giữ nguyên):
/// - một ngày địa phương bất kỳ, không bao giờ sau hôm nay (`?date=` tương lai
///   kẹp về hôm nay; mũi tên "ngày sau" tắt ở hôm nay);
/// - đọc `meal_entries` trong `[nửa đêm, nửa đêm hôm sau)` địa phương rồi
///   `meal_entry_items` của các bữa ấy — lượt đọc THỨ HAI hỏng cũng là hỏng
///   (không bao giờ "0 món · 520 kcal");
/// - gom theo loại bữa theo thứ tự một ngày; tổng làm tròn MỘT lần trên tổng;
/// - xoá một món: chụp hàng + bữa trước (chụp hỏng vẫn xoá, chỉ không mời hoàn
///   tác) → xoá (`confirmWrite`: không hàng nào = lỗi) → tính lại tổng bữa (hết
///   món thì xoá bữa) → dựng lại `daily_logs` của NGÀY ĐANG XEM;
/// - hoàn tác: upsert bữa rồi món theo id, `ignoreDuplicates` (chạy hai lần
///   không đổi gì) → tính lại tổng → dựng lại ngày;
/// - sửa khẩu phần: 0,5…20 bước 0,5; nhân mọi cột (cả `fiber_g`) theo tỉ lệ
///   mới / cũ, lưu số CHÍNH XÁC (làm tròn chỉ lúc đọc);
/// - mọi lệnh sửa chỉ khi có mạng (`useOnlineMutation`, `now(3)`).
///
/// Khác RN: sửa khẩu phần áp giá trị tuyệt đối lên danh sách ngay và rollback
/// nguyên trạng nếu ghi chưa được server xác nhận; thành công vẫn đọc lại từ
/// server để server là sự thật cuối. Xoá/hoàn tác vẫn chờ server như cũ.
public enum MealDiary {
  /// `ORDER` của `today-meals.tsx`.
  public static let order = ["breakfast", "lunch", "dinner", "snack", "preworkout", "postworkout"]

  /// `Stepper` của sheet sửa khẩu phần.
  public static let servingsRange = 0.5...20.0
  public static let servingsStep = 0.5

  /// Cột đầy đủ — lượt chụp trước khi xoá và lượt chèn lại không thể lệch nhau
  /// (`fiber_g`, `food_item_id` không có trên màn).
  public static let itemColumns =
    "id, meal_entry_id, food_item_id, food_name, servings, kcal, protein_g, carbs_g, fat_g, fiber_g"
  public static let entryColumns =
    "id, user_id, meal_type, date_time, total_kcal, total_protein_g, total_carbs_g, total_fat_g, total_fiber_g"

  /// Một món đã ghi (số đã nhân theo khẩu phần đã ghi).
  public struct Item: Sendable, Hashable, Identifiable {
    public let id: String
    public let entryId: String
    public let foodName: String
    public let servings: Double
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double
    /// Còn nằm trong outbox, server chưa có — không sửa / xoá được cho tới khi gửi xong.
    public internal(set) var pending = false

    public init(
      id: String, entryId: String, foodName: String, servings: Double, kcal: Double, protein: Double,
      carbs: Double, fat: Double, fiber: Double = 0
    ) {
      self.id = id
      self.entryId = entryId
      self.foodName = foodName
      self.servings = servings
      self.kcal = kcal
      self.protein = protein
      self.carbs = carbs
      self.fat = fat
      self.fiber = fiber
    }

    /// Hàng `meal_entry_items` của `useTodayLog`: số làm tròn, khẩu phần 0 / hỏng → 1.
    public init?(row: JSONValue) {
      guard let id = row["id"]?.stringValue, let entry = row["meal_entry_id"]?.stringValue else { return nil }
      let s = MealDiary.num(row["servings"])
      self.init(
        id: id, entryId: entry, foodName: row["food_name"]?.stringValue ?? "", servings: s == 0 ? 1 : s,
        kcal: JS.round(MealDiary.num(row["kcal"])), protein: JS.round(MealDiary.num(row["protein_g"])),
        carbs: JS.round(MealDiary.num(row["carbs_g"])), fat: JS.round(MealDiary.num(row["fat_g"])),
        fiber: JS.round(MealDiary.num(row["fiber_g"])))
    }
  }

  /// Một bản ghi `meal_entries` và các món của nó.
  public struct Meal: Sendable, Hashable, Identifiable {
    public let id: String
    public let type: String
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    /// Fibre total (`total_fiber_g`); queued meals carry it too, so today's
    /// fibre tile counts offline meals before they sync.
    ///
    /// Tổng chất xơ; bữa còn trong outbox cũng mang theo để ô xơ hôm nay
    /// tính cả bữa chưa gửi.
    public let fiber: Double
    public internal(set) var items: [Item]
    /// Bữa còn nằm trong outbox (`MealLog.pendingMeals`).
    public internal(set) var pending = false
    /// When the meal was eaten (`date_time`); `nil` if the row had none.
    ///
    /// Giờ ăn của bữa (`date_time`) — sổ lịch sử in giờ và xếp theo nó.
    public internal(set) var at: EpochMillis?

    public init(
      id: String, type: String, kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double = 0,
      items: [Item]
    ) {
      self.id = id
      self.type = type
      self.kcal = kcal
      self.protein = protein
      self.carbs = carbs
      self.fat = fat
      self.fiber = fiber
      self.items = items
    }
  }

  /// Các bữa cùng loại gộp lại (`MealGroup`).
  public struct Group: Sendable, Hashable, Identifiable {
    public let type: String
    public let entries: Int
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public var fiber: Double = 0
    public let items: [Item]
    public var id: String { type }
  }

  /// `Number(x) || 0`.
  static func num(_ v: JSONValue?) -> Double {
    let n = JS.number(v)
    return n.isNaN ? 0 : n
  }

  /// Bản server ⊕ bữa chưa gửi. Hàng đã gửi nhưng outbox chưa kịp bỏ thì server
  /// đã có cùng id — giữ bản server, không hiện hai lần.
  public static func merge(server: [Meal], pending: [Meal]) -> [Meal] {
    let ids = Set(server.map(\.id))
    return server + pending.filter { !ids.contains($0.id) }
  }

  /// Ghép hai lượt đọc của `useTodayLog`: bữa theo thứ tự đọc, món theo bữa.
  public static func meals(entries: [JSONValue], items: [JSONValue]) -> [Meal] {
    var byEntry: [String: [Item]] = [:]
    for row in items {
      guard let it = Item(row: row) else { continue }
      byEntry[it.entryId, default: []].append(it)
    }
    return entries.compactMap { e in
      guard let id = e["id"]?.stringValue else { return nil }
      var m = Meal(
        id: id, type: e["meal_type"]?.stringValue ?? "", kcal: JS.round(num(e["total_kcal"])),
        protein: JS.round(num(e["total_protein_g"])), carbs: JS.round(num(e["total_carbs_g"])),
        fat: JS.round(num(e["total_fat_g"])), fiber: JS.round(num(e["total_fiber_g"])),
        items: byEntry[id] ?? [])
      m.at = e["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) }
      return m
    }
  }

  /// `groupByType`: cộng thô, làm tròn MỘT lần trên tổng, xếp theo `order`
  /// (loại lạ đứng TRƯỚC như `indexOf` = -1 của JS, giữ thứ tự gặp).
  public static func groups(_ meals: [Meal]) -> [Group] {
    var keys: [String] = []
    var acc: [String: (entries: Int, kcal: Double, p: Double, c: Double, f: Double, fiber: Double, items: [Item])] = [:]
    for m in meals {
      if acc[m.type] == nil {
        keys.append(m.type)
        acc[m.type] = (0, 0, 0, 0, 0, 0, [])
      }
      acc[m.type]!.entries += 1
      acc[m.type]!.kcal += m.kcal
      acc[m.type]!.p += m.protein
      acc[m.type]!.c += m.carbs
      acc[m.type]!.f += m.fat
      acc[m.type]!.fiber += m.fiber
      acc[m.type]!.items += m.items
    }
    let rank = { (t: String) in order.firstIndex(of: t) ?? -1 }
    return keys.enumerated()
      .sorted { a, b in rank(a.element) != rank(b.element) ? rank(a.element) < rank(b.element) : a.offset < b.offset }
      .map { _, t in
        let g = acc[t]!
        return Group(
          type: t, entries: g.entries, kcal: JS.round(g.kcal), protein: JS.round(g.p), carbs: JS.round(g.c),
          fat: JS.round(g.f), fiber: JS.round(g.fiber), items: g.items)
      }
  }

  /// Tổng của ngày cộng từ CHÍNH danh sách (không đọc `daily_logs`).
  public static func dayTotal(_ meals: [Meal])
    -> (kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double)
  {
    meals.reduce((0.0, 0.0, 0.0, 0.0, 0.0)) { a, m in
      (a.0 + m.kcal, a.1 + m.protein, a.2 + m.carbs, a.3 + m.fat, a.4 + m.fiber)
    }
  }

  /// Ngày mở màn: `?date=` chỉ khi không sau hôm nay.
  public static func startDate(_ requested: LocalDate?, today: LocalDate) -> LocalDate {
    guard let requested, requested <= today else { return today }
    return requested
  }

  /// The badge next to a food, only when it is not exactly one serving; at most two decimals, written with the
  /// decimal separator of the app's language ("1,5" in Vietnamese and Spanish, "1.5" in English).
  public static func servingsBadge(_ s: Double, locale: Locale = .app) -> String? {
    guard s != 1 else { return nil }
    return jsNumber(JS.round(s * 100) / 100).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
  }

  /// The stepper's value: whole numbers bare, otherwise one decimal in the app's language ("2", "1,5" / "1.5").
  public static func servingsText(_ s: Double, locale: Locale = .app) -> String {
    s.truncatingRemainder(dividingBy: 1) == 0
      ? jsNumber(s) : JS.fixed(s, 1).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
  }

  /// Bước stepper, kẹp vào dải.
  public static func step(_ s: Double, by direction: Int) -> Double {
    let next = s + Double(direction) * servingsStep
    return Swift.min(Swift.max(next, servingsRange.lowerBound), servingsRange.upperBound)
  }

  /// Món sau khi đổi khẩu phần — cùng tỉ lệ server sẽ nhân (xem trước của sheet).
  public static func scaled(_ it: Item, to servings: Double) -> Item {
    let k = servings / (it.servings == 0 ? 1 : it.servings)
    return Item(
      id: it.id, entryId: it.entryId, foodName: it.foodName, servings: servings, kcal: it.kcal * k,
      protein: it.protein * k, carbs: it.carbs * k, fat: it.fat * k, fiber: it.fiber * k)
  }

  /// Applies an absolute servings value to the displayed meals and adjusts
  /// the containing meal totals by the same item delta.
  ///
  /// Áp khẩu phần tuyệt đối lên danh sách đang hiện; tổng bữa đổi theo đúng
  /// phần chênh của món, các bữa/món khác giữ nguyên.
  public static func applyingServings(_ meals: [Meal], item: Item, to servings: Double) -> [Meal] {
    meals.map { meal in
      guard meal.id == item.entryId,
        let current = meal.items.first(where: { $0.id == item.id })
      else { return meal }
      let scaled = scaled(current, to: servings)
      var updated = Meal(
        id: meal.id, type: meal.type,
        kcal: meal.kcal + scaled.kcal - current.kcal,
        protein: meal.protein + scaled.protein - current.protein,
        carbs: meal.carbs + scaled.carbs - current.carbs,
        fat: meal.fat + scaled.fat - current.fat,
        fiber: meal.fiber + scaled.fiber - current.fiber,
        items: meal.items.map { $0.id == item.id ? scaled : $0 })
      updated.pending = meal.pending
      updated.at = meal.at
      return updated
    }
  }

  /// Cột ghi của `useUpdateMealItemServings` từ hàng đọc ngay trước: nhân theo
  /// tỉ lệ, KHÔNG làm tròn (đổi đi đổi lại vẫn về đúng số cũ).
  public static func servingsUpdate(row: JSONValue, servings: Double) -> [String: JSONValue] {
    let was = num(row["servings"])
    let k = servings / (was == 0 ? 1 : was)
    var out: [String: JSONValue] = ["servings": .number(servings)]
    for col in ["kcal", "protein_g", "carbs_g", "fat_g", "fiber_g"] {
      out[col] = .number(num(row[col]) * k)
    }
    return out
  }

  /// `resyncMealEntry`: tổng mới của bữa từ các món còn lại; `nil` = hết món,
  /// xoá bữa.
  public static func entryTotals(_ rest: [JSONValue]) -> [String: JSONValue]? {
    guard !rest.isEmpty else { return nil }
    func sum(_ k: String) -> JSONValue { .number(JS.round(rest.reduce(0) { $0 + num($1[k]) })) }
    return [
      "total_kcal": sum("kcal"), "total_protein_g": sum("protein_g"), "total_carbs_g": sum("carbs_g"),
      "total_fat_g": sum("fat_g"), "total_fiber_g": sum("fiber_g"),
    ]
  }

  /// `String(n)` của JS cho số hữu hạn: số nguyên không có ".0".
  static func jsNumber(_ x: Double) -> String {
    if x == x.rounded(), abs(x) < 1e15 { return String(Int(x)) }
    return String(x)
  }
}

/// Enough to restore a deleted meal item exactly, including its id.
///
/// Đủ để dựng lại một món đã xoá, nguyên văn — kể cả id (`DeletedMealItem`).
public struct DeletedMealItem: Sendable, Hashable {
  public let item: JSONValue
  public let entry: JSONValue
  public init(item: JSONValue, entry: JSONValue) {
    self.item = item
    self.entry = entry
  }
}

/// Reads/edits `meal_entries` + `meal_entry_items`.
///
/// Đọc / sửa `meal_entries` + `meal_entry_items` (`ASCNDBackend.SupabaseMealDiary`).
public protocol MealDiarySource: Sendable {
  /// `useTodayLog`, lượt 1: bữa của người trong `[start, end)`, theo `date_time` tăng.
  func entries(userId: String, start: String, end: String) async throws -> [JSONValue]
  /// `useTodayLog`, lượt 2: món của các bữa ấy.
  func items(entryIds: [String]) async throws -> [JSONValue]
  /// Hàng món (cột `MealDiary.itemColumns`); không có → `nil`.
  func item(id: String) async throws -> JSONValue?
  /// Hàng bữa của chính người (cột `MealDiary.entryColumns`); không có → `nil`.
  func entry(id: String, userId: String) async throws -> JSONValue?
  /// Xoá món; trả số hàng đã chạm.
  func deleteItem(id: String) async throws -> Int
  /// Sửa món; trả số hàng đã chạm.
  func updateItem(id: String, _ row: [String: JSONValue]) async throws -> Int
  /// Món còn lại của một bữa (`kcal…fiber_g`).
  func remainingItems(entryId: String) async throws -> [JSONValue]
  /// Xoá / sửa tổng một bữa; trả số hàng đã chạm.
  func deleteEntry(id: String) async throws -> Int
  func updateEntry(id: String, _ row: [String: JSONValue]) async throws -> Int
  /// `upsert(row, { onConflict: 'id', ignoreDuplicates: true })`.
  func restore(entry: JSONValue) async throws
  func restore(item: JSONValue) async throws
}

/// A confirmed write touched no row — it was changed or deleted on another device.
///
/// `confirmWrite` không chạm hàng nào — hàng đã bị xoá / đổi ở máy khác.
public struct MealDiaryNothingWritten: Error, Sendable, Hashable {}

/// Meal diary of ONE user, one day at a time.
///
/// Nhật ký bữa ăn của MỘT người, xem MỘT ngày tại một lúc.
@MainActor
@Observable
public final class MealDiaryBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed(TodayController.RefreshFailure)
    case ready([MealDiary.Meal])
  }

  public enum EditOutcome: Sendable, Hashable {
    /// Đã ghi và đã dựng lại ngày. `undo` = ảnh chụp để hoàn tác (rỗng: không mời).
    case done(undo: [DeletedMealItem])
    /// Mất mạng — không gì được ghi (`useOnlineMutation`).
    case onlineOnly
    /// Không hàng nào bị chạm — có lẽ đã sửa / xoá ở máy khác.
    case nothingWritten
    /// Ghi hỏng.
    case failed
    /// Món còn chờ gửi (outbox) — server chưa có, chưa sửa / xoá được.
    case pendingSync
    /// Đã ghi, nhưng dựng lại tổng ngày hỏng — KHÔNG được trông như đã xong.
    case rebuildFailed
  }

  public let userId: String
  /// Ngày đang xem.
  public private(set) var date: LocalDate
  public private(set) var phase: Phase = .loading
  /// Một lệnh sửa đang chạy — nút xoá / lưu khoá lại.
  public private(set) var busy = false

  public var today: LocalDate { LocalDate(clock.nowMillis(), in: timeZone) }
  public var isToday: Bool { date == today }
  public var meals: [MealDiary.Meal] {
    if case .ready(let m) = phase { return m }
    return []
  }

  @ObservationIgnored private let source: any MealDiarySource
  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let pendingWrites: (any PendingWrites)?
  /// Server ĐÃ nhận ít nhất một lệnh sửa / xoá / hoàn tác VÀ `daily_logs` của
  /// ngày ấy đã dựng lại xong — mốc `onSettled → invalidateLogQueries` của RN
  /// (`use-nutrition.ts` `useDeleteMealItem` / `useRestoreMealItem` /
  /// `useUpdateMealItemServings`). Không gọi khi chưa ghi được gì, khi chỉ
  /// chạm món còn trong outbox, hay khi dựng lại hỏng (`daily_logs` chưa đổi).
  @ObservationIgnored private let onRebuilt: @MainActor (LocalDate) -> Void
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var closed = false
  /// "Hôm nay" ở lần nhìn đồng hồ trước — để biết đang xem hôm nay khi nửa đêm qua.
  @ObservationIgnored private var seenToday: LocalDate

  public init(
    userId: String, source: any MealDiarySource, store: any RowStore, pending: (any PendingWrites)? = nil,
    date: LocalDate? = nil, clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent,
    onRebuilt: @escaping @MainActor (LocalDate) -> Void = { _ in }
  ) {
    self.userId = userId
    self.source = source
    self.store = store
    self.pendingWrites = pending
    self.onRebuilt = onRebuilt
    self.clock = clock
    self.timeZone = timeZone
    let today = LocalDate(clock.nowMillis(), in: timeZone)
    self.seenToday = today
    self.date = MealDiary.startDate(date, today: today)
  }

  /// Đổi tài khoản / đóng màn: lượt đọc về muộn không đổi gì nữa.
  public func close() {
    closed = true
    generation += 1
  }

  /// Lùi / tiến `days` ngày; không bao giờ qua hôm nay. Đổi ngày thì đang tải
  /// (không bao giờ "chưa ghi bữa nào" cho một ngày chưa đọc xong).
  @discardableResult
  public func go(_ days: Int) -> Bool {
    let next = date.adding(days: days)
    guard next <= today, !closed else { return false }
    show(next)
    return true
  }

  /// Về hôm nay.
  public func goToday() { show(today) }

  /// Ra tiền cảnh / qua nửa đêm: đang xem hôm nay thì sang hôm nay MỚI (ngày
  /// đang xem khác thì giữ). `true` = đã đổi ngày, cần `load()`.
  @discardableResult
  public func followToday() -> Bool {
    let now = today
    defer { seenToday = now }
    guard !closed, now != seenToday, date == seenToday else { return false }
    show(now)
    return true
  }

  private func show(_ day: LocalDate) {
    guard day != date else { return }
    date = day
    phase = .loading
    generation += 1
  }

  /// Shows meals that just entered the queue before asking the server, so a slow network never hides them.
  ///
  /// Bữa vừa ghi nằm sẵn trên máy: hiện ngay, không đợi lượt đọc server thử lại xong (23/12).
  private func showQueued(_ range: DailyLog.Window, _ gen: Int) async {
    guard let pendingWrites, case .ready = phase else { return }
    let queued = (try? await pendingWrites.pending(userId: userId)) ?? []
    guard !closed, gen == generation, case .ready(let shown) = phase else { return }
    let undone = MealLog.undoneIds(queued, userId: userId)
    let next = MealDiary.merge(
      server: shown.filter { !undone.contains($0.id) }, pending: MealLog.pendingMeals(queued, userId: userId, window: range))
    if next.map(\.id) != shown.map(\.id) { phase = .ready(next) }
  }

  /// Đọc ngày đang xem (server ⊕ bữa còn trong outbox của ngày ấy). Lỗi khi
  /// đang hiện đúng ngày ấy thì giữ số cũ.
  public func load() async {
    guard !closed else { return }
    generation += 1
    let gen = generation
    let range = DailyLog.dayRange(date, in: timeZone)
    let source = self.source, userId = self.userId, pendingWrites = self.pendingWrites
    await showQueued(range, gen)
    guard !closed, gen == generation else { return }
    var failure: TodayController.RefreshFailure?
    var known: [MealDiary.Meal]?
    do {
      let entries = try await source.entries(userId: userId, start: range.start, end: range.end)
      let ids = entries.compactMap { $0["id"]?.stringValue }
      let items = ids.isEmpty ? [] : try await source.items(entryIds: ids)
      guard !closed, gen == generation else { return }
      known = MealDiary.meals(entries: entries, items: items)
    } catch {
      // Hỏng khi đang hiện đúng ngày ấy: giữ những gì đang hiện, rồi thêm bữa mới ghi.
      if case .ready(let shown) = phase { known = shown }
      failure = TodayController.failure([error]) ?? .unavailable
    }
    // Đọc outbox SAU server: hàng gửi xong giữa hai lượt thì đã có ở server. Mất mạng cũng đọc: bữa vừa ghi phải hiện.
    let queued = (try? await pendingWrites?.pending(userId: userId)) ?? []
    guard !closed, gen == generation else { return }
    let undone = MealLog.undoneIds(queued, userId: userId)
    let pending = MealLog.pendingMeals(queued, userId: userId, window: range)
    if let failure, known == nil, pending.isEmpty {
      phase = .failed(failure)
    } else {
      phase = .ready(MealDiary.merge(server: (known ?? []).filter { !undone.contains($0.id) }, pending: pending))
    }
  }

  /// Xoá các món (một món, hay cả một bữa — từng món, như RN), rồi dựng lại ngày.
  public func delete(_ items: [MealDiary.Item], online: Bool) async -> EditOutcome {
    guard !closed, !busy, !items.isEmpty else { return .failed }
    // Món chưa tới server: xoá ở server không chạm hàng nào — bỏ ra, không báo lỗi giả.
    let items = items.filter { !$0.pending }
    guard !items.isEmpty else { return .pendingSync }
    guard online else { return .onlineOnly }
    busy = true
    defer { if !closed { busy = false } }
    // The day these items belong to, captured before any await: changing
    // the viewed day mid-write must not rebuild the wrong day.
    let editedDay = date
    var snaps: [DeletedMealItem] = []
    var outcome: EditOutcome?
    var wrote = false
    for it in items {
      let snap = await snapshot(it)
      do {
        guard try await source.deleteItem(id: it.id) > 0 else { throw MealDiaryNothingWritten() }
        wrote = true
        if let snap { snaps.append(snap) }
        try await resync(entryId: it.entryId)
      } catch {
        outcome = Self.failure(error)
        break
      }
    }
    return await finish(outcome, undo: snaps, wrote: wrote, days: [editedDay])
  }

  /// Đặt lại các món vừa xoá, nguyên văn.
  public func restore(_ snaps: [DeletedMealItem], online: Bool) async -> EditOutcome {
    guard !closed, !busy, !snaps.isEmpty else { return .failed }
    guard online else { return .onlineOnly }
    busy = true
    defer { if !closed { busy = false } }
    // Rebuild the day each restored meal was eaten, not whatever day is
    // on screen when the undo lands; the viewed day is only a fallback
    // for a snapshot without a readable `date_time`.
    var editedDays: [LocalDate] = []
    for snap in snaps {
      let day = snap.entry["date_time"]?.stringValue
        .flatMap { EpochMillis(iso8601: $0) }
        .map { LocalDate($0, in: timeZone) } ?? date
      if !editedDays.contains(day) { editedDays.append(day) }
    }
    var outcome: EditOutcome?
    var wrote = false
    for s in snaps {
      do {
        try await source.restore(entry: s.entry)
        try await source.restore(item: s.item)
        wrote = true
        if let entry = s.item["meal_entry_id"]?.stringValue { try await resync(entryId: entry) }
      } catch {
        outcome = Self.failure(error)
        break
      }
    }
    return await finish(outcome, undo: [], wrote: wrote, days: editedDays)
  }

  /// Đổi số khẩu phần của một món. Không đổi gì thì không ghi.
  public func setServings(_ it: MealDiary.Item, to servings: Double, online: Bool) async -> EditOutcome {
    guard !closed, !busy else { return .failed }
    guard !it.pending else { return .pendingSync }
    guard servings != it.servings else { return .done(undo: []) }
    guard MealDiary.servingsRange.contains(servings) else { return .failed }
    guard online else { return .onlineOnly }
    busy = true
    defer { if !closed { busy = false } }
    let snapshot = phase
    let startDate = date
    let startGeneration = generation
    var appliedOptimistic = false
    if case .ready(let meals) = phase {
      phase = .ready(MealDiary.applyingServings(meals, item: it, to: servings))
      appliedOptimistic = true
    }
    var outcome: EditOutcome?
    var confirmedWrite = false
    do {
      guard let row = try await source.item(id: it.id) else { throw MealDiaryNothingWritten() }
      guard try await source.updateItem(id: it.id, MealDiary.servingsUpdate(row: row, servings: servings)) > 0 else {
        throw MealDiaryNothingWritten()
      }
      confirmedWrite = true
      try await resync(entryId: it.entryId)
    } catch {
      outcome = Self.failure(error)
    }
    if outcome != nil, !confirmedWrite, appliedOptimistic, !closed,
      date == startDate, generation == startGeneration
    {
      phase = snapshot
    }
    return await finish(
      outcome, undo: [], wrote: outcome == nil, days: [startDate],
      reload: confirmedWrite || !appliedOptimistic)
  }

  /// Chụp hàng + bữa; hỏng thì `nil` (vẫn xoá, chỉ không mời hoàn tác).
  private func snapshot(_ it: MealDiary.Item) async -> DeletedMealItem? {
    let source = self.source, userId = self.userId
    async let item = try? source.item(id: it.id)
    async let entry = try? source.entry(id: it.entryId, userId: userId)
    let (i, e) = await (item, entry)
    guard let i, let e else { return nil }
    return DeletedMealItem(item: i, entry: e)
  }

  /// `resyncMealEntry`.
  private func resync(entryId: String) async throws {
    let rest = try await source.remainingItems(entryId: entryId)
    let touched: Int
    if let totals = MealDiary.entryTotals(rest) {
      touched = try await source.updateEntry(id: entryId, totals)
    } else {
      touched = try await source.deleteEntry(id: entryId)
    }
    guard touched > 0 else { throw MealDiaryNothingWritten() }
  }

  /// Rebuilds the edited day(s) — captured when the edit started, never
  /// the day on screen at finish time — then reloads unless the caller
  /// already rolled back an unconfirmed optimistic update.
  ///
  /// Dựng lại đúng ngày đã sửa (chụp lúc bắt đầu, không phải ngày đang
  /// xem lúc xong — đổi ngày giữa chừng từng dựng sai ngày, để ngày đã
  /// sửa mang tổng cũ), rồi đọc lại trừ khi caller đã rollback.
  private func finish(
    _ failure: EditOutcome?, undo: [DeletedMealItem], wrote: Bool, days: [LocalDate], reload: Bool = true
  ) async -> EditOutcome {
    guard !closed else { return failure ?? .done(undo: undo) }
    var rebuilt = true
    if wrote {
      for day in days {
        do {
          try await DailyLog.recompute(
            userId: userId, date: day, store: store, now: clock.nowMillis(), in: timeZone)
          onRebuilt(day)
        } catch {
          rebuilt = false
        }
      }
    }
    if reload { await load() }
    if let failure { return failure }
    return rebuilt ? .done(undo: undo) : .rebuildFailed
  }

  private static func failure(_ error: any Error) -> EditOutcome {
    if error is MealDiaryNothingWritten { return .nothingWritten }
    return NetworkFailure.isOffline(error) ? .onlineOnly : .failed
  }
}
