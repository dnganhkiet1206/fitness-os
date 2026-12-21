@testable import ASCNDCore
import Foundation
import Testing

/// Chụp món / gợi ý món (#527): thân yêu cầu đúng hợp đồng của hai edge
/// function, trả lời đọc như `normalize` của RN.
struct AIFoodTests {
  @Test func scanBodyIsTheFunctionsContract() {
    let b = AIFood.scanBody(imageBase64: "abc", lang: "vi", mode: .label)
    #expect(b["image_base64"] == .string("abc"))
    #expect(b["lang"] == .string("vi"))
    #expect(b["mode"] == .string("label"))
    #expect(b["note"] == nil)
  }

  @Test func scanBodySendsATrimmedNoteOnlyWhenThereIsOne() {
    #expect(AIFood.scanBody(imageBase64: "a", lang: "vi", mode: .food, note: "   \n")["note"] == nil)
    let b = AIFood.scanBody(imageBase64: "a", lang: "vi", mode: .food, note: "  cơm gạo lứt, nửa bát ")
    #expect(b["note"] == .string("cơm gạo lứt, nửa bát"))
    let long = AIFood.scanBody(imageBase64: "a", lang: "vi", mode: .food, note: String(repeating: "x", count: 500))
    #expect(long["note"]?.stringValue?.count == AIFood.maxNoteChars)
  }

  @Test func scannedItemsReadPortionAndConfidenceWhenPresent() {
    let body: JSONValue = .object([
      "items": .array([
        .object([
          "food_name": .string("Cơm"), "kcal": .number(260), "protein_g": .number(5),
          "carbs_g": .number(56), "fat_g": .number(1), "fiber_g": .number(1), "serving_g": .number(200),
          "portion_desc": .string("  1 bát  "), "confidence": .string("low"),
        ]),
        .object([
          "food_name": .string("Gà"), "kcal": .number(300), "protein_g": .number(30),
          "carbs_g": .number(0), "fat_g": .number(18), "fiber_g": .number(0), "confidence": .string("sure"),
        ]),
      ])
    ])
    let items = AIFood.scannedItems(body)
    #expect(items[0].portion == "1 bát")
    #expect(items[0].confidence == .low)
    #expect(items[1].portion == nil)
    #expect(items[1].confidence == nil)
  }

  @Test func scannedItemsRoundAndDropEmptyOrZero() {
    let body: JSONValue = .object([
      "items": .array([
        .object([
          "food_name": .string(" Phở bò "), "kcal": .number(449.6), "protein_g": .number(23.5), "carbs_g": .number(55.2),
          "fat_g": .number(11.4), "fiber_g": .number(3), "serving_g": .number(500),
        ]),
        .object(["food_name": .string("Nước"), "kcal": .number(0)]),
        .object(["food_name": .string(""), "kcal": .number(120)]),
        .object([
          "food_name": .string("Quẩy"), "kcal": .number(180), "protein_g": .number(3),
          "carbs_g": .number(20), "fat_g": .number(-3), "fiber_g": .number(1),
        ]),
        .object(["food_name": .string("Thiếu macro"), "kcal": .number(180)]),
      ])
    ])
    var n = 0
    let items = AIFood.scannedItems(body) {
      n += 1
      return "i\(n)"
    }
    // Negative or missing macros drop the item — never a measured zero.
    #expect(items.map(\.name) == ["Phở bò"])
    // R2: exact FoodDatabase match replaces AI numbers with database ones.
    #expect(items[0].source == .ascndDatabase)
    #expect(items[0].kcal > 0 && items[0].protein > 0)
    #expect(items[0].servingG == 500)
    #expect(AIFood.scannedItems(nil).isEmpty)
    #expect(AIFood.scannedItems(.object(["items": .string("x")])).isEmpty)
  }

  @Test func localDatabaseBeatsGenericUsdaButNotBranded() {
    func body(kind: String) -> JSONValue {
      .object(["items": .array([.object([
        "food_name": .string("Phở bò"), "kcal": .number(999), "protein_g": .number(10),
        "carbs_g": .number(10), "fat_g": .number(10), "fiber_g": .number(1),
        "serving_g": .number(500), "source": .string("usda"),
        "match_kind": .string(kind), "match_confidence": .number(0.9),
      ])])])
    }
    // Generic USDA must not override the reliable Vietnamese local match.
    let generic = AIFood.scannedItems(body(kind: "generic"))
    #expect(generic.first?.source == .ascndDatabase)
    #expect(generic.first?.kcal != 999)
    // Branded exact USDA stays.
    let branded = AIFood.scannedItems(body(kind: "branded"))
    #expect(branded.first?.source == .usda)
    #expect(branded.first?.kcal == 999)
  }

  @Test func scannedItemsReadABoxClippedIntoThePhoto() throws {
    let body: JSONValue = .object([
      "items": .array([
        .object([
          "food_name": .string("Cơm"), "kcal": .number(260), "protein_g": .number(5),
          "carbs_g": .number(56), "fat_g": .number(1), "fiber_g": .number(1),
          "box": .object(["x": .number(0.8), "y": .number(0.1), "w": .number(0.5), "h": .number(0.3)]),
        ]),
        .object([
          "food_name": .string("Thịt"), "kcal": .number(300), "protein_g": .number(30),
          "carbs_g": .number(0), "fat_g": .number(18), "fiber_g": .number(0),
          "box": .object(["x": .number(0.1)]),
        ]),
        .object([
          "food_name": .string("Rau"), "kcal": .number(40), "protein_g": .number(2),
          "carbs_g": .number(6), "fat_g": .number(0), "fiber_g": .number(2),
          "box": .object(["x": .number(0.1), "y": .number(0.1), "w": .number(0.01), "h": .number(0.3)]),
        ]),
      ])
    ])
    let items = AIFood.scannedItems(body)
    let box = try #require(items[0].box)
    #expect(box.x == 0.8 && box.y == 0.1 && box.h == 0.3 && abs(box.w - 0.2) < 1e-9)
    #expect(items[1].box == nil)
    #expect(items[2].box == nil)
  }

  @Test func suggestBodyClampsTheMealType() {
    let d = LocalDate("2026-10-13")!
    let b = AIFood.suggestBody(mealType: "dinner", lang: "en", date: d, tzOffsetMinutes: 300)
    #expect(b["meal_type"] == .string("dinner"))
    #expect(b["date"] == .string("2026-10-13"))
    #expect(b["tzOffset"] == .number(300))
    #expect(AIFood.suggestBody(mealType: "brunch", lang: "en", date: d, tzOffsetMinutes: 0)["meal_type"] == .string("any"))
    #expect(AIFood.suggestBody(mealType: nil, lang: "en", date: d, tzOffsetMinutes: 0)["meal_type"] == .string("any"))
  }

  @Test func suggestionsKeepIngredientsAndPrepTime() {
    let body: JSONValue = .object([
      "suggestions": .array([
        .object([
          "name": .string("Cá hồi áp chảo"), "description": .string("Nhanh"), "kcal": .number(520.4),
          "protein_g": .number(38), "carbs_g": .number(30), "fat_g": .number(24),
          "ingredients": .array([.string("cá hồi"), .string(" "), .string("chanh")]), "prep_time_min": .number(20),
        ]),
        .object(["name": .string("Không calo"), "kcal": .number(0)]),
      ])
    ])
    let s = AIFood.suggestions(body)
    #expect(s.count == 1)
    #expect(s[0].kcal == 520 && s[0].ingredients == ["cá hồi", "chanh"] && s[0].prepMinutes == 20)
    let f = s[0].mealFood(id: "x")
    #expect(f.foodItemId == nil && f.kcal == 520 && f.protein == 38)
  }

  /// Client-side net behind the server's: a missing macro is not a
  /// measured 0, a huge prep time drops the suggestion instead of
  /// trapping `Int(prep)`, and absent fibre stays flagged missing.
  @Test func suggestionsDropMissingMacrosAndHugePrep() {
    func row(_ extra: [String: JSONValue]) -> JSONValue {
      var r: [String: JSONValue] = [
        "name": .string("Món"), "kcal": .number(500), "protein_g": .number(40),
        "carbs_g": .number(40), "fat_g": .number(20), "prep_time_min": .number(15),
      ]
      for (k, v) in extra { r[k] = v }
      return .object(r)
    }
    var missingFat = row([:])
    if case .object(var o) = missingFat { o["fat_g"] = nil; missingFat = .object(o) }
    let body: JSONValue = .object(["suggestions": .array([
      missingFat,
      row(["prep_time_min": .number(1e20)]),
      row(["protein_g": .number(-5)]),
      row(["kcal": .number(9_999)]),
      row(["name": .string("Món tốt")]),
    ])])
    let s = AIFood.suggestions(body)
    #expect(s.map(\.name) == ["Món tốt"])
    #expect(s.first?.fiber == nil)
    #expect(s.first?.mealFood(id: "x").missing == [.fiber])
    // Reported fibre is kept and not flagged.
    let withFiber = AIFood.suggestions(.object(["suggestions": .array([row(["fiber_g": .number(6)])])]))
    #expect(withFiber.first?.fiber == 6)
    #expect(withFiber.first?.mealFood(id: "x").missing.isEmpty == true)
  }

  // MARK: - Ước lượng từ mô tả (14/12)

  @Test func estimateBodyTrimsAndRefusesTooShort() {
    #expect(AIFood.estimateBody(text: "  a ", lang: "vi") == nil)
    let b = AIFood.estimateBody(text: "  1 tô phở bò  ", lang: "vi")
    #expect(b?["mode"] == .string("estimate"))
    #expect(b?["text"] == .string("1 tô phở bò"))
    #expect(b?["lang"] == .string("vi"))
    let long = String(repeating: "x", count: 500)
    #expect(AIFood.estimateBody(text: long, lang: "en")?["text"]?.stringValue?.count == AIFood.maxDescribeChars)
  }

  @Test func estimateReadsOk() {
    let body: JSONValue = .object([
      "mode": .string("estimate"), "status": .string("ok"), "name": .string(" Phở bò tái "),
      "portion": .string("1 tô vừa (~500 g)"), "kcal": .number(452.4), "protein_g": .number(28.6),
      "carbs_g": .number(55), "fat_g": .number(12),
    ])
    #expect(
      AIFood.estimate(body)
        == .ok(name: "Phở bò tái", portion: "1 tô vừa (~500 g)", kcal: 452, protein: 29, carbs: 55, fat: 12))
  }

  @Test func estimateUnclearAndOutdated() {
    #expect(AIFood.estimate(.object(["mode": .string("estimate"), "status": .string("unclear")])) == .unclear)
    // Bản function cũ bỏ qua `mode` và trả danh sách mục của "Ghi hôm nay".
    #expect(AIFood.estimate(.object(["items": .array([]), "unclear": .array([])])) == .outdatedServer)
    #expect(AIFood.estimate(nil) == .outdatedServer)
    // Thiếu tên / kcal 0 / số vượt dải của form → unclear, không điền nửa vời.
    let base: [String: JSONValue] = [
      "mode": .string("estimate"), "status": .string("ok"), "name": .string("x"), "kcal": .number(300),
      "protein_g": .number(20), "carbs_g": .number(30), "fat_g": .number(10),
    ]
    var noName = base
    noName["name"] = .string(" ")
    #expect(AIFood.estimate(.object(noName)) == .unclear)
    var zero = base
    zero["kcal"] = .number(0)
    #expect(AIFood.estimate(.object(zero)) == .unclear)
    var huge = base
    huge["fat_g"] = .number(5000)
    #expect(AIFood.estimate(.object(huge)) == .unclear)
    #expect(AIFood.estimate(.object(base)) != .unclear)
  }

  @Test func scannedItemSourceProvenance() {
    func body(_ extra: [String: JSONValue]) -> JSONValue {
      var item: [String: JSONValue] = [
        "food_name": .string("Món lạ xyz"), "serving_g": .number(200), "kcal": .number(300),
        "protein_g": .number(20), "carbs_g": .number(30), "fat_g": .number(10), "fiber_g": .number(2),
      ]
      for (k, v) in extra { item[k] = v }
      return .object(["items": .array([.object(item)])])
    }
    // No server source + no database match: labelled AI estimate, numbers kept.
    let ai = AIFood.scannedItems(body([:]))
    #expect(ai.first?.source == .aiEstimate && ai.first?.kcal == 300)
    // Server USDA match is preserved as-is.
    let usda = AIFood.scannedItems(body(["source": .string("usda"), "match_confidence": .number(0.92)]))
    #expect(usda.first?.source == .usda && usda.first?.matchConfidence == 0.92)
  }

  @Test func scannedItemMatchesBundledDatabase() {
    // A bundled entry by its exact Vietnamese name takes database numbers.
    guard let entry = FoodDatabase.all.first(where: { $0.names["vi"] == "Phở bò" }) else {
      Issue.record("Phở bò missing from FoodDatabase")
      return
    }
    let body: JSONValue = .object(["items": .array([.object([
      "food_name": .string("Phở bò"), "serving_g": .number(entry.servingG), "kcal": .number(999),
      "protein_g": .number(1), "carbs_g": .number(1), "fat_g": .number(1), "fiber_g": .number(0),
    ])])])
    let items = AIFood.scannedItems(body)
    #expect(items.first?.source == .ascndDatabase)
    #expect(items.first?.kcal == JS.round(entry.kcal))
  }

  // MARK: - NUT-01: label mode is never enriched

  /// The P0 regression: a label whose name exactly matches the bundled
  /// database ("Phở bò") kept the database's numbers, not the package's.
  /// Label mode must keep every label number and say `.label`.
  @Test func labelModeNeverOverwritesLabelNumbersWithDatabase() {
    let body: JSONValue = .object(["items": .array([.object([
      "food_name": .string("Phở bò"), "serving_g": .number(500), "kcal": .number(321),
      "protein_g": .number(17), "carbs_g": .number(44), "fat_g": .number(9), "fiber_g": .number(2),
      "source": .string("ai_estimate"),
    ])])])
    let label = AIFood.scannedItems(body, mode: .label)
    #expect(label.first?.source == .label)
    #expect(label.first?.kcal == 321 && label.first?.protein == 17)
    #expect(label.first?.carbs == 44 && label.first?.fat == 9 && label.first?.fiber == 2)
    // Same answer in food mode still enriches from the database (R2 order).
    let food = AIFood.scannedItems(body, mode: .food)
    #expect(food.first?.source == .ascndDatabase)
    #expect(food.first?.kcal != 321)
  }

  /// Even a server answer claiming a USDA branded match cannot demote a
  /// label read: the package in hand is the top of the precedence order.
  @Test func labelModeBeatsServerUsdaClaim() {
    let body: JSONValue = .object(["items": .array([.object([
      "food_name": .string("Phở bò"), "serving_g": .number(500), "kcal": .number(321),
      "protein_g": .number(17), "carbs_g": .number(44), "fat_g": .number(9), "fiber_g": .number(2),
      "source": .string("usda"), "match_kind": .string("branded"), "match_confidence": .number(1),
    ])])])
    let items = AIFood.scannedItems(body, mode: .label)
    #expect(items.first?.source == .label && items.first?.kcal == 321)
    #expect(items.first?.matchKind == nil && items.first?.matchConfidence == nil)
    // The server's own "label" tag (newer functions) reads as label too,
    // and only in label mode — a food photo cannot claim label provenance.
    var tagged = body
    if case .object(var root) = tagged, case .array(var rows)? = root["items"],
      case .object(var item) = rows[0]
    {
      item["source"] = .string("label")
      rows[0] = .object(item)
      root["items"] = .array(rows)
      tagged = .object(root)
    }
    #expect(AIFood.scannedItems(tagged, mode: .label).first?.source == .label)
    #expect(AIFood.scannedItems(tagged, mode: .food).first?.source != .label)
  }

  /// A label without a fiber line (or serving weight) keeps the item with
  /// the gap flagged — missing stays missing, never a measured 0. Core
  /// macros missing still drops the item rather than inventing numbers.
  @Test func labelMissingFiberAndServingStayMissing() {
    let body: JSONValue = .object(["items": .array([
      .object([
        "food_name": .string("Bánh quy"), "kcal": .number(210),
        "protein_g": .number(3), "carbs_g": .number(28), "fat_g": .number(10),
      ]),
      .object([
        "food_name": .string("Thiếu đạm"), "kcal": .number(210),
        "carbs_g": .number(28), "fat_g": .number(10), "fiber_g": .number(1),
      ]),
    ])])
    let items = AIFood.scannedItems(body, mode: .label)
    #expect(items.map(\.name) == ["Bánh quy"])
    #expect(items.first?.missing == [.fiber, .serving])
    #expect(items.first?.mealFood().missing == [.fiber, .serving])
  }
}
