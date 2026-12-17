@testable import ASCNDCore
import Foundation
import Testing

/// Tra mã vạch (#527, `scan-barcode`). Golden: `lookupBarcode` của
/// `app/scan-barcode.tsx` @ fac9ac2 biên dịch, `fetch` giả (`gen-barcode.mjs`).
struct BarcodeLookupGoldenTests {
  static func golden() throws -> [JSONValue] {
    let url = try #require(
      Bundle.module.url(forResource: "barcode-golden", withExtension: "json", subdirectory: "Fixtures"))
    let g = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    if case .array(let a)? = g["cases"] { return a }
    return []
  }

  /// Ô số của golden: `null` (NaN qua `JSON.stringify`) là NaN.
  static func same(_ a: Double, _ e: JSONValue?) -> Bool {
    if case .null? = e { return a.isNaN }
    return a == e?.doubleValue
  }

  @Test func matchesRN() throws {
    let cases = try Self.golden()
    #expect(cases.count == 37)
    for c in cases {
      let code = try #require(c["code"]?.stringValue)
      let lang = try #require(c["lang"]?.stringValue)
      let ok = c["ok"] == .bool(true)
      #expect(BarcodeLookup.url(code)?.absoluteString == c["url"]?.stringValue, "\(code) url")
      let food = BarcodeLookup.parse(c["body"], ok: ok, code: code, lang: lang)
      guard let r = c["result"], r != .null else {
        #expect(food == nil, "\(code) \(lang) phải là không tìm thấy")
        continue
      }
      let f = try #require(food, "\(code) \(lang) phải tìm thấy")
      #expect(f.foodName == r["food_name"]?.stringValue, "\(code) \(lang) tên")
      #expect(Self.same(f.kcal, r["kcal"]), "\(code) kcal")
      #expect(Self.same(f.proteinG, r["protein_g"]), "\(code) đạm")
      #expect(Self.same(f.carbsG, r["carbs_g"]), "\(code) tinh bột")
      #expect(Self.same(f.fatG, r["fat_g"]), "\(code) béo")
      #expect(Self.same(f.fiberG, r["fiber_g"]), "\(code) xơ")
      #expect(Self.same(f.servingG, r["serving_g"]), "\(code) khẩu phần")
    }
  }

  @Test func statusMustBeTheNumberOne() {
    let body: JSONValue = .object(["status": .string("1"), "product": .object(["product_name": .string("x")])])
    #expect(BarcodeLookup.parse(body, ok: true, code: "1", lang: "en") == nil)
  }

  /// Luật native (khác RN, có chủ ý): thiếu `serving_quantity` thì 100 g chứ
  /// không phải cả gói; có `serving_quantity` thì như RN.
  @Test func nativeDefaultsToHundredGramsNotThePackage() throws {
    let jar: JSONValue = .object([
      "status": .number(1),
      "product": .object([
        "product_name": .string("Nutella"), "product_quantity": .number(400),
        "nutriments": .object(["energy-kcal_100g": .number(539), "fat_100g": .number(30.9)]),
      ]),
    ])
    let rn = try #require(BarcodeLookup.parse(jar, ok: true, code: "3017620422003", lang: "en"))
    #expect(rn.servingG == 400 && rn.kcal == 2156, "luật RN giữ nguyên")
    let native = try #require(
      BarcodeLookup.parse(jar, ok: true, code: "3017620422003", lang: "en", packageAsServing: false))
    #expect(native.servingG == 100)
    #expect(native.kcal == 539)
    #expect(native.fatG == 31)

    let withServing: JSONValue = .object([
      "status": .number(1),
      "product": .object([
        "product_name": .string("Bar"), "serving_quantity": .number(40), "product_quantity": .number(400),
        "nutriments": .object(["energy-kcal_100g": .number(400)]),
      ]),
    ])
    let n2 = try #require(BarcodeLookup.parse(withServing, ok: true, code: "1", lang: "en", packageAsServing: false))
    #expect(n2.servingG == 40 && n2.kcal == 160)
  }

  // MARK: - Native basis discipline (audit 16/12/2026)

  private func native(_ product: [String: JSONValue], lang: String = "en") -> BarcodeLookup.Food? {
    BarcodeLookup.parse(
      .object(["status": .number(1), "product": .object(product)]),
      ok: true, code: "8930000000000", lang: lang, packageAsServing: false)
  }

  @Test func perServingValuesAreNeverScaled() throws {
    // Label basis is per serving; only *_serving values exist.
    let f = try #require(native([
      "product_name": .string("Bar"), "brands": .string("Acme"), "serving_size": .string("1 bar (40 g)"),
      "serving_quantity": .number(40), "nutrition_data_per": .string("serving"),
      "nutriments": .object([
        "energy-kcal_serving": .number(160), "proteins_serving": .number(4),
        "carbohydrates_serving": .number(25), "fat_serving": .number(6), "fiber_serving": .number(3),
      ]),
    ]))
    #expect(f.kcal == 160 && f.proteinG == 4 && f.carbsG == 25 && f.fatG == 6 && f.fiberG == 3)
    #expect(f.servingG == 40 && f.brand == "Acme" && f.portion == "1 bar (40 g)")
    let meal = f.mealFood(id: "x")
    #expect(meal.brand == "Acme" && meal.portion == "1 bar (40 g)" && meal.kcal == 160)
  }

  @Test func unsuffixedEnergyFollowsNutritionDataPer() throws {
    // `energy-kcal` with nutrition_data_per=serving is per serving: the old
    // reading scaled it by serving/100 and understated a 40 g bar 2.5×.
    let f = try #require(native([
      "product_name": .string("Bar"), "serving_quantity": .number(40),
      "nutrition_data_per": .string("serving"),
      "nutriments": .object(["energy-kcal": .number(160), "proteins_100g": .number(10)]),
    ]))
    #expect(f.kcal == 160)
    #expect(f.proteinG == 4)
  }

  @Test func missingEnergyIsNotAZeroKcalFood() {
    #expect(native([
      "product_name": .string("Mystery"),
      "nutriments": .object(["proteins_100g": .number(3)]),
    ]) == nil)
    #expect(native(["product_name": .string("No nutriments")]) == nil)
  }

  @Test func presentZeroEnergyIsARealZero() throws {
    let f = try #require(native([
      "product_name": .string("Water"), "serving_quantity": .number(500),
      "nutriments": .object(["energy-kcal_100g": .number(0)]),
    ]))
    #expect(f.kcal == 0 && f.servingG == 500)
  }

  @Test func kilojoulesAreConvertedNotReadAsKcal() throws {
    let f = try #require(native([
      "product_name": .string("Juice"),
      "nutriments": .object(["energy-kj_100g": .number(188)]),
    ]))
    #expect(f.kcal == 45)
  }

  @Test func implausibleValuesAreAbsentNotClamped() {
    #expect(native([
      "product_name": .string("Bad"),
      "nutriments": .object(["energy-kcal_100g": .number(-50)]),
    ]) == nil)
    #expect(native([
      "product_name": .string("Bad"),
      "nutriments": .object(["energy-kcal_100g": .number(5_000)]),
    ]) == nil)
  }

  @Test func servingPhraseSuppliesTheWeight() throws {
    let f = try #require(native([
      "product_name": .string("Milk"), "serving_size": .string("250 ml"),
      "nutriments": .object(["energy-kcal_100g": .number(64), "proteins_100g": .number(3.3)]),
    ]))
    #expect(f.servingG == 250 && f.kcal == 160 && f.proteinG == 8)
    #expect(BarcodeLookup.servingGrams("1 bar (40 g)") == 40)
    #expect(BarcodeLookup.servingGrams("1 slice") == nil)
    #expect(BarcodeLookup.servingGrams("1,5 l") == 1_500)
  }

  @Test func perServingOnlyWithoutWeightIsOneLabelServing() throws {
    let f = try #require(native([
      "product_name": .string("Bar"), "serving_size": .string("1 bar"),
      "nutrition_data_per": .string("serving"),
      "nutriments": .object(["energy-kcal_serving": .number(160), "proteins_serving": .number(4)]),
    ]))
    #expect(f.kcal == 160 && f.proteinG == 4 && f.servingG == 0 && f.portion == "1 bar")
  }

  @Test func spanishNameAndGenericFallback() throws {
    let es = try #require(native([
      "product_name_es": .string("Leche"), "generic_name": .string("Milk"),
      "nutriments": .object(["energy-kcal_100g": .number(64)]),
    ], lang: "es"))
    #expect(es.foodName == "Leche")
    let generic = try #require(native([
      "generic_name": .string("Milk"),
      "nutriments": .object(["energy-kcal_100g": .number(64)]),
    ]))
    #expect(generic.foodName == "Milk")
  }

  @Test func upcAIsPaddedToEan13ForLookup() {
    #expect(
      BarcodeLookup.url("036000291452")?.absoluteString
        == "https://world.openfoodfacts.org/api/v2/product/0036000291452.json")
    #expect(
      BarcodeLookup.url("3017620422003")?.absoluteString
        == "https://world.openfoodfacts.org/api/v2/product/3017620422003.json")
  }

  @Test func httpClassificationSeparatesNotFoundFromOutage() {
    #expect(BarcodeLookup.classify(status: 200, retryAfter: nil) == .ok)
    #expect(BarcodeLookup.classify(status: 404, retryAfter: nil) == .notFound)
    #expect(BarcodeLookup.classify(status: 429, retryAfter: "30") == .rateLimited(retryAfterSeconds: 30))
    #expect(BarcodeLookup.classify(status: 408, retryAfter: nil) == .rateLimited(retryAfterSeconds: nil))
    #expect(BarcodeLookup.classify(status: 429, retryAfter: "soon") == .rateLimited(retryAfterSeconds: nil))
    #expect(BarcodeLookup.classify(status: 500, retryAfter: nil) == .serverError)
    #expect(BarcodeLookup.classify(status: 503, retryAfter: nil) == .serverError)
    #expect(BarcodeLookup.classify(status: 403, retryAfter: nil) == .networkError)
    #expect(BarcodeLookup.classify(status: 0, retryAfter: nil) == .networkError)
  }
}
