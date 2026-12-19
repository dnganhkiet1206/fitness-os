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

struct MealHistoryView: View {
  let book: MealHistoryBook
  /// Các ngày đang bung (mặc định thu gọn hết).
  @State private var expanded: Set<LocalDate> = []
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Một khối của danh sách: một ngày có ghi, hay một quãng ngày liền nhau không ghi gì.
  enum Block: Identifiable {
    case day(MealHistory.Day)
    case gap(from: LocalDate, to: LocalDate)

    var id: String {
      switch self {
      case .day(let d): "d\(d.date)"
      case .gap(let a, let b): "g\(a)-\(b)"
      }
    }
  }

  static func blocks(_ days: [MealHistory.Day]) -> [Block] {
    var out: [Block] = []
    var gap: (newest: LocalDate, oldest: LocalDate)?
    for d in days {
      if d.isEmpty {
        gap = (gap?.newest ?? d.date, d.date)
        continue
      }
      if let g = gap { out.append(.gap(from: g.oldest, to: g.newest)) }
      gap = nil
      out.append(.day(d))
    }
    if let g = gap { out.append(.gap(from: g.oldest, to: g.newest)) }
    return out
  }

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
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed(.offline):
      DSOfflineView { Task { await book.load() } }
    case .failed:
      DSErrorView(message: String(localized: "async.error.generic")) { Task { await book.load() } }
    case .ready:
      summary
      let blocks = Self.blocks(book.days)
      if book.days.allSatisfy(\.isEmpty) {
        Text(String(localized: "diary.history.empty"))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .padding(.horizontal, 4)
      } else {
        // Một thẻ danh sách (Kiệt 14/12 "làm gọn"): mỗi ngày một hàng, ngăn bằng đường kẻ mảnh.
        VStack(spacing: 0) {
          ForEach(Array(blocks.enumerated()), id: \.element.id) { i, block in
            if i > 0 { Divider().overlay(DS.Color.foreground.swiftUI.opacity(0.08)).padding(.leading, DS.Spacing.md) }
            switch block {
            case .day(let d): dayCard(d)
            case .gap(let a, let b): gapRow(a, b)
            }
          }
        }
        .dsCard()
      }
    }
  }

  /// "30 ngày gần nhất · 12 ngày có ghi · TB 1.840 kcal/ngày".
  private var summary: some View {
    let logged = book.days.filter { !$0.isEmpty }
    let avg = logged.isEmpty ? 0 : logged.reduce(0) { $0 + $1.total.kcal } / Double(logged.count)
    var parts = [String(localized: "diary.history.window \(MealHistory.windowDays)")]
    if !logged.isEmpty {
      parts.append(String(localized: "diary.history.logged \(logged.count)"))
      parts.append(String(localized: "diary.history.avg \(DiaryView.whole(avg))"))
    }
    return Text(verbatim: parts.joined(separator: " · "))
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .padding(.horizontal, 4)
  }

  private func dayTitle(_ d: LocalDate) -> String {
    let name = DiaryView.dayLabel(d, today: book.today)
    guard let sub = DiaryView.daySub(d, today: book.today) else { return name }
    return "\(name) · \(sub)"
  }

  /// Hàng ngày, mặc định thu gọn (Kiệt 14/12): tên ngày + số bữa · macro, kcal bên phải; chạm để
  /// bung các bữa, rồi "Sửa ngày này" để vào màn sửa.
  private func dayCard(_ day: MealHistory.Day) -> some View {
    let total = day.total
    let open = expanded.contains(day.date)
    return VStack(alignment: .leading, spacing: 8) {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          if open { expanded.remove(day.date) } else { expanded.insert(day.date) }
        }
      } label: {
        HStack(alignment: .center, spacing: 10) {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: dayTitle(day.date))
              .font(.system(size: 16, weight: .semibold))
              .lineLimit(1)
            Text(verbatim: String(localized: "diary.history.meals \(day.meals.count)") + " · "
              + DiaryView.macros(total.protein, total.carbs, total.fat))
              .font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
          }
          Spacer(minLength: 0)
          Text(verbatim: "\(DiaryView.whole(total.kcal)) kcal")
            .font(.system(size: 15, weight: .semibold).monospacedDigit())
            .fixedSize()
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
          ForEach(day.meals) { meal in mealRow(meal) }
          NavigationLink(value: DiaryDayRoute(userId: book.userId, date: day.date)) {
            HStack(spacing: 6) {
              Image(systemName: "square.and.pencil").accessibilityHidden(true)
              Text(String(localized: "diary.history.edit"))
            }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(MascotRoomView.signalColor(.meal))
            .frame(minHeight: 32)
            .contentShape(Rectangle())
          }
          .buttonStyle(TodayPressStyle(scale: 0.97))
        }
        .padding(.top, 2)
        .transition(.opacity)
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 10)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// "07:30  Bữa sáng — Oatmeal, Chuối … 380 kcal".
  private func mealRow(_ meal: MealDiary.Meal) -> some View {
    let names = meal.items.map(\.foodName).filter { !$0.isEmpty }.joined(separator: ", ")
    return HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(verbatim: meal.at.map { $0.date.formatted(Date.FormatStyle().hour().minute().locale(.app)) } ?? "—")
        .font(DS.TextStyle.footnote.monospacedDigit())
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .frame(width: 46, alignment: .leading)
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

  /// Quãng ngày không ghi: một dòng nhạt, không phải thẻ.
  private func gapRow(_ from: LocalDate, _ to: LocalDate) -> some View {
    let style = Date.FormatStyle().day().month(.abbreviated).locale(.app)
    let range = from == to
      ? DiaryView.dayLabel(from, today: book.today)
      : "\(from.calendarDate.formatted(style)) – \(to.calendarDate.formatted(style))"
    return HStack(spacing: 8) {
      Image(systemName: "minus").accessibilityHidden(true)
      Text(verbatim: "\(range) · \(String(localized: "diary.history.none"))")
    }
    .font(DS.TextStyle.footnote)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.8))
    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    .padding(.horizontal, DS.Spacing.md)
    .accessibilityElement(children: .combine)
  }
}
