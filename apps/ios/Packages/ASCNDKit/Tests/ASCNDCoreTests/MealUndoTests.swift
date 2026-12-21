@testable import ASCNDCore
import Foundation
import Testing

/// Undoing a meal from an "eat again" row (Kiệt 04/12: "cho bấm lại 1 lần nữa để hoàn tác").
///
/// Huỷ bữa vừa ghi: lệnh `meal_undo` trong hàng đợi; số hôm nay giảm ngay.
struct MealUndoRuleTests {
  static let day = PendingMealsRuleTests.day

  /// Bữa còn chờ + lệnh huỷ: triệt nhau — không hiện, không cộng.
  @Test func queuedMealAndUndoCancelOut() {
    let e = PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let u = MealLog.undo(e, at: EpochMillis(5))
    #expect(MealLog.isUndoRow(u))
    #expect(u.id == "m1@undo-5")
    #expect(MealLog.pendingMeals([e, u], userId: "u1", window: Self.day).isEmpty)
    #expect(MealLog.pendingTotals([e, u], userId: "u1", window: Self.day).isEmpty)
    #expect(MealLog.undoneIds([e, u], userId: "u1") == ["m1"])
  }

  /// Bữa đã lên server (không còn trong hàng đợi): tổng trừ đúng số của bữa cho tới khi gửi lệnh huỷ.
  @Test func undoOfSentMealSubtracts() throws {
    let e = PendingMealsRuleTests.entry("m1", at: "2026-10-09T05:00:00.000Z")
    let u = MealLog.undo(e, at: EpochMillis(5))
    let t = try #require(MealLog.pendingTotals([u], userId: "u1", window: Self.day).first)
    #expect(t.kcal == -901)
    #expect(t.protein == -40)
    #expect(t.fiber == -6)
    #expect(MealLog.pendingMeals([u], userId: "u1", window: Self.day).isEmpty)
    #expect(MealLog.pendingTotals([u], userId: "u2", window: Self.day).isEmpty)
    #expect(
      DailyLog.rebuildDays(after: u, today: LocalDate("2026-10-10")!, in: PendingMealsRuleTests.utc)
        == [LocalDate("2026-10-09")!])
  }
}
