public import Foundation

/// Per-muscle-group training load for the library's body map: sets logged in the last 7 days
/// (today included) and days since the group was last trained, from the analysis window
/// (`InsightBook.performances`). An exercise counts towards every group its library row maps to;
/// a free-typed name is matched to the library by normalised name or a one-or-two-letter typo,
/// and skipped if nothing is close. Cardio is left out (no muscle). The headline total comes
/// from `totalSets`, not from summing groups.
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
    let groups = groupLookup(library, for: Set(performances.map { Pair(key: $0.exerciseKey, name: $0.exerciseName) }))
    var out: [MuscleGroup: Load] = [:]
    for p in performances {
      let days = today.daysSinceEpoch - p.date.daysSinceEpoch
      guard days >= 0, let gs = groups[p.exerciseKey] else { continue }
      for g in gs {
        var l = out[g] ?? Load()
        if days < windowDays { l.sets += p.setCount }
        l.lastTrainedDays = min(l.lastTrainedDays ?? days, days)
        out[g] = l
      }
    }
    return out
  }

  /// Working sets logged in the last 7 days (today included), every exercise counted once —
  /// including ones not in the library. Summing `loads` instead counts an exercise once per
  /// muscle group it maps to and drops free-typed names.
  ///
  /// Tổng set 7 ngày (Kiệt 15/12: "hôm nay tập 18 set mà ghi 11"): cộng theo nhóm cơ thì bài
  /// nhiều nhóm bị đếm lặp, bài gõ tay bị bỏ.
  public static func totalSets(_ performances: [ExercisePerformance], today: LocalDate) -> Int {
    performances.reduce(0) { sum, p in
      let days = today.daysSinceEpoch - p.date.daysSinceEpoch
      return days >= 0 && days < windowDays ? sum + p.setCount : sum
    }
  }

  private struct Pair: Hashable {
    let key: String
    let name: String
  }

  /// Nhóm cơ theo khoá bài: trùng khoá thư viện, không thì trùng tên chuẩn hoá (số nhiều, viết
  /// tắt, dấu câu), không thì sai 1–2 chữ ("Machine chess press" → Machine Chest Press). Chỉ để
  /// tô bản đồ — không đổi tên bài ở đâu cả.
  private static func groupLookup(_ library: [LibraryExercise], for names: Set<Pair>) -> [String: [MuscleGroup]] {
    var byKey: [String: [MuscleGroup]] = [:]
    var byNorm: [String: [MuscleGroup]] = [:]
    for e in library {
      let gs = e.muscles.filter { $0 != .cardio }
      guard !gs.isEmpty else { continue }
      let key = PersonalRecords.exerciseKey(e.name)
      if byKey[key] == nil { byKey[key] = gs }
    }
    var out: [String: [MuscleGroup]] = [:]
    var unmatched: [(key: String, norm: String)] = []
    for p in names where out[p.key] == nil {
      if let gs = byKey[p.key] { out[p.key] = gs } else { unmatched.append((p.key, normalized(p.name))) }
    }
    guard !unmatched.isEmpty else { return out }
    for e in library {
      let gs = e.muscles.filter { $0 != .cardio }
      guard !gs.isEmpty else { continue }
      let n = normalized(e.name)
      if !n.isEmpty, byNorm[n] == nil { byNorm[n] = gs }
    }
    for u in unmatched where !u.norm.isEmpty && out[u.key] == nil {
      if let gs = byNorm[u.norm] { out[u.key] = gs; continue }
      let letters = u.norm.filter { $0 != " " }.count
      let limit = letters <= 4 ? 0 : letters <= 8 ? 1 : 2
      guard limit > 0 else { continue }
      var best: (d: Int, n: String, gs: [MuscleGroup])?
      for (n, gs) in byNorm where abs(n.count - u.norm.count) <= limit {
        let d = ExerciseText.editDistance(u.norm, n)
        // Cùng khoảng cách: chọn theo chữ cái cho ổn định (thứ tự từ điển Swift không cố định).
        if d <= limit, best.map({ (d, n) < ($0.d, $0.n) }) ?? true { best = (d, n, gs) }
      }
      if let best { out[u.key] = best.gs }
    }
    return out
  }

  private static func normalized(_ name: String) -> String { ExerciseText.tokens(name).joined(separator: " ") }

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
