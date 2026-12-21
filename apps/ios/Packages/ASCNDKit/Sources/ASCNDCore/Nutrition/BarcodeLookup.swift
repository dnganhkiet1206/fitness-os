public import Foundation

/// Barcode lookup via Open Food Facts.
///
/// Tra mã vạch qua Open Food Facts (#527, `scan-barcode`) — `lookupBarcode` của
/// `app/scan-barcode.tsx` @ fac9ac2, port nguyên văn phần đọc trả lời; lời gọi
/// mạng ở app (Core build được trên Linux, không kéo `URLSession`).
///
/// Như RN:
/// - một sản phẩm = MỘT khẩu phần: `serving_quantity`, không có thì
///   `product_quantity`, không có nữa thì 100 g; mọi số `Math.round` theo khẩu
///   phần ấy;
/// - kcal là `energy-kcal_100g`, thiếu thì `energy-kcal`, thiếu nữa thì 0;
/// - tên: bản tiếng Việt (chỉ khi app đang tiếng Việt) → tên chung → tên tiếng
///   Anh → chính mã vạch;
/// - `status` khác 1, không có `product`, HTTP lỗi → không tìm thấy.
///
/// Golden: `barcode-golden.json` sinh từ chính hàm RN (`gen-barcode.mjs`).
public enum BarcodeLookup {
  /// Món đọc được — cùng các trường với `ScannedFood` của `scan-bridge.ts`.
  /// Số là `Double` vì RN để `NaN` đi xuyên (khẩu phần là chuỗi hỏng).
  public struct Food: Sendable, Hashable {
    public let foodName: String
    public let kcal: Double
    public let proteinG: Double
    public let carbsG: Double
    public let fatG: Double
    public let fiberG: Double
    /// Grams (or ml) in one serving; 0 when the label serving is known only
    /// as a phrase ("1 bar") and its weight is not.
    public let servingG: Double
    /// Brand as Open Food Facts lists it (`brands`), when present.
    public let brand: String?
    /// The label's serving phrase (`serving_size`), preserved verbatim.
    public let portion: String?
    /// Which record these numbers came from (provenance for the tray).
    public let origin: Origin
    /// True only when `servingG` is the label's own serving weight. False
    /// when the numbers are per 100 g by fallback, or one label serving of
    /// unknown weight (`servingG == 0`) — never present either as exact.
    public let servingKnown: Bool
    /// Nutrients the record never reported (placeholder 0, shown "—").
    public let missing: Set<MissingNutrient>
    /// Unit of the per-100 basis ("g" / "ml") when the numbers are per 100
    /// by fallback; `nil` when the serving is known or its weight is not.
    ///
    /// Đơn vị của basis trên 100 khi số là số fallback; khẩu phần đã biết
    /// hay chưa rõ trọng lượng thì `nil`.
    public let per100Unit: String?

    /// Where a barcode record came from. `usdaBranded` is the exact-GTIN
    /// FoodData Central fallback, second only to the label itself (ADR-3).
    public enum Origin: String, Sendable, Hashable {
      case openFoodFacts = "open_food_facts"
      case usdaBranded = "usda_branded"
    }

    public init(
      foodName: String, kcal: Double, proteinG: Double, carbsG: Double, fatG: Double, fiberG: Double,
      servingG: Double, brand: String? = nil, portion: String? = nil,
      origin: Origin = .openFoodFacts, servingKnown: Bool = true, missing: Set<MissingNutrient> = [],
      per100Unit: String? = nil
    ) {
      self.foodName = foodName
      self.kcal = kcal
      self.proteinG = proteinG
      self.carbsG = carbsG
      self.fatG = fatG
      self.fiberG = fiberG
      self.servingG = servingG
      self.brand = brand
      self.portion = portion
      self.origin = origin
      self.servingKnown = servingKnown
      self.missing = missing
      self.per100Unit = per100Unit
    }
  }

  /// Loại mã camera nhận (`barcodeScannerSettings.barcodeTypes`).
  public static let symbologies = ["ean13", "ean8", "upc_a", "upc_e", "code128"]

  /// `https://world.openfoodfacts.org/api/v2/product/<mã>.json`. Mã chỉ giữ
  /// ký tự an toàn cho đường dẫn (mã vạch là chữ số; Code 128 có thể có chữ).
  public static func url(_ code: String) -> URL? {
    // UPC-A is 12 digits; Open Food Facts keys it as EAN-13 with a leading
    // zero (which is also how VisionKit reports it). A hand-typed UPC-A must
    // reach the same product instead of a 404-shaped "not found".
    let normalized =
      code.count == 12 && code.allSatisfy(\.isNumber) ? "0" + code : code
    let safe = normalized.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#")))
    guard let safe, !safe.isEmpty else { return nil }
    return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(safe).json")
  }

  /// Đọc trả lời (`res.json()`). `ok == false` (HTTP lỗi) → `nil`.
  ///
  /// `packageAsServing`: `true` = luật RN (thiếu `serving_quantity` thì CẢ GÓI
  /// `product_quantity` là một khẩu phần — golden khoá đúng luật này); `false` =
  /// luật của app native (thiết kế lại 13/10): thiếu khẩu
  /// phần thì 100 g — số của nhãn là trên 100 g, cả hũ 400 g Nutella thành một
  /// lần thêm 2.156 kcal là sai cho gần như mọi người.
  public static func parse(
    _ body: JSONValue?, ok: Bool, code: String, lang: String, packageAsServing: Bool = true
  ) -> Food? {
    guard ok, let body else { return nil }
    // `json.status !== 1`: so sánh nghiêm ngặt — chuỗi "1" không phải 1.
    guard case .number(let status)? = body["status"], status == 1 else { return nil }
    guard let p = body["product"], JS.truthyValue(p) else { return nil }
    if !packageAsServing { return parseNative(p, code: code, lang: lang) }
    let n = p["nutriments"].flatMap { JS.truthyValue($0) ? $0 : nil }

    let servingG: Double
    if let sq = p["serving_quantity"], JS.truthyValue(sq) {
      servingG = JS.number(sq)
    } else if packageAsServing, let pq = p["product_quantity"], JS.truthyValue(pq) {
      servingG = JS.number(pq)
    } else {
      servingG = 100
    }
    let factor = servingG / 100

    /// `(a || b || 0) * factor` rồi `Math.round`.
    func per(_ keys: String...) -> Double {
      let v = keys.lazy.compactMap { n?[$0] }.first { JS.truthyValue($0) }
      return JS.round((v.map { JS.number($0) } ?? 0) * factor)
    }

    // Tên tiếng Việt chỉ được xét khi app đang tiếng Việt (`lang === 'vi' ? … : null`).
    var names: [JSONValue?] = [p["product_name"], p["product_name_en"]]
    if lang.hasPrefix("vi") && lang.count == 2 { names.insert(p["product_name_vi"], at: 0) }
    let name = names.lazy.compactMap { $0 }.first { JS.truthyValue($0) }.map(text) ?? code

    return Food(
      foodName: name,
      kcal: per("energy-kcal_100g", "energy-kcal"),
      proteinG: per("proteins_100g"),
      carbsG: per("carbohydrates_100g"),
      fatG: per("fat_100g"),
      fiberG: per("fiber_100g"),
      servingG: servingG)
  }

  // MARK: - Native rules (audit 16/12/2026)

  /// The native reading of an Open Food Facts product.
  ///
  /// Basis discipline is the whole point: `<nutrient>_100g` is scaled by
  /// serving/100, `<nutrient>_serving` is already one label serving and is
  /// never scaled, and the unsuffixed `<nutrient>` follows
  /// `nutrition_data_per`. The two bases are only combined when the serving
  /// weight is actually known; with no known serving the product is read
  /// per 100 g, or — when only per-serving values exist — as one label
  /// serving of unknown weight (`servingG == 0`, phrase preserved).
  ///
  /// Missing is not zero: a product with no usable energy value is not a
  /// 0-kcal food, it is a product we cannot log honestly, so it reads as
  /// not found. A present 0 (water, diet soda) is a real zero and logs.
  /// Implausible values (negative, >100 g of a macro per 100 g, >1,000
  /// kcal per 100 g) are treated as absent rather than clamped into
  /// plausible-looking numbers.
  private static func parseNative(_ p: JSONValue, code: String, lang: String) -> Food? {
    let n = p["nutriments"]
    func num(_ key: String) -> Double? {
      guard let v = n?[key]?.doubleValue, v.isFinite else { return nil }
      return v
    }
    /// A per-100g value inside physical bounds, or nil.
    func per100(_ key: String, max: Double) -> Double? {
      guard let v = num(key), v >= 0, v <= max else { return nil }
      return v
    }
    /// A per-serving value inside the diary's own bounds, or nil.
    func perServing(_ key: String, max: Double) -> Double? {
      guard let v = num(key), v >= 0, v <= max else { return nil }
      return v
    }

    let servingPhrase = p["serving_size"]?.stringValue?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let knownServing: Double? = {
      if let sq = p["serving_quantity"]?.doubleValue, sq.isFinite, sq > 0, sq <= 5_000 { return sq }
      return servingPhrase.flatMap(servingGrams)
    }()
    let dataPerServing = p["nutrition_data_per"]?.stringValue == "serving"

    // Energy first: no usable energy, no food. kJ is converted, never
    // silently read as kcal.
    let kcal100 = per100("energy-kcal_100g", max: 1_000)
      ?? per100("energy-kj_100g", max: 4_184).map { $0 / 4.184 }
      ?? (dataPerServing ? nil : per100("energy-kcal", max: 1_000))
    let kcalServing = perServing("energy-kcal_serving", max: MealLog.kcalBounds.upperBound)
      ?? (dataPerServing ? perServing("energy-kcal", max: MealLog.kcalBounds.upperBound) : nil)
    guard kcal100 != nil || kcalServing != nil else { return nil }

    // One nutrient, resolved to the chosen serving without mixing bases.
    // Absent or implausible is missing (flagged, shown "—"), never a
    // measured-looking 0 (NUT-02).
    func nutrient(_ base: String, servingG: Double, servingKnown: Bool) -> Double? {
      if let v = per100("\(base)_100g", max: 100) { return JS.round(v * servingG / 100) }
      if servingKnown, let v = perServing("\(base)_serving", max: MealLog.macroBounds.upperBound) {
        return JS.round(v)
      }
      if !servingKnown, kcal100 == nil, let v = perServing("\(base)_serving", max: MealLog.macroBounds.upperBound) {
        return JS.round(v)
      }
      return nil
    }

    let servingG: Double
    let servingKnown: Bool
    let kcal: Double
    if let known = knownServing {
      servingG = known
      servingKnown = true
      kcal = kcal100.map { JS.round($0 * known / 100) } ?? JS.round(kcalServing ?? 0)
    } else if let kcal100 {
      servingG = 100
      servingKnown = false
      kcal = JS.round(kcal100)
    } else {
      // Only per-serving energy and no serving weight: one label serving.
      servingG = 0
      servingKnown = false
      kcal = JS.round(kcalServing ?? 0)
    }
    guard kcal <= MealLog.kcalBounds.upperBound else { return nil }

    var names: [JSONValue?] = [p["product_name"], p["generic_name"], p["product_name_en"]]
    if lang == "vi" { names.insert(p["product_name_vi"], at: 0) }
    if lang == "es" { names.insert(p["product_name_es"], at: 0) }
    let name = names.lazy.compactMap { $0?.stringValue }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .first { !$0.isEmpty } ?? code
    let brand = p["brands"]?.stringValue?
      .trimmingCharacters(in: .whitespacesAndNewlines)

    let protein = nutrient("proteins", servingG: servingG, servingKnown: servingKnown)
    let carbs = nutrient("carbohydrates", servingG: servingG, servingKnown: servingKnown)
    let fat = nutrient("fat", servingG: servingG, servingKnown: servingKnown)
    let fiber = nutrient("fiber", servingG: servingG, servingKnown: servingKnown)
    var missing: Set<MissingNutrient> = []
    if protein == nil { missing.insert(.protein) }
    if carbs == nil { missing.insert(.carbs) }
    if fat == nil { missing.insert(.fat) }
    if fiber == nil { missing.insert(.fiber) }
    if !servingKnown { missing.insert(.serving) }
    return Food(
      foodName: name, kcal: kcal,
      proteinG: protein ?? 0, carbsG: carbs ?? 0, fatG: fat ?? 0, fiberG: fiber ?? 0,
      servingG: servingG,
      brand: (brand?.isEmpty ?? true) ? nil : brand,
      portion: (servingPhrase?.isEmpty ?? true) ? nil : servingPhrase,
      servingKnown: servingKnown, missing: missing,
      per100Unit: !servingKnown && servingG > 0 ? "g" : nil)
  }

  /// Grams from a serving phrase: "40 g", "250 ml", "1 bar (40 g)".
  /// Anything else ("1 slice") is not a weight and stays unknown.
  static func servingGrams(_ phrase: String) -> Double? {
    let s = phrase.lowercased()
    // Prefer a parenthesised weight: "1 bar (40 g)" is 40, not 1.
    let candidates = [s.split(separator: "(").last.map(String.init), s].compactMap { $0 }
    for c in candidates {
      var number = ""
      var seenDigit = false
      for ch in c {
        if ch.isNumber || (ch == "." && seenDigit) || (ch == "," && seenDigit) {
          number.append(ch == "," ? "." : ch)
          seenDigit = true
        } else if seenDigit {
          break
        }
      }
      guard seenDigit, let v = Double(number), v > 0, v <= 5_000 else { continue }
      let tail = c.drop(while: { !$0.isLetter })
      if tail.hasPrefix("g") || tail.hasPrefix("ml") { return v }
      if tail.hasPrefix("kg") || tail.hasPrefix("l") { return v * 1_000 <= 5_000 ? v * 1_000 : nil }
    }
    return nil
  }

  /// Một ô "truthy" thành chữ như JS ghép chuỗi (tên gần như luôn là chuỗi).
  private static func text(_ v: JSONValue) -> String {
    switch v {
    case .string(let s): s
    case .number(let x): ReadinessEngine.jsString(x)
    case .bool(let b): b ? "true" : "false"
    default: "\(v)"
    }
  }
}

extension BarcodeLookup.Food {
  /// Thành món tìm được của màn Ghi bữa (`consumePendingScan` của `log-meal.tsx`):
  /// không gắn `food_items` (`food_item_id: null`), một khẩu phần. Số NaN (khẩu
  /// phần là chuỗi hỏng) thành 0 — RN để NaN đi vào bữa; ở đây không ghi NaN.
  public func mealFood(id: String) -> MealLog.Food {
    func n(_ x: Double) -> Double { x.isFinite ? x : 0 }
    return MealLog.Food(
      id: id, foodItemId: nil, name: foodName, brand: brand, kcal: n(kcal), protein: n(proteinG),
      carbs: n(carbsG), fat: n(fatG), fiber: n(fiberG),
      // A 100 g fallback is not "1 serving = 100 g": no portion claim.
      portion: portion ?? (servingKnown && servingG > 0 ? "\(Int(servingG.rounded())) g" : nil),
      missing: missing)
  }
}

extension BarcodeLookup {
  /// How an Open Food Facts HTTP response should be read (R2, 16/12/2026).
  ///
  /// Only 404 (and a 200 whose body has no product) means "not found". A rate
  /// limit or a server outage reported as "product not found" sends the
  /// person re-scanning a product that exists, so 408/429/5xx and transport
  /// failures each keep their own message. `Retry-After` (seconds) is carried
  /// when the server sends it so the UI can say when to try again.
  ///
  /// Chỉ 404 mới là "không tìm thấy"; 429/5xx/mạng có lời báo riêng.
  public enum HTTPOutcome: Sendable, Equatable {
    case ok
    case notFound
    case rateLimited(retryAfterSeconds: Int?)
    case serverError
    case networkError
  }

  public static func classify(status: Int, retryAfter: String?) -> HTTPOutcome {
    switch status {
    case 200..<300: .ok
    case 404: .notFound
    case 408, 429:
      .rateLimited(retryAfterSeconds: retryAfter.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0 > 0 ? $0 : nil })
    case 500...599: .serverError
    default: .networkError
    }
  }
}

extension BarcodeLookup {
  // MARK: - Code validation (NUT-02)

  /// Which symbology the camera reported, when it knows. Manual entry has
  /// no hint: an 8-digit code is read as EAN-8 first, and only as UPC-E
  /// when the EAN-8 check digit fails but the UPC-E expansion checks out
  /// (the two can both validate; the camera hint is authoritative).
  ///
  /// Loại mã camera báo; nhập tay 8 số ưu tiên EAN-8, UPC-E chỉ khi
  /// EAN-8 sai số kiểm mà bản mở rộng UPC-E đúng.
  public enum Symbology: Sendable, Hashable { case ean13, ean8, upcA, upcE, code128 }

  /// The code to look up, or nil when it cannot be a real code of its
  /// symbology (wrong length, bad check digit). A misread digit must stop
  /// here with an honest "check the code", never resolve to a different
  /// product that then lands in the tray as if exact. UPC-E expands to
  /// its UPC-A form, which is what Open Food Facts and USDA key on.
  /// Code 128 has no standard check digit and passes through trimmed.
  ///
  /// Mã sẽ tra, hoặc nil khi sai độ dài / sai số kiểm; UPC-E mở rộng
  /// thành UPC-A; Code 128 giữ nguyên.
  public static func normalizedCode(_ raw: String, symbology: Symbology? = nil) -> String? {
    let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !code.isEmpty else { return nil }
    if symbology == .code128 { return code }
    // Letters can only be Code 128 from the camera (handled above);
    // anything else alphanumeric is not a product code we can check.
    guard code.allSatisfy(\.isNumber) else { return nil }
    switch (symbology, code.count) {
    case (.upcE, 8), (nil, 8) where !checkDigitValid(code):
      return expandUPCE(code)
    case (.ean8, 8), (nil, 8):
      return checkDigitValid(code) ? code : nil
    case (.upcA, 12), (nil, 12):
      return checkDigitValid(code) ? code : nil
    case (.ean13, 13), (nil, 13), (nil, 14):
      return checkDigitValid(code) ? code : nil
    default:
      return nil
    }
  }

  /// GS1 check digit: from the digit left of the check, weights 3,1,3,1…
  /// Covers EAN-8, UPC-A, EAN-13 and GTIN-14 with one rule.
  public static func checkDigitValid(_ code: String) -> Bool {
    let digits = code.compactMap(\.wholeNumberValue)
    guard digits.count == code.count, digits.count >= 2 else { return false }
    var sum = 0
    for (i, d) in digits.dropLast().reversed().enumerated() {
      sum += d * (i % 2 == 0 ? 3 : 1)
    }
    return (10 - sum % 10) % 10 == digits.last
  }

  /// UPC-E (number system 0/1 + 6 digits + check) expanded to UPC-A,
  /// nil when the shape or the check digit is wrong. The check digit is
  /// the UPC-A check digit of the expanded form.
  public static func expandUPCE(_ code: String) -> String? {
    let d = Array(code)
    guard d.count == 8, d.allSatisfy(\.isNumber), d[0] == "0" || d[0] == "1" else { return nil }
    let x = Array(d[1...6])
    let manufacturer: [Character]
    let product: [Character]
    switch x[5] {
    case "0", "1", "2":
      manufacturer = [x[0], x[1], x[5], "0", "0"]
      product = ["0", "0", x[2], x[3], x[4]]
    case "3":
      manufacturer = [x[0], x[1], x[2], "0", "0"]
      product = ["0", "0", "0", x[3], x[4]]
    case "4":
      manufacturer = [x[0], x[1], x[2], x[3], "0"]
      product = ["0", "0", "0", "0", x[4]]
    default:
      manufacturer = Array(x[0...4])
      product = ["0", "0", "0", "0", x[5]]
    }
    let expanded = String([d[0]] + manufacturer + product + [d[7]])
    return checkDigitValid(expanded) ? expanded : nil
  }

  // MARK: - USDA branded fallback (NUT-02)

  /// Reads a `food-lookup` barcode answer. Missing macros stay missing
  /// (flagged, shown "—") and a missing serving stays unknown — the old
  /// `?? 0` / `?? 100` invented a 0 g macro and a 100 g serving the
  /// record never claimed. Present-but-implausible values are treated as
  /// absent, never clamped; no usable name/kcal means no food.
  ///
  /// Đọc trả lời `food-lookup`: thiếu giữ thiếu, khẩu phần thiếu là
  /// chưa biết — không bịa 0 / 100 g.
  public static func usdaFood(_ body: JSONValue?) -> Food? {
    guard body?["found"]?.boolValue == true else { return nil }
    let name = (body?["food_name"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty,
      let kcal = body?["kcal"]?.doubleValue, kcal.isFinite,
      MealLog.kcalBounds.contains(kcal)
    else { return nil }
    func macro(_ key: String) -> Double? {
      guard let v = body?[key]?.doubleValue, v.isFinite, MealLog.macroBounds.contains(v) else { return nil }
      return JS.round(v)
    }
    let protein = macro("protein_g")
    let carbs = macro("carbs_g")
    let fat = macro("fat_g")
    let fiber = macro("fiber_g")
    var missing: Set<MissingNutrient> = []
    if protein == nil { missing.insert(.protein) }
    if carbs == nil { missing.insert(.carbs) }
    if fat == nil { missing.insert(.fat) }
    if fiber == nil { missing.insert(.fiber) }
    let serving = body?["serving_g"]?.doubleValue.flatMap { $0.isFinite && $0 > 0 && $0 <= 5_000 ? $0 : nil }
    // `serving_known: false` means `serving_g` is the per-100 basis amount,
    // not a serving the label claimed — a real 100 g serving and the
    // fallback are told apart by the flag, never by the number. Older
    // functions send no flag; their amount reads as before.
    let servingKnown = serving != nil && body?["serving_known"]?.boolValue != false
    if !servingKnown { missing.insert(.serving) }
    let basisUnit: String? = switch body?["basis"]?.stringValue {
    case "per_100ml": "ml"
    case "per_100g": "g"
    default: nil
    }
    let brand = body?["brand"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    // `serving_unit` is the label's own phrase ("1 bar (40 g)", "250 ml");
    // a bare unit ("g") is not a portion and is not shown as one. An
    // unknown serving has no portion phrase to claim either.
    let unit = body?["serving_unit"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
    let portion = !servingKnown || (unit?.isEmpty ?? true) || unit == "g" || unit == "ml" ? nil : unit
    return Food(
      foodName: name, kcal: JS.round(kcal),
      proteinG: protein ?? 0, carbsG: carbs ?? 0, fatG: fat ?? 0, fiberG: fiber ?? 0,
      servingG: serving ?? 0,
      brand: (brand?.isEmpty ?? true) ? nil : brand,
      portion: portion, origin: .usdaBranded,
      servingKnown: servingKnown, missing: missing,
      per100Unit: !servingKnown && serving != nil ? basisUnit ?? "g" : nil)
  }

  // MARK: - Conditional confirmation (NUT-02)

  /// Why a found product needs one confirming tap before the tray. A clean
  /// match (real name + brand + the label's own serving + complete
  /// numbers) needs none and keeps its one-tap path with Undo; anything
  /// less is shown exactly as the record claims — flavor/size never
  /// dressed up as certain — for one tap to accept or rescan.
  ///
  /// Lý do cần một chạm xác nhận; khớp sạch thì vào khay ngay + Hoàn tác.
  public enum ConfirmationReason: String, Sendable, Hashable, CaseIterable {
    case unnamed
    case missingBrand
    case servingUnknown
    case missingNutrients
    case usdaFallback
    case implausibleKcal
  }

  public static func confirmationReasons(_ food: Food, code: String) -> [ConfirmationReason] {
    var reasons: [ConfirmationReason] = []
    if food.foodName == code || food.foodName.trimmingCharacters(in: .whitespaces).isEmpty {
      reasons.append(.unnamed)
    }
    if (food.brand?.isEmpty ?? true) { reasons.append(.missingBrand) }
    if !food.servingKnown { reasons.append(.servingUnknown) }
    if !food.missing.subtracting([.serving]).isEmpty { reasons.append(.missingNutrients) }
    if food.origin == .usdaBranded { reasons.append(.usdaFallback) }
    // 0 kcal with real macros, or a single "serving" beyond any plausible
    // packaged portion, is a record to look at before it is logged.
    let macroKcal = 4 * food.proteinG + 4 * food.carbsG + 9 * food.fatG
    if (food.kcal == 0 && macroKcal > 0) || food.kcal > 1_500 { reasons.append(.implausibleKcal) }
    return reasons
  }
}
