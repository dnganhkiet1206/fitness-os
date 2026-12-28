/// Picks the 3D picture on today's workout card from the exercises in that workout.
/// An exercise with its own picture wins; otherwise a picture that trains the same muscle group is used,
/// and the choice moves with the date so the same workout does not show the same picture every time.
///
/// Hình 3D trên thẻ buổi tập hôm nay (Kiệt 27/12: "làm nhiều bài vào để không lặp lại").
public enum WorkoutArt {
  public enum Motion: String, Sendable, CaseIterable {
    case bench, row, curl, hammer, press, raise, deadlift

    /// Tên ảnh trong kho của app (mỗi ảnh có bản sáng và bản tối).
    public var images: [String] {
      let angles = self == .hammer ? 1 : 2
      let key = self == .deadlift ? "sldl" : rawValue
      return (1...angles).map { "workout-art-\(key)-\($0)" }
    }
  }

  /// Bài có hình riêng, nhận theo tên tiếng Anh gốc.
  public static func motion(name: String) -> Motion? {
    let n = MuscleGroup.fold(name)
    let words = n.split(whereSeparator: { !$0.isLetter }).map(String.init)
    if n.contains("bench press") { return .bench }
    if n.contains("lateral raise") { return .raise }
    if n.contains("shoulder press") || n.contains("overhead press") || n.contains("military press") { return .press }
    if words.contains("deadlift") || words.contains("deadlifts") { return .deadlift }
    if words.contains("curl") || words.contains("curls") {
      if words.contains(where: { ["leg", "hamstring", "nordic", "wrist"].contains($0) }) { return nil }
      return words.contains("hammer") ? .hammer : .curl
    }
    if words.contains("row") || words.contains("rows") { return words.contains("upright") ? nil : .row }
    return nil
  }

  /// Bài không có hình riêng: hình của bài cùng nhóm cơ.
  static func motions(for group: MuscleGroup) -> [Motion] {
    switch group {
    case .chest: [.bench]
    case .back: [.row]
    case .shoulders: [.raise, .press]
    case .biceps: [.curl, .hammer]
    case .triceps: [.press]
    case .legs, .glutes, .calves: [.deadlift]
    case .abs, .cardio: []
    }
  }

  public static func image(exercises: [(name: String, muscles: [MuscleGroup])], day: LocalDate) -> String {
    var motions = exercises.compactMap { motion(name: $0.name) }
    if motions.isEmpty { motions = exercises.flatMap { $0.muscles.flatMap(motions(for:)) } }
    if motions.isEmpty { motions = Motion.allCases }
    var seen = Set<Motion>()
    let images = motions.filter { seen.insert($0).inserted }.flatMap(\.images)
    return images[((day.daysSinceEpoch % images.count) + images.count) % images.count]
  }
}
