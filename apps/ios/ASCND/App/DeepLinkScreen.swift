import ASCNDCore
import ASCNDDesignSystem
import Observation
import SwiftUI

/// Link `ascnd://` chờ được mở (#527, deep link lát 2). Sống cả đời app: link
/// đến lúc chưa đăng nhập chờ tới khi `RootTabView` của người vừa đăng nhập
/// nhận nó — như RN, nơi `Gate` hiện màn đăng nhập rồi mới tới route của link.
@MainActor
@Observable
final class DeepLinkInbox {
  private(set) var pending: DeepLink.Target?

  func receive(_ target: DeepLink.Target) {
    pending = target
  }

  /// Lấy và xoá — mỗi link mở đúng một lần.
  func take() -> DeepLink.Target? {
    defer { pending = nil }
    return pending
  }
}

extension PerformancePage {
  /// Trang Performance mà link mở; `nil` cho link của tab khác.
  init?(_ tab: DeepLink.Tab) {
    switch tab {
    case .workouts: self = .workouts
    case .nutrition: self = .nutrition
    case .today, .community, .assistant: return nil
    }
  }
}

extension AppTab {
  init(_ tab: DeepLink.Tab) {
    switch tab {
    case .today: self = .today
    // Kiệt 03/12: hai trang chung tab Performance (`PerformancePage` chọn trang).
    case .nutrition, .workouts: self = .performance
    // GĐ3: Cộng đồng mở từ Tiến bộ (link đẩy thẳng màn Cộng đồng, `openCommunity`);
    // Trợ lý đã gộp vào Tiến bộ.
    case .community, .assistant: self = .progress
    }
  }
}

extension View {
  /// Presents linked screens on top of a running workout instead of closing it.
  ///
  /// Đặt trên lớp màn tập (22/12). Trước link đổi tab ở dưới, làm màn tập đóng lại và sheet của gốc bị chặn: bấm
  /// widget Ghi bữa giữa buổi tập thì mất màn tập mà cũng không thấy màn ghi bữa.
  func linksOverWorkout(_ services: AppServices?) -> some View {
    sheet(
      isPresented: Binding(get: { services?.linkOverWorkout != nil }, set: { if !$0 { services?.linkOverWorkout = nil } }),
      onDismiss: { services?.noteLinkClosed() }
    ) {
      if let screen = services?.linkOverWorkout { DeepLinkScreen(screen: screen) }
    }
  }
}

/// Màn mà một link mở thẳng, trình bày thành sheet trên tab của nó. Dựng từ
/// cùng sổ / luồng của phiên như khi đi từ tab, nên dữ liệu không tách đôi.
struct DeepLinkScreen: View {
  let screen: DeepLink.Screen
  @Environment(AppServices.self) private var services
  @Environment(WorkoutFlow.self) private var flow
  @Environment(NutritionBooks.self) private var nutrition: NutritionBooks?
  @Environment(\.dismiss) private var dismiss

  private var userId: String { services.session.session?.userId ?? "" }

  var body: some View {
    switch screen {
    // Sáu màn ghi tự có `NavigationStack` và nút đóng của chúng.
    case .logMeal(let date, let meal):
      LogMealView(userId: userId, date: date, mealType: meal) { dismiss() }
    case .photoMeal:
      LogMealView(userId: userId, start: .photo) { dismiss() }
    case .logWeight:
      LogWeightView(makeLogger: { services.makeWeightLogger(userId: userId) }) { dismiss() }
    case .logMeasurement:
      LogMeasurementView(makeLogger: { services.makeMeasurementLogger(userId: userId) }) { dismiss() }
    case .logSleep:
      LogSleepView(makeLogger: { services.makeSleepLogger(userId: userId) }) { dismiss() }
    case .logBiometrics:
      LogBiometricsView(makeLogger: { services.makeBiometricLogger(userId: userId) }) { dismiss() }
    case .logWorkout:
      ManualLogView(flow: flow)
    // Như chạm thẻ ở Cộng đồng: màn bình luận bật lên, kèm cả bài.
    case .communityPost(let id):
      CommunityCommentsSheet(postId: id, showsPost: true)
    default:
      NavigationStack {
        content
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button(String(localized: "common.close")) { dismiss() }
            }
          }
      }
      .fullSheet()
    }
  }

  @ViewBuilder private var content: some View {
    switch screen {
    case .water:
      if let water = nutrition?.water { WaterView(book: water) } else { DSLoadingView() }
    case .supplements:
      if let supplements = nutrition?.supplements { SupplementsView(book: supplements) } else { DSLoadingView() }
    case .diary(let date):
      DiaryScreen(userId: userId, date: date)
    case .foods:
      FoodsScreen(userId: userId)
    case .nutritionInsights:
      InsightsScreen(userId: userId)
    case .mealPlans:
      MealPlansScreen(userId: userId)
    case .mealPlan(let id):
      MealPlanScreen(route: MealPlanRoute(userId: userId, planId: id, plan: nil))
    case .history:
      if let history = flow.history { WorkoutHistoryView(book: history) } else { DSLoadingView() }
    case .reminders:
      RemindersView()
    case .templates:
      TemplateListView(flow: flow)
    case .communityUser(let id):
      CommunityUserScreen(targetId: id)
    case .progressPhotos:
      LinkedBook(make: { services.makeProgressPhotos(userId: userId) }) { ProgressPhotosView(book: $0) }
    case .weeklyReview:
      LinkedBook(make: { services.makeWeeklyReview(userId: userId, today: LocalDate(SystemWallClock().nowMillis(), in: .current)) }) {
        WeeklyReviewView(book: $0, lang: services.preferences.lang)
      }
    case .logMeal, .photoMeal, .logWeight, .logMeasurement, .logSleep, .logBiometrics, .logWorkout, .communityPost, .koaRoom:
      EmptyView()
    }
  }
}

/// Sổ của màn mở bằng link: dựng một lần khi màn hiện, giữ tới khi đóng.
private struct LinkedBook<Book, Content: View>: View {
  let make: () -> Book?
  @ViewBuilder let content: (Book) -> Content
  @State private var book: Book?

  var body: some View {
    if let book { content(book) } else { DSLoadingView().onAppear { book = make() } }
  }
}
