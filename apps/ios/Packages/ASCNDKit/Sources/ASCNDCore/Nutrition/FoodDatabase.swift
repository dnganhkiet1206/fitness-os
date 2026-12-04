import Foundation

/// The food database bundled in the app: 413 foods (USDA FoodData Central SR Legacy, CC0 + ASCND
/// Vietnamese recipes marked as estimates), generated from the same migration that seeds the server's
/// `food_items`, so search works offline and instantly while the numbers stay identical to the server.
///
/// Cơ sở dữ liệu món nằm sẵn trong app (03/12, #527). Sinh bằng `tools/food-library/gen_swift.py` từ
/// chính migration `20261018120000_food_exercise_library.sql` — cùng số với `food_items` trên server.
/// Nguồn và giấy phép:
/// - 233 món cơ bản: USDA FoodData Central, SR Legacy (2018-04) — công cộng (CC0); ghi nguồn
///   "USDA FoodData Central".
/// - 180 món Việt: công thức gram do ASCND soạn (`vn_recipes.py`), số cộng từ USDA — của ASCND,
///   gắn "ước tính" (`isEstimate`).
///
/// Món trong app không có id server: ghi bữa thì `foodItemId = nil` (như món nhập tay). Khi lượt tìm
/// trên server trả về đúng món ấy (có id) thì kết quả dùng hàng server (`FoodSearch.merge`).
public enum FoodDatabase {
  /// One food, per ONE portion (`servingG` grams).
  public struct Entry: Sendable, Hashable, Identifiable {
    /// `source:source_ref` — khoá ổn định, như khoá seed trên server.
    public let id: String
    public let source: String
    public let sourceRef: String
    /// Tên theo ngôn ngữ: `vi` / `en` / `es`.
    public let names: [String: String]
    /// Phần ăn theo ngôn ngữ ("1 tô", "1 bowl").
    public let portions: [String: String]
    public let servingG: Double
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let fiber: Double
    public let isEstimate: Bool

    /// Tên theo ngôn ngữ app (không có thì tiếng Anh).
    public func name(_ lang: String = FoodNames.lang) -> String { names[lang] ?? names["en"] ?? id }

    /// Thành một món để thêm vào bữa (một phần ăn, số làm tròn như hàng server).
    public func food(_ lang: String = FoodNames.lang) -> MealLog.Food {
      MealLog.Food(
        id: "db:\(id)", foodItemId: nil, name: name(lang), kcal: JS.round(kcal), protein: JS.round(protein),
        carbs: JS.round(carbs), fat: JS.round(fat), fiber: JS.round(fiber), portion: portions[lang] ?? portions["en"],
        isEstimate: isEstimate)
    }
  }

  /// Mọi món, theo thứ tự của migration.
  public static let all: [Entry] = parse(tsv)

  /// Một dòng TSV → món; dòng hỏng bị bỏ (test giữ số món đúng 413).
  static func parse(_ text: String) -> [Entry] {
    text.split(separator: "\n").compactMap { line in
      let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard c.count == 15, let g = Double(c[8]), let kcal = Double(c[9]), let p = Double(c[10]),
        let carbs = Double(c[11]), let fat = Double(c[12]), let fiber = Double(c[13])
      else { return nil }
      return Entry(
        id: "\(c[0]):\(c[1])", source: c[0], sourceRef: c[1], names: ["vi": c[2], "en": c[3], "es": c[4]],
        portions: ["vi": c[5], "en": c[6], "es": c[7]], servingG: g, kcal: kcal, protein: p, carbs: carbs, fat: fat,
        fiber: fiber, isEstimate: c[14] == "1")
    }
  }

  /// Ứng viên tìm kiếm của cả database (tên cả ba thứ tiếng đều tìm được).
  public static func candidates(lang: String = FoodNames.lang) -> [FoodSearch.Candidate] {
    all.map { (e: Entry) -> FoodSearch.Candidate in
      let others: [String] = ["vi", "en", "es"].filter { $0 != lang }.compactMap { e.names[$0] }
      return FoodSearch.Candidate(food: e.food(lang), names: others, kind: .database)
    }
  }
}
