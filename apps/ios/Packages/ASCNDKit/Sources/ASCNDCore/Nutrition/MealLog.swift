public import Foundation
public import Observation

/// Logging a meal: items, search, recent foods, offline write.
///
/// Ghi bữa ăn (#527 Phase 3 · 3.2) — `app/log-meal.tsx` + `case 'meal'` của
/// `offline-write.ts` + `useRecentFoods` / tìm `food_items` (`use-nutrition.ts`).
///
/// RN behavior (giữ nguyên):
/// - bữa từ `?meal=` khi là một trong sáu loại, không thì "lunch";
/// - ngày từ `?date=` khi đúng dạng và không sau hôm nay; hôm nay đóng dấu
///   ĐÚNG GIỜ, ngày đã qua đóng dấu GIỮA TRƯA địa phương (`diaryStampAt`);
/// - món nhập tay: tên + kcal / đạm / tinh bột / béo; ô trống là 0, ô sai dạng
///   hay ngoài dải (kcal 0–10000, macro 0–2000 g) khoá nút; kcal trống thì tính
///   `round(P×4 + C×4 + F×9)`;
/// - LƯU LUÔN đi qua hàng đợi bền (`RECORD`): id bữa và id từng món sinh lúc
///   chạm; phát lại upsert bữa rồi các món, cả hai bỏ trùng; xong thì dựng lại
///   `daily_logs` của NGÀY ĂN (không phải ngày hàng đợi chạy);
/// - số mỗi món ghi đã nhân theo khẩu phần và làm tròn; tổng bữa làm tròn trên
///   tổng thô.
/// A nutrient a source did not report. Missing is not a measured zero:
/// the numeric field stays 0 only as a placeholder and every surface that
/// shows the number must show it as unknown ("—") instead. Carried on the
/// client only (tray/review); persisting provenance is NUT-05's migration.
///
/// Chất dinh dưỡng nguồn không báo: thiếu không phải 0 đã đo; số 0 chỉ là
/// chỗ giữ, nơi hiển thị phải hiện "—".
public enum MissingNutrient: String, Sendable, Hashable, CaseIterable {
  case protein, carbs, fat, fiber, serving
}

public enum MealLog {
  /// `kind` của outbox (`OfflineWrite` `kind: 'meal'`).
  public static let kind = "meal"
  /// Đổi loại bữa của một bữa ĐÃ lưu (Kiệt 22/10: ghi bữa không hỏi bữa nào trước;
  /// muốn thì chọn sau, không bắt buộc). Xếp SAU bản ghi bữa nên luôn tới sau nó.
  public static let retypeKind = "meal_type"
  /// Undoes a meal logged moments ago from a one-tap "eat again" row: deletes the meal row (its
  /// items go with it through `ON DELETE CASCADE`). Queued after the meal, so it always reaches
  /// the server after it.
  ///
  /// Huỷ bữa vừa ghi bằng "Ăn lại" (Kiệt 04/12: "cho bấm lại 1 lần nữa để hoàn tác").
  public static let undoKind = "meal_undo"
  public static let defaultMeal = "lunch"
  /// `BOUNDS.meal_kcal` / `BOUNDS.macro_g`.
  public static let kcalBounds = 0.0...10_000.0
  public static let macroBounds = 0.0...2_000.0
  /// Ít nhất 2 ký tự mới tìm (`debounced.length >= 2`).
  public static let searchMinLength = 2
  /// Hàng server mỗi lần tìm (03/12: 8 → 20). Server chỉ còn bổ sung món riêng của người dùng và id
  /// của món thư viện — xếp hạng làm trên máy (`FoodSearch.rank`), nên lấy rộng hơn rồi xếp lại.
  public static let searchLimit = 20
  /// Món gần đây: đọc 30 dòng, giữ 12 tên khác nhau.
  public static let recentReadLimit = 30
  public static let recentKeep = 12

  /// Một món trong bữa đang soạn — số của MỘT khẩu phần.
  public struct Item: Sendable, Hashable, Identifiable {
    public let id: String
    public let foodItemId: String?
    public let name: String
    public var servings: Double
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double
    /// Nutrients the source never reported (placeholder 0, shown as "—").
    public let missing: Set<MissingNutrient>

    public init(
      id: String, foodItemId: String?, name: String, servings: Double = 1, kcal: Double, protein: Double,
      carbs: Double, fat: Double, fiber: Double = 0, missing: Set<MissingNutrient> = []
    ) {
      self.id = id
      self.foodItemId = foodItemId
      self.name = name
      self.servings = servings
      self.kcal = kcal
      self.protein = protein
      self.carbs = carbs
      self.fat = fat
      self.fiber = fiber
      self.missing = missing
    }
  }

  /// Một món tìm được trong `food_items` / món gần đây.
  public struct Food: Sendable, Hashable, Identifiable {
    public let id: String
    public let foodItemId: String?
    public let name: String
    public let brand: String?
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double
    /// Phần ăn theo ngôn ngữ app ("1 tô") — chỉ món thư viện có.
    public let portion: String?
    /// Món Việt tự soạn: số dinh dưỡng là ước tính từ công thức.
    public let isEstimate: Bool
    /// Nutrients the source never reported (placeholder 0, shown as "—").
    public let missing: Set<MissingNutrient>

    public init(
      id: String, foodItemId: String?, name: String, brand: String? = nil, kcal: Double, protein: Double,
      carbs: Double, fat: Double, fiber: Double, portion: String? = nil, isEstimate: Bool = false,
      missing: Set<MissingNutrient> = []
    ) {
      self.id = id
      self.foodItemId = foodItemId
      self.name = name
      self.brand = brand
      self.kcal = kcal
      self.protein = protein
      self.carbs = carbs
      self.fat = fat
      self.fiber = fiber
      self.portion = portion
      self.isEstimate = isEstimate
      self.missing = missing
    }

    /// `pickFood`: hàng `food_items`, số làm tròn. Tên theo ngôn ngữ app (`FoodNames`).
    public init?(foodRow r: JSONValue) {
      guard let id = r["id"]?.stringValue, let name = FoodNames.pick(r) else { return nil }
      self.init(
        id: id, foodItemId: id, name: name, brand: r["brand"]?.stringValue, kcal: JS.round(JS.number(r["kcal"])),
        protein: JS.round(JS.number(r["protein_g"])), carbs: JS.round(JS.number(r["carbs_g"])),
        fat: JS.round(JS.number(r["fat_g"])), fiber: JS.round(MealDiary.num(r["fiber_g"])),
        portion: FoodNames.portion(r), isEstimate: r["is_estimate"] == .bool(true))
    }

    /// Thành một món mới trong bữa, một khẩu phần.
    public func item(id: String) -> Item {
      Item(id: id, foodItemId: foodItemId, name: name, kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber, missing: missing)
    }
  }

  /// Bữa từ route: chỉ một trong sáu loại. Không có (mở từ ô "Bạn vừa ăn
  /// gì?", nút ghi nhanh…) mà biết giờ → bữa theo giờ (19/10, chủ dự án: "lúc
  /// nào cũng mặc định bữa trưa"); không biết giờ → "lunch" như RN.
  public static func mealType(_ requested: String?, hour: Int? = nil) -> String {
    if let requested, MealDiary.order.contains(requested) { return requested }
    return hour.map(mealForHour) ?? defaultMeal
  }

  /// Bữa theo giờ địa phương: sáng 4–11, trưa 11–15, phụ 15–17, tối 17–22,
  /// khuya (22–4) là bữa phụ.
  public static func mealForHour(_ hour: Int) -> String {
    switch hour {
    case 4..<11: "breakfast"
    case 11..<15: "lunch"
    case 15..<17: "snack"
    case 17..<22: "dinner"
    default: "snack"
    }
  }

  /// `diaryStampAt`: hôm nay → đúng lúc này; ngày đã qua → 12:00 địa phương.
  public static func stamp(_ date: LocalDate, now: EpochMillis, in tz: TimeZone) -> String {
    if date == LocalDate(now, in: tz) { return WorkoutSessionRecord.iso8601(now) }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let noon = cal.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)) ?? Date()
    return WorkoutSessionRecord.iso8601(EpochMillis(Int64((noon.timeIntervalSince1970 * 1000).rounded())))
  }

  /// `dedupeSeedShadows`: bỏ món mẫu chung khi người đã có món riêng cùng tên.
  public static func dedupeSeedShadows(_ rows: [JSONValue]) -> [JSONValue] {
    let own = Set(rows.filter { JS.present($0["user_id"]) }.compactMap { $0["name"]?.stringValue?.lowercased() })
    return rows.filter { JS.present($0["user_id"]) || !own.contains($0["name"]?.stringValue?.lowercased() ?? "") }
  }

  /// `useRecentFoods`: mới → cũ, bỏ tên trùng, chia về MỘT khẩu phần, tối đa 12.
  ///
  /// With `mealType`, foods ever logged at that meal (rows carrying `meal_type`) come first, newest first
  /// within each group, so breakfast foods lead at breakfast. Without it the order is plain newest-first.
  /// (10/12, Kiệt: "Thêm nhanh đã thông minh chưa") Có `mealType` thì món từng ăn ở bữa ấy lên trước.
  public static func recentFoods(_ rows: [JSONValue], mealType: String? = nil) -> [Food] {
    var order: [String] = []
    var first: [String: JSONValue] = [:]
    var atMeal = Set<String>()
    for r in rows {
      guard let name = r["food_name"]?.stringValue else { continue }
      if first[name] == nil {
        first[name] = r
        order.append(name)
      }
      if let mealType, r["meal_type"]?.stringValue == mealType { atMeal.insert(name) }
    }
    let ranked = order.filter { atMeal.contains($0) } + order.filter { !atMeal.contains($0) }
    var out: [Food] = []
    for name in ranked.prefix(recentKeep) {
      guard let r = first[name] else { continue }
      let s = JS.number(r["servings"])
      let per = JS.truthy(s) ? s : 1
      func one(_ k: String) -> Double { JS.round(JS.number(r[k]) / per) }
      let fiber = JS.round(MealDiary.num(r["fiber_g"]) / per)
      out.append(
        Food(
          id: "rec-\(out.count)", foodItemId: r["food_item_id"]?.stringValue, name: name, kcal: one("kcal"),
          protein: one("protein_g"), carbs: one("carbs_g"), fat: one("fat_g"), fiber: fiber))
      if out.count >= recentKeep { break }
    }
    return out
  }

  // MARK: - Yêu thích / thêm nhanh / ăn lại

  /// `useFavoriteFoods`: món riêng có sao, xếp theo tên, tối đa 50.
  public static let favoritesLimit = 50
  /// "Thêm nhanh": yêu thích trước, rồi món gần đây, tối đa 14 ô.
  public static let quickAddLimit = 14
  /// `useRecentMeals`: đọc 40 bữa mới nhất, giữ 6 bữa khác nhau.
  public static let recentMealsRead = 40
  public static let recentMealsKeep = 6

  /// Một ô "Thêm nhanh"; `favorite` hiện ngôi sao.
  public struct QuickAdd: Sendable, Hashable, Identifiable {
    public let id: String
    public let food: Food
    public let favorite: Bool
  }

  /// Quick-add rows: favourites (`fav-<id>`) then recents (`rec-<i>`), capped at 14. A recent that is
  /// also a favourite shows once (as the favourite); foods already in the tray are left out — the tray's
  /// stepper adjusts them.
  ///
  /// `quickAdds` của màn. (10/12, Kiệt: "đang trùng với phần nào") món gần đây trùng món
  /// yêu thích chỉ hiện một lần; món đã có trong khay không lặp lại ở đây.
  ///
  /// `hidden` (14/12, Kiệt: swipe a card away "như Apple Music"): name keys of recents the person
  /// removed from quick add; favourites leave by losing their star instead.
  public static func quickAdds(
    favorites: [Food], recents: [Food], inTray: [Item] = [], hidden: Set<String> = []
  ) -> [QuickAdd] {
    let favKeys = Set(favorites.map { FoodSearch.nameKey($0.name) })
    let favs = favorites.map { QuickAdd(id: "fav-\($0.id)", food: $0, favorite: true) }
    let recs = recents.enumerated()
      .filter { !favKeys.contains(FoodSearch.nameKey($0.element.name)) && !hidden.contains(FoodSearch.nameKey($0.element.name)) }
      .map { QuickAdd(id: "rec-\($0.offset)", food: $0.element, favorite: false) }
    let shown = (favs + recs).filter { q in !inTray.contains { same($0, q.food) } }
    return Array(shown.prefix(quickAddLimit))
  }

  /// The tray item stands for this food: same library id, or same name and per-serving kcal
  /// (an item whose numbers were edited counts as a different food).
  ///
  /// Món trong khay là món này: cùng id thư viện, hoặc cùng tên + kcal một khẩu phần.
  public static func same(_ it: Item, _ food: Food) -> Bool {
    if let a = it.foodItemId, let b = food.foodItemId { return a == b && it.kcal == food.kcal }
    return FoodSearch.nameKey(it.name) == FoodSearch.nameKey(food.name) && it.kcal == food.kcal
  }

  /// Một bữa đã ghi để "Ăn lại bữa này": số mỗi món về MỘT khẩu phần, giữ
  /// khẩu phần đã ăn; tổng = Σ kcal × khẩu phần.
  public struct RecentMeal: Sendable, Hashable, Identifiable {
    public let id: String
    public let mealType: String
    public let at: EpochMillis?
    public let kcal: Double
    public let foods: [(food: Food, servings: Double)]

    public static func == (a: RecentMeal, b: RecentMeal) -> Bool {
      guard a.id == b.id, a.mealType == b.mealType, a.at == b.at, a.kcal == b.kcal else { return false }
      let fa: [Food] = a.foods.map { $0.food }
      let fb: [Food] = b.foods.map { $0.food }
      let sa: [Double] = a.foods.map { $0.servings }
      let sb: [Double] = b.foods.map { $0.servings }
      return fa == fb && sa == sb
    }
    public func hash(into h: inout Hasher) { h.combine(id) }
  }

  /// `mealSignature`: loại bữa + TẬP tên món (bỏ khoảng trắng hai đầu, chữ
  /// thường, bỏ trống, bỏ trùng; không tính thứ tự).
  public static func mealSignature(_ mealType: String, _ names: [String?]) -> String {
    let set = Set(names.compactMap { n -> String? in
      let c = RepEntry.trimJS(n ?? "").lowercased()
      return c.isEmpty ? nil : c
    })
    return "\(mealType)|" + set.sorted().joined(separator: ",")
  }

  /// `foldRecentMeals`: mới → cũ, bỏ bữa không còn món, bỏ bữa trùng chữ ký
  /// (giữ lần gần nhất), tối đa `limit`.
  /// Bữa quen của một loại bữa (Kiệt 01/11, nút "Ghi như mọi khi" trên thông báo nhắc
  /// bữa): cùng món ăn nhiều lần nhất trong các bữa đã đọc; hoà thì bữa gần nhất.
  /// `entries` xếp mới trước (như `recentMeals`). Chưa từng ghi loại bữa ấy: `nil`.
  public static func usualMeal(_ entries: [JSONValue], mealType: String) -> RecentMeal? {
    let same = entries.filter { $0["meal_type"]?.stringValue == mealType }
    var count: [String: Int] = [:]
    var first: [String: Int] = [:]
    for (i, e) in same.enumerated() {
      guard case .array(let rows)? = e["meal_entry_items"], !rows.isEmpty else { continue }
      let sig = mealSignature(mealType, rows.map { $0["food_name"]?.stringValue })
      count[sig, default: 0] += 1
      if first[sig] == nil { first[sig] = i }
    }
    guard let best = count.keys.max(by: { (count[$0]!, -first[$0]!) < (count[$1]!, -first[$1]!) }), let i = first[best]
    else { return nil }
    return recentMeals([same[i]], limit: 1).first
  }

  public static func recentMeals(_ entries: [JSONValue], limit: Int = recentMealsKeep) -> [RecentMeal] {
    var seen = Set<String>()
    var out: [RecentMeal] = []
    for e in entries {
      guard let id = e["id"]?.stringValue, case .array(let rows)? = e["meal_entry_items"], !rows.isEmpty else {
        continue
      }
      let type = e["meal_type"]?.stringValue ?? ""
      let sig = mealSignature(type, rows.map { $0["food_name"]?.stringValue })
      guard !seen.contains(sig) else { continue }
      seen.insert(sig)
      let foods: [(food: Food, servings: Double)] = rows.enumerated().map { i, r in
        let raw = JS.number(r["servings"])
        let s = JS.truthy(raw) ? raw : 1
        func one(_ k: String) -> Double { JS.round(JS.number(r[k]) / s) }
        let food = Food(
          id: "\(id)-\(i)", foodItemId: r["food_item_id"]?.stringValue, name: r["food_name"]?.stringValue ?? "",
          kcal: one("kcal"), protein: one("protein_g"), carbs: one("carbs_g"), fat: one("fat_g"),
          fiber: JS.round(MealDiary.num(r["fiber_g"]) / s))
        return (food, s)
      }
      out.append(
        RecentMeal(
          id: id, mealType: type, at: e["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) },
          kcal: foods.reduce(0) { $0 + $1.food.kcal * $1.servings }, foods: foods))
      if out.count >= limit { break }
    }
    return out
  }

  /// "Ăn như hôm qua" (17/10, chủ dự án: app bắt ghi quá nhiều — khác RN):
  /// các bữa của HÔM QUA (ngày địa phương), cũ → mới, mỗi
  /// bữa giữ nguyên món và khẩu phần (cùng cách đọc với `recentMeals`, nhưng
  /// không gộp bữa trùng chữ ký). Rỗng khi hôm nay đã ghi bữa nào — để một ngày
  /// không bao giờ bị chép đôi — hoặc hôm qua không có bữa nào có calo.
  public static func yesterdayMeals(_ entries: [JSONValue], today: LocalDate, in tz: TimeZone) -> [RecentMeal] {
    func day(_ e: JSONValue) -> LocalDate? {
      e["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) }.map { LocalDate($0, in: tz) }
    }
    if entries.contains(where: { day($0) == today }) { return [] }
    let yesterday = today.adding(days: -1)
    var meals: [RecentMeal] = []
    for e in entries where day(e) == yesterday {
      if let m = recentMeals([e], limit: 1).first, m.kcal > 0 { meals.append(m) }
    }
    func time(_ m: RecentMeal) -> Int64 { m.at?.millis ?? 0 }
    meals.sort { time($0) < time($1) }
    return meals
  }

  /// `whenLabel`: số ngày lịch giữa ngày bữa ăn và hôm nay (≤ 0 = hôm nay).
  public static func daysAgo(_ at: EpochMillis?, today: LocalDate, in tz: TimeZone) -> Int {
    guard let at else { return 0 }
    return today.daysSinceEpoch - LocalDate(at, in: tz).daysSinceEpoch
  }

  // MARK: - Món nhập tay

  /// Một ô số của form: trống / số trong dải / sai.
  public enum Field: Sendable, Hashable {
    case blank
    case value(Double)
    case bad
  }

  public static func field(_ text: String, _ bounds: ClosedRange<Double>) -> Field {
    if RepEntry.trimJS(text).isEmpty { return .blank }
    return FitnessCalc.readStat(text, bounds).map(Field.value) ?? .bad
  }

  /// `Number(v) || 0`.
  static func number(_ text: String) -> Double { MealDiary.num(.string(text)) }

  /// Bốn ô số có ô nào ngoài dải không (`customBad`).
  public static func customBad(kcal: String, protein: String, carbs: String, fat: String) -> Bool {
    field(kcal, kcalBounds) == .bad || [protein, carbs, fat].contains { field($0, macroBounds) == .bad }
  }

  /// `addCustom`: món nhập tay, hay `nil` khi chưa thêm được (`canAddCustom`).
  public static func customItem(
    id: String, name: String, kcal: String, protein: String, carbs: String, fat: String
  ) -> Item? {
    let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !n.isEmpty, !customBad(kcal: kcal, protein: protein, carbs: carbs, fat: fat) else { return nil }
    let k = number(kcal), p = number(protein), c = number(carbs), f = number(fat)
    guard k > 0 || p + c + f > 0 else { return nil }
    let energy = k > 0 ? k : JS.round(p * 4 + c * 4 + f * 9)
    return Item(id: id, foodItemId: nil, name: n, kcal: energy, protein: p, carbs: c, fat: f)
  }

  /// `applyEdit`: số MỘT khẩu phần mới của một món đã thêm (ô trống = 0);
  /// `nil` khi có ô ngoài dải (`draftBad`). Giữ tên, khẩu phần, chất xơ, id món.
  public static func edited(_ it: Item, kcal: String, protein: String, carbs: String, fat: String) -> Item? {
    guard !customBad(kcal: kcal, protein: protein, carbs: carbs, fat: fat) else { return nil }
    // Cờ thiếu sống sót qua sửa tay, trừ chất người dùng vừa nhập số:
    // ô trống vẫn là "chưa biết" nếu nguồn chưa từng báo, không thành
    // 0 giả; xơ/khẩu phần không sửa ở đây nên giữ nguyên cờ.
    var missing = it.missing
    if field(protein, macroBounds) != .blank { missing.remove(.protein) }
    if field(carbs, macroBounds) != .blank { missing.remove(.carbs) }
    if field(fat, macroBounds) != .blank { missing.remove(.fat) }
    return Item(
      id: it.id, foodItemId: it.foodItemId, name: it.name, servings: it.servings, kcal: number(kcal),
      protein: number(protein), carbs: number(carbs), fat: number(fat), fiber: it.fiber, missing: missing)
  }

  /// `String(it.kcal || '')` — ô sửa điền sẵn; 0 thì để trống.
  public static func draftText(_ v: Double) -> String { v == 0 || v.isNaN ? "" : MealDiary.jsNumber(v) }

  // MARK: - Tổng và bản ghi

  public struct Totals: Sendable, Hashable {
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double
  }

  /// Tổng thô (chưa làm tròn) — số × khẩu phần.
  public static func totals(_ items: [Item]) -> Totals {
    items.reduce(Totals(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0)) { a, it in
      Totals(
        kcal: a.kcal + it.kcal * it.servings, protein: a.protein + it.protein * it.servings,
        carbs: a.carbs + it.carbs * it.servings, fat: a.fat + it.fat * it.servings,
        fiber: a.fiber + it.fiber * it.servings)
    }
  }

  // MARK: - Lưu thành bữa

  /// Item count from which the meal screen suggests saving the tray as one reusable meal.
  ///
  /// Khay có từ chừng này món thì gợi ý "Lưu thành bữa" (Kiệt 10/12: "nếu như nhiều
  /// món thì đề xuất tạo thành meal") — một, hai món thì thêm lại cũng nhanh.
  public static let comboMinItems = 3
  /// Tên gợi ý dài hơn chừng này ký tự thì chỉ giữ hai món đầu.
  static let comboNameMax = 40

  /// Default name for a saved meal: item names joined with " + ", or the first two and "…" when long.
  ///
  /// Tên gợi ý của bữa lưu — người dùng sửa được trước khi lưu.
  public static func comboName(_ items: [Item]) -> String {
    let names = items.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let all = names.joined(separator: " + ")
    guard all.count > comboNameMax, names.count > 2 else { return all }
    return names.prefix(2).joined(separator: " + ") + " + …"
  }

  /// The tray as ONE library food: totals with servings applied, rounded; one serving = the whole meal.
  ///
  /// Khay thành MỘT món thư viện (`food_items`, không đổi schema): số = tổng đã nhân
  /// khẩu phần, làm tròn; một khẩu phần của món này là cả bữa. Ngoài dải của form
  /// (kcal > 10000…) thì `canSave` là `false` như món tự nhập.
  public static func comboForm(name: String, items: [Item]) -> FoodLibrary.Form {
    let t = totals(items)
    func s(_ v: Double) -> String {
      let n = JS.round(v)
      return n == 0 || n.isNaN ? "" : MealDiary.jsNumber(n)
    }
    var f = FoodLibrary.Form()
    f.name = name
    f.kcal = s(t.kcal)
    f.protein = s(t.protein)
    f.carbs = s(t.carbs)
    f.fat = s(t.fat)
    f.fiber = s(t.fiber)
    return f
  }

  /// Bản ghi outbox `meal` — cùng hình `OfflineWrite` của RN, phẳng thành một
  /// hàng `meal_entries` (+ `items`). Id bữa và id món sinh lúc chạm. Mỗi món
  /// làm tròn một lần sau khi nhân khẩu phần; tổng là tổng các món ĐÃ làm tròn
  /// (cùng quy tắc `MealDiary.entryTotals`) — tổng hiện ra bằng tổng các số đã
  /// hiện, không làm tròn lần nữa trên tổng thô (3 × 100.4 → 300).
  public static func entry(
    id: String, itemIds: [String], userId: String, mealType: String, dateTime: String, items: [Item],
    createdAt: EpochMillis
  ) -> OutboxEntry {
    let id = id.lowercased()
    let rounded: [Totals] = items.map {
      Totals(
        kcal: JS.round($0.kcal * $0.servings), protein: JS.round($0.protein * $0.servings),
        carbs: JS.round($0.carbs * $0.servings), fat: JS.round($0.fat * $0.servings),
        fiber: JS.round($0.fiber * $0.servings))
    }
    let rows: [JSONValue] = zip(zip(itemIds, items), rounded).map { pair, r in
      let (iid, it) = pair
      return .object([
        "id": .string(iid.lowercased()), "food_item_id": it.foodItemId.map(JSONValue.string) ?? .null,
        "food_name": .string(it.name), "servings": .number(it.servings),
        "kcal": .number(r.kcal), "protein_g": .number(r.protein), "carbs_g": .number(r.carbs),
        "fat_g": .number(r.fat), "fiber_g": .number(r.fiber),
      ])
    }
    let t = rounded.reduce(Totals(kcal: 0, protein: 0, carbs: 0, fat: 0, fiber: 0)) { a, r in
      Totals(
        kcal: a.kcal + r.kcal, protein: a.protein + r.protein, carbs: a.carbs + r.carbs, fat: a.fat + r.fat,
        fiber: a.fiber + r.fiber)
    }
    return OutboxEntry(
      id: id, userId: userId, kind: kind,
      payload: .object([
        "id": .string(id), "user_id": .string(userId), "date_time": .string(dateTime), "meal_type": .string(mealType),
        "total_kcal": .number(t.kcal), "total_protein_g": .number(t.protein),
        "total_carbs_g": .number(t.carbs), "total_fat_g": .number(t.fat),
        "total_fiber_g": .number(t.fiber), "items": .array(rows),
      ]),
      createdAt: createdAt)
  }

  /// Bữa còn trong outbox của `userId` có `date_time` trong `window` — dựng lại
  /// đúng hai hàng server sẽ nhận (`entryRow` + `itemRows`) rồi đi qua CHÍNH
  /// `MealDiary.meals`, nên số hiện ra trùng số sau khi gửi. Chỉ đọc hàng đợi.
  public static func pendingMeals(_ entries: [OutboxEntry], userId: String, window: DailyLog.Window) -> [MealDiary.Meal] {
    guard let start = EpochMillis(iso8601: window.start), let end = EpochMillis(iso8601: window.end) else { return [] }
    // Lệnh đổi loại bữa còn chờ: áp lên bữa còn chờ (lệnh sau cùng thắng).
    var retyped: [String: String] = [:]
    for e in entries where isRetypeRow(e) && e.userId == userId {
      if let id = e.payload["id"]?.stringValue, let type = e.payload["meal_type"]?.stringValue { retyped[id] = type }
    }
    // Bữa còn chờ mà đã có lệnh huỷ: cả hai triệt nhau, bữa không hiện (Kiệt 04/12).
    let undone = undoneIds(entries, userId: userId)
    let mine = entries.compactMap { e -> OutboxEntry? in
      guard let type = e.payload["id"]?.stringValue.flatMap({ retyped[$0] }), e.kind == kind,
        case .object(var o) = e.payload
      else { return e }
      o["meal_type"] = .string(type)
      return OutboxEntry(id: e.id, userId: e.userId, kind: e.kind, payload: .object(o), createdAt: e.createdAt)
    }.filter { e in
      guard e.kind == kind, e.userId == userId, e.payload["user_id"]?.stringValue == userId, !undone.contains(e.id),
        let at = e.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
      else { return false }
      return at >= start && at < end
    }
    return MealDiary.meals(entries: mine.map { entryRow($0.payload) }, items: mine.flatMap { itemRows($0.payload) })
      .map { m in
        var m = m
        m.pending = true
        m.items = m.items.map { var it = $0; it.pending = true; return it }
        return m
      }
  }

  /// Hàng `meal_entries` (bỏ `items`).
  public static func entryRow(_ payload: JSONValue) -> JSONValue {
    guard case .object(var o) = payload else { return payload }
    o["items"] = nil
    return .object(o)
  }

  /// Các hàng `meal_entry_items`, mang `meal_entry_id`.
  public static func itemRows(_ payload: JSONValue) -> [JSONValue] {
    guard case .array(let rows)? = payload["items"], let entryId = payload["id"] else { return [] }
    return rows.map { r in
      guard case .object(var o) = r else { return r }
      o["meal_entry_id"] = entryId
      return .object(o)
    }
  }

  /// Hàng outbox `meal` dùng được: của chính chủ, id khớp, loại bữa hợp lệ,
  /// dấu thời gian đọc được, có ít nhất một món và món nào cũng có id.
  /// Lệnh đổi loại bữa: id `"<bữa>@type-<ms>"`, payload `{id, user_id, meal_type}`.
  public static func retype(mealId: String, userId: String, mealType: String, at: EpochMillis) -> OutboxEntry {
    let id = mealId.lowercased()
    return OutboxEntry(
      id: "\(id)@type-\(at.millis)", userId: userId, kind: retypeKind,
      payload: .object(["id": .string(id), "user_id": .string(userId), "meal_type": .string(mealType)]),
      createdAt: at)
  }

  public static func isRetypeRow(_ e: OutboxEntry) -> Bool {
    guard e.kind == retypeKind, let id = e.payload["id"]?.stringValue, !id.isEmpty, e.id.hasPrefix(id + "@"),
      e.payload["user_id"]?.stringValue?.lowercased() == e.userId.lowercased(),
      let meal = e.payload["meal_type"]?.stringValue, MealDiary.order.contains(meal)
    else { return false }
    return true
  }

  /// Undo command for a meal this device queued: id `"<meal>@undo-<ms>"`. The payload carries the
  /// meal's time, type and totals, so today's numbers drop at once, before the delete reaches the
  /// server, and the day can be rebuilt after it.
  ///
  /// Lệnh huỷ bữa: payload mang giờ, loại và tổng của bữa — số hôm nay giảm ngay, chưa cần mạng.
  public static func undo(_ meal: OutboxEntry, at: EpochMillis) -> OutboxEntry {
    var o: [String: JSONValue] = ["id": .string(meal.id), "user_id": .string(meal.userId)]
    for key in ["date_time", "meal_type", "total_kcal", "total_protein_g", "total_carbs_g", "total_fat_g", "total_fiber_g"] {
      o[key] = meal.payload[key]
    }
    return OutboxEntry(
      id: "\(meal.id)@undo-\(at.millis)", userId: meal.userId, kind: undoKind, payload: .object(o), createdAt: at)
  }

  public static func isUndoRow(_ e: OutboxEntry) -> Bool {
    guard e.kind == undoKind, let id = e.payload["id"]?.stringValue, !id.isEmpty, e.id.hasPrefix(id + "@"),
      e.payload["user_id"]?.stringValue?.lowercased() == e.userId.lowercased()
    else { return false }
    return true
  }

  /// Ids of `userId`'s meals that have an undo still in the queue: lists hide them at once.
  ///
  /// Bữa đang chờ huỷ: danh sách ẩn ngay, không đợi gửi.
  public static func undoneIds(_ entries: [OutboxEntry], userId: String) -> Set<String> {
    Set(entries.filter { isUndoRow($0) && $0.userId == userId }.compactMap { $0.payload["id"]?.stringValue })
  }

  /// What the queue adds to a day's totals: meals still queued (`pendingMeals`), plus a negative
  /// meal for each queued undo of a meal that already reached the server (its row still counts in
  /// `daily_logs` until the undo is sent and the day rebuilt). For sums only, not for lists.
  ///
  /// Phần hàng đợi cộng vào tổng ngày: bữa còn chờ, trừ bữa đã lên server mà đang chờ huỷ.
  public static func pendingTotals(_ entries: [OutboxEntry], userId: String, window: DailyLog.Window) -> [MealDiary.Meal] {
    guard let start = EpochMillis(iso8601: window.start), let end = EpochMillis(iso8601: window.end) else { return [] }
    let queued = Set(entries.filter { $0.kind == kind && $0.userId == userId }.map(\.id))
    let removed = entries.compactMap { e -> MealDiary.Meal? in
      guard isUndoRow(e), e.userId == userId, let id = e.payload["id"]?.stringValue, !queued.contains(id),
        let at = e.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) }), at >= start, at < end
      else { return nil }
      func minus(_ key: String) -> Double { -(e.payload[key]?.doubleValue ?? 0) }
      return MealDiary.Meal(
        id: e.id, type: e.payload["meal_type"]?.stringValue ?? "", kcal: minus("total_kcal"),
        protein: minus("total_protein_g"), carbs: minus("total_carbs_g"), fat: minus("total_fat_g"),
        fiber: minus("total_fiber_g"), items: [])
    }
    return pendingMeals(entries, userId: userId, window: window) + removed
  }

  public static func isRow(_ e: OutboxEntry) -> Bool {
    guard e.kind == kind, e.payload["id"]?.stringValue == e.id,
      e.payload["user_id"]?.stringValue?.lowercased() == e.userId.lowercased(),
      let meal = e.payload["meal_type"]?.stringValue, MealDiary.order.contains(meal),
      e.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) }) != nil,
      case .array(let rows)? = e.payload["items"], !rows.isEmpty,
      rows.allSatisfy({ ($0["id"]?.stringValue ?? "").isEmpty == false })
    else { return false }
    return true
  }

  /// Ngày phải dựng lại sau khi server nhận: NGÀY ĂN (`rebuildAfterReplay`).
  public static func day(_ e: OutboxEntry, in tz: TimeZone) -> LocalDate? {
    e.payload["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) }.map { LocalDate($0, in: tz) }
  }
}

/// Reads foods to add to a meal.
///
/// Đọc món để thêm vào bữa (`ASCNDBackend.SupabaseMealLog`).
public protocol MealFoodSource: Sendable {
  /// `food_items` theo tên (`ilike %q%`), xếp theo tên, `limit` hàng.
  func search(_ text: String, limit: Int) async throws -> [JSONValue]
  /// `meal_entry_items` mới nhất của người (`useRecentFoods`).
  func recentItems(userId: String, limit: Int) async throws -> [JSONValue]
  /// `useFavoriteFoods`: `food_items` của người, `is_favorite`, theo tên.
  func favorites(userId: String, limit: Int) async throws -> [JSONValue]
  /// `useRecentMeals`: `meal_entries` (+ `meal_entry_items` lồng) mới → cũ.
  func recentMeals(userId: String, limit: Int) async throws -> [JSONValue]
}

/// Meal logging screen of ONE user for ONE day.
///
/// Màn ghi bữa của MỘT người cho MỘT ngày.
@MainActor
@Observable
public final class MealLogger {
  public enum Outcome: Sendable, Hashable {
    /// Đã vào hàng đợi; `online` = sẽ gửi ngay.
    case queued(online: Bool)
    /// Chưa có món / sổ đã đóng / đã lưu rồi.
    case unavailable
    /// Không ghi được hàng đợi trên máy.
    case failed
  }

  public let userId: String
  public let date: LocalDate
  public var mealType: String
  public private(set) var items: [MealLog.Item] = []
  /// Kết quả tìm cho đúng chữ đang gõ; `nil` khi chưa tìm / đang tìm.
  public private(set) var results: [MealLog.Food]?
  /// Không ra món nào với chữ gõ nên đang hiện kết quả cho chữ đã sửa chính tả ("Có phải bạn muốn…").
  public private(set) var correctedQuery: String?
  /// Results are near matches (not every typed word matched) — `FoodSearch.rankPartial`.
  ///
  /// Kết quả là "gần giống" (không món nào khớp đủ mọi từ gõ).
  public private(set) var partialMatch = false
  /// Search-as-you-type completions for the query (`FoodSearch.completions`).
  ///
  /// Gợi ý cụm tìm khi gõ (chip như YouTube).
  public private(set) var suggestions: [String] = []
  /// Chỉ `true` khi server hỏng VÀ database trong app cũng không có món nào khớp.
  public private(set) var searchFailed = false
  public private(set) var recents: [MealLog.Food] = []
  public private(set) var favorites: [MealLog.Food] = []
  public private(set) var recentMeals: [MealLog.RecentMeal] = []
  /// Các bữa hôm qua để chép sang hôm nay (`MealLog.yesterdayMeals`).
  public private(set) var yesterdayMeals: [MealLog.RecentMeal] = []

  /// "Thêm nhanh" (yêu thích + gần đây).
  public var quickAdds: [MealLog.QuickAdd] {
    MealLog.quickAdds(favorites: favorites, recents: recents, inTray: items, hidden: hiddenQuick)
  }
  /// Name keys of recents swiped out of "Quick add". The screen keeps them on the device per account
  /// (`restoreHidden`) and saves `hiddenQuick` after each change.
  ///
  /// Món gần đây đã vuốt bỏ khỏi "Thêm nhanh" (Kiệt 14/12).
  public private(set) var hiddenQuick: Set<String> = []
  /// Upper bound on remembered hidden names, so the device list cannot grow forever.
  public static let hiddenQuickLimit = 200

  public func restoreHidden(_ keys: Set<String>) { hiddenQuick = keys }

  /// Swipe right: the food shows in "Quick add" as a favourite right away (the screen writes the
  /// star / saves it to My foods). Un-hides it if it had been swiped away.
  ///
  /// Ghim vào "Thêm nhanh": hiện ngay như món có sao.
  public func pinQuick(_ food: MealLog.Food) {
    let key = FoodSearch.nameKey(food.name)
    hiddenQuick.remove(key)
    guard !favorites.contains(where: { FoodSearch.nameKey($0.name) == key }) else { return }
    favorites.insert(food, at: 0)
  }

  /// Swipe left: a favourite drops out (the screen removes its star); either way the name is hidden.
  ///
  /// Bỏ khỏi "Thêm nhanh".
  public func removeQuick(_ q: MealLog.QuickAdd) {
    let key = FoodSearch.nameKey(q.food.name)
    // A favourite that was also eaten lately must not come straight back as a recent.
    if q.favorite { favorites.removeAll { FoodSearch.nameKey($0.name) == key } }
    if hiddenQuick.count < Self.hiddenQuickLimit { hiddenQuick.insert(key) }
  }

  /// Undo for a failed write: put a favourite back where it was not.
  public func unpinQuick(_ food: MealLog.Food) {
    let key = FoodSearch.nameKey(food.name)
    favorites.removeAll { FoodSearch.nameKey($0.name) == key }
  }
  /// "Ăn lại bữa này" chỉ khi chưa có món nào — không bao giờ thay một bữa đang soạn.
  public var showsRepeat: Bool { items.isEmpty && !recentMeals.isEmpty && !saved }
  public private(set) var saving = false
  public private(set) var saved = false
  /// Id của bữa vừa lưu — để đổi loại bữa sau khi lưu (`retype`).
  public private(set) var savedId: String?
  /// Ids of the meals the last "eat like yesterday" copy queued, for `undo`.
  ///
  /// Các bữa lần "Ăn như hôm qua" vừa chép — để huỷ cả lần chép.
  public private(set) var copiedIds: [String] = []

  public var totals: MealLog.Totals { MealLog.totals(items) }
  public var canSave: Bool { !items.isEmpty && !saving && !saved }

  @ObservationIgnored private let source: any MealFoodSource
  @ObservationIgnored private let store: (any PlanWriteStore)?
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private let makeId: @Sendable () -> String
  @ObservationIgnored private let onEnqueued: @MainActor (OutboxEntry) -> Void
  @ObservationIgnored private let onChanged: @MainActor () -> Void
  @ObservationIgnored private var searchGeneration = 0
  @ObservationIgnored private var closed = false
  /// Bữa sổ này đã xếp hàng (theo id) — chỉ những bữa này huỷ được.
  @ObservationIgnored private var written: [String: OutboxEntry] = [:]
  /// Bữa hôm qua trước lần chép — huỷ cả lần chép thì hàng "Ăn như hôm qua" quay lại.
  @ObservationIgnored private var copiedFrom: [MealLog.RecentMeal] = []
  /// Database món trong app + món của người dùng, đã chuẩn hoá sẵn (`FoodSearch.Index`).
  @ObservationIgnored private var index: FoodSearch.Index
  /// Số lần đã ăn theo tên (`FoodSearch.eatenCounts`) — món quen nhích lên khi tìm.
  @ObservationIgnored private var eaten: [String: Int] = [:]
  /// Lịch sử tìm + món đã chọn sau tìm (trên máy, theo tài khoản); `nil` = không nhớ.
  public let memory: FoodSearchMemory?

  public init(
    userId: String, source: any MealFoodSource, store: (any PlanWriteStore)?, date: LocalDate? = nil,
    mealType: String? = nil, clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent,
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in },
    onChanged: @escaping @MainActor () -> Void = {},
    database: [FoodSearch.Candidate] = [],
    memory: FoodSearchMemory? = nil
  ) {
    self.userId = userId
    self.source = source
    self.index = FoodSearch.Index(database)
    self.memory = memory
    self.store = store
    self.clock = clock
    self.timeZone = timeZone
    self.makeId = makeId
    self.onEnqueued = onEnqueued
    self.onChanged = onChanged
    self.date = MealDiary.startDate(date, today: LocalDate(clock.nowMillis(), in: timeZone))
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let hour = cal.component(.hour, from: Date(timeIntervalSince1970: Double(clock.nowMillis().millis) / 1000))
    self.mealType = MealLog.mealType(mealType, hour: hour)
  }

  public func close() {
    closed = true
    searchGeneration += 1
  }

  /// Món gần đây, yêu thích, bữa gần đây. Đọc hỏng: không có hàng gợi ý ấy
  /// (như RN — `data` rỗng); ba lượt độc lập.
  public func loadRecents() async {
    guard !closed else { return }
    let source = self.source, userId = self.userId
    async let r = try? source.recentItems(userId: userId, limit: MealLog.recentReadLimit)
    async let f = try? source.favorites(userId: userId, limit: MealLog.favoritesLimit)
    async let m = try? source.recentMeals(userId: userId, limit: MealLog.recentMealsRead)
    let (rows, favs, meals) = await (r, f, m)
    guard !closed else { return }
    recents = MealLog.recentFoods(rows ?? [], mealType: mealType)
    favorites = (favs ?? []).compactMap(MealLog.Food.init(foodRow:))
    eaten = FoodSearch.eatenCounts(rows ?? [])
    // Món riêng có sao và món đã ăn (cả món nhập tay) tìm được cả khi mất mạng.
    index = index.merging(
      favorites.map { FoodSearch.Candidate(food: $0, kind: .own) }
        + recents.map { FoodSearch.Candidate(food: $0, kind: .recent) })
    recentMeals = MealLog.recentMeals(meals ?? [])
    let today = LocalDate(clock.nowMillis(), in: timeZone)
    // Bữa hôm nay còn trong hàng đợi (vừa chép / ghi lúc mất mạng) mà server chưa
    // thấy: cũng tính là "hôm nay đã ghi" — không đề nghị chép đôi.
    let queued = (try? await store?.pending(userId: userId)) ?? []
    guard !closed else { return }
    let queuedToday = queued.contains { e in
      e.kind == MealLog.kind
        && e.payload["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) }).map { LocalDate($0, in: timeZone) } == today
    }
    yesterdayMeals = queuedToday ? [] : MealLog.yesterdayMeals(meals ?? [], today: today, in: timeZone)
  }

  /// "Ăn như hôm qua": mỗi bữa hôm qua thành MỘT bữa hôm nay (cùng loại bữa,
  /// món, khẩu phần), tất cả vào hàng đợi trong một lần. Một lần cho mỗi sổ,
  /// như `save`.
  public func copyYesterday(online: Bool) async -> Outcome {
    let now = clock.nowMillis()
    // Sổ mở từ hôm qua: "hôm qua" của nó không còn là hôm qua. Không chép; màn dựng sổ mới cho ngày mới.
    guard !closed, !saving, !saved, !yesterdayMeals.isEmpty, let store, date == LocalDate(now, in: timeZone)
    else { return .unavailable }
    saving = true
    defer { if !closed { saving = false } }
    let stamp = MealLog.stamp(date, now: now, in: timeZone)
    let entries = yesterdayMeals.map { meal -> OutboxEntry in
      let items = meal.foods.map { f -> MealLog.Item in
        var it = f.food.item(id: makeId())
        it.servings = f.servings
        return it
      }
      return MealLog.entry(
        id: makeId(), itemIds: items.map { _ in makeId() }, userId: userId,
        mealType: MealLog.mealType(meal.mealType), dateTime: stamp, items: items, createdAt: now)
    }
    do {
      try await store.enqueue(entries)
    } catch {
      return .failed
    }
    saved = true
    copiedFrom = yesterdayMeals
    copiedIds = entries.map(\.id)
    for e in entries { written[e.id] = e }
    yesterdayMeals = []
    for e in entries { onEnqueued(e) }
    return .queued(online: online)
  }

  /// "Ghi như mọi khi" từ thông báo nhắc bữa (Kiệt 01/11): bữa quen của loại bữa theo
  /// giờ hiện tại (`MealLog.usualMeal`) vào hàng đợi, không mở màn. Trả bữa đã ghi;
  /// `nil` khi chưa có bữa quen / đọc hỏng / ghi hỏng.
  public func logUsual() async -> MealLog.RecentMeal? {
    guard !closed, !saving, !saved, let store,
      let rows = try? await source.recentMeals(userId: userId, limit: MealLog.recentMealsRead),
      let meal = MealLog.usualMeal(rows, mealType: mealType)
    else { return nil }
    saving = true
    defer { if !closed { saving = false } }
    let now = clock.nowMillis()
    let items = meal.foods.map { f -> MealLog.Item in
      var it = f.food.item(id: makeId())
      it.servings = f.servings
      return it
    }
    let entry = MealLog.entry(
      id: makeId(), itemIds: items.map { _ in makeId() }, userId: userId, mealType: mealType,
      dateTime: MealLog.stamp(date, now: now, in: timeZone), items: items, createdAt: now)
    do {
      try await store.enqueue([entry])
    } catch {
      return nil
    }
    saved = true
    savedId = entry.id
    onEnqueued(entry)
    return meal
  }

  /// Reopens the logger for another meal after a save or a copy, so one-tap "eat again" rows can
  /// log several meals in a row. Clears the draft and the saved marker; recent meals stay loaded.
  /// Does nothing while a save is running.
  ///
  /// Mở sổ cho bữa tiếp (Kiệt 04/12: "sao mấy nút này k bấm đc" — sau "Ăn như hôm qua" các hàng
  /// "Ăn lại" bấm không ghi gì, vì sổ chỉ ghi một lần). Chỉ "Ăn lại" gọi; màn Ghi bữa vẫn một lần.
  public func startNext() {
    guard !closed, !saving else { return }
    items = []
    saved = false
    savedId = nil
  }

  /// Undoes meals this logger queued (one "eat again" row, or a whole "eat like yesterday" copy
  /// via `copiedIds`): one undo command per meal, in one transaction. Ids it did not write are
  /// ignored. Undoing the whole copy brings yesterday's meals back for another copy.
  ///
  /// Huỷ bữa sổ này vừa ghi (Kiệt 04/12: bấm lại một lần để hoàn tác). Không gọi `onEnqueued`:
  /// đó là "đã ghi bữa" (đếm, widget); lệnh huỷ chỉ đẩy đồng bộ (`onChanged`).
  public func undo(_ ids: [String], online: Bool) async -> Outcome {
    guard !closed, !saving, let store else { return .unavailable }
    let now = clock.nowMillis()
    let entries = ids.compactMap { written[$0] }.map { MealLog.undo($0, at: now) }
    guard !entries.isEmpty else { return .unavailable }
    saving = true
    defer { if !closed { saving = false } }
    do {
      try await store.enqueue(entries)
    } catch {
      return .failed
    }
    for id in ids { written[id] = nil }
    if !copiedIds.isEmpty, copiedIds.allSatisfy({ written[$0] == nil }) {
      yesterdayMeals = copiedFrom
      copiedIds = []
      copiedFrom = []
    }
    onChanged()
    return .queued(online: online)
  }

  /// Repeats a past meal with the same foods and servings. By default the meal slot follows the
  /// current time, not the original meal; `keepingType` keeps the original slot instead, for
  /// surfaces whose row is labelled with that slot.
  ///
  /// "Ăn lại bữa này": đúng các món và khẩu phần đã ăn. Mặc định loại bữa theo giờ hiện tại
  /// (Kiệt 28/10: ăn lại bữa tối hôm qua lúc trưa thì là bữa trưa — sheet ghi bữa). `keepingType`:
  /// giữ loại bữa gốc — hàng "Ghi nhanh bữa quen" ghi rõ "Bữa trưa"… nên chạm là ghi vào đúng bữa
  /// ấy (Kiệt 04/12: "lưu sẽ bị tính vào bữa tối dù có ghi ở mục nào").
  public func repeatMeal(_ meal: MealLog.RecentMeal, keepingType: Bool = false) {
    guard showsRepeat else { return }
    if keepingType, MealDiary.order.contains(meal.mealType) { mealType = meal.mealType }
    items = meal.foods.map { f in
      var it = f.food.item(id: makeId())
      it.servings = f.servings
      return it
    }
  }

  /// Changes the per-serving numbers of one item; `false` when a field is out of range.
  /// `base` is the item as it was when editing started: edits applied while typing keep its
  /// "source never reported" flags even if a field is typed into and then cleared again.
  ///
  /// Sửa số một khẩu phần của một món; `false` khi có ô ngoài dải.
  @discardableResult
  public func edit(
    _ id: String, kcal: String, protein: String, carbs: String, fat: String, from base: MealLog.Item? = nil
  ) -> Bool {
    guard !saved, let i = items.firstIndex(where: { $0.id == id }),
      var it = MealLog.edited(base ?? items[i], kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    else { return false }
    it.servings = items[i].servings
    items[i] = it
    return true
  }

  /// Tìm theo chữ đang gõ (bên gọi lo trễ 250 ms). Dưới 2 ký tự thì không tìm.
  ///
  /// 03/12: kết quả từ database trong app hiện NGAY (không chờ mạng, chạy cả khi mất mạng); rồi lượt
  /// hỏi server gộp thêm món riêng của người dùng và id của món thư viện, xếp lại. Server hỏng mà
  /// database có kết quả thì không báo lỗi. Không ra món nào → tự tìm theo chữ đã sửa chính tả.
  public func search(_ text: String) async {
    guard !closed else { return }
    searchGeneration += 1
    let gen = searchGeneration
    let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
    results = nil
    correctedQuery = nil
    partialMatch = false
    searchFailed = false
    guard q.count >= MealLog.searchMinLength else {
      suggestions = []
      return
    }
    if index.count > 0 { show(q, in: index) }
    do {
      let rows = try await source.search(q, limit: MealLog.searchLimit)
      guard !closed, gen == searchGeneration else { return }
      let more = MealLog.dedupeSeedShadows(rows).compactMap { r -> FoodSearch.Candidate? in
        guard let food = MealLog.Food(foodRow: r) else { return nil }
        let names = ["name", "name_vi", "name_en", "name_es"].compactMap { r[$0]?.stringValue }
        return FoodSearch.Candidate(food: food, names: names, kind: JS.present(r["user_id"]) ? .own : .server)
      }
      let merged = index.merging(more)
      // Món riêng mới thấy (tạo ở máy khác) ở lại cho các lần gõ sau.
      index = index.merging(more.filter { $0.kind == .own })
      show(q, in: merged)
    } catch {
      guard !closed, gen == searchGeneration else { return }
      if (results ?? []).isEmpty {
        results = []
        searchFailed = true
      }
    }
  }

  private func show(_ q: String, in index: FoodSearch.Index) {
    var habits = FoodSearch.Habits(eaten: eaten, favorites: Set(favorites.map { FoodSearch.nameKey($0.name) }))
    habits.picks = memory?.picks(for: q) ?? [:]
    suggestions = FoodSearch.completions(index, query: q, habits: habits)
    partialMatch = false
    correctedQuery = nil
    let direct = FoodSearch.rank(index, query: q, habits: habits)
    guard direct.isEmpty else {
      results = direct
      return
    }
    // Không món nào khớp đủ mọi từ (Kiệt 20/12): gõ từ ba từ trở lên thì "gần giống" trước sửa chính
    // tả — "banh can tom" ra "Bánh canh cua", không bị sửa thành món canh; hai từ thì sửa chính tả trước.
    let words = FoodText.tokens(q).count
    let near = { FoodSearch.rankPartial(index, query: q, habits: habits) }
    if words >= 3, case let found = near(), !found.isEmpty {
      results = found
      partialMatch = true
      return
    }
    if let fixed = FoodSearch.correction(q, in: index) {
      var fixedHabits = habits
      fixedHabits.picks = memory?.picks(for: fixed) ?? [:]
      let found = FoodSearch.rank(index, query: fixed, habits: fixedHabits)
      if !found.isEmpty {
        results = found
        correctedQuery = fixed
        return
      }
    }
    let found = words >= 3 ? [] : near()
    results = found
    partialMatch = !found.isEmpty
  }

  /// What one `add` did, so a one-tap add (barcode) can be undone exactly:
  /// a merged row goes back to its previous servings, a new row is removed.
  ///
  /// Kết quả một lần `add` để Hoàn tác đúng: dòng gộp trả khẩu phần cũ,
  /// dòng mới thì bỏ hẳn.
  public enum AddOutcome: Sendable, Equatable {
    case added(id: String, resultingServings: Double)
    case merged(id: String, previousServings: Double, resultingServings: Double)
    case refused
  }

  /// Thêm một món chọn từ kết quả tìm `query`: nhớ lựa chọn để lần sau món này lên đầu.
  public func add(_ food: MealLog.Food, searched query: String) {
    add(food)
    memory?.recordPick(query: correctedQuery ?? query, foodName: food.name)
  }

  /// Adds one serving of `food`; if the tray already holds it, that row gets one more serving instead
  /// of a duplicate row (Kiệt 10/12: two "Greek Yogurt" rows).
  ///
  /// Thêm một khẩu phần; món đã có trong khay thì tăng khẩu phần dòng ấy, không thêm dòng trùng.
  public func add(_ food: MealLog.Food) { _ = addReversible(food) }

  /// `add` that reports what it did, for the barcode undo toast (NUT-02).
  @discardableResult
  public func addReversible(_ food: MealLog.Food) -> AddOutcome {
    guard !saved else { return .refused }
    if let i = items.firstIndex(where: { MealLog.same($0, food) }) {
      let previous = items[i].servings
      items[i].servings = min(previous + 1, MealDiary.servingsRange.upperBound)
      return .merged(id: items[i].id, previousServings: previous, resultingServings: items[i].servings)
    }
    let item = food.item(id: makeId())
    items.append(item)
    return .added(id: item.id, resultingServings: item.servings)
  }

  /// Reverses one `addReversible`, but only while the row still holds
  /// exactly the servings the add left behind. If the person has since
  /// stepped the servings themselves (or removed the row), undo is a
  /// no-op — it never clobbers their edit or resurrects a removed row.
  ///
  /// Hoàn tác chỉ khi khẩu phần còn đúng giá trị sau khi thêm; người
  /// dùng đã tự sửa thì không đụng vào.
  public func undoAdd(_ outcome: AddOutcome) {
    guard !saved else { return }
    switch outcome {
    case .added(let id, let resulting):
      if let i = items.firstIndex(where: { $0.id == id }), items[i].servings == resulting {
        items.remove(at: i)
      }
    case .merged(let id, let previous, let resulting):
      if let i = items.firstIndex(where: { $0.id == id }), items[i].servings == resulting {
        items[i].servings = previous
      }
    case .refused:
      break
    }
  }

  /// Món nhập tay; `false` khi form chưa hợp lệ.
  @discardableResult
  public func addCustom(name: String, kcal: String, protein: String, carbs: String, fat: String) -> Bool {
    guard !saved,
      let it = MealLog.customItem(id: makeId(), name: name, kcal: kcal, protein: protein, carbs: carbs, fat: fat)
    else { return false }
    items.append(it)
    return true
  }

  public func setServings(_ id: String, _ servings: Double) {
    guard let i = items.firstIndex(where: { $0.id == id }), MealDiary.servingsRange.contains(servings) else { return }
    items[i].servings = servings
  }

  public func remove(_ id: String) { items.removeAll { $0.id == id } }

  /// Lưu: luôn qua hàng đợi bền; một lần cho mỗi màn.
  public func save(online: Bool) async -> Outcome {
    guard !closed, canSave, let store else { return .unavailable }
    saving = true
    defer { if !closed { saving = false } }
    let now = clock.nowMillis()
    let entry = MealLog.entry(
      id: makeId(), itemIds: items.map { _ in makeId() }, userId: userId, mealType: mealType,
      dateTime: MealLog.stamp(date, now: now, in: timeZone), items: items, createdAt: now)
    do {
      try await store.enqueue([entry])
    } catch {
      return .failed
    }
    saved = true
    savedId = entry.id
    written[entry.id] = entry
    onEnqueued(entry)
    return .queued(online: online)
  }

  /// Đổi loại bữa của bữa VỪA lưu — không bắt buộc (Kiệt 22/10). Một lệnh outbox
  /// riêng, xếp sau bản ghi bữa. Trả `false` khi chưa lưu / cùng loại / ghi hỏng.
  @discardableResult
  public func retype(_ type: String) async -> Bool {
    guard saved, let savedId, let store, type != mealType, MealDiary.order.contains(type) else { return false }
    let entry = MealLog.retype(mealId: savedId, userId: userId, mealType: type, at: clock.nowMillis())
    do {
      try await store.enqueue([entry])
    } catch {
      return false
    }
    mealType = type
    onChanged()
    return true
  }
}
