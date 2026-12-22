public import Foundation

/// What each meal contributes over the same seven days as the averages above it, so "you are 46 g short" can
/// say where the easiest place to add protein is.
///
/// Mỗi bữa góp bao nhiêu trong bảy ngày của `AverageWindow` (22/12). Nút "Xem bữa nào hay thiếu" ở Hiệu chỉnh mục
/// tiêu dẫn tới Dinh dưỡng 7 ngày, mà màn ấy trước chỉ có đạm theo NGÀY, không trả lời được câu hỏi.
///
/// Trung bình của một bữa chia cho số ngày bữa ấy ĐƯỢC GHI: bữa không ghi thì không biết là nhịn hay quên.
public enum MealSplit {
  /// Ba bữa chính luôn có hàng; bữa khác chỉ hiện khi đã ghi.
  public static let main = ["breakfast", "lunch", "dinner"]
  /// Dưới chừng này ngày thì chưa đủ để nói bữa nào ít đạm.
  public static let minDays = 3

  public struct Row: Sendable, Hashable, Identifiable {
    /// `meal_type`.
    public let type: String
    /// Trung bình mỗi ngày có ghi bữa này; `nil` khi chưa ghi ngày nào.
    public let protein: Double?
    public let kcal: Double?
    public let days: Int
    public var id: String { type }
  }

  public static func query(userId: String, today: LocalDate, in timeZone: TimeZone) -> RowQuery {
    RowQuery(
      table: "meal_entries", columns: "meal_type, date_time, total_kcal, total_protein_g",
      filters: [
        .eq("user_id", .string(userId)),
        .gte("date_time", .string(DailyLog.dayRange(AverageWindow.first(before: today), in: timeZone).start)),
        .lt("date_time", .string(DailyLog.dayRange(today, in: timeZone).start)),
      ],
      order: RowQuery.Order(column: "date_time", ascending: true))
  }

  /// Hàng `meal_entries` → một hàng mỗi loại bữa, theo thứ tự trong ngày. Không ghi bữa nào thì rỗng.
  public static func rows(_ entries: [JSONValue], today: LocalDate, in timeZone: TimeZone) -> [Row] {
    var sums: [String: (kcal: Double, protein: Double, days: Set<LocalDate>)] = [:]
    for e in entries {
      guard let type = e["meal_type"]?.stringValue, MealDiary.order.contains(type),
        let at = e["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
      else { continue }
      let day = LocalDate(at, in: timeZone)
      guard AverageWindow.contains(day, before: today) else { continue }
      let kcal = positive(e["total_kcal"]), protein = positive(e["total_protein_g"])
      // bữa rỗng (đã xoá hết món) không phải một bữa đã ăn
      guard kcal > 0 || protein > 0 else { continue }
      var s = sums[type] ?? (0, 0, [])
      s.kcal += kcal
      s.protein += protein
      s.days.insert(day)
      sums[type] = s
    }
    guard !sums.isEmpty else { return [] }
    return MealDiary.order.compactMap { type in
      guard let s = sums[type] else { return main.contains(type) ? Row(type: type, protein: nil, kcal: nil, days: 0) : nil }
      let n = Double(s.days.count)
      return Row(type: type, protein: s.protein / n, kcal: s.kcal / n, days: s.days.count)
    }
  }

  /// The main meal that is easiest to add protein to: the lowest average, only when the day falls short
  /// and that meal is clearly below an even share.
  ///
  /// Bữa chính ít đạm nhất, chỉ khi cả ngày còn thiếu (> 10 g như `NutritionInsights.insights`) và bữa ấy thấp
  /// hơn một phần tư mục tiêu (cách chia ở Hiệu chỉnh mục tiêu). Cần hai bữa đủ ngày để có cái mà so.
  public static func lightest(_ rows: [Row], avgProtein: Double?, target: Double) -> Row? {
    guard let avgProtein, target - avgProtein > 10 else { return nil }
    let known = rows.filter { main.contains($0.type) && $0.days >= minDays && $0.protein != nil }
    guard known.count >= 2, let low = known.min(by: { $0.protein! < $1.protein! }), low.protein! < target / 4 else { return nil }
    return low
  }

  private static func positive(_ v: JSONValue?) -> Double {
    let n = MealDiary.num(v)
    return n.isFinite && n > 0 ? n : 0
  }
}
