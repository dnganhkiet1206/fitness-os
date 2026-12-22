import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Nhật ký bữa ăn" as a real history (Kiệt 14/12): the old screen repeated the Nutrition tab's
/// meal slots (with suggested usual meals that looked logged). Now: the last 30 days, newest
/// first; each day lists only what was eaten, with the time, kcal and macros. Days with nothing
/// logged fold into one quiet line. Day cards start collapsed; tap to expand, then "edit this day".
///
/// Sổ lịch sử: chỉ 30 ngày gần nhất (đỡ tốn backend), không có hàng gợi ý, không có khung trống.
struct MealHistoryScreen: View {
  let userId: String
  @Environment(AppServices.self) private var services
  @State private var book: MealHistoryBook?

  var body: some View {
    Group {
      if let book {
        MealHistoryView(book: book)
      } else {
        DSLoadingView()
      }
    }
    .navigationTitle(String(localized: "diary.title"))
    .navigationBarTitleDisplayMode(.large)
    .navigationDestination(for: DiaryDayRoute.self) { route in
      DiaryDayScreen(userId: route.userId, date: route.date)
    }
    .task {
      if book == nil { book = services.makeMealHistory(userId: userId) }
    }
  }
}

/// Sổ 30 ngày (làm lại 20/12, Kiệt: "UI quá loạn thông tin và ngày bỏ lỡ k có cách nào ghi lại đc"):
/// - chia theo TUẦN, mỗi tuần một thẻ, đầu thẻ là "TB kcal · số ngày có ghi" của tuần ấy;
/// - hàng ngày thu gọn chỉ còn: tên ngày, thanh kcal so với mục tiêu, "1.750 / 2.600";
///   số bữa và macro dời vào phần bung;
/// - MỖI ngày không ghi là một hàng có nút "Ghi bù" — mở thẳng màn ghi bữa của ngày ấy
///   (đóng dấu trưa ngày ấy, dựng lại `daily_logs` của ĐÚNG ngày ăn).
struct MealHistoryView: View {
  let book: MealHistoryBook
  /// Các ngày đang bung (mặc định thu gọn hết).
  @State private var expanded: Set<LocalDate> = []
  /// Ngày đang ghi bù (sheet ghi bữa).
  @State private var backfilling: Backfill?
  struct Backfill: Identifiable {
    let date: LocalDate
    var id: LocalDate { date }
  }
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Một tuần (thứ Hai → Chủ nhật) của cửa sổ 30 ngày, ngày mới nhất trước.
  struct Week: Identifiable {
    let start: LocalDate
    let days: [MealHistory.Day]
    var id: LocalDate { start }
    var logged: [MealHistory.Day] { days.filter { !$0.isEmpty } }
  }

  static func weeks(_ days: [MealHistory.Day]) -> [Week] {
    var out: [Week] = []
    for d in days {
      let w = d.date.weekStart
      if let last = out.last, last.start == w {
        out[out.count - 1] = Week(start: w, days: last.days + [d])
      } else {
        out.append(Week(start: w, days: [d]))
      }
    }
    return out
  }

  private var target: Double { NutritionToday.calorieTarget(profile?.profile) }

  var body: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
        content
      }
      .padding(DS.Spacing.md)
    }
    .ascndPage()
    .refreshable { await book.load() }
    // Mỗi lần trang hiện lại (quay về từ màn sửa ngày) thì đọc lại.
    .onAppear { Task { await book.load() } }
    .sheet(item: $backfilling) { b in
      LogMealView(userId: book.userId, date: b.date, start: .search) {
        Task { await book.load() }
      }
    }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed(.offline):
      DSOfflineView { Task { await book.load() } }
    case .failed:
      DSErrorView(message: String(localized: "async.loadFailed")) { Task { await book.load() } }
    case .ready:
      summary
      ForEach(Self.weeks(book.days)) { week in weekSection(week) }
    }
  }

  /// "TB 1.676 kcal/ngày · 14/30 ngày có ghi".
  private var summary: some View {
    let logged = book.days.filter { !$0.isEmpty }
    let ratio = String(localized: "diary.history.ratio \(logged.count) \(book.days.count)")
    let text = logged.isEmpty
      ? String(localized: "diary.history.empty")
      : [avgText(logged), ratio].compactMap { $0 }.joined(separator: " · ")
    return Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .padding(.horizontal, 4)
  }

  /// "TB 1.750 kcal/ngày"; `nil` khi mới chỉ có hôm nay.
  private func avgText(_ days: [MealHistory.Day]) -> String? {
    MealHistory.averageKcal(days, today: book.today)
      .map { String(localized: "diary.history.avg \(DiaryView.whole($0))") }
  }

  private func weekTitle(_ w: Week) -> String {
    let thisWeek = book.today.weekStart
    if w.start == thisWeek { return String(localized: "diary.history.thisWeek") }
    if w.start == thisWeek.adding(days: -7) { return String(localized: "diary.history.lastWeek") }
    let style = Date.FormatStyle().day().month(.abbreviated).locale(.app)
    return "\(w.start.calendarDate.formatted(style)) – \(w.start.adding(days: 6).calendarDate.formatted(style))"
  }

  private func weekSection(_ w: Week) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: weekTitle(w))
          .font(DS.TextStyle.headline)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        if let avg = avgText(w.logged) {
          Text(verbatim: avg)
            .font(DS.TextStyle.footnote.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .padding(.horizontal, 4)
      VStack(spacing: 0) {
        ForEach(Array(w.days.enumerated()), id: \.element.id) { i, d in
          if i > 0 { Divider().overlay(DS.Color.foreground.swiftUI.opacity(0.08)).padding(.leading, DS.Spacing.md) }
          if d.isEmpty { missedRow(d.date) } else { dayRow(d) }
        }
      }
      .dsCard()
    }
    .padding(.top, DS.Spacing.xs)
  }

  private func dayName(_ d: LocalDate) -> String {
    if d == book.today { return String(localized: "diary.today") }
    if d == book.today.adding(days: -1) { return String(localized: "diary.yesterday") }
    return d.calendarDate.formatted(Date.FormatStyle().weekday(.wide).day().month(.defaultDigits).locale(.app))
  }

  private static func mealCount(_ n: Int) -> String {
    n == 1 ? String(localized: "diary.history.meals.one") : String(localized: "diary.history.meals \(n)")
  }

  /// Hàng ngày có ghi: tên ngày + thanh kcal/mục tiêu bên trái, "1.750 / 2.600" bên phải.
  /// Chạm để bung các bữa, macro và "Sửa ngày này".
  private func dayRow(_ day: MealHistory.Day) -> some View {
    let total = day.total
    let open = expanded.contains(day.date)
    let color = MascotRoomView.signalColor(.meal)
    return VStack(alignment: .leading, spacing: 10) {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          if open { expanded.remove(day.date) } else { expanded.insert(day.date) }
        }
      } label: {
        HStack(alignment: .center, spacing: 12) {
          AdaptiveRow(spacing: 12, stackedSpacing: 6) {
          VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: dayName(day.date))
              .font(DS.TextStyle.body.weight(.semibold))
              .lineLimit(1)
              .minimumScaleFactor(0.7)
            Capsule()
              .fill(DS.Color.foreground.swiftUI.opacity(0.08))
              .frame(height: 4)
              .overlay(alignment: .leading) {
                GeometryReader { g in
                  Capsule().fill(color)
                    .frame(width: g.size.width * min(1, target > 0 ? total.kcal / target : 0))
                }
              }
              .accessibilityHidden(true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          (Text(verbatim: DiaryView.whole(total.kcal))
            .font(DS.TextStyle.sized(16, .semibold).monospacedDigit())
            + Text(verbatim: " / \(DiaryView.whole(target))")
            .font(DS.TextStyle.footnote.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI))
            .fixedSize()
          }
          Image(systemName: "chevron.down")
            .font(.caption.weight(.semibold))
            .rotationEffect(.degrees(open ? 180 : 0))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.98))
      .dsHaptic(.selection, trigger: open)
      .accessibilityAddTraits(open ? [.isSelected] : [])
      if open {
        VStack(alignment: .leading, spacing: 8) {
          Text(verbatim: Self.mealCount(day.meals.count) + " · "
            + DiaryView.macros(total.protein, total.carbs, total.fat))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          ForEach(day.meals) { meal in mealRow(meal) }
          NavigationLink(value: DiaryDayRoute(userId: book.userId, date: day.date)) {
            HStack(spacing: 6) {
              Image(systemName: "square.and.pencil").accessibilityHidden(true)
              Text(String(localized: "diary.history.edit"))
            }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(color)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle(scale: 0.97))
        }
        .transition(.opacity)
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private static var widestTime: String { ClockText.text(hour: 12, minute: 0) }

  /// Giờ ăn; bữa ghi bù không biết giờ thì "—".
  private static func time(_ meal: MealDiary.Meal) -> String {
    guard let at = meal.at, !MealHistory.isBackfillStamp(at, in: .current) else { return "—" }
    return at.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(.app))
  }

  /// "07:30  Bữa sáng — Oatmeal, Chuối … 380 kcal".
  private func mealRow(_ meal: MealDiary.Meal) -> some View {
    let names = meal.items.map(\.foodName).filter { !$0.isEmpty }.joined(separator: ", ")
    return HStack(alignment: .firstTextBaseline, spacing: 12) {
      // Cột rộng bằng giờ dài nhất ("12:00 PM"): trước 22/12 rộng cứng 46 pt nên bản tiếng Anh vỡ thành "8:00A / M".
      Text(verbatim: Self.widestTime)
        .fixedSize()
        .hidden()
        .overlay(alignment: .leading) {
          Text(verbatim: Self.time(meal)).fixedSize()
        }
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: DiaryView.mealName(meal.type))
          .font(DS.TextStyle.footnote.weight(.semibold))
        if !names.isEmpty {
          Text(verbatim: names)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(2)
        }
      }
      Spacer(minLength: 0)
      Text(verbatim: "\(DiaryView.whole(meal.kcal)) kcal")
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
    }
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .accessibilityElement(children: .combine)
  }

  /// Ngày không ghi: tên ngày nhạt + nút "Ghi bù" (hôm nay: "Ghi bữa") mở thẳng màn ghi bữa
  /// của ngày ấy.
  private func missedRow(_ d: LocalDate) -> some View {
    let color = MascotRoomView.signalColor(.meal)
    let label = d == book.today ? String(localized: "diary.history.logToday") : String(localized: "diary.history.backfill")
    return HStack(spacing: 12) {
      Text(verbatim: dayName(d))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Spacer(minLength: 8)
      Button { backfilling = Backfill(date: d) } label: {
        HStack(spacing: 4) {
          Image(systemName: "plus").font(.system(size: 12, weight: .bold)).accessibilityHidden(true)
          Text(verbatim: label)
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle(scale: 0.95))
      .accessibilityLabel(Text(verbatim: "\(label), \(dayName(d))"))
      .accessibilityIdentifier("history.backfill")
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, DS.Spacing.xs)
    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
  }
}
