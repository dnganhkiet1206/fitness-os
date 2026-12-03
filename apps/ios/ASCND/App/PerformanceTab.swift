import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// One of the two pages inside the Performance tab.
///
/// Trang trong tab Performance (Kiệt 03/12): Tập luyện và Dinh dưỡng gộp một tab.
enum PerformancePage: String, Hashable, CaseIterable {
  case workouts, nutrition

  var title: LocalizedStringResource {
    switch self {
    case .workouts: "tab.workouts"
    case .nutrition: "tab.nutrition"
    }
  }

  var symbol: String {
    switch self {
    case .workouts: "dumbbell.fill"
    case .nutrition: "fork.knife"
    }
  }

  @MainActor var tint: Color {
    switch self {
    case .workouts: MascotRoomView.signalColor(.workout)
    case .nutrition: MascotRoomView.signalColor(.meal)
    }
  }

  var other: PerformancePage { self == .workouts ? .nutrition : .workouts }
}

/// Navigation state of the Performance tab: which page is showing, which page comes first
/// (remembered per account on this device), and the weekly review opened from the round button.
///
/// Trang đang xem, trang đứng đầu (nhớ theo tài khoản trên máy, nút ⇄ đổi một chạm — Kiệt 03/12)
/// và Tổng kết tuần của nút tròn.
@MainActor @Observable final class PerformanceNav {
  /// Trang đang hiện.
  var page: PerformancePage = .workouts
  /// Trang đứng đầu hàng nút, cũng là trang mở đầu khi vào app.
  private(set) var first: PerformancePage = .workouts
  /// Tổng kết tuần của nút tròn; `nil` khi màn không dựng được (bảng chữ hỏng, chưa có kho).
  var weekly: WeeklyReviewBook?
  private var userId: String?

  var order: [PerformancePage] { [first, first.other] }

  /// Đọc thứ tự đã lưu của tài khoản và mở trang đứng đầu.
  func load(userId: String) {
    guard self.userId != userId else { return }
    self.userId = userId
    first = UserDefaults.standard.string(forKey: Self.key(userId)).flatMap(PerformancePage.init(rawValue:)) ?? .workouts
    page = first
  }

  /// Nút ⇄: đổi chỗ hai nút, lần sau vào app mở trang mới đứng đầu. Không đổi trang đang xem.
  func swap() {
    first = first.other
    if let userId { UserDefaults.standard.set(first.rawValue, forKey: Self.key(userId)) }
  }

  private static func key(_ userId: String) -> String { "performance.first.\(userId)" }
}

/// Tab Performance (Kiệt 03/12): Tập luyện và Dinh dưỡng giữ nguyên, chỉ chung một tab — còn chỗ
/// cho tính năng sau này. Hai trang cùng sống (mỗi trang giữ vị trí cuộn và màn con đang mở); trang
/// ẩn không nhận chạm và VoiceOver. Hàng nút (`PerformanceSwitcher`) nằm ở đầu trang của mỗi trang.
struct PerformanceTab<Workouts: View, Nutrition: View>: View {
  let nav: PerformanceNav
  @ViewBuilder var workouts: Workouts
  @ViewBuilder var nutrition: Nutrition
  @Environment(WorkoutFlow.self) private var flow
  @Environment(AppServices.self) private var services

  var body: some View {
    ZStack {
      page(.workouts) { workouts }
      page(.nutrition) { nutrition }
    }
    .environment(nav)
    .task(id: flow.today.userId) {
      let userId = flow.today.userId
      nav.load(userId: userId)
      nav.weekly?.close()
      nav.weekly = services.makeWeeklyReview(userId: userId, today: Self.today())
    }
    .onNewDay { Task { await nav.weekly?.move(to: Self.today()) } }
    .onChange(of: services.session.session?.userId) { _, id in
      if id != flow.today.userId { nav.weekly?.close() }
    }
  }

  private func page<Content: View>(_ p: PerformancePage, @ViewBuilder _ content: () -> Content) -> some View {
    let shown = nav.page == p
    return content()
      .environment(\.performanceShown, shown)
      .opacity(shown ? 1 : 0)
      .allowsHitTesting(shown)
      .accessibilityHidden(!shown)
      .zIndex(shown ? 1 : 0)
  }

  private static func today() -> LocalDate { LocalDate(SystemWallClock().nowMillis(), in: .current) }
}

extension EnvironmentValues {
  /// Trang này đang hiện trong tab Performance (trang kia vẫn sống nhưng ẩn). Ngoài Performance: `true`.
  @Entry var performanceShown = true
}

/// Đầu trang chung của Tập luyện và Dinh dưỡng khi nằm trong Performance: tiêu đề "Performance" và
/// hàng nút. Ngoài Performance (preview, test) chỉ là tiêu đề cũ của trang.
struct PerformanceTitle: View {
  let fallback: LocalizedStringResource
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?

  var body: some View {
    Text(nav == nil ? fallback : "tab.performance")
      .font(.largeTitle.bold())
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityAddTraits(.isHeader)
  }
}

/// Hàng nút kiểu Trung tâm điều khiển của iOS (Kiệt 03/12, ảnh mẫu): hai nút viên thuốc lớn, nút
/// ⇄ ở giữa đổi chỗ một chạm, nút tròn Tổng kết tuần bên phải. Nút đang chọn sáng lên như công tắc bật.
struct PerformanceSwitcher: View {
  @Environment(PerformanceNav.self) private var nav: PerformanceNav?
  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Trang ẩn không vẽ hàng nút: hai bản cùng định danh làm VoiceOver / UI test thấy nút trùng
  /// (CI a11y #1064: "Multiple matching elements found").
  @Environment(\.performanceShown) private var shown

  var body: some View {
    if let nav, shown {
      let order = nav.order
      Group {
        if typeSize.isAccessibilitySize {
          // Chữ trợ năng: hai nút xếp dọc, ⇄ và Tổng kết tuần nằm dưới.
          VStack(spacing: DS.Spacing.sm) {
            pill(order[0], nav)
            pill(order[1], nav)
            HStack(spacing: DS.Spacing.sm) {
              swapButton(nav)
              Spacer(minLength: 0)
              weeklyButton(nav)
            }
          }
        } else {
          HStack(spacing: 6) {
            pill(order[0], nav)
            swapButton(nav)
            pill(order[1], nav)
            weeklyButton(nav)
          }
        }
      }
      .padding(.top, DS.Spacing.xs)
    }
  }

  private func pill(_ p: PerformancePage, _ nav: PerformanceNav) -> some View {
    let on = nav.page == p
    return Button {
      guard nav.page != p else { return }
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { nav.page = p }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: p.symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(on ? .white : p.tint)
          .frame(width: 32, height: 32)
          .background(Circle().fill(on ? p.tint : p.tint.opacity(0.16)))
        Text(p.title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        Spacer(minLength: 0)
      }
      .padding(.leading, 10)
      .padding(.trailing, 8)
      .frame(maxWidth: .infinity, minHeight: 56)
      .background {
        Capsule().fill(on ? AnyShapeStyle(Material.regularMaterial) : AnyShapeStyle(Material.ultraThinMaterial))
        if on { Capsule().fill(p.tint.opacity(0.14)) }
      }
      .overlay(
        Capsule().strokeBorder(on ? p.tint.opacity(0.55) : DS.Color.foreground.swiftUI.opacity(0.1), lineWidth: on ? 1.5 : 0.75)
      )
      .contentShape(Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("performance.page.\(p.rawValue)")
  }

  private func swapButton(_ nav: PerformanceNav) -> some View {
    Button {
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { nav.swap() }
    } label: {
      Image(systemName: "arrow.left.arrow.right")
        .font(.footnote.weight(.bold))
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.75))
        .frame(width: 30, height: 30)
        .background(Circle().fill(.thinMaterial))
        .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.1), lineWidth: 0.75))
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text("performance.swap"))
    .accessibilityHint(Text("performance.swap.hint"))
    .accessibilityIdentifier("performance.swap")
  }

  /// Tổng kết tuần cần function AI (như lối cũ ở Tiến bộ): chưa có thì không hiện nút.
  @ViewBuilder private func weeklyButton(_ nav: PerformanceNav) -> some View {
    if let weekly = nav.weekly, let services, services.isAIDeployed(.weeklyReview) {
      NavigationLink {
        WeeklyReviewView(book: weekly, lang: services.preferences.lang)
      } label: {
        Image(systemName: "calendar")
          .font(.body.weight(.semibold))
          .foregroundStyle(DS.Color.metricBlue.swiftUI)
          .frame(width: 56, height: 56)
          .background(Circle().fill(.ultraThinMaterial))
          .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.1), lineWidth: 0.75))
          .contentShape(Circle())
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityLabel(Text("assistant.tool.week"))
      .accessibilityIdentifier("performance.weekly")
    }
  }
}
