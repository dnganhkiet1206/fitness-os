import Foundation

/// In-session exercise substitution (WRK-03): ranking of replacements and the
/// prescription that may safely carry over to the new exercise.
///
/// Thay bài trong buổi (WRK-03, audit 16/12): máy bận / hết tạ thì chạm
/// "Thay bài" → chạm một gợi ý, thay vì xoá + thêm từ đầu (5–7 chạm).
/// Xếp hạng chỉ dùng dữ liệu đã có (nhóm cơ chính = phần tử đầu của
/// `muscles`, thiết bị, loại bài, quen thuộc) — chưa có movement pattern,
/// nên gợi ý KHÔNG được nói là "tương đương": màn hình phải giải thích
/// phần khác nhau, và prescription không tương thích thì không mang sang:
/// - tạ KHÔNG BAO GIỜ mang từ bài cũ (60 kg bench ≠ 60 kg máy ngực);
///   tạ hạt giống chỉ từ lần tập gần nhất của CHÍNH bài mới, không có
///   lịch sử thì để trống;
/// - reps của bài giữ (timed) và bài đếm rep không đổi cho nhau được:
///   lệch loại ấy thì reps lấy từ lịch sử bài mới hoặc để trống cho
///   người dùng nhập, không bịa số;
/// - số set, RPE mục tiêu và nghỉ là prescription của buổi nên giữ nguyên.
public enum ExerciseSwap {
  /// The exercise being replaced, as the library knows it. Fields are
  /// optional because a hand-typed exercise may have no library row.
  ///
  /// Bài bị thay, theo thư viện biết. Thiếu trường nào thì trường ấy
  /// không tham gia xếp hạng — không suy diễn.
  public struct Original: Sendable, Hashable {
    public let name: String
    public let exerciseId: String?
    public let muscles: [MuscleGroup]
    public let equipment: String?
    public let kind: ExerciseKind?

    public init(name: String, exerciseId: String?, muscles: [MuscleGroup], equipment: String?, kind: ExerciseKind?) {
      self.name = name
      self.exerciseId = exerciseId
      self.muscles = muscles
      self.equipment = equipment
      self.kind = kind
    }

    public init(_ e: LibraryExercise) {
      self.init(
        name: e.name, exerciseId: e.id, muscles: e.muscles, equipment: e.equipment,
        kind: e.kind.flatMap(ExerciseKind.init(rawValue:)))
    }
  }

  /// One ranked replacement with the facts the sheet explains from.
  ///
  /// Một gợi ý kèm các dữ kiện để màn hình giải thích vì sao nó đứng đó.
  public struct Suggestion: Sendable, Hashable, Identifiable {
    public let exercise: LibraryExercise
    public let score: Double
    /// Cùng nhóm cơ chính (phần tử đầu) với bài cũ.
    public let samePrimaryMuscle: Bool
    /// Số nhóm cơ chung.
    public let sharedMuscles: Int
    /// Cùng loại bài; `nil` khi một bên chưa khai loại.
    public let sameKind: Bool?
    /// Thiết bị khác bài cũ (máy đang bận là ca chính); `nil` khi thiếu dữ liệu.
    public let differentEquipment: Bool?
    /// Số buổi đã tập bài này trong cửa sổ lịch sử.
    public let sessions: Int
    public let isFavorite: Bool

    public var id: String { exercise.id }
  }

  /// Ranked replacements: same primary muscle first, then shared muscles,
  /// same kind, different equipment, familiarity. The exercise itself and
  /// anything already in the session are excluded. A timed ↔ rep-counted
  /// mismatch is penalised, not hidden — the sheet explains it.
  ///
  /// Xếp hạng gợi ý thay bài. Bài đang có trong buổi bị loại (thay bằng
  /// bài đã có là gộp set, không phải thay).
  public static func suggestions(
    for original: Original, in library: [LibraryExercise],
    excludingNames: Set<String> = [], excludingIds: Set<String> = [],
    usage: [String: Int] = [:], favorites: Set<String> = [], limit: Int = 4
  ) -> [Suggestion] {
    let takenNames = Set(excludingNames.map(PersonalRecords.exerciseKey))
    let takenIds = Set(excludingIds.map { $0.lowercased() })
    let ownKey = PersonalRecords.exerciseKey(original.name)
    let ownEquipment = Equipment.matchKey(original.equipment)
    var seen = Set<String>()
    var out: [(index: Int, suggestion: Suggestion)] = []
    for (i, e) in library.enumerated() {
      let key = PersonalRecords.exerciseKey(e.name)
      guard !key.isEmpty, key != ownKey, !takenNames.contains(key),
        !takenIds.contains(e.id.lowercased()),
        original.exerciseId.map({ $0.lowercased() != e.id.lowercased() }) ?? true,
        seen.insert(key).inserted
      else { continue }
      let muscles = e.muscles
      let samePrimary = original.muscles.first != nil && muscles.first == original.muscles.first
      let shared = muscles.filter { original.muscles.contains($0) }.count
      let candidateKind = e.kind.flatMap(ExerciseKind.init(rawValue:))
      let sameKind: Bool? = original.kind.flatMap { o in candidateKind.map { $0 == o } }
      let gear = Equipment.matchKey(e.equipment)
      let differentEquipment: Bool? = ownEquipment.flatMap { o in gear.map { $0 != o } }
      let sessions = usage[key] ?? 0
      let favorite = favorites.contains(e.id.lowercased())
      var score = 0.0
      if samePrimary { score += 100 }
      score += Double(shared) * 10
      if sameKind == true { score += 15 }
      if isTimedMismatch(original.kind, candidateKind) { score -= 40 }
      if differentEquipment == true { score += 12 } else if differentEquipment == nil { score += 4 }
      if favorite { score += 8 }
      score += min(10, Double(sessions) * 2)
      score += ExerciseSearch.popularity(of: e)
      out.append((i, Suggestion(
        exercise: e, score: score, samePrimaryMuscle: samePrimary, sharedMuscles: shared,
        sameKind: sameKind, differentEquipment: differentEquipment, sessions: sessions, isFavorite: favorite)))
    }
    return out
      .sorted { $0.suggestion.score != $1.suggestion.score ? $0.suggestion.score > $1.suggestion.score : $0.index < $1.index }
      .prefix(max(0, limit))
      .map(\.suggestion)
  }

  static func isTimedMismatch(_ a: ExerciseKind?, _ b: ExerciseKind?) -> Bool {
    guard let a, let b else { return false }
    return (a == .timed) != (b == .timed)
  }

  /// How the replacement's prescription relates to the original's. Every
  /// case is "not fully equivalent" — the cases say WHAT differs.
  ///
  /// Mức tương thích của prescription. Mọi trường hợp đều không tương
  /// đương hoàn toàn; enum nói rõ khác ở đâu để màn hình giải thích.
  public enum Compatibility: String, Sendable, Hashable {
    /// Cùng loại bài: giữ set/reps/RPE/nghỉ, tạ vẫn lấy từ lịch sử bài mới.
    case compatible
    /// Compound ↔ isolation: kích thích khác, tạ không so được.
    case stimulusDiffers
    /// Bodyweight ↔ có tạ: mức tải không so được.
    case loadNotComparable
    /// Timed ↔ đếm rep: reps/thời gian giữ không mang sang được.
    case timedMismatch
    /// Một bên chưa khai loại: không khẳng định được gì.
    case unknownKind
  }

  public static func compatibility(original: ExerciseKind?, candidate: ExerciseKind?) -> Compatibility {
    guard let original, let candidate else { return .unknownKind }
    if isTimedMismatch(original, candidate) { return .timedMismatch }
    if original == candidate { return .compatible }
    if original == .bodyweight || candidate == .bodyweight { return .loadNotComparable }
    return .stimulusDiffers
  }

  /// One remaining set of the original exercise, as prescribed today.
  ///
  /// Một set chưa tập của bài cũ, đúng prescription hôm nay (kể cả chữ
  /// người dùng đã gõ vào ô reps).
  public struct RemainingSet: Sendable, Hashable {
    public let warmup: Bool
    /// Reps kế hoạch; 0 = kế hoạch không yêu cầu (bài thêm tay).
    public let reps: Int
    /// Chữ trong ô reps nếu người dùng đã gõ ("8", "45s").
    public let repsText: String?
    public let restSeconds: Int
    public let targetRpe: Int

    public init(warmup: Bool, reps: Int, repsText: String?, restSeconds: Int, targetRpe: Int) {
      self.warmup = warmup
      self.reps = reps
      self.repsText = repsText
      self.restSeconds = restSeconds
      self.targetRpe = targetRpe
    }
  }

  /// One set of the replacement after the transfer rules above.
  ///
  /// Một set của bài mới sau khi áp luật mang prescription.
  public struct PlannedSwapSet: Sendable, Hashable {
    public let warmup: Bool
    /// Chữ ô reps của bài mới; `nil` = để trống, người dùng nhập
    /// (không có số nào đáng tin để điền).
    public let repsText: String?
    public let restSeconds: Int
    public let targetRpe: Int
  }

  /// The full transfer: per-set prescription plus the load seed.
  ///
  /// Toàn bộ phần mang sang: prescription từng set + tạ hạt giống.
  public struct Plan: Sendable, Hashable {
    public let compatibility: Compatibility
    public let sets: [PlannedSwapSet]
    /// Tạ hạt giống (kg) từ lần tập gần nhất của bài MỚI; `nil` = để
    /// trống. Không bao giờ là tạ của bài cũ.
    public let seedWeightKg: Double?
    /// Reps có được giữ từ bài cũ không (false ở ca timed lệch loại).
    public let repsKept: Bool
  }

  /// Builds the transfer plan. `last` is the candidate's own last
  /// performance — the only source of load/reps seeds.
  ///
  /// Dựng kế hoạch mang prescription. `last` là lịch sử của chính bài
  /// mới — nguồn duy nhất cho tạ/reps hạt giống.
  public static func plan(
    originalKind: ExerciseKind?, candidate: LibraryExercise,
    remaining: [RemainingSet], last: LastPerformance?
  ) -> Plan {
    let candidateKind = candidate.kind.flatMap(ExerciseKind.init(rawValue:))
    let compat = compatibility(original: originalKind, candidate: candidateKind)
    let repsKept = compat != .timedMismatch
    let sets = remaining.map { set -> PlannedSwapSet in
      PlannedSwapSet(
        warmup: set.warmup,
        repsText: repsText(for: set, candidateKind: candidateKind, repsKept: repsKept, last: last),
        restSeconds: set.restSeconds, targetRpe: set.targetRpe)
    }
    var seed: Double?
    if candidateKind != .timed, let top = last?.topSet, top.weightKg > 0, top.weightKg.isFinite {
      seed = top.weightKg
    }
    return Plan(compatibility: compat, sets: sets, seedWeightKg: seed, repsKept: repsKept)
  }

  private static func repsText(
    for set: RemainingSet, candidateKind: ExerciseKind?, repsKept: Bool, last: LastPerformance?
  ) -> String? {
    if repsKept {
      // Chữ người dùng đã gõ thắng kế hoạch, như mọi ô reps khác.
      if let text = set.repsText, RepEntry.parse(text).isEntered { return text }
      if set.reps > 0 { return String(set.reps) }
      // Kế hoạch không có reps (bài thêm tay chưa gõ): hạt giống từ
      // lịch sử bài mới, không thì để trống.
      return seedReps(candidateKind: candidateKind, last: last)
    }
    // Timed ↔ đếm rep: số cũ vô nghĩa với bài mới.
    return seedReps(candidateKind: candidateKind, last: last)
  }

  private static func seedReps(candidateKind: ExerciseKind?, last: LastPerformance?) -> String? {
    guard let last else { return nil }
    if candidateKind == .timed {
      return last.bestDurationSec.flatMap { $0 > 0 ? "\($0)s" : nil }
    }
    return last.topSet.flatMap { $0.reps > 0 ? String($0.reps) : nil }
  }
}
