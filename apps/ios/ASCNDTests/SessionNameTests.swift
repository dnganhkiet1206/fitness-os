import ASCNDCore
import Foundation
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

  /// Buổi ghi bù (đúng 12 giờ trưa) chỉ hiện ngày; buổi thật vẫn có giờ.
  @Test func aBackfilledSessionShowsNoTime() throws {
    let noon = try #require(LocalDate("2026-12-21")).calendarDate.addingTimeInterval(12 * 3600)
    let dayOnly = SessionDetailView.when(noon)
    let withTime = SessionDetailView.when(noon.addingTimeInterval(61))
    #expect(!dayOnly.contains(":"))
    #expect(withTime.contains(":"))
  }
}
