/// Decides what a typed exercise name refers to before it is added to a workout.
///
/// A name that is the same once case, accents, spacing, punctuation, plurals and
/// common aliases are ignored is an exact match and is used without asking. A
/// name a letter or two away (a typo) is a suggestion the user must confirm.
/// Anything else is a new name. Nothing is ever renamed silently.
///
/// Kiệt 15/12: "đúng kí tự thì tự động nhận, sai kí tự sẽ hỏi". Tìm trong ba
/// nguồn theo thứ tự ưu tiên: bài đang có trong buổi, thư viện, tên đã từng tập.
public enum ExerciseNameMatch {
  /// Where a candidate name comes from.
  public enum Source: Sendable, Hashable {
    /// An exercise already in today's workout; the value is its group key
    /// (`WorkoutFocus.exerciseKey`).
    case workout(String)
    case library
    case history

    var rank: Int {
      switch self {
      case .workout: 0
      case .library: 1
      case .history: 2
      }
    }
  }

  /// One name the typed text may refer to.
  public struct Candidate: Sendable, Hashable {
    public let name: String
    public let exerciseId: String?
    public let source: Source

    public init(name: String, exerciseId: String? = nil, source: Source) {
      self.name = name
      self.exerciseId = exerciseId
      self.source = source
    }
  }

  /// The decision for a typed name.
  public enum Outcome: Sendable, Hashable {
    /// Same exercise: use it without asking.
    case exact(Candidate)
    /// Probably a typo of this name: ask "Did you mean …?".
    case typo(Candidate)
    /// Nothing close: keep the typed name.
    case none
  }

  /// Comparable form of a name: normalised tokens joined by single spaces.
  public static func normalized(_ name: String) -> String {
    ExerciseText.tokens(name).joined(separator: " ")
  }

  /// Letters a typo may differ by: none for very short names (too many real
  /// exercises sit one letter apart), one up to 8 letters, two beyond.
  public static func allowedTypos(_ normalized: String) -> Int {
    let letters = normalized.filter { $0 != " " }.count
    if letters <= 4 { return 0 }
    return letters <= 8 ? 1 : 2
  }

  /// Resolves `typed` against `candidates`. Exact beats typo; among equals the
  /// workout wins over the library, the library over history, then the closest.
  public static func resolve(_ typed: String, in candidates: [Candidate]) -> Outcome {
    let q = normalized(typed)
    guard !q.isEmpty else { return .none }
    let prepared = candidates.map { (c: $0, n: normalized($0.name)) }.filter { !$0.n.isEmpty }
    if let hit = prepared.filter({ $0.n == q }).min(by: { $0.c.source.rank < $1.c.source.rank }) {
      return .exact(hit.c)
    }
    // Bàn phím Telex đổi "curl" thành "củl": khớp sau khi gỡ Telex vẫn là đoán, nên hỏi.
    let untelexed = normalized(ExerciseText.untelex(typed))
    let limit = allowedTypos(q)
    var best: (c: Candidate, d: Int)?
    for p in prepared {
      var d: Int?
      if untelexed != q, p.n == untelexed { d = 1 }
      if limit > 0, abs(p.n.count - q.count) <= limit {
        let e = ExerciseText.editDistance(q, p.n)
        if e <= limit { d = min(d ?? e, e) }
      }
      guard let d, d > 0 else { continue }
      if let b = best, (b.d, b.c.source.rank) <= (d, p.c.source.rank) { continue }
      best = (p.c, d)
    }
    return best.map { .typo($0.c) } ?? .none
  }
}
