@testable import ASCNDCore
import Foundation
import Testing

/// Mỗi bữa góp bao nhiêu (22/12).
@MainActor struct MealSplitTests {
  let today = LocalDate("2026-12-22")!
  let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh")!

  func meal(_ type: String, _ at: String, _ kcal: Double, _ protein: Double) -> JSONValue {
    .object(["meal_type": .string(type), "date_time": .string(at), "total_kcal": .number(kcal), "total_protein_g": .number(protein)])
  }

  @Test func averagesOverTheDaysThatMealWasLogged() throws {
    let rows = MealSplit.rows([
      // 7 giờ sáng ở Việt Nam = 0 giờ UTC
      meal("breakfast", "2026-12-20T00:00:00Z", 300, 10),
      meal("breakfast", "2026-12-21T00:00:00Z", 500, 20),
      // hai lần ghi bữa trưa cùng ngày là MỘT ngày
      meal("lunch", "2026-12-21T05:00:00Z", 400, 30),
      meal("lunch", "2026-12-21T06:00:00Z", 200, 10),
      meal("preworkout", "2026-12-21T09:00:00Z", 100, 0),
      // hôm nay và bữa rỗng không tính
      meal("dinner", "2026-12-22T11:00:00Z", 900, 60),
      meal("dinner", "2026-12-19T11:00:00Z", 0, 0),
      meal("brunch", "2026-12-20T03:00:00Z", 900, 60),
    ], today: today, in: tz)
    #expect(rows.map(\.type) == ["breakfast", "lunch", "dinner", "preworkout"])
    #expect(rows[0].protein == 15 && rows[0].kcal == 400 && rows[0].days == 2)
    #expect(rows[1].protein == 40 && rows[1].kcal == 600 && rows[1].days == 1)
    #expect(rows[2].protein == nil && rows[2].days == 0)
    #expect(MealSplit.rows([], today: today, in: tz).isEmpty)
  }

  /// 23 giờ ở Việt Nam ngày 21 là ngày 21, dù UTC cũng vậy; 6 giờ sáng ngày 15 là ngày 15 dù UTC còn ngày 14.
  @Test func daysAreLocal() {
    let rows = MealSplit.rows([
      meal("breakfast", "2026-12-14T23:00:00Z", 300, 10), meal("breakfast", "2026-12-14T16:00:00Z", 300, 90),
    ], today: today, in: tz)
    #expect(rows.first?.days == 1 && rows.first?.protein == 10)
  }

  @Test func queryStartsAtTheWindowAndStopsBeforeToday() {
    let q = MealSplit.query(userId: "u1", today: today, in: tz)
    #expect(q.table == "meal_entries")
    #expect(q.filters.contains(.gte("date_time", .string(DailyLog.dayRange(LocalDate("2026-12-15")!, in: tz).start))))
    #expect(q.filters.contains(.lt("date_time", .string(DailyLog.dayRange(today, in: tz).start))))
  }

  @Test func namesTheLightestMealOnlyWhenTheDayIsShort() {
    func row(_ t: String, _ p: Double?, _ days: Int = 7) -> MealSplit.Row { .init(type: t, protein: p, kcal: 400, days: days) }
    let rows = [row("breakfast", 14), row("lunch", 48), row("dinner", 42), row("snack", 3)]
    #expect(MealSplit.lightest(rows, avgProtein: 104, target: 150)?.type == "breakfast")
    #expect(MealSplit.lightest(rows, avgProtein: 145, target: 150) == nil)
    #expect(MealSplit.lightest(rows, avgProtein: nil, target: 150) == nil)
    // mới ghi hai ngày thì chưa nói; bữa trưa còn trên một phần tư mục tiêu cũng không
    #expect(MealSplit.lightest([row("breakfast", 14, 2), row("lunch", 48), row("dinner", 42)], avgProtein: 104, target: 150) == nil)
    #expect(MealSplit.lightest([row("breakfast", nil, 0), row("lunch", 20)], avgProtein: 20, target: 150) == nil)
  }
}
