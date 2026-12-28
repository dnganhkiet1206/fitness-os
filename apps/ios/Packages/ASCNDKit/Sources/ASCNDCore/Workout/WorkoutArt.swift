/// Picks the 3D picture on today's workout card from the exercises in that workout.
/// An exercise with its own picture wins; otherwise a picture that trains the same muscle group is used,
/// and the choice moves with the date so the same workout does not show the same picture every time.
///
/// Hình 3D trên thẻ buổi tập hôm nay (Kiệt 27/12: "làm nhiều bài vào để không lặp lại").
public enum WorkoutArt {
  public enum Motion: String, Sendable, CaseIterable {
    case bench, row, curl, hammer, press, raise, deadlift, squat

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
    // Squat đã là hình chính của trang web nên không lên thẻ buổi tập (Kiệt 27/12).
    if motions.isEmpty { motions = Motion.allCases.filter { $0 != .squat } }
    var seen = Set<Motion>()
    let images = motions.filter { seen.insert($0).inserted }.flatMap(\.images)
    return images[((day.daysSinceEpoch % images.count) + images.count) % images.count]
  }

  /// The picture shown while the user performs an exercise, or `nil` when no picture shows that exact movement
  /// with that equipment. Someone mid-set reads the picture as an instruction, so a near match is worse than none.
  ///
  /// Hình ở màn đang tập (27/12): chỉ khi đúng động tác và đúng dụng cụ. Không có thì màn ấy vẽ nhóm cơ của bài.
  public static func sessionImage(name: String, day: LocalDate) -> String? {
    let n = MuscleGroup.fold(name)
    let words = Set(n.split(whereSeparator: { !$0.isLetter }).map(String.init))
    let motion: Motion
    if words.contains("squat") || words.contains("squats") {
      motion = .squat
    } else if let m = self.motion(name: name) {
      motion = m
    } else {
      return nil
    }
    // Chữ còn lại phải nằm trong cách gọi quen của đúng bài ấy; có chữ lạ ("incline", "cable", "goblet"…) là bài khác.
    let allowed: Set<String> = switch motion {
    case .bench: ["bench", "press", "barbell", "flat", "medium", "grip"]
    case .squat: ["squat", "squats", "back", "barbell", "full"]
    case .row: ["row", "rows", "bent", "over", "two", "dumbbell", "db"]
    case .curl: ["curl", "curls", "dumbbell", "bicep", "biceps", "db", "standing"]
    case .hammer: ["hammer", "curl", "curls", "dumbbell", "db", "standing"]
    case .press: ["shoulder", "overhead", "press", "dumbbell", "db"]
    case .raise: ["side", "lateral", "raise", "raises", "dumbbell", "db", "standing"]
    case .deadlift: ["stiff", "leg", "legged", "romanian", "dumbbell", "db", "deadlift", "deadlifts"]
    }
    guard words.isSubset(of: allowed) else { return nil }
    // Hình dựng bằng tạ đơn: tên không nói tạ gì mà bài thường tập bằng tạ đòn thì phải có chữ "dumbbell".
    let dumbbell = words.contains("dumbbell") || words.contains("db")
    if [.row, .press, .deadlift].contains(motion), !dumbbell { return nil }
    let images = motion.images
    return images[((day.daysSinceEpoch % images.count) + images.count) % images.count]
  }

  /// The athlete standing in a pose, with one muscle group lit, for an exercise that has no picture of its own.
  /// The pose is no exercise at all, so it cannot be mistaken for the technique; the light says what the set trains.
  ///
  /// Người đứng tạo dáng (Kiệt 27/12: "3D tư thế không tập bài gì, chỉ pose rồi gán vào"). Không rõ nhóm cơ: dáng không tô cơ.
  public static func poseImage(muscles: [MuscleGroup]) -> String {
    let group = muscles.first { $0 != .cardio }
    return "workout-pose-\(group?.rawValue ?? "plain")"
  }

  /// Lower-body poses show the whole body; the others are cropped at the thighs and need a fade at the bottom.
  public static func poseIsFullBody(_ image: String) -> Bool {
    ["legs", "glutes", "calves"].contains { image == "workout-pose-\($0)" }
  }
}
