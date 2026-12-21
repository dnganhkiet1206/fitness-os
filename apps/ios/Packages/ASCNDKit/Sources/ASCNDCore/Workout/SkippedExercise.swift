/// A planned exercise the user did not do in a finished session: removed from the session,
/// or left with no working set ticked. Stored in `workout_sessions.skipped_exercises` so
/// short-session personalisation (D12) can learn which exercises tend to be dropped.
/// Only planned exercises count; exercises added during the session are not "skipped".
///
/// Bài theo kế hoạch không tập trong buổi đã chốt: bị bỏ khỏi buổi, hoặc không tick set chính
/// nào. Dùng cho "buổi ngắn" cá nhân hoá (D12, Kiệt duyệt migration 18/12).
public struct SkippedExercise: Sendable, Hashable {
  public enum Reason: String, Sendable, Hashable {
    /// Người dùng bỏ bài khỏi buổi (⋯ › Bỏ bài).
    case removed
    /// Bài còn trong buổi nhưng không tick set chính nào.
    case notDone = "not_done"
    /// Bài bị thay bằng bài khác giữa buổi (WRK-03) trước khi tập set chính
    /// nào. Khác `removed`: người dùng vẫn tập phần ấy, chỉ đổi bài.
    case replaced
  }

  public let exerciseId: String?
  public let exerciseName: String
  public let reason: Reason

  public init(exerciseId: String?, exerciseName: String, reason: Reason) {
    self.exerciseId = exerciseId
    self.exerciseName = exerciseName
    self.reason = reason
  }

  /// Planned exercises of the day that were removed or have no ticked working set,
  /// in plan order. Warm-up sets do not count as doing the exercise.
  public static func of(planned: [PlannedSet], _ progress: DayProgress) -> [SkippedExercise] {
    let removed = Set(progress.removed)
    let replaced = Set(progress.replacedGroups)
    var order: [String] = []
    var first: [String: PlannedSet] = [:]
    var done: Set<String> = []
    for row in planned where row.adHoc == nil {
      let key = WorkoutFocus.exerciseKey(row)
      if first[key] == nil {
        first[key] = row
        order.append(key)
      }
      if progress.done[row.key] == true, !WorkoutDay.isWarmup(row, progress) { done.insert(key) }
    }
    return order.compactMap { key in
      guard let row = first[key] else { return nil }
      if removed.contains(key) {
        return SkippedExercise(exerciseId: row.exerciseId, exerciseName: row.exerciseName, reason: .removed)
      }
      // Thay bài sau khi đã tập một phần: phần đã tập là thật, không "bỏ".
      if replaced.contains(key), !done.contains(key) {
        return SkippedExercise(exerciseId: row.exerciseId, exerciseName: row.exerciseName, reason: .replaced)
      }
      if !done.contains(key) {
        return SkippedExercise(exerciseId: row.exerciseId, exerciseName: row.exerciseName, reason: .notDone)
      }
      return nil
    }
  }

  var json: JSONValue {
    let name = exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
    var o: [String: JSONValue] = [
      "exerciseName": .string(name.isEmpty ? "Exercise" : name),
      "reason": .string(reason.rawValue),
    ]
    if let exerciseId { o["exerciseId"] = .string(exerciseId) }
    return .object(o)
  }
}
