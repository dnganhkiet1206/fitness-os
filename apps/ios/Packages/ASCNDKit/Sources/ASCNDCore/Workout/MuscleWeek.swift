public import Foundation

/// Per-muscle-group training load for the library's body map: sets logged in the last 7 days
/// (today included) and days since the group was last trained, from the analysis window
/// (`InsightBook.performances`). An exercise counts towards every group its library row maps to;
/// exercises not in the library (free-typed names) are skipped. Cardio is left out (no muscle).
///
/// Tải tập theo nhóm cơ cho bản đồ cơ ở Thư viện (Kiệt 11/12): số set 7 ngày gần nhất và số ngày
/// từ lần tập gần nhất.
public enum MuscleWeek {
  public struct Load: Sendable, Hashable {
    public var sets: Int
    /// `nil` = chưa tập trong cửa sổ phân tích (90 ngày).
    public var lastTrainedDays: Int?

    public init(sets: Int = 0, lastTrainedDays: Int? = nil) {
      self.sets = sets
      self.lastTrainedDays = lastTrainedDays
    }
  }

  public static let windowDays = 7
  /// Từ chừng này set / tuần trở lên thì tô đậm nhất (≈ ngưỡng 10 set / tuần hay gặp).
  public static let fullSets = 10
  /// Chưa tập từ chừng này ngày thì coi là "nghỉ lâu".
  public static let restingDays = 5

  public static func loads(
    _ performances: [ExercisePerformance], library: [LibraryExercise], today: LocalDate
  ) -> [MuscleGroup: Load] {
    var groupsByKey: [String: [MuscleGroup]] = [:]
    for e in library {
      let key = PersonalRecords.exerciseKey(e.name)
      let gs = e.muscles.filter { $0 != .cardio }
      if !gs.isEmpty, groupsByKey[key] == nil { groupsByKey[key] = gs }
    }
    var out: [MuscleGroup: Load] = [:]
    for p in performances {
      let days = today.daysSinceEpoch - p.date.daysSinceEpoch
      guard days >= 0, let gs = groupsByKey[p.exerciseKey] else { continue }
      for g in gs {
        var l = out[g] ?? Load()
        if days < windowDays { l.sets += p.setCount }
        l.lastTrainedDays = min(l.lastTrainedDays ?? days, days)
        out[g] = l
      }
    }
    return out
  }

  /// 0…1 — độ đậm trên bản đồ.
  public static func intensity(_ load: Load?) -> Double {
    guard let s = load?.sets, s > 0 else { return 0 }
    return min(1, 0.25 + 0.75 * Double(s) / Double(fullSets))
  }

  /// Thứ tự hàng thẻ: nhóm nghỉ lâu nhất (hay chưa tập) trước, giữ thứ tự gốc khi bằng nhau.
  public static func restFirst(_ groups: [MuscleGroup], loads: [MuscleGroup: Load]) -> [MuscleGroup] {
    groups.enumerated().sorted { a, b in
      let da = loads[a.element]?.lastTrainedDays ?? Int.max
      let db = loads[b.element]?.lastTrainedDays ?? Int.max
      return da != db ? da > db : a.offset < b.offset
    }.map(\.element)
  }
}
