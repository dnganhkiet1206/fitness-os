import ASCNDCore
import Foundation
import Testing

/// Link `ascnd://` tới một màn (#527 deep link lát 2): đường dẫn expo-router
/// (tệp route @ fac9ac2, bỏ nhóm `(tabs)`) → đích native.
struct DeepLinkTests {
  static func target(_ s: String) -> DeepLink.Target? { URL(string: s).flatMap(DeepLink.target) }

  /// Cả ba cách viết của cùng một route.
  @Test func hostOrPathOrGroup() {
    #expect(Self.target("ascnd://water") == .screen(.water))
    #expect(Self.target("ascnd:///water") == .screen(.water))
    #expect(Self.target("ascnd:///(tabs)/nutrition") == .tab(.nutrition))
    #expect(Self.target("ascnd://nutrition/") == .tab(.nutrition))
  }

  @Test func tabs() {
    #expect(Self.target("ascnd://") == .tab(.today))
    #expect(Self.target("ascnd:///") == .tab(.today))
    #expect(Self.target("ascnd://index") == .tab(.today))
    #expect(Self.target("ascnd://workouts") == .tab(.workouts))
    #expect(Self.target("ascnd://workouts/plan?day=2") == .tab(.workouts))
    #expect(Self.target("ascnd://workouts/library") == .tab(.workouts))
    #expect(Self.target("ascnd://community") == .tab(.community))
    #expect(Self.target("ascnd://assistant") == .tab(.assistant))
  }

  /// Màn mở thẳng, kèm tham số của chúng.
  @Test func screensWithParams() throws {
    let day = try #require(LocalDate("2026-10-01"))
    #expect(Self.target("ascnd://diary?date=2026-10-01") == .screen(.diary(date: day)))
    #expect(Self.target("ascnd://diary") == .screen(.diary(date: nil)))
    #expect(Self.target("ascnd://diary?date=abc") == .screen(.diary(date: nil)), "ngày hỏng → hôm nay")
    #expect(Self.target("ascnd://diary?date=2026-02-30") == .screen(.diary(date: nil)))
    #expect(Self.target("ascnd://log-meal?date=2026-10-01&meal=lunch") == .screen(.logMeal(date: day, meal: "lunch")))
    #expect(Self.target("ascnd://log-meal") == .screen(.logMeal(date: nil, meal: nil)))
    #expect(Self.target("ascnd://meal-plan?plan=p-1") == .screen(.mealPlan(id: "p-1")))
    #expect(Self.target("ascnd://meal-plan") == .screen(.mealPlans), "thiếu id → danh sách")
    #expect(Self.target("ascnd://meal-plan?plan=") == .screen(.mealPlans))
  }

  @Test func everyNativeScreen() {
    let cases: [(String, DeepLink.Screen)] = [
      ("supplements", .supplements), ("food-list", .foods), ("food-editor?id=x", .foods),
      ("nutrition-insights", .nutritionInsights), ("meal-plans", .mealPlans), ("log-weight", .logWeight), ("log-measurement", .logMeasurement), ("log-sleep", .logSleep), ("log-biometrics", .logBiometrics),
      ("sessions", .history), ("log-workout", .logWorkout), ("reminders", .reminders), ("templates", .templates),
      ("workout-builder", .templates),
    ]
    for (path, screen) in cases {
      #expect(Self.target("ascnd://\(path)") == .screen(screen), "\(path)")
    }
  }

  /// Bài / người trong Cộng đồng mở thẳng, trên tab Cộng đồng (→ Tiến bộ › Cộng đồng).
  @Test func communityPostAndUser() {
    #expect(Self.target("ascnd://community-post?id=abc") == .screen(.communityPost(id: "abc")))
    #expect(Self.target("ascnd://community-user?id=u") == .screen(.communityUser(id: "u")))
    #expect(DeepLink.Target.screen(.communityPost(id: "abc")).tab == .community)
    #expect(DeepLink.Target.screen(.communityUser(id: "u")).tab == .community)
  }

  /// Màn chỉ có trong một tab, hay chưa có bản native → tab chứa nó.
  @Test func fallbacksToTheirTab() {
    #expect(Self.target("ascnd://community-post") == .tab(.community))
    #expect(Self.target("ascnd://community-user?id=") == .tab(.community))
    #expect(Self.target("ascnd://community-profile") == .tab(.community))
    #expect(Self.target("ascnd://ai-coach?q=hi") == .tab(.assistant))
    #expect(Self.target("ascnd://mascot-room") == .screen(.koaRoom))
    #expect(DeepLink.Target.screen(.koaRoom).tab == .today)
    #expect(Self.target("ascnd://shop") == .tab(.today))
    // 23/12: nhiệm vụ khám phá trong phòng Koa dẫn thẳng tới hai màn này
    #expect(Self.target("ascnd://progress-photos") == .screen(.progressPhotos))
    #expect(Self.target("ascnd://weekly-review") == .screen(.weeklyReview))
    #expect(Self.target("ascnd://settings") == .tab(.today))
    #expect(Self.target("ascnd://exercises?group=chest") == .tab(.workouts))
    #expect(Self.target("ascnd://grocery") == .tab(.nutrition))
    #expect(Self.target("ascnd://scan-food") == .screen(.photoMeal))
  }

  /// Quản trị, gỡ lỗi, route lạ, scheme khác: không có đích — chỉ mở app.
  @Test func noTarget() {
    #expect(Self.target("ascnd://admin/users") == nil)
    #expect(Self.target("ascnd://koa-debug") == nil)
    #expect(Self.target("ascnd://nope") == nil)
    #expect(Self.target("https://example.com/water") == nil)
  }

  /// Màn biết tab đứng sau nó.
  @Test func screensKnowTheirTab() {
    #expect(DeepLink.Target.screen(.water).tab == .nutrition)
    #expect(DeepLink.Target.screen(.mealPlan(id: "x")).tab == .nutrition)
    #expect(DeepLink.Target.screen(.history).tab == .workouts)
    #expect(DeepLink.Target.screen(.templates).tab == .workouts)
    #expect(DeepLink.Target.screen(.logWeight).tab == .today)
    #expect(DeepLink.Target.screen(.reminders).tab == .today)
    #expect(DeepLink.Target.screen(.logMeasurement).tab == .today)
    #expect(DeepLink.Target.tab(.community).tab == .community)
  }
}

/// Link tới một tab chỉ đóng màn đang XEM, không đóng màn đang ghi dở (22/12).
@Test func onlyScreensWithTypedDataCountAsLogging() {
  #expect(DeepLink.Screen.logMeal(date: nil, meal: nil).isLogging && DeepLink.Screen.logWeight.isLogging)
  #expect(DeepLink.Screen.communityPost(id: "1").isLogging, "đang viết bình luận")
  #expect(!DeepLink.Screen.water.isLogging && !DeepLink.Screen.nutritionInsights.isLogging)
}
