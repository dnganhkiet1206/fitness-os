import Testing

@testable import ASCNDCore

@Suite struct FoodMatchTests {
  func food(_ name: String) -> MealLog.Food {
    MealLog.Food(id: name, foodItemId: name, name: name, kcal: 100, protein: 1, carbs: 1, fat: 1, fiber: 0)
  }

  /// Kiệt 10/12: tạo món / lưu bữa — trùng chắc chắn thì dùng món có sẵn, lỗi gõ thì gợi ý.
  @Test func duplicateOnCreate() {
    let names = ["Phở bò", "Bò kho", "Cơm trắng", "Greek Yogurt", "Ức gà luộc"]
    func dup(_ n: String, brand: String? = nil) -> (item: String, identical: Bool)? {
      FoodMatch.duplicate(name: n, brand: brand, in: names, name: { $0 })
    }
    for n in ["pho bo", "PHỞ BÒ", "phobo", "Phở  bò"] {
      #expect(dup(n)?.item == "Phở bò", "\(n)")
      #expect(dup(n)?.identical == true, "\(n)")
    }
    #expect(dup("greek yogurts")?.identical == true)
    #expect(dup("GreekYogurt")?.identical == true)
    #expect(dup("uc ga luoc")?.identical == true)
    // Lỗi gõ → gợi ý.
    #expect(dup("Greek Yoghurt")?.item == "Greek Yogurt")
    #expect(dup("Greek Yoghurt")?.identical == false)
    #expect(dup("Com trang trang")?.identical != true)
    // Cùng chữ khi bỏ dấu, nhưng hai bên có dấu khác nhau: món khác, chỉ gợi ý.
    #expect(dup("Bò khô")?.identical == false)
    // Món khác hẳn: im lặng.
    #expect(dup("Phở gà") == nil)
    #expect(dup("Bún chả") == nil)
    #expect(dup("") == nil)
    // Khác thương hiệu là sản phẩm khác.
    let branded = [("Greek Yogurt", "Vinamilk")]
    #expect(FoodMatch.duplicate(name: "Greek Yogurt", brand: "TH", in: branded, name: { $0.0 }, brand: { $0.1 }) == nil)
    #expect(FoodMatch.duplicate(name: "greek yogurt", brand: "vinamilk", in: branded, name: { $0.0 }, brand: { $0.1 })?.identical == true)
  }

  @Test func exactIgnoresAccentsAndCase() {
    #expect(FoodMatch.best("pho bo", in: [food("Phở bò")])?.confidence == .exact)
    #expect(FoodMatch.best("Cơm trắng", in: [food("cơm trắng")])?.confidence == .exact)
  }

  @Test func pluralIsExact() {
    #expect(FoodMatch.best("eggs", in: [food("Egg")])?.confidence == .exact)
    #expect(FoodMatch.best("huevos", in: [food("huevo")])?.confidence == .exact)
  }

  @Test func oneDescriptiveWordIsStrong() {
    #expect(FoodMatch.best("trứng", in: [food("Trứng gà")])?.food.name == "Trứng gà")
    #expect(FoodMatch.best("toast", in: [food("White toast")])?.confidence == .strong)
  }

  /// Không bao giờ ghi nhầm món khác.
  @Test func differentDishIsNoMatch() {
    #expect(FoodMatch.best("phở bò", in: [food("Phở gà")]) == nil)
    #expect(FoodMatch.best("cơm gà", in: [food("Cơm trắng"), food("Gà rán")]) == nil)
    #expect(FoodMatch.best("chicken", in: [food("Chicken nuggets fried")]) == nil)
    #expect(FoodMatch.best("ga", in: [food("Gà rán")]) == nil)
  }

  @Test func exactBeatsStrongAndOrderBreaksTies() {
    let r = FoodMatch.best("trứng", in: [food("Trứng gà"), food("Trứng")])
    #expect(r?.food.name == "Trứng")
    let first = FoodMatch.best("trứng", in: [food("Trứng gà"), food("Trứng vịt")])
    #expect(first?.food.name == "Trứng gà")
  }

  @Test func emptyNameIsNoMatch() {
    #expect(FoodMatch.best("  ", in: [food("Trứng")]) == nil)
  }
}
