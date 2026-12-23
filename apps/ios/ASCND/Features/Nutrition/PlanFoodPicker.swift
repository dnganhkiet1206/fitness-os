import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// The foods to put into one meal of a plan: the person's own list until they type, then the search results. Used by the
/// plan wizard and by "Add food" on a finished plan, so choosing food looks and works the same in both.
///
/// Danh sách món để xếp vào một bữa của kế hoạch: chưa gõ thì món của mình, gõ rồi thì kết quả tìm. Dùng chung cho màn
/// tạo kế hoạch và tấm "Thêm món" (23/12: trước là hai kiểu hàng khác nhau cho cùng một việc).
struct PlanFoodPicker: View {
  let book: MealPlanBook
  @Binding var query: String
  let day: Int
  let meal: String
  let add: (FoodLibrary.Food) async -> Void

  private var typed: String { query.trimmingCharacters(in: .whitespaces) }
  private var searching: Bool { typed.count >= MealLog.searchMinLength }

  var body: some View {
    let foods: [FoodLibrary.Food]? = searching ? book.results : book.myFoods
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if !searching, !book.myFoods.isEmpty { FormCaption(text: String(localized: "plans.fromList")) }
      if let foods {
        if foods.isEmpty {
          if searching { note(String(localized: "plans.noMatch \(typed)")) }
        } else {
          list(foods)
        }
      } else if book.searchFailed {
        // Tìm hỏng không phải đang tìm (22/12): trước đây vòng xoay chạy mãi.
        VStack(alignment: .leading, spacing: 0) {
          note(String(localized: "async.error.generic"))
          Button(String(localized: "common.retry")) { Task { await book.search(query) } }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .buttonStyle(TapTargetStyle())
        }
      } else {
        ProgressView().frame(maxWidth: .infinity)
      }
    }
    .task(id: query) {
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      await book.search(query)
    }
  }

  private func note(_ text: String) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private func list(_ foods: [FoodLibrary.Food]) -> some View {
    let here = MealPlans.alreadyHere(book.items, day: day, mealType: meal)
    return VStack(spacing: 0) {
      ForEach(Array(foods.enumerated()), id: \.element.id) { i, f in
        if i > 0 { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
        row(f, inMeal: here.contains(f.name.trimmingCharacters(in: .whitespaces).lowercased()))
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
  }

  private func row(_ f: FoodLibrary.Food, inMeal: Bool) -> some View {
    let tint = MascotRoomView.signalColor(.meal)
    return Button { Task { await add(f) } } label: {
      FoodRow(name: f.name, brand: nil, kcal: f.kcal, p: f.protein, c: f.carbs, fat: f.fat) {
        Image(systemName: inMeal ? "checkmark" : "plus")
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(inMeal ? tint : .white)
          .frame(width: 32, height: 32)
          .background(inMeal ? tint.opacity(0.16) : tint, in: Circle())
          .accessibilityHidden(true)
          .padding(.trailing, DS.Spacing.md)
      }
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .disabled(book.busy)
    .accessibilityValue(inMeal ? Text(String(localized: "plans.a11y.inMeal")) : Text(verbatim: ""))
  }
}
