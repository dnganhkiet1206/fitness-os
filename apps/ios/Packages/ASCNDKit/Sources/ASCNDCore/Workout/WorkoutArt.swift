/// Picks the 3D picture on today's workout card from the muscles the workout is mostly about.
/// Among those muscles an exercise with its own picture wins; otherwise a picture of the same muscle group is used,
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

  /// Nhóm cơ mà hình ấy tô sáng.
  static func lit(_ motion: Motion) -> [MuscleGroup] {
    switch motion {
    case .bench: [.chest]
    case .row: [.back]
    case .curl, .hammer: [.biceps]
    case .press, .raise: [.shoulders]
    case .deadlift, .squat: [.legs, .glutes, .calves]
    }
  }

  /// Bài không có hình riêng: hình của bài cùng nhóm cơ. Tay sau và bụng không có bài nào thì dùng dáng đứng của nhóm ấy.
  static func images(for group: MuscleGroup) -> [String] {
    switch group {
    case .chest: Motion.bench.images
    case .back: Motion.row.images
    case .shoulders: Motion.raise.images + Motion.press.images
    case .biceps: Motion.curl.images + Motion.hammer.images
    case .legs, .glutes, .calves: Motion.deadlift.images
    case .triceps, .abs: [poseImage(muscles: [group])]
    case .cardio: []
    }
  }

  /// The muscle groups a workout is about: the ones trained by at least half as many exercises as the busiest one.
  /// An arm exercise added to a back day does not make it an arm day, so biceps and triceps only count when nothing
  /// bigger is trained as much.
  ///
  /// Nhóm cơ chính của buổi (01/01, Kiệt: "toàn bài tập lưng với vai mà lại hiện nhân vật tập cơ cẳng tay"): buổi lưng vai
  /// có thêm một bài cuốn tay vẫn là buổi lưng vai.
  static func leading(_ exercises: [(name: String, muscles: [MuscleGroup])]) -> [MuscleGroup] {
    var count: [MuscleGroup: Int] = [:]
    for e in exercises {
      let main = e.muscles.first { $0 != .cardio } ?? motion(name: e.name).flatMap { lit($0).first }
      if let main { count[main, default: 0] += 1 }
    }
    let arms: Set<MuscleGroup> = [.biceps, .triceps]
    let most = count.values.max() ?? 0
    let big = count.filter { !arms.contains($0.key) }.values.max() ?? 0
    let armDay = most > big
    return MuscleGroup.allCases.filter { arms.contains($0) == armDay && (count[$0] ?? 0) * 2 >= most && count[$0] != nil }
  }

  public static func image(exercises: [(name: String, muscles: [MuscleGroup])], day: LocalDate) -> String {
    let groups = leading(exercises)
    var seen = Set<String>()
    var images = exercises.compactMap { motion(name: $0.name) }
      // Squat đã là hình chính của trang web nên không lên thẻ buổi tập (Kiệt 27/12).
      .filter { m in m != .squat && lit(m).contains(where: groups.contains) }
      .flatMap(\.images).filter { seen.insert($0).inserted }
    if images.isEmpty { images = groups.flatMap { Self.images(for: $0) }.filter { seen.insert($0).inserted } }
    // Không rõ buổi tập gì: dáng đứng không tô cơ, hơn là tô bừa một nhóm.
    if images.isEmpty { return poseImage(muscles: []) }
    return images[((day.daysSinceEpoch % images.count) + images.count) % images.count]
  }

  /// The athlete standing in a pose, with one muscle group lit: the picture on the active set card for every exercise.
  /// The pose is no exercise at all, so it cannot be mistaken for the technique; the light says what the set trains.
  ///
  /// Người đứng tạo dáng (Kiệt 27/12: "3D tư thế không tập bài gì, chỉ pose rồi gán vào"; 30/12: "không cần làm riêng cho từng
  /// thẻ, chỉ làm cho nhóm cơ"). Không rõ nhóm cơ: dáng không tô cơ.
  public static func poseImage(muscles: [MuscleGroup]) -> String {
    let group = muscles.first { $0 != .cardio }
    return "workout-pose-\(group?.rawValue ?? "plain")"
  }

  /// Lower-body poses show the whole body; the others are cropped at the thighs and need a fade at the bottom.
  public static func poseIsFullBody(_ image: String) -> Bool {
    ["legs", "glutes", "calves"].contains { image == "workout-pose-\($0)" }
  }
}
