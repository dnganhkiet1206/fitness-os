import Foundation

/// Recognises an exercise from the name being typed and guesses its muscle group, movement kind and
/// equipment, so the "Add exercise" form can fill itself in. Rule-based and on-device: no AI, no
/// network. English names are matched by whole words ("db" only on its own); Vietnamese names by
/// phrase, keeping diacritics ("tạ đơn" is a dumbbell, "tạ đòn" a barbell). Rules are ordered from
/// specific to general, and the first rule that matches wins for each field.
///
/// Nhận diện bài tập theo tên (Kiệt 10/12: "thêm tính năng nhận diện bài tập"): đoán nhóm cơ, loại
/// động tác, dụng cụ để form "Thêm bài tập" tự điền. Luật trên máy, không AI, không mạng.
public enum ExerciseGuess {
  public struct Result: Equatable, Sendable {
    public var group: ExerciseCatalog.PickGroup?
    public var kind: ExerciseKind?
    public var equipment: Equipment?

    public init(group: ExerciseCatalog.PickGroup? = nil, kind: ExerciseKind? = nil, equipment: Equipment? = nil) {
      self.group = group
      self.kind = kind
      self.equipment = equipment
    }

    public var isEmpty: Bool { group == nil && kind == nil && equipment == nil }
  }

  /// Guess from the typed name. An empty result means nothing was recognised.
  public static func guess(_ name: String) -> Result {
    let text = Text(name)
    guard !text.words.isEmpty else { return Result() }
    let equipment = first(equipmentRules, in: text)
    let group = first(groupRules, in: text)
    var kind = first(kindRules, in: text)
    // Bài cardio không có "loại" tiến bộ theo tạ / rep; bài tay không mà chưa có luật riêng → bodyweight.
    if group == .cardio, kind != .timed { kind = nil }
    if kind == nil, equipment == .bodyweight { kind = .bodyweight }
    return Result(group: group, kind: kind, equipment: equipment)
  }

  // MARK: - Matching

  /// Lowercased name: `words` (English, diacritics folded, "-" / "_" as spaces) and `raw` (Vietnamese).
  struct Text {
    let words: [String]
    let raw: String

    init(_ name: String) {
      let lower = name.lowercased()
      raw = lower
      let folded = lower.folding(options: .diacriticInsensitive, locale: nil)
        .replacingOccurrences(of: "đ", with: "d")
      // "Push-ups" / "pull ups" → "push up" / "pull up".
      words = folded.split { !($0.isLetter || $0.isNumber) }.map { $0 == "ups" ? "up" : String($0) }
    }

    /// Whole-word phrase ("leg press" matches "Seated Leg Press", not "legpress").
    func has(_ phrase: String) -> Bool {
      let p = phrase.split(separator: " ").map(String.init)
      guard !p.isEmpty, p.count <= words.count else { return false }
      for i in 0...(words.count - p.count) where Array(words[i..<(i + p.count)]) == p { return true }
      return false
    }
  }

  /// A rule: English whole-word phrases and Vietnamese substrings (with diacritics).
  struct Rule<Value: Sendable>: Sendable {
    let en: [String]
    let vi: [String]
    let value: Value

    init(_ value: Value, en: [String], vi: [String] = []) {
      self.value = value
      self.en = en
      self.vi = vi
    }

    func matches(_ t: Text) -> Bool {
      en.contains { t.has($0) } || vi.contains { t.raw.contains($0) }
    }
  }

  static func first<V: Sendable>(_ rules: [Rule<V>], in t: Text) -> V? {
    rules.first { $0.matches(t) }?.value
  }

  // MARK: - Rules (specific → general)

  static let equipmentRules: [Rule<Equipment>] = [
    Rule(.dumbbell, en: ["dumbbell", "dumbbells", "db"], vi: ["tạ đơn", "tạ tay"]),
    Rule(.barbell, en: ["barbell", "bb", "ez bar", "trap bar", "deadlift", "bench press", "back squat", "front squat"],
      vi: ["tạ đòn", "thanh đòn"]),
    Rule(.cable, en: ["cable", "pulldown", "pushdown", "face pull", "crossover"], vi: ["cáp"]),
    Rule(.machine, en: ["machine", "smith", "leg press", "pec deck", "leg extension", "leg curl", "hack squat"],
      vi: ["máy"]),
    Rule(.bodyweight,
      en: [
        "push up", "pushup", "pull up", "pullup", "chin up", "chinup", "dip", "dips", "plank", "burpee", "burpees",
        "bodyweight", "air squat", "sit up", "situp", "crunch", "crunches", "mountain climber", "jumping jacks",
      ],
      vi: ["hít đất", "chống đẩy", "hít xà", "kéo xà", "tay không", "gập bụng"]),
  ]

  static let groupRules: [Rule<ExerciseCatalog.PickGroup>] = [
    // Cardio / toàn thân trước: "rowing machine" không phải bài lưng, "burpee" không phải bài ngực.
    Rule(.cardio,
      en: [
        "run", "running", "jog", "treadmill", "bike", "cycling", "elliptical", "rowing machine", "rower",
        "jump rope", "skipping", "stair", "sprint", "walk", "walking", "swim", "swimming",
      ],
      vi: ["chạy", "đạp xe", "nhảy dây", "đi bộ", "bơi"]),
    Rule(.fullBody,
      en: ["clean", "snatch", "thruster", "burpee", "burpees", "turkish get up", "man maker", "full body"],
      vi: ["toàn thân"]),
    // Trước đùi: "calf press on leg press" là bài bắp chân.
    Rule(.calves, en: ["calf", "calves"], vi: ["bắp chân", "bắp chuối"]),
    Rule(.hamstrings,
      en: ["leg curl", "hamstring", "romanian", "rdl", "stiff leg", "good morning", "nordic"],
      vi: ["đùi sau", "chân sau"]),
    Rule(.glutes,
      en: ["hip thrust", "glute", "glutes", "bridge", "abduction", "donkey kick", "kickback glute"],
      vi: ["mông"]),
    Rule(.quads,
      en: ["squat", "leg press", "lunge", "lunges", "leg extension", "step up", "split squat", "wall sit", "quad"],
      vi: ["đùi trước", "chân trước", "gánh đùi", "đứng lên ngồi xuống"]),
    Rule(.triceps,
      en: ["tricep", "triceps", "pushdown", "skull crusher", "kickback", "close grip", "dip", "dips", "french press"],
      vi: ["tay sau"]),
    Rule(.biceps,
      en: ["bicep", "biceps", "curl", "curls", "hammer"],
      vi: ["tay trước", "cuốn tạ"]),
    Rule(.shoulders,
      en: [
        "overhead press", "shoulder press", "military press", "ohp", "arnold", "lateral raise", "side raise",
        "front raise", "rear delt", "reverse fly", "face pull", "upright row", "shoulder", "delt", "shrug",
      ],
      vi: ["vai"]),
    Rule(.abs,
      en: [
        "crunch", "crunches", "plank", "sit up", "situp", "leg raise", "ab", "abs", "core", "russian twist",
        "mountain climber", "hollow", "oblique", "rollout",
      ],
      vi: ["bụng"]),
    Rule(.back,
      en: [
        "row", "rows", "pull up", "pullup", "chin up", "chinup", "pulldown", "lat", "deadlift", "back extension",
        "pullover", "back",
      ],
      vi: ["lưng", "kéo xà", "hít xà", "chèo"]),
    Rule(.chest,
      en: [
        "bench", "chest", "pec", "fly", "flye", "flyes", "push up", "pushup", "incline", "decline", "press",
        "crossover",
      ],
      vi: ["ngực", "hít đất", "chống đẩy", "đẩy tạ"]),
  ]

  static let kindRules: [Rule<ExerciseKind>] = [
    Rule(.timed, en: ["plank", "hold", "wall sit", "hang", "dead hang", "l sit", "hollow"], vi: ["giữ"]),
    Rule(.isolation,
      en: [
        "curl", "curls", "extension", "raise", "fly", "flye", "flyes", "kickback", "pushdown", "crunch", "crunches",
        "shrug", "pec deck", "calf", "skull crusher", "face pull", "abduction", "adduction", "pullover",
      ],
      vi: ["cô lập"]),
    Rule(.bodyweight,
      en: ["push up", "pushup", "pull up", "pullup", "chin up", "chinup", "dip", "dips", "burpee", "sit up", "air squat"],
      vi: ["hít đất", "chống đẩy", "hít xà", "kéo xà"]),
    Rule(.compound,
      en: [
        "squat", "deadlift", "press", "row", "rows", "lunge", "lunges", "pulldown", "clean", "snatch", "thrust",
        "thruster", "step up", "good morning", "rdl", "romanian",
      ]),
  ]
}
