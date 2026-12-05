import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Eat again" on the Nutrition page: copy all of yesterday's meals, or re-log one of the last
/// three meals, with a single tap. Hidden when there is nothing to repeat.
///
/// "Ăn lại" (15/10, audit giữ chân — ghi bữa quá nhiều bước). Trước 03/12 nằm trong bảng Ghi
/// nhanh; Kiệt gỡ dải Ghi nhanh (03/12) nên chuyển nguyên về trang Dinh dưỡng, dưới ô "Bạn vừa ăn
/// gì?". Cùng logic: `MealLogger.copyYesterday` / `repeatMeal` + `save`, cùng khoá chuỗi.
struct EatAgainSection: View {
  let userId: String
  /// Ghi xong (vào hàng chờ): trang đọc lại số của hôm nay.
  let onLogged: () -> Void
  @Environment(AppServices.self) private var services
  @State private var logger: MealLogger?
  /// "Ăn như hôm qua" đã chép: các bữa vừa chép (giữ để hàng còn hiện dấu tích).
  @State private var copiedMeals: [MealLog.RecentMeal]?
  /// Các bữa đã "ăn lại" lần này (hàng hiện dấu tích, không ghi trùng lần nữa).
  @State private var logged: Set<String> = []

  var body: some View {
    // Khung luôn có mặt (kể cả khi chưa có gì để ăn lại): `.task` gắn lên `Group` rỗng không bao
    // giờ chạy, nên mục không bao giờ tải (soát simulator 03/12).
    VStack(spacing: 0) {
      if showsRepeats {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
          Text("quicklog.again")
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
          rows.todayCard()
        }
        .transition(.opacity)
      }
    }
    .sensoryFeedback(.success, trigger: logged)
    .sensoryFeedback(.success, trigger: copiedMeals != nil)
    .task(id: userId) {
      let l = services.makeMealLogger(userId: userId, date: nil, mealType: nil)
      logger = l
      copiedMeals = nil
      logged = []
      await l?.loadRecents()
    }
  }

  private var rows: some View {
    VStack(spacing: 0) {
      if !yesterday.isEmpty || copiedYesterday {
        row(
          symbol: copiedYesterday ? "checkmark" : "arrow.uturn.backward",
          done: copiedYesterday,
          title: String(localized: "meal.yesterday.title"),
          subtitle: YesterdayMealsCard.names(yesterday),
          trailing: YesterdayMealsCard.kcal(yesterday),
          id: "nutrition.again.yesterday"
        ) { Task { await copyYesterday() } }
        .disabled(copiedYesterday || (logger?.saving ?? false))
      }
      ForEach(Array(recentMeals.enumerated()), id: \.element.id) { i, m in
        VStack(spacing: 0) {
          if i > 0 || !yesterday.isEmpty || copiedYesterday {
            Divider().padding(.leading, 60).opacity(0.6)
          }
          row(
            symbol: logged.contains(m.id) ? "checkmark" : Self.mealSymbol(m.mealType),
            done: logged.contains(m.id),
            title: DiaryView.mealName(m.mealType),
            subtitle: m.foods.map { $0.food.name }.joined(separator: ", "),
            trailing: "\(DiaryView.whole(m.kcal)) kcal",
            id: "nutrition.again.\(m.id)",
            label: Text("quicklog.again.a11y \(DiaryView.mealName(m.mealType)) \(DiaryView.whole(m.kcal))")
          ) { Task { await relog(m) } }
          // Mỗi hàng ghi một lần; các hàng khác vẫn bấm được (Kiệt 04/12: "sao mấy nút này k bấm đc" —
          // trước khoá cả mục sau một lần ghi, kể cả sau "Ăn như hôm qua").
          .disabled(logged.contains(m.id) || (logger?.saving ?? false))
        }
      }
    }
  }

  /// Bữa có năng lượng thật — bữa chỉ có nước / đồ uống 0 kcal không phải "bữa để ăn lại" (16/10).
  private var recentMeals: [MealLog.RecentMeal] {
    Array((logger?.recentMeals ?? []).filter { $0.kcal > 0 }.prefix(3))
  }

  private var yesterday: [MealLog.RecentMeal] { copiedMeals ?? logger?.yesterdayMeals ?? [] }
  private var copiedYesterday: Bool { copiedMeals != nil }
  private var showsRepeats: Bool { !yesterday.isEmpty || copiedYesterday || !recentMeals.isEmpty }

  /// Icon theo loại bữa (17/11): nhìn là biết bữa nào.
  private static func mealSymbol(_ type: String) -> String {
    switch type {
    case "breakfast": "sunrise.fill"
    case "lunch": "sun.max.fill"
    case "dinner": "moon.stars.fill"
    case "snack": "carrot.fill"
    case "preworkout": "bolt.fill"
    case "postworkout": "dumbbell.fill"
    default: "fork.knife"
    }
  }

  private func row(
    symbol: String, done: Bool, title: String, subtitle: String, trailing: String, id: String,
    label: Text? = nil, action: @escaping () -> Void
  ) -> some View {
    let tint = done ? DS.Color.readinessGreen.swiftUI : DS.Color.metricOrangeGraphic.swiftUI
    return Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: symbol)
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(tint)
          .frame(width: 36, height: 36)
          .background(tint.opacity(0.14), in: Circle())
          .contentTransition(.symbolEffect(.replace))
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: title)
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          if !subtitle.isEmpty {
            Text(verbatim: subtitle)
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
          }
        }
        Spacer(minLength: DS.Spacing.sm)
        Text(verbatim: trailing)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityIdentifier(id)
    .accessibilityLabel(label ?? Text(verbatim: title))
  }

  private func copyYesterday() async {
    guard let logger else { return }
    let meals = logger.yesterdayMeals
    if case .queued = await logger.copyYesterday(online: services.sync.online) {
      copiedMeals = meals
      logger.startNext()
      Telemetry.capture(.eatLikeYesterday)
      AccessibilityNotification.Announcement(String(localized: "meal.yesterday.done")).post()
      onLogged()
    }
  }

  private func relog(_ m: MealLog.RecentMeal) async {
    guard let logger else { return }
    logger.startNext()
    logger.repeatMeal(m)
    if case .queued = await logger.save(online: services.sync.online) {
      logged.insert(m.id)
      logger.startNext()
      Telemetry.capture(.eatAgainUsed)
      AccessibilityNotification.Announcement(String(localized: "quicklog.again.done")).post()
      onLogged()
    }
  }
}
