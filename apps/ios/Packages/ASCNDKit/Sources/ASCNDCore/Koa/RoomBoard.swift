import Foundation

/// The number board on the room wall: the user picks what it shows.
///
/// Bảng số trên tường phòng Koa (#527 phần 3, Kiệt 29/10): người dùng chọn số hiện —
/// hạng Gains (mặc định), số buổi tuần này, hay kỷ lục gần nhất. Chạm bảng để đổi.
public enum RoomBoard {
  public enum Stat: String, Sendable, Hashable, CaseIterable {
    case today, week, rank, record, strength

    /// Lựa chọn kế tiếp khi chạm bảng.
    public var next: Stat {
      let all = Stat.allCases
      return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
  }

  /// Chữ đầu bảng (vẽ trên tranh, theo ngôn ngữ app như `StudioScene.signText`).
  static let words: [Stat: [String: String]] = [
    .today: ["vi": "HÔM NAY", "en": "TODAY", "es": "HOY"],
    .rank: ["vi": "HẠNG", "en": "RANK", "es": "RANGO"],
    .week: ["vi": "TUẦN NÀY", "en": "THIS WEEK", "es": "ESTA SEMANA"],
    .record: ["vi": "KỶ LỤC", "en": "BEST", "es": "RÉCORD"],
    .strength: ["vi": "SỨC MẠNH", "en": "STRENGTH", "es": "FUERZA"],
  ]

  public static func word(_ s: Stat, lang: String) -> String { words[s]?[lang] ?? words[s]?["en"] ?? "" }

  /// Hạng `rank` (0-based) trên `count` hạng: số hạng 1…n, mỗi hạng một chấm.
  public static func rank(_ rank: Int, of count: Int, lang: String) -> StudioScene.Board {
    let n = max(0, min(rank, count - 1)) + 1
    return .init(word: word(.rank, lang: lang), value: "\(n)", icon: .dumbbell, dots: count, lit: n)
  }

  /// Buổi tuần này: số buổi đã tập, mỗi buổi trong lịch một chấm (tối đa 7).
  public static func week(done: Int, target: Int, lang: String) -> StudioScene.Board {
    let done = max(0, done)
    return .init(
      word: word(.week, lang: lang), value: "\(done)", icon: .check, dots: min(7, max(0, target)),
      lit: min(done, 7))
  }

  /// The main lift that grew the most, as an estimate ("~93"), so the wall answers "am I getting stronger?".
  ///
  /// Sức mạnh (23/12): bài tạ đòn chính tiến bộ nhiều nhất. Có dấu "~" vì là mức ước tính, không phải số đã nâng.
  /// `nil` khi chưa có bài chính nào: bảng bỏ qua lựa chọn này.
  public static func strength(_ lifts: [GymStrength.Lift], unit: WeightUnit) -> StudioScene.Board? {
    let names: [GymStrength.Main: String] = [.squat: "SQUAT", .bench: "BENCH", .deadlift: "DEADLIFT", .press: "PRESS"]
    guard let l = lifts.filter({ $0.main != nil }).max(by: { ($0.changePct ?? 0, $0.sessions) < ($1.changePct ?? 0, $1.sessions) }),
      let main = l.main, let name = names[main]
    else { return nil }
    return .init(
      word: "\(name) · \(unit.label.uppercased())", value: "~\(Int(unit.convert(l.best).rounded()))", icon: .dumbbell, dots: 0, lit: 0)
  }

  /// Kỷ lục gần nhất trong cửa sổ phân tích: buổi mới nhất có kỷ lục, kỷ lục đứng đầu
  /// của buổi ấy (`records` xếp tốt nhất trước).
  public static func latestRecord(_ performances: [ExercisePerformance]) -> PersonalRecord? {
    performances.filter { !$0.records.isEmpty }.max { $0.at < $1.at }?.records.first
  }

  /// Kỷ lục: số tạ (theo đơn vị của người dùng) hay số rep; chưa có thì "–".
  public static func record(_ r: PersonalRecord?, unit: WeightUnit, lang: String) -> StudioScene.Board {
    let head = word(.record, lang: lang)
    guard let r else { return .init(word: head, value: "–", icon: .trophy, dots: 0, lit: 0) }
    switch r.kind {
    case .weight:
      return .init(
        word: "\(head) · \(unit.label.uppercased())", value: unit.text(r.value), icon: .trophy, dots: 0, lit: 0)
    case .reps:
      return .init(word: "\(head) · REP", value: "\(Int(r.value.rounded()))", icon: .trophy, dots: 0, lit: 0)
    }
  }
}

/// The five pages of the wall display: one question each, answered in plain words.
///
/// Năm trang của bảng (Kiệt 23/12): mỗi trang trả lời một câu hỏi, có câu giải thích để không phải đoán con số là gì.
extension RoomBoard {
  static func say(_ lang: String, _ vi: String, _ en: String, _ es: String) -> String { ["vi": vi, "es": es][lang] ?? en }

  /// Chỗ của trang trong các trang đang có.
  public static func placed(_ b: StudioScene.Board, _ s: Stat, in pages: [Stat]) -> StudioScene.Board {
    var b = b
    b.detail?.page = pages.firstIndex(of: s) ?? 0
    b.detail?.pages = pages.count
    return b
  }

  public enum Session: Sendable, Hashable {
    case planned(String), done(String?), rest, free
  }

  /// Hôm nay tập gì: tên buổi, đã tập chưa.
  public static func today(_ session: Session, lang: String) -> StudioScene.Board {
    let (value, aside, good, caption): (String, String, Bool, String) =
      switch session {
      case .planned(let name):
        (name, say(lang, "Chưa tập", "To do", "Pendiente"), false, say(lang, "Chạm để bắt đầu buổi tập", "Tap to start the workout", "Toca para empezar"))
      case .done(let name):
        (name ?? say(lang, "Đã tập", "Trained", "Entrenado"), "", false, say(lang, "Xong buổi hôm nay. Nghỉ ngơi nhé!", "Today's workout is done. Rest up!", "Entreno de hoy hecho. ¡Descansa!"))
      case .rest:
        (say(lang, "Ngày nghỉ", "Rest day", "Descanso"), "", false, say(lang, "Cơ hồi phục và lớn lên lúc nghỉ", "Muscle recovers and grows at rest", "El músculo crece al descansar"))
      case .free:
        (say(lang, "Tự do", "Open day", "Día libre"), "", false, say(lang, "Chưa có lịch. Chạm để tập", "Nothing planned. Tap to train", "Sin plan. Toca para entrenar"))
      }
    var b = StudioScene.Board(word: word(.today, lang: lang), value: value, icon: .check, dots: 0, lit: 0)
    b.detail = .init(symbol: .today, caption: caption, aside: aside, good: good)
    if case .done = session { b.detail?.progress = 1 }
    return b
  }

  /// Tuần này: đã tập mấy buổi trên mấy buổi, từng ngày một, còn thiếu bao nhiêu.
  public static func week(_ state: KoaWeek.State?, today: LocalDate, lang: String) -> StudioScene.Board {
    let done = state?.done ?? 0, target = state?.target ?? 0
    var b = week(done: done, target: target, lang: lang)
    guard let state else {
      b.value = "–"
      b.detail = .init(symbol: .week, caption: say(lang, "Chưa có lịch tập cho tuần này", "No workouts planned this week", "Sin entrenos esta semana"))
      return b
    }
    b.value = "\(done)/\(target)"
    let left = max(0, target - done)
    let caption =
      left == 0
      ? say(lang, "Đủ tuần rồi. Giỏi lắm!", "Week complete. Great work!", "Semana completa. ¡Genial!")
      : left == 1
        ? say(lang, "Còn 1 buổi nữa là đủ tuần", "1 more workout to finish the week", "Falta 1 entreno esta semana")
        : say(lang, "Còn \(left) buổi nữa là đủ tuần", "\(left) more workouts to finish the week", "Faltan \(left) entrenos esta semana")
    let letters = say(lang, "2,3,4,5,6,7,CN", "M,T,W,T,F,S,S", "L,M,X,J,V,S,D").split(separator: ",").map(String.init)
    let days = state.days.enumerated().map { i, d in
      StudioScene.Board.Day(
        letter: letters[i % 7], mark: d.trained ? .trained : d.planned && d.date >= today ? .planned : .rest, today: d.date == today)
    }
    b.detail = .init(symbol: .week, caption: caption, progress: target > 0 ? Double(done) / Double(target) : nil, days: days)
    return b
  }

  /// Hạng: tên hạng thay cho con số trơ, còn bao nhiêu Gains tới bậc kế. `caption` do app viết (tên bậc theo ngôn ngữ).
  public static func rank(points: Int, name: String, caption: String, lang: String) -> StudioScene.Board {
    let tier = KoaGains.tier(points), count = MascotRules.ranks.count
    var b = rank(tier.rank, of: count, lang: lang)
    b.value = name
    b.detail = .init(symbol: .rank, caption: caption, aside: "\(tier.rank + 1)/\(count)", progress: tier.progress)
    return b
  }

  /// Rank page where only the rank is known (shop preview, small room cards): no Gains bar.
  ///
  /// Chỉ biết hạng (tiệm, thẻ phòng nhỏ): tên hạng và bậc, không có thanh Gains.
  public static func rankOnly(_ rank: Int, lang: String) -> StudioScene.Board {
    let count = MascotRules.ranks.count, at = max(0, min(rank, count - 1))
    var b = self.rank(rank, of: count, lang: lang)
    b.value = MascotRules.ranks[at].name(AppPreferences.Lang(rawValue: lang) ?? .en)
    b.detail = .init(
      symbol: .rank, caption: say(lang, "Koa lớn theo Gains của bạn", "Koa grows with your Gains", "Koa crece con tus Gains"),
      aside: "\(at + 1)/\(count)")
    return b
  }

  /// Kỷ lục mới nhất: số, đơn vị, hơn lần trước bao nhiêu, bài nào.
  public static func recordPage(_ r: PersonalRecord?, unit: WeightUnit, lang: String) -> StudioScene.Board {
    var b = record(r, unit: unit, lang: lang)
    b.word = say(lang, "KỶ LỤC MỚI NHẤT", "LATEST BEST", "ÚLTIMO RÉCORD")
    guard let r else {
      b.value = say(lang, "Chưa có", "None yet", "Aún nada")
      b.detail = .init(symbol: .record, caption: say(lang, "Ghi hai buổi cùng bài để có kỷ lục", "Log a lift twice to set a best", "Registra un ejercicio dos veces"))
      return b
    }
    switch r.kind {
    case .weight:
      b.value = "\(unit.text(r.value)) \(unit.label)"
      b.detail = .init(symbol: .record, caption: r.exercise, aside: r.previous > 0 ? "+\(unit.text(r.value - r.previous))" : "", good: r.previous > 0)
    case .reps:
      let at = r.atWeight.map { " · \(unit.text($0)) \(unit.label)" } ?? ""
      b.value = "\(Int(r.value.rounded())) rep"
      b.detail = .init(symbol: .record, caption: r.exercise + at, aside: r.previous > 0 ? "+\(Int((r.value - r.previous).rounded()))" : "", good: r.previous > 0)
    }
    return b
  }

  /// Sức mạnh: bài chính tiến bộ nhiều nhất, mức nâng một lần ước tính, tăng bao nhiêu phần trăm.
  public static func strengthPage(_ lifts: [GymStrength.Lift], unit: WeightUnit, lang: String) -> StudioScene.Board? {
    guard var b = strength(lifts, unit: unit),
      let l = lifts.filter({ $0.main != nil }).max(by: { ($0.changePct ?? 0, $0.sessions) < ($1.changePct ?? 0, $1.sessions) })
    else { return nil }
    let pct = Int((l.changePct ?? 0).rounded())
    b.word = word(.strength, lang: lang)
    b.value += " \(unit.label)"
    b.detail = .init(
      symbol: .strength, caption: l.name + say(lang, " · nâng 1 lần, ước tính", " · estimated 1 rep max", " · 1 rep estimada"),
      aside: pct > 0 ? "+\(pct)%" : "", good: pct > 0)
    return b
  }
}
