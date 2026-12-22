import Testing

@testable import ASCND

/// Buổi không đặt tên được lưu là "Workout"; màn hiện bằng ngôn ngữ của app (22/12).
struct SessionNameTests {
  @Test func anUnnamedSessionIsShownInTheAppLanguage() {
    let fallback = String(localized: "sd.title.fallback")
    #expect(WorkoutHistoryView.fullName("Workout") == fallback)
    #expect(WorkoutHistoryView.shortName("Workout") == fallback)
    #expect(WorkoutHistoryView.fullName("Workout A") == "Workout A")
    #expect(WorkoutHistoryView.shortName("Push — ngực") == "Push")
  }
}
