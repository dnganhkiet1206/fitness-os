import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Màn Dinh dưỡng 7 ngày (#527 Phase 3 · 3.6) — `app/nutrition-insights.tsx`
/// trên `NutritionInsightsBook`.
///
/// Như RN: số to = đạm trung bình / ngày ("mục tiêu Xg"); cột đạm từng ngày so
/// với đường mục tiêu (đạt mục tiêu tô xanh); thẻ "Nhận xét"; rỗng → "Chưa có
/// dữ liệu"; đọc hỏng → lỗi có thử lại. Mục tiêu từ hồ sơ (`macroTargetsFor`).
///
/// Khác RN: đúng bảy ngày (RN đọc tám — xem `NutritionInsights`); biểu đồ là
/// Swift Charts, VoiceOver đọc từng cột (ngày, gam, đạt / chưa đạt).
/// Thiết kế lại 13/10 (chủ dự án duyệt mock): hai ô số Menlo (đạm TB / mục
/// tiêu, kcal TB), biểu đồ ĐỦ bảy cột (RN chỉ vẽ ngày có dữ liệu), cam bữa
/// ăn, đường mục tiêu nét đứt, chú giải; nhận xét không còn gạch đầu dòng.
struct NutritionInsightsView: View {
  let book: NutritionInsightsBook
  /// Khối trên cùng khi mở từ hàng Kết quả của Tiến bộ (trạng thái + lời khuyên); `nil` ở lối khác.
  var top: AnyView? = nil
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Mở màn ghi bữa từ trang trống (23/12): trước đó trang bảo "ghi bữa ăn" mà không có chỗ nào để ghi.
  @State private var logging = false

  private var targets: MacroTargets.Grams {
    let p = profile?.profile
    return MacroTargets.grams(
      tdeeKcal: p?.tdeeTargetKcal, protein: p?.macroProteinG, carbs: p?.macroCarbsG, fat: p?.macroFatG,
      fiber: p?.macroFiberG)
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.lg) {
        if let top { top }
        content
      }
      .padding(DS.Spacing.md)
    }
    .ascndPage()
    .refreshable {
      async let meals: Void = book.loadMeals()
      await book.load()
      await meals
    }
    .loadTask { await book.load() }
    .loadTask { await book.loadMeals() }
    .sheet(isPresented: $logging) {
      LogMealView(userId: book.userId, start: .search) { reload() }
    }
  }

  /// Cả hai lượt đọc: "Đạm theo bữa" hỏng cùng lúc thì cũng phải đọc lại, không thì thẻ ấy mất hẳn.
  private func reload() {
    Task { await book.load() }
    Task { await book.loadMeals() }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed(.offline):
      DSOfflineView { reload() }
    case .failed:
      DSErrorView(message: String(localized: "async.loadFailed")) { reload() }
    case .ready(let days) where days.isEmpty:
      KoaEmptyCard(
        spot: .nutrition, title: String(localized: "insights.empty"),
        message: String(localized: "insights.empty.hint"),
        actionTitle: String(localized: "diary.history.logToday")) { logging = true }
    case .ready(let days):
      let t = targets
      let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
      // Trung bình bỏ hôm nay (`AverageWindow`, Kiệt 27/10); biểu đồ vẫn có cột hôm nay.
      let averaged = NutritionInsights.averaged(days, today: today)
      let stats = NutritionInsights.stats(averaged, proteinTarget: t.protein)
      if let stats {
        // Cỡ chữ trợ năng: hai ô chồng lên nhau ("782 / 2.550 kcal" không vừa nửa màn).
        let pair = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(spacing: DS.Spacing.sm)) : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))
        pair {
          tile(String(localized: "insights.avgProtein"), stats.avgProtein.map(DiaryView.whole) ?? "—",
               unit: "/ " + DiaryView.whole(t.protein) + " g")
          // Có mục tiêu đi kèm như ô đạm bên cạnh (trước 29/10 chỉ "782" trơ trọi).
          tile(String(localized: "insights.avgKcal"),
               NutritionInsights.avgKcal(averaged).map(DiaryView.whole) ?? "—",
               unit: "/ " + DiaryView.whole(NutritionToday.calorieTarget(profile?.profile)) + " kcal")
        }
      }
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        ChartHeader(goal: ChartGoalKey(value: DiaryView.whole(t.protein) + " g", tint: MascotRoomView.signalColor(.meal).opacity(0.7))) {
          Text(String(localized: "insights.proteinTitle"))
            .font(DS.TextStyle.headline)
            .accessibilityAddTraits(.isHeader)
        }
        chart(NutritionInsights.week(days, today: today), target: t.protein, top: NutritionInsights.maxProtein(averaged, target: t.protein))
        let keys = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs)) : AnyLayout(HStackLayout(spacing: DS.Spacing.md))
        keys {
          legend(MascotRoomView.signalColor(.meal), String(localized: "insights.legend.hit"))
          legend(GoalStyle.tint(MascotRoomView.signalColor(.meal), reached: false), String(localized: "insights.legend.miss"))
          legend(GoalStyle.missing, String(localized: "chart.notLogged"))
        }
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        // Chú giải đọc một lần, thay vì giấu chữ đang hiện (bộ kiểm trợ năng 29/12).
        .accessibilityElement(children: .combine)
      }
      .padding(DS.Spacing.md)
      .todayCard()
      if !book.meals.isEmpty { mealSplit(book.meals, avgProtein: stats?.avgProtein, target: t.protein) }
      let notes = NutritionInsights.insights(stats, targets: t)
      if !notes.isEmpty {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          Label {
            Text(String(localized: "insights.head"))
          } icon: {
            Image(systemName: "lightbulb").foregroundStyle(MascotRoomView.signalColor(.meal))
          }
          .font(DS.TextStyle.headline)
          .accessibilityAddTraits(.isHeader)
          ForEach(notes, id: \.self) { n in
            Text(verbatim: Self.text(n))
              .font(DS.TextStyle.body)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
        .todayCard()
      }
    }
  }

  /// Ô số (thiết kế lại 13/10): nhãn nhỏ, số Menlo.
  private func tile(_ label: String, _ value: String, unit: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      // Mục tiêu xuống dòng riêng: "1.750 / 2.600 kcal" chung một dòng thì ô kcal phải co chữ, lùn hơn ô đạm bên cạnh.
      Text(verbatim: value)
        .font(DS.TextStyle.number(24, .title2).weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(verbatim: unit)
        .font(DS.TextStyle.number(13, .footnote))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .todayCard()
    .accessibilityElement(children: .combine)
  }

  /// Mỗi bữa góp bao nhiêu (22/12): đạm trung bình là thanh, kcal và số ngày đã ghi là chữ; một câu chỉ ra chỗ dễ thêm nhất.
  private func mealSplit(_ rows: [MealSplit.Row], avgProtein: Double?, target: Double) -> some View {
    let top = rows.compactMap(\.protein).reduce(1) { Swift.max($0, $1) }
    let low = MealSplit.lightest(rows, avgProtein: avgProtein, target: target)
    let accent = MascotRoomView.signalColor(.meal)
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      Text("insights.meals.title")
        .font(DS.TextStyle.headline)
        .accessibilityAddTraits(.isHeader)
      ForEach(rows) { r in
        VStack(alignment: .leading, spacing: 6) {
          ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
              mealName(r)
              Spacer(minLength: DS.Spacing.sm)
              mealValue(r)
            }
            VStack(alignment: .leading, spacing: 2) {
              mealName(r)
              mealValue(r)
            }
          }
          GeometryReader { geo in
            Capsule().fill(GoalStyle.missing.opacity(0.5))
              .overlay(alignment: .leading) {
                if let p = r.protein, p > 0 {
                  Capsule()
                    .fill(GoalStyle.tint(accent, reached: r.type != low?.type))
                    .frame(width: Swift.max(6, geo.size.width * p / top))
                }
              }
          }
          .frame(height: 6)
          .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
      }
      if let low, let p = low.protein {
        Text("insights.meals.low \(DiaryView.mealName(low.type)) \(DiaryView.whole(p)) \(DiaryView.whole(target))")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Spacing.md)
    .todayCard()
  }

  private func mealName(_ r: MealSplit.Row) -> some View {
    Text(verbatim: DiaryView.mealName(r.type)).font(DS.TextStyle.body)
  }

  @ViewBuilder private func mealValue(_ r: MealSplit.Row) -> some View {
    if let p = r.protein, let k = r.kcal {
      (Text(verbatim: DiaryView.whole(p) + " g").fontWeight(.semibold).foregroundColor(DS.Color.foreground.swiftUI)
        + Text(verbatim: "  ")
        + Text("insights.meals.row \(DiaryView.whole(k)) \(r.days.formatted(.number.locale(.app)))"))
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    } else {
      Text("insights.meals.none")
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  private func legend(_ color: Color, _ text: String) -> some View {
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
      Text(verbatim: text)
    }
  }

  /// Đủ bảy cột; đạt mục tiêu tô cam đậm; số gam trên đầu cột; ngày chưa ghi là vạch xám
  /// (trước 29/10 để trống — trông như lỗi), đường mục tiêu có nhãn.
  private func chart(_ week: [(date: LocalDate, day: NutritionInsights.Day?)], target: Double, top: Double) -> some View {
    let accent = MascotRoomView.signalColor(.meal)
    return Chart {
      ForEach(week, id: \.date) { slot in
        // 0 g là "chưa ghi", như trung bình (`nutritionMean` lọc > 0): hàng ngày ấy có thể chỉ do
        // đồng bộ bước chân tạo ra, không phải một ngày ăn 0 g đạm.
        let g = slot.day?.protein
        BarMark(
          x: .value("day", Self.weekday(slot.date)),
          y: .value("protein", g ?? top * 0.02)
        )
        .foregroundStyle(
          g == nil ? GoalStyle.missing : GoalStyle.tint(accent, reached: (g ?? 0) >= target))
        .cornerRadius(5)
        .annotation(
          position: .top,
          spacing: GoalStyle.labelSpacing(g ?? 0, goal: target, domainTop: top * 1.15, height: 170)
        ) {
          Text(verbatim: g.map { DiaryView.whole($0) + "\u{00A0}g" } ?? "—")
            .font(.system(size: 9).monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .accessibilityLabel(Text(verbatim: Self.weekday(slot.date)))
        .accessibilityValue(Text(Self.a11y(slot.day, target: target)))
      }
      RuleMark(y: .value("target", target))
        .foregroundStyle(accent.opacity(0.7))
        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
        .accessibilityHidden(true)
    }
    .chartXScale(domain: week.map { Self.weekday($0.date) })
    .chartXAxis {
      AxisMarks { v in
        AxisValueLabel {
          if let d = v.as(String.self) {
            // Co chữ thay vì "…" khi hai chữ ("CN") rộng hơn cột ở cỡ chữ trợ năng.
            Text(verbatim: d).lineLimit(1).minimumScaleFactor(0.5)
          }
        }
      }
    }
    .chartYScale(domain: 0...(top * 1.15))
    .chartYAxis(.hidden)
    .frame(height: 170)
  }

  static func a11y(_ d: NutritionInsights.Day?, target: Double) -> String {
    guard let protein = d?.protein else { return String(localized: "insights.a11y.none") }
    return protein >= target
      ? String(localized: "insights.a11y.hit \(DiaryView.whole(protein))")
      : String(localized: "insights.a11y.miss \(DiaryView.whole(protein))")
  }

  /// "T2"…"CN": "Thứ 5" thành "T…" ở cỡ chữ trợ năng.
  static func weekday(_ d: LocalDate) -> String {
    d.calendarDate.formatted(Date.FormatStyle().weekday(.short).locale(.app))
  }

  static func text(_ n: NutritionInsights.Insight) -> String {
    switch n {
    case .proteinGap(let avg, let gap, let target):
      String(localized: "insights.proteinGap \(avg) \(gap) \(target)")
    case .proteinHit(let days, let of):
      String(localized: "insights.proteinHit \(days) \(of)")
    case .fiberLow(let avg, let target):
      String(localized: "insights.fiberLow \(avg) \(target)")
    }
  }
}

/// Lối "Xem xu hướng 7 ngày" + sổ thuộc MÀN.
struct InsightsRoute: Hashable {
  let userId: String
  /// Id nguồn zoom khi mở từ nút tròn "7 ngày" (03/12); `nil` = đẩy thường.
  var zoom: String? = nil
}

struct InsightsScreen: View {
  let userId: String
  /// Khối trên cùng khi mở từ hàng Kết quả của Tiến bộ; `nil` ở lối khác.
  var top: AnyView? = nil
  @Environment(AppServices.self) private var services
  @State private var book: NutritionInsightsBook?

  var body: some View {
    Group {
      if let book {
        NutritionInsightsView(book: book, top: top)
      } else {
        DSLoadingView()
      }
    }
    // tiêu đề lớn đặt ở lớp bọc (Kiệt 12/11): đặt trên màn con thì lúc đang tải chưa có
    // ScrollView, tiêu đề lớn bị thu lại và không hiện
    .navigationTitle(String(localized: "insights.title"))
    .navigationBarTitleDisplayMode(.large)
    .task {
      if book == nil { book = services.makeNutritionInsights(userId: userId) }
    }
    // Không đóng sổ ở `onDisappear`: đổi tab cũng gọi nó, và sổ đã đóng thì không nhận gì nữa (22/12).
  }
}
