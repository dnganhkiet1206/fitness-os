import Foundation
import Testing

@testable import ASCNDCore

/// Database món trong app + tìm món kiểu bài tập (03/12, #527).
struct FoodDatabaseTests {
  @Test func databaseMatchesTheMigration() {
    let all = FoodDatabase.all
    #expect(all.count == 413)
    #expect(Set(all.map(\.id)).count == all.count)
    #expect(all.filter { $0.source == "usda_sr_legacy" }.count == 233)
    #expect(all.filter { $0.source == "ascnd_recipe" }.count == 180)
    // Chỉ món Việt tự soạn là ước tính.
    #expect(all.allSatisfy { $0.isEstimate == ($0.source == "ascnd_recipe") })
    for e in all {
      #expect(e.servingG > 0, "\(e.id)")
      #expect(e.kcal >= 0 && e.protein >= 0 && e.carbs >= 0 && e.fat >= 0 && e.fiber >= 0, "\(e.id)")
      #expect(["vi", "en", "es"].allSatisfy { !(e.names[$0] ?? "").isEmpty }, "\(e.id)")
      // kcal ≈ 4P + 4C + 9F (± chất xơ, làm tròn) — bắt cột đổi chỗ khi sinh lại. Bia / rượu: cồn 7 kcal/g.
      if ["Beer", "Red wine"].contains(e.names["en"]) { continue }
      let est = 4 * e.protein + 4 * e.carbs + 9 * e.fat
      #expect(abs(e.kcal - est) <= max(40, 0.3 * e.kcal), "\(e.id): \(e.kcal) vs \(est)")
    }
  }

  @Test func entryBecomesAMealFoodInTheAppLanguage() throws {
    let pho = try #require(FoodDatabase.all.first { $0.names["en"] == "Beef pho" })
    let vi = pho.food("vi")
    #expect(vi.name == "Phở bò")
    #expect(vi.portion == "1 tô")
    #expect(vi.foodItemId == nil)
    #expect(vi.isEstimate)
    #expect(vi.kcal == 393)
    #expect(pho.food("es").name == "Pho de res")
  }

  @Test func parseSkipsBrokenLines() {
    let rows = FoodDatabase.parse("a\tb\tX\tX\tX\tp\tp\tp\t10\t1\t0\t0\t0\t0\t0\nbroken line\n")
    #expect(rows.count == 1)
    #expect(rows[0].id == "a:b")
  }
}

struct FoodSearchRankTests {
  static let vi = FoodSearch.Index(FoodDatabase.candidates(lang: "vi"))
  static let en = FoodSearch.Index(FoodDatabase.candidates(lang: "en"))

  static func top(_ q: String, _ index: FoodSearch.Index = vi, habits: FoodSearch.Habits = .init()) -> [String] {
    FoodSearch.rank(index, query: q, habits: habits).map(\.name)
  }

  @Test func foldsVietnameseDiacritics() {
    #expect(Self.top("pho bo").first == "Phở bò")
    #expect(Self.top("phở bò").first == "Phở bò")
    #expect(Self.top("PHO  BO ").first == "Phở bò")
    #expect(Self.top("trung ga luoc").first == "Trứng gà luộc")
  }

  /// Gõ có dấu thì dấu có nghĩa: "bò" (thịt bò) không để "Bơ" lên đầu; gõ "bơ" thì ngược lại.
  @Test func accentsTypedAreRespected() throws {
    let beef = Self.top("bò")
    #expect(!beef.isEmpty)
    #expect(beef.prefix(5).allSatisfy { $0.lowercased().contains("bò") }, "\(beef.prefix(5))")
    let butter = Self.top("bơ")
    #expect(butter.prefix(3).allSatisfy { $0.lowercased().contains("bơ") }, "\(butter.prefix(3))")
    // Không dấu: cả hai đều ra.
    let both = Self.top("bo")
    #expect(both.contains { $0.contains("bò") } && both.contains { $0.contains("Bơ") })
  }

  @Test func everyLanguageFindsTheSameFood() {
    #expect(Self.top("beef pho").first == "Phở bò")
    #expect(Self.top("huevo cocido").first == "Trứng gà luộc")
    #expect(Self.top("phở bò", Self.en).first == "Beef pho")
    #expect(Self.top("boiled egg", Self.en).first == "Boiled egg")
  }

  @Test func shortAndPrefixMatches() {
    // Đang gõ dở từ cuối.
    #expect(Self.top("banh m").contains { $0.hasPrefix("Bánh mì") })
    // Tên gọn trước tên dài cùng độ khớp: "Ức gà" trước "Ức gà tây".
    let breast = Self.top("uc ga")
    #expect(breast.first == "Ức gà")
    // Từ nối không cần gõ: "rice with chicken" ↔ "chicken rice".
    #expect(Self.top("chicken rice", Self.en).first == "Chicken rice")
  }

  @Test func typosAreForgiven() {
    #expect(Self.top("chiken breast", Self.en).first == "Chicken breast")
    #expect(Self.top("brocoli", Self.en).contains { $0.lowercased().contains("broccoli") })
    // Từ ngắn phải đúng: "gu" (gừng, guava…) không thành "ga".
    #expect(!Self.top("gu").contains("Gà luộc"))
    #expect(Self.top("gu").contains("Gà kho gừng"))
  }

  /// Gõ Telex khi chưa bật bộ gõ tiếng Việt.
  @Test func rawTelexIsUnderstood() {
    #expect(FoodText.rawTelex("phowr bof") == "pho bo")
    #expect(FoodText.rawTelex("ddaauf") == "dau")
    #expect(FoodText.rawTelex("trungws") == "trung")
    #expect(Self.top("phowr bof").first == "Phở bò")
  }

  @Test func plurals() {
    #expect(FoodText.tokens("Eggs").map(\.folded) == ["egg"])
    #expect(FoodText.tokens("Huevos con arroz").map(\.folded) == ["huevo", "arroz"])
    #expect(Self.top("eggs", Self.en).contains("Boiled egg"))
  }

  @Test func habitsLiftFoodsThatMatch() throws {
    let plain = Self.top("trung")
    #expect(plain.prefix(2).allSatisfy { $0.hasPrefix("Trứng") && $0.split(separator: " ").count == 2 })
    let pick = try #require(plain.last { $0.contains("trứng") })
    #expect(plain.first != pick)
    let picked = Self.top("trung", habits: .init(picks: [FoodSearch.nameKey(pick): 3]))
    #expect(picked.first == pick)
    let fav = Self.top("trung", habits: .init(favorites: [FoodSearch.nameKey(pick)]))
    #expect(fav.first == pick)
    // Thói quen không kéo món không khớp vào kết quả.
    let off = Self.top("trung", habits: .init(eaten: ["phở bò": 50], picks: ["pho bo": 9]))
    #expect(!off.contains("Phở bò"))
  }

  @Test func correctionWhenNothingMatches() {
    #expect(Self.top("cmo tam").isEmpty)
    #expect(FoodSearch.correction("cmo tam", in: Self.vi) == "com tam")
    #expect(Self.top("com tam").first?.hasPrefix("Cơm tấm") == true)
    #expect(FoodSearch.correction("pho bo", in: Self.vi) == nil)
    #expect(FoodSearch.correction("zzzzqx", in: Self.vi) == nil)
  }

  @Test func resultsAreCapped() {
    #expect(FoodSearch.rank(Self.vi, query: "a").count <= FoodSearch.rankLimit)
    #expect(Self.top("   ").isEmpty)
    #expect(Self.top("và với").isEmpty)
  }

  /// Gộp nguồn: hàng server có id thay món database (giữ tên 3 thứ tiếng); món riêng thay mọi nguồn.
  @Test func mergingServerAndOwnFoods() throws {
    let serverPho = MealLog.Food(id: "srv-1", foodItemId: "srv-1", name: "Phở bò", kcal: 393, protein: 30, carbs: 54, fat: 5, fiber: 3)
    let merged = Self.vi.merging([FoodSearch.Candidate(food: serverPho, names: ["Beef pho"], kind: .server)])
    #expect(merged.count == Self.vi.count)
    let pho = try #require(FoodSearch.rank(merged, query: "beef pho").first)
    #expect(pho.foodItemId == "srv-1")
    #expect(pho.name == "Phở bò")
    #expect(pho.portion == "1 tô")

    let mine = MealLog.Food(id: "own-1", foodItemId: "own-1", name: "phở bò", kcal: 500, protein: 35, carbs: 60, fat: 12, fiber: 2)
    let own = merged.merging([FoodSearch.Candidate(food: mine, kind: .own)])
    let first = try #require(FoodSearch.rank(own, query: "pho bo").first)
    #expect(first.foodItemId == "own-1")
    #expect(first.kcal == 500)

    let brand = MealLog.Food(id: "own-2", foodItemId: "own-2", name: "Protein bar", brand: "Quest", kcal: 200, protein: 20, carbs: 20, fat: 8, fiber: 1)
    let withBrand = Self.en.merging([FoodSearch.Candidate(food: brand, kind: .own)])
    #expect(FoodSearch.rank(withBrand, query: "quest").first?.id == "own-2")
  }

  @Test func eatenCountsFoldNames() {
    let rows: [JSONValue] = [
      .object(["food_name": .string("Phở bò")]), .object(["food_name": .string("phở  bò")]),
      .object(["food_name": .string("Cơm")]), .object([:]),
    ]
    #expect(FoodSearch.eatenCounts(rows) == ["pho bo": 2, "com": 1])
  }
}

@MainActor
struct FoodSearchMemoryTests {
  final class Store: FoodSearchMemoryStore, @unchecked Sendable {
    let lock = NSLock()
    var data: [String: Data] = [:]
    func load(userId: String) -> Data? { lock.withLock { data[userId] } }
    func save(userId: String, _ d: Data) { lock.withLock { data[userId] = d } }
  }

  @Test func remembersSearchesAndPicks() {
    let s = Store()
    let m = FoodSearchMemory(userId: "U1", store: s)
    m.recordSearch(" Phở bò ")
    m.recordSearch("pho  bo")
    #expect(m.recent == ["pho  bo"])
    m.recordPick(query: "pho", foodName: "Phở bò")
    m.recordPick(query: "pho", foodName: "Phở bò")
    #expect(m.recent.first == "pho")
    #expect(m.picks(for: "ph") == ["pho bo": 2])
    #expect(m.picks(for: "phở bò") == ["pho bo": 2])
    #expect(m.picks(for: "com").isEmpty)
    // Bền qua lần mở sau, theo tài khoản.
    let again = FoodSearchMemory(userId: "u1", store: s)
    #expect(again.recent == m.recent)
    #expect(again.picks(for: "pho") == ["pho bo": 2])
    again.removeRecent("PHO")
    #expect(!again.recent.contains("pho"))
    again.clear()
    #expect(again.recent.isEmpty && again.picks(for: "pho").isEmpty)
  }

  @Test func keepsAtMostEightRecent() {
    let m = FoodSearchMemory(userId: "u", store: Store())
    for i in 0..<12 { m.recordSearch("mon \(i)") }
    #expect(m.recent.count == FoodSearchMemory.recentLimit)
    #expect(m.recent.first == "mon 11")
  }
}

@MainActor
struct MealLoggerDatabaseSearchTests {
  typealias T = MealLoggerTests

  static func logger(_ foods: T.FakeFoods, memory: FoodSearchMemory? = nil) -> MealLogger {
    MealLogger(
      userId: "u1", source: foods, store: T.MealOutbox(), clock: T.Clock(), timeZone: MealLogRuleTests.hanoi,
      database: FoodDatabase.candidates(lang: "vi"), memory: memory)
  }

  /// Mất mạng: database trong app vẫn ra món, không báo lỗi.
  @Test func offlineStillFindsDatabaseFoods() async {
    let f = T.FakeFoods()
    f.fail = true
    let l = Self.logger(f)
    await l.search("com tam")
    #expect(!l.searchFailed)
    #expect(l.results?.first?.name.hasPrefix("Cơm tấm") == true)
    await l.search("khong co mon nay xyz")
    #expect(l.searchFailed)
    #expect(l.results == [])
  }

  /// Hàng server cùng món: kết quả mang id của server (ghi bữa giữ `food_item_id`).
  @Test func serverRowGivesTheDatabaseFoodItsId() async throws {
    let f = T.FakeFoods()
    f.rows = [.object(["id": .string("f-pho"), "user_id": .null, "name": .string("Phở bò"), "name_en": .string("Beef pho"),
                       "kcal": .number(393), "protein_g": .number(30), "carbs_g": .number(54), "fat_g": .number(5)])]
    let l = Self.logger(f)
    await l.search("pho bo")
    let first = try #require(l.results?.first)
    #expect(first.name == "Phở bò")
    #expect(first.foodItemId == "f-pho")
  }

  @Test func typoFallsBackToCorrection() async {
    let f = T.FakeFoods()
    f.rows = []
    let l = Self.logger(f)
    await l.search("cmo tam")
    #expect(l.correctedQuery == "com tam")
    #expect(l.results?.first?.name.hasPrefix("Cơm tấm") == true)
  }

  @Test func pickedFoodComesFirstNextTime() async throws {
    let f = T.FakeFoods()
    f.rows = []
    let memory = FoodSearchMemory(userId: "u1", store: FoodSearchMemoryTests.Store())
    let l = Self.logger(f, memory: memory)
    await l.search("trung")
    let last = try #require(l.results?.last { $0.name.contains("trứng") })
    l.add(last, searched: "trung")
    #expect(l.items.count == 1)
    await l.search("trung")
    #expect(l.results?.first == last)
    #expect(memory.recent == ["trung"])
  }
}

/// Tìm thông minh kiểu YouTube (Kiệt 20/12): gợi ý khi gõ + kết quả gần giống.
struct FoodSearchSmartTests {
  static let vi = FoodSearch.Index(FoodDatabase.candidates(lang: "vi"))

  @Test func nearMatchesWhenNotEveryWordMatches() {
    // Không có "bánh căn tôm": mọi từ không cùng khớp một món → gần giống, món "bánh canh" lên đầu.
    #expect(FoodSearch.rank(Self.vi, query: "banh can tom").isEmpty)
    let near = FoodSearch.rankPartial(Self.vi, query: "banh can tom").map(\.name)
    #expect(near.first?.hasPrefix("Bánh canh") == true, "\(near.prefix(5))")
    // Một từ: không có "gần giống".
    #expect(FoodSearch.rankPartial(Self.vi, query: "banh").isEmpty)
  }

  @Test func completionsExtendWhatWasTyped() {
    let banh = FoodSearch.completions(Self.vi, query: "banh")
    #expect(banh.contains("bánh mì"), "\(banh)")
    #expect(banh.allSatisfy { FoodSearch.nameKey($0).hasPrefix("banh ") })
    // Từ cuối gõ dở thì hoàn tất từ ấy.
    #expect(FoodSearch.completions(Self.vi, query: "banh cu").contains("bánh cuốn"))
    // Gõ đủ tên một món thì không gợi ý lại chính nó.
    #expect(!FoodSearch.completions(Self.vi, query: "bánh mì").contains("bánh mì"))
    #expect(FoodSearch.completions(Self.vi, query: "zzqx").isEmpty)
  }
}
