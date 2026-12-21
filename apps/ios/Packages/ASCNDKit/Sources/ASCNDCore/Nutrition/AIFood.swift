public import Foundation

/// Nutrition AI features: `scan-food` and `ai-meal-suggest`.
///
/// Hai tính năng AI của Dinh dưỡng (#527, chủ dự án bật 13/10) — `scan-food`
/// (`app/scan-food.tsx`) và `ai-meal-suggest` (`components/ascnd/ai-meal-suggest.tsx`)
/// @ fac9ac2. Core chỉ dựng thân yêu cầu và đọc trả lời; lời gọi qua `EdgeCaller`.
public enum AIFood {
  // MARK: - Chụp món

  /// `ScanMode` của RN (hàm nhận thêm "barcode", app không dùng).
  public enum ScanMode: String, Sendable, Hashable, CaseIterable { case food, label }

  /// `MAX_IMAGE_CHARS` của `scan-food`: base64 dài hơn thì hàm từ chối (413).
  public static let maxImageChars = 4_000_000

  /// Longest correction note the app sends (the function cuts at 200 too).
  public static let maxNoteChars = 200

  /// Request body for `scan-food`: `{ image_base64, lang, mode, note? }`.
  ///
  /// `note` is the person's own correction ("this is brown rice, half a bowl"),
  /// sent when they re-analyse the same photo. Blank notes are dropped; an older
  /// function ignores the field.
  ///
  /// Thân yêu cầu; `note` là lời người dùng sửa cho AI khi phân tích lại.
  public static func scanBody(imageBase64: String, lang: String, mode: ScanMode, note: String? = nil)
    -> [String: JSONValue]
  {
    var body: [String: JSONValue] = [
      "image_base64": .string(imageBase64), "lang": .string(lang), "mode": .string(mode.rawValue),
    ]
    let trimmed = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty { body["note"] = .string(String(trimmed.prefix(maxNoteChars))) }
    return body
  }

  /// Where an item's numbers come from (R2 provenance), in precedence order
  /// (ADR-3): `label` (read off the package in hand) beats a barcode-exact
  /// branded record, which beats a FoodDatabase exact/strong match
  /// (`ascndDatabase`), which beats a generic USDA record (`usda`), which
  /// beats an AI estimate. Enrichment never overwrites a higher source.
  ///
  /// Nguồn số theo thứ tự ưu tiên: nhãn > branded exact > database ASCND >
  /// USDA generic > AI ước tính; enrich không bao giờ ghi đè nguồn cao hơn.
  public enum Source: String, Sendable, Hashable {
    case label
    case usda
    case ascndDatabase = "ascnd_database"
    case aiEstimate = "ai_estimate"
  }

  /// How sure the model is about one item (`confidence` from `scan-food`).
  ///
  /// Mức chắc chắn của AI cho một món; `low` thì app nhắc người dùng kiểm lại.
  public enum Confidence: String, Sendable, Hashable, CaseIterable { case high, medium, low }

  /// Một món AI thấy — số của MỘT khẩu phần như `ScannedFood`.
  public struct ScannedItem: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var kcal: Double
    public var protein: Double
    public var carbs: Double
    public var fat: Double
    public var fiber: Double
    public var servingG: Double
    /// Human-readable portion the model saw ("1 bát", "2 slices"); nil from older functions.
    public var portion: String?
    /// Model confidence; nil from older functions.
    public var confidence: Confidence?
    /// Where the item is in the photo; nil from older functions or when the model gave none.
    public var box: Box?
    public var source: Source = .aiEstimate
    /// Server USDA match kind ("branded"/"generic"); nil for other sources.
    public var matchKind: String?
    public var matchConfidence: Double?
    /// Nutrients the source never reported (placeholder 0, shown as "—"):
    /// a label without a fiber line keeps the item, flagged, instead of
    /// inventing fiber 0 or dropping the whole label read.
    public var missing: Set<MissingNutrient> = []

    /// A rectangle as fractions of the photo (0…1), top-left origin.
    ///
    /// Vị trí món trên ảnh, theo phần của chiều rộng / cao, gốc trên trái.
    public struct Box: Sendable, Hashable {
      public var x: Double
      public var y: Double
      public var w: Double
      public var h: Double
      public init(x: Double, y: Double, w: Double, h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
      }

      /// Rebuilt like the function does: four finite numbers, clipped into the image, nil if tiny.
      public init?(_ json: JSONValue?) {
        guard let x0 = json?["x"]?.doubleValue, let y0 = json?["y"]?.doubleValue,
          let w0 = json?["w"]?.doubleValue, let h0 = json?["h"]?.doubleValue,
          [x0, y0, w0, h0].allSatisfy(\.isFinite)
        else { return nil }
        let x = min(max(x0, 0), 1)
        let y = min(max(y0, 0), 1)
        let w = min(max(w0, 0), 1 - x)
        let h = min(max(h0, 0), 1 - y)
        guard w >= 0.02, h >= 0.02 else { return nil }
        self.init(x: x, y: y, w: w, h: h)
      }
    }

    public init(
      id: String, name: String, kcal: Double, protein: Double, carbs: Double, fat: Double, fiber: Double = 0,
      servingG: Double = 0, portion: String? = nil, confidence: Confidence? = nil, box: Box? = nil
    ) {
      self.id = id
      self.name = name
      self.kcal = kcal
      self.protein = protein
      self.carbs = carbs
      self.fat = fat
      self.fiber = fiber
      self.servingG = servingG
      self.portion = portion
      self.confidence = confidence
      self.box = box
    }

    /// Thành món tìm được của màn Ghi bữa (không gắn `food_items`).
    public func mealFood() -> MealLog.Food {
      MealLog.Food(
        id: id, foodItemId: nil, name: name, kcal: kcal, protein: protein, carbs: carbs, fat: fat,
        fiber: fiber, missing: missing)
    }
  }

  /// `normalize` + `.filter(kcal > 0)` của RN: mọi số `Math.round(x || 0)`;
  /// món không có tên bị bỏ (RN giữ tên rỗng — một hàng không tên trong nhật ký
  /// không giúp được ai).
  /// Reads a `scan-food` answer for the mode the photo was taken in.
  ///
  /// Label mode is the top of the precedence order (NUT-01): the numbers
  /// read off the package are never enriched or overwritten — not by the
  /// bundled FoodDatabase, not by a server USDA match — and every item is
  /// labelled `.label`. Food mode keeps the R2/R3 order: USDA branded
  /// exact > FoodDatabase exact/strong > USDA generic > AI estimate.
  ///
  /// Chế độ nhãn: số trên nhãn không bao giờ bị enrich/ghi đè, nguồn
  /// `.label`; chế độ món giữ thứ tự ưu tiên R2/R3.
  public static func scannedItems(
    _ body: JSONValue?, mode: ScanMode = .food, makeId: () -> String = { UUID().uuidString.lowercased() }
  ) -> [ScannedItem] {
    guard case .array(let rows)? = body?["items"] else { return [] }
    return rows.compactMap { r -> ScannedItem? in
      let name = (r["food_name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      // Defence in depth behind the function's own gate (audit 16/12/2026):
      // a missing or negative macro is not a measured zero. The item is
      // dropped visibly rather than logged with invented numbers.
      func measured(_ key: String, max: Double) -> Double? {
        guard let v = r[key]?.doubleValue, v.isFinite, v >= 0, v <= max else { return nil }
        return JS.round(v)
      }
      // kcal/protein/carbs/fat are the log's core: missing or invalid drops
      // the item rather than logging invented numbers. Fiber is the one
      // nutrient labels routinely omit, so a missing fiber keeps the item
      // flagged `.fiber` (shown "—"), never a measured-looking 0.
      guard !name.isEmpty, let kcal = measured("kcal", max: MealLog.kcalBounds.upperBound), kcal > 0,
        let protein = measured("protein_g", max: MealLog.macroBounds.upperBound),
        let carbs = measured("carbs_g", max: MealLog.macroBounds.upperBound),
        let fat = measured("fat_g", max: MealLog.macroBounds.upperBound)
      else { return nil }
      let fiber = measured("fiber_g", max: MealLog.macroBounds.upperBound)
      let portion = (r["portion_desc"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      var item = ScannedItem(
        id: makeId(), name: String(name.prefix(120)), kcal: kcal, protein: protein, carbs: carbs,
        fat: fat, fiber: fiber ?? 0, servingG: measured("serving_g", max: 5_000) ?? 0,
        portion: portion.isEmpty ? nil : String(portion.prefix(60)),
        confidence: r["confidence"]?.stringValue.flatMap(Confidence.init(rawValue:)),
        box: ScannedItem.Box(r["box"]))
      if fiber == nil { item.missing.insert(.fiber) }
      if item.servingG <= 0 { item.missing.insert(.serving) }
      if mode == .label {
        // The package in hand outranks every database (ADR-3): keep the
        // label's own numbers exactly as read, whatever the server called
        // them, and never run the local match below.
        item.source = .label
        return item
      }
      item.source = r["source"]?.stringValue.flatMap(Source.init(rawValue:)) ?? .aiEstimate
      // A server claiming "label" outside label mode is not provenance we
      // can trust for a food photo; it reads as the estimate it is.
      if item.source == .label { item.source = .aiEstimate }
      item.matchKind = r["match_kind"]?.stringValue
      item.matchConfidence = r["match_confidence"]?.doubleValue
      // Local reference match (R2/R3 priority): USDA branded exact >
      // FoodDatabase exact/strong > USDA generic > AI estimate. A generic
      // USDA record never overrides a reliable local (Vietnamese) match;
      // a branded exact record is never replaced. Only exact/strong local
      // name matches count, scaled to the AI-estimated portion.
      if (item.source == .aiEstimate || (item.source == .usda && item.matchKind == "generic")),
        item.servingG > 0,
        let hit = FoodMatch.best(item.name, in: FoodDatabase.all.flatMap { e in
          e.names.values.map { MealLog.Food(id: "db:\(e.id)", foodItemId: nil, name: $0, kcal: e.kcal, protein: e.protein, carbs: e.carbs, fat: e.fat, fiber: e.fiber) }
        }),
        let entry = FoodDatabase.all.first(where: { "db:\($0.id)" == hit.food.id })
      {
        let f = item.servingG / entry.servingG
        item.kcal = JS.round(entry.kcal * f)
        item.protein = JS.round(entry.protein * f)
        item.carbs = JS.round(entry.carbs * f)
        item.fat = JS.round(entry.fat * f)
        item.fiber = JS.round(entry.fiber * f)
        item.missing.remove(.fiber)
        item.source = .ascndDatabase
        item.matchKind = nil
        item.matchConfidence = hit.confidence == .exact ? 1 : 0.85
      }
      return item
    }
  }

  // MARK: - Gợi ý món

  /// `meal_type` gửi đi: sáu bữa của nhật ký, còn lại "any".
  public static func suggestBody(mealType: String?, lang: String, date: LocalDate, tzOffsetMinutes: Int)
    -> [String: JSONValue]
  {
    let meal = mealType.flatMap { MealDiary.order.contains($0) ? $0 : nil } ?? "any"
    return [
      "meal_type": .string(meal), "lang": .string(lang), "date": .string(date.description),
      "tzOffset": .number(Double(tzOffsetMinutes)),
    ]
  }

  /// Một gợi ý (`MealSuggestion`).
  public struct Suggestion: Sendable, Hashable, Identifiable {
    public let id: Int
    public let name: String
    public let description: String
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    /// Fibre when the answer reported it; `nil` is missing, never a
    /// measured 0. The current function sends no fibre at all.
    ///
    /// Chất xơ khi trả lời có báo; `nil` là thiếu, không phải 0 đã đo.
    public let fiber: Double?
    public let ingredients: [String]
    public let prepMinutes: Int?

    /// Thêm vào bữa như một món tự nhập, một khẩu phần (native: RN chỉ cho xem).
    public func mealFood(id: String) -> MealLog.Food {
      MealLog.Food(
        id: id, foodItemId: nil, name: name, kcal: kcal, protein: protein, carbs: carbs, fat: fat,
        fiber: fiber ?? 0, missing: fiber == nil ? [.fiber] : [])
    }
  }

  /// Reads the `ai-meal-suggest` answer with the same rules the function
  /// applies to the model (`suggestions.ts`): a missing or implausible
  /// macro drops the suggestion instead of becoming a measured 0, numbers
  /// are never clamped into range, and a prep time beyond a day drops it
  /// too — the old `Int(prep)` trapped on a huge value. Fibre is the one
  /// optional nutrient: absent stays missing, flagged on the tray item.
  ///
  /// Đọc gợi ý theo đúng luật phía server: thiếu/sai macro thì bỏ món,
  /// không thành 0, không clamp; prep quá một ngày cũng bỏ (trước đây
  /// `Int(prep)` crash với số khổng lồ).
  public static func suggestions(_ body: JSONValue?) -> [Suggestion] {
    guard case .array(let rows)? = body?["suggestions"] else { return [] }
    func measured(_ v: JSONValue?, max: Double) -> Double? {
      guard let x = v?.doubleValue, x.isFinite, x >= 0, x <= max else { return nil }
      return JS.round(x)
    }
    var out: [Suggestion] = []
    for r in rows.prefix(12) {
      if out.count >= 3 { break }
      let name = (r["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, name.count <= 120,
        let kcal = measured(r["kcal"], max: 3_000), kcal > 0,
        let protein = measured(r["protein_g"], max: 500),
        let carbs = measured(r["carbs_g"], max: 500),
        let fat = measured(r["fat_g"], max: 500)
      else { continue }
      // kcal and macros must describe the same meal (server's rule).
      let macroKcal = 4 * protein + 4 * carbs + 9 * fat
      guard macroKcal <= kcal * 1.4 + 40, kcal <= 300 || macroKcal >= kcal * 0.3 else { continue }
      let description = (r["description"]?.stringValue ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard r["description"] == nil || r["description"]?.stringValue != nil,
        description.count <= 300
      else { continue }
      var ingredients: [String] = []
      if let raw = r["ingredients"] {
        guard case .array(let xs) = raw, xs.count <= 30 else { continue }
        var malformed = false
        for x in xs {
          guard let s = x.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            malformed = true
            break
          }
          if s.isEmpty { continue }
          if s.count > 120 { malformed = true; break }
          ingredients.append(s)
        }
        if malformed { continue }
      }
      var prepMinutes: Int?
      if let raw = r["prep_time_min"] {
        guard let prep = measured(raw, max: 1_440) else { continue }
        prepMinutes = prep > 0 ? Int(prep) : nil
      }
      var fiber: Double?
      if let raw = r["fiber_g"], raw != .null {
        guard let f = measured(raw, max: 500) else { continue }
        fiber = f
      }
      out.append(
        Suggestion(
          id: out.count, name: name, description: description, kcal: kcal,
          protein: protein, carbs: carbs, fat: fat, fiber: fiber,
          ingredients: ingredients, prepMinutes: prepMinutes))
    }
    return out
  }

  // MARK: - Ước lượng từ mô tả (Tự nhập món)

  /// Longest description sent to `ai-log-parse` in estimate mode (the function cuts at 600).
  public static let maxDescribeChars = 300

  /// Request body for the macro estimate of a typed description (`ai-log-parse`, `mode: "estimate"`,
  /// 14/12/2026). `nil` when the description is too short to say anything about.
  ///
  /// Thân yêu cầu ước lượng macro từ mô tả gõ tay; mô tả dưới 2 ký tự thì không gửi.
  public static func estimateBody(text: String, lang: String) -> [String: JSONValue]? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.count >= 2 else { return nil }
    return ["mode": .string("estimate"), "text": .string(String(t.prefix(maxDescribeChars))), "lang": .string(lang)]
  }

  /// What the estimate answered.
  ///
  /// `unclear`: the words did not identify a food — the form asks for a better description.
  /// `outdatedServer`: the deployed function predates estimate mode (it answered with log-parse
  /// items), so the feature is not on the server yet.
  public enum Estimate: Sendable, Hashable {
    case ok(name: String, portion: String?, kcal: Double, protein: Double, carbs: Double, fat: Double)
    case unclear
    case outdatedServer
  }

  /// Reads the estimate answer. Numbers outside the manual-entry bounds, or a zero kcal, count as
  /// `unclear` — the form never prefills a number it would itself reject.
  ///
  /// Đọc trả lời ước lượng; số ngoài dải của form hay kcal 0 coi như `unclear`.
  public static func estimate(_ body: JSONValue?) -> Estimate {
    guard body?["mode"]?.stringValue == "estimate" else { return .outdatedServer }
    guard body?["status"]?.stringValue == "ok" else { return .unclear }
    let name = (body?["name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let kcal = rounded(body?["kcal"])
    let macros = [body?["protein_g"], body?["carbs_g"], body?["fat_g"]].map(rounded)
    guard !name.isEmpty, kcal > 0, MealLog.kcalBounds.contains(kcal),
      macros.allSatisfy({ MealLog.macroBounds.contains($0) })
    else { return .unclear }
    let portion = (body?["portion"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return .ok(
      name: String(name.prefix(80)), portion: portion.isEmpty ? nil : String(portion.prefix(60)),
      kcal: kcal, protein: macros[0], carbs: macros[1], fat: macros[2])
  }

  /// `Math.round(x || 0)`; số âm / hỏng thành 0.
  static func rounded(_ v: JSONValue?) -> Double {
    let x = JS.number(v)
    guard x.isFinite, x > 0 else { return 0 }
    return JS.round(x)
  }
}
