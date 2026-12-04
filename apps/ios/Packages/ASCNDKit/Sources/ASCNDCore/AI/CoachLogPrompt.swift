import Foundation

/// Detects when the user tells the coach something they did ("I slept 7 hours") and offers a one-tap
/// log button.
///
/// "Tôi ngủ được 7 tiếng" → nút "Ghi 7 giờ ngủ" dưới câu trả lời (16/10, chủ dự
/// án: AI nói "đã ghi nhận" trong khi app chưa lưu gì). App tự nhận ra người dùng
/// KỂ một việc đã làm — ngủ, tập, ăn, uống nước, cân — và chỉ gợi ý ghi khi
/// HÔM NAY chưa có bản ghi đó (chủ dự án: "phải nhận diện là đã log ngày hôm đó
/// chưa"). Không phụ thuộc AI trả lời gì. vi / en / es, có dấu hay không dấu.
///
/// Cố ý hẹp: câu hỏi hay câu nói về mục tiêu ("nên ngủ 8 tiếng?", "mục tiêu 2 lít")
/// không phải lời kể — không gợi ý.
public enum CoachLogPrompt {
  public enum Kind: String, Sendable, CaseIterable, Codable {
    case sleep, workout, meal, water, weight
  }

  public struct Detected: Equatable, Sendable {
    public let kind: Kind
    /// Phút (ngủ / tập), ml (nước), kg (cân); `nil` khi câu không nói số.
    public let value: Double?
    /// Bữa nào (`breakfast` / `lunch` / `dinner` / `snack`) — chỉ cho `.meal`.
    public let meal: String?

    public init(kind: Kind, value: Double? = nil, meal: String? = nil) {
      self.kind = kind
      self.value = value
      self.meal = meal
    }
  }

  /// Hôm nay đã ghi gì (đọc từ `daily_logs`, `meal_entries`, `weight_logs`).
  public struct LoggedToday: Equatable, Sendable {
    /// Phút ngủ của đêm qua (0 = chưa ghi).
    public var sleepMin: Double
    public var workout: Bool
    public var waterMl: Double
    /// Cân hôm nay (`nil` = chưa cân).
    public var weightKg: Double?
    public var meals: Set<String>

    public var sleep: Bool { sleepMin > 0 }
    public var weight: Bool { weightKg != nil }

    public init(sleepMin: Double = 0, workout: Bool = false, waterMl: Double = 0, weightKg: Double? = nil,
                meals: Set<String> = []) {
      self.sleepMin = sleepMin
      self.workout = workout
      self.waterMl = waterMl
      self.weightKg = weightKg
      self.meals = meals
    }
  }

  /// Lời người dùng nói khác số đã ghi hôm nay (16/10, chủ dự án): cả hai số được
  /// gửi cho AI để nó hỏi lại cái nào đúng; chọn số mới → app hỏi có ghi lại không.
  public struct Conflict: Equatable, Sendable, Codable {
    public let kind: Kind
    /// Số đã ghi và số vừa nói — phút (ngủ), ml (nước), kg (cân).
    public let logged: Double
    public let stated: Double

    public init(kind: Kind, logged: Double, stated: Double) {
      self.kind = kind
      self.logged = logged
      self.stated = stated
    }
  }

  public struct Analysis: Equatable, Sendable {
    /// Chưa ghi hôm nay → nút "Ghi …".
    public var suggestions: [Detected] = []
    /// Đã ghi nhưng khác lời kể → AI hỏi lại.
    public var conflicts: [Conflict] = []
  }

  /// Lời kể so với hôm nay: chưa ghi → gợi ý; ghi rồi mà khác → lệch; khớp → không gì.
  /// `unit`: phần nước còn thiếu làm tròn theo đơn vị người dùng — 50 ml, hay 1 oz
  /// (làm tròn 50 ml biến "32 oz" − 16 oz đã ghi thành 15 oz).
  public static func analyze(_ text: String, logged: LoggedToday, hour: Int, unit: Water.Unit = .ml) -> Analysis {
    var a = Analysis()
    for d in detect(text, hour: hour) {
      switch d.kind {
      case .sleep:
        guard let m = d.value else { continue }
        if !logged.sleep {
          a.suggestions.append(d)
        } else if abs(m - logged.sleepMin) > 15 {
          a.conflicts.append(Conflict(kind: .sleep, logged: logged.sleepMin, stated: m))
        }
      case .weight:
        guard let kg = d.value else { continue }
        if let w = logged.weightKg {
          if abs(kg - w) >= 0.3 { a.conflicts.append(Conflict(kind: .weight, logged: w, stated: kg)) }
        } else {
          a.suggestions.append(d)
        }
      case .water:
        // Nước cộng dồn: nói nhiều hơn đã ghi → ghi thêm phần thiếu; ít hơn → lệch.
        guard let ml = d.value else { continue }
        let left = ml - logged.waterMl
        if left >= 100 {
          let rounded = unit == .oz
            ? Double(Water.toMl(Water.jsRound(left / Water.mlPerFloz), .oz)) : (left / 50).rounded() * 50
          a.suggestions.append(Detected(kind: .water, value: rounded))
        } else if left <= -250 {
          a.conflicts.append(Conflict(kind: .water, logged: logged.waterMl, stated: ml))
        }
      case .workout:
        if !logged.workout { a.suggestions.append(d) }
      case .meal:
        if !logged.meals.contains(d.meal ?? "") { a.suggestions.append(d) }
      }
    }
    return a
  }

  /// Gợi ý ghi cho `text`, bỏ những gì hôm nay đã có. Nước: chỉ phần còn thiếu.
  public static func suggestions(_ text: String, logged: LoggedToday, hour: Int, unit: Water.Unit = .ml) -> [Detected] {
    analyze(text, logged: logged, hour: hour, unit: unit).suggestions
  }

  /// Số để hiện trên nút / hộp thoại: "7 giờ 30 phút", "1.5 L", "16 oz", "60.5 kg".
  /// Nước theo đơn vị người dùng (26/10, audit vòng 3: tài khoản oz thấy "473 ml").
  /// Cân theo đơn vị tài khoản (KOA-T34): tài khoản lb thấy "139.3 lb", không phải "63.2 kg".
  public static func display(_ kind: Kind, _ v: Double, lang: String, unit: Water.Unit = .ml, weight: WeightUnit = .kg) -> String {
    let l = CoachQuickReply.Lang(lang)
    switch kind {
    case .sleep, .workout: return CoachQuickReply.duration(v, l)
    case .water where unit == .oz: return "\(Int(Water.jsRound(v / Water.mlPerFloz))) oz"
    case .water: return v >= 1000 ? "\(CoachOverview.format((v / 100).rounded() / 10)) L" : "\(Int(v.rounded())) ml"
    // Một chữ số thập phân như mọi chỗ khác của app (Devin #972: `format` làm tròn ≥ 100 thành số
    // nguyên — "139 lb" trên nút nhưng `choice` đối chiếu 139,3).
    case .weight: return "\(weight.text(v)) \(weight.label)"
    case .meal: return ""
    }
  }

  /// Câu hỏi lại dựng sẵn — dùng khi AI làm lộ chỉ dẫn thay vì hỏi (16/10).
  public static func question(_ c: Conflict, lang: String, unit: Water.Unit = .ml, weight: WeightUnit = .kg) -> String {
    let said = display(c.kind, c.stated, lang: lang, unit: unit, weight: weight)
    let logged = display(c.kind, c.logged, lang: lang, unit: unit, weight: weight)
    switch CoachQuickReply.Lang(lang) {
    case .en: return "You said \(said), but the app has \(logged) logged — which one is correct?"
    case .es: return "Dijiste \(said), pero la app tiene registrado \(logged). ¿Cuál es el correcto?"
    case .vi: return "Bạn vừa nói \(said), nhưng app đang ghi \(logged) — số nào mới đúng nhỉ?"
    }
  }

  /// Câu trả lời chép lại chữ của chỉ dẫn hệ thống. KOA-T34: chỉ những cụm GIỐNG CHỈ DẪN —
  /// "quan trọng" / "important" / "instruction" một mình là chữ thường gặp trong câu trả lời đúng.
  public static func leaksInstructions(_ answer: String) -> Bool {
    leaks(CoachQuickReply.fold(answer))
  }

  static let leakPhrases = [
    "kiem tra du lieu", "data check", "chi dan he thong", "theo chi dan", "system instruction", "my instructions",
    "app se hien nut", "the app will show", "nguoi dung vua noi", "the user just said", "the user's message",
    "the user said", "tin nhan cua nguoi dung", "el usuario dijo", "mensaje del usuario", "verificacion de datos",
  ]

  static func leaks(_ folded: String) -> Bool { leakPhrases.contains { folded.contains($0) } }

  /// Bỏ riêng những câu lộ chỉ dẫn, giữ phần còn lại của câu trả lời (KOA-T34: trước đây cả
  /// câu trả lời bị thay bằng câu hỏi dựng sẵn). `nil` khi không còn gì đáng giữ.
  public static func strippingLeaks(_ answer: String) -> String? {
    guard leaksInstructions(answer) else { return answer }
    var kept: [String] = []
    var current = ""
    for idx in answer.indices {
      let ch = answer[idx]
      current.append(ch)
      // Dấu chấm giữa hai chữ số là dấu thập phân, không phải hết câu (Devin #972: "7.5" → "5 hours").
      let prev = current.dropLast().last, nextIsDigit = answer[answer.index(after: idx)...].first?.isNumber == true
      if ".!?\n".contains(ch), !(ch == "." && prev?.isNumber == true && nextIsDigit) {
        if !leaks(CoachQuickReply.fold(current)) { kept.append(current) }
        current = ""
      }
    }
    if !current.isEmpty, !leaks(CoachQuickReply.fold(current)) { kept.append(current) }
    let out = kept.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    return out.filter(\.isLetter).count >= 12 ? out : nil
  }

  /// Người dùng đã chọn số nào trong một câu trả lời tự gõ: số mới / số cũ / chưa rõ.
  public enum Choice: Equatable, Sendable { case stated, logged, unclear }

  public static func choice(_ reply: String, for c: Conflict, unit: Water.Unit = .ml, weight: WeightUnit = .kg) -> Choice {
    let t = " " + CoachQuickReply.fold(reply).replacingOccurrences(of: ",", with: ".") + " "
    // Không số: đọc lời chọn ("số mới", "cái app ghi") — KOA-T34, trước đây là ngõ cụt.
    let wordsStated = statedCues.contains { t.contains(" \($0) ") }
    let wordsLogged = loggedCues.contains { t.contains(" \($0) ") }
    let numbers = regex(#"\d+(?:\.\d+)?"#)
      .map { r in r.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { Range($0.range, in: t).map { Double(t[$0]) ?? .nan } } } ?? []
    func display(_ v: Double) -> Double {
      if c.kind == .water, unit == .oz { return v / Water.mlPerFloz }
      if c.kind == .weight { return Units.jsRound1(weight.convert(v)) }
      return c.kind == .sleep ? v / 60 : c.kind == .water && v >= 1000 ? v / 1000 : v
    }
    let near = { (v: Double, target: Double) in abs(v - target) < 0.26 || abs(v - target * 60) < 10 }
    let saysStated = numbers.contains { near($0, display(c.stated)) || near($0, c.stated) }
    let saysLogged = numbers.contains { near($0, display(c.logged)) || near($0, c.logged) }
    if saysStated != saysLogged { return saysStated ? .stated : .logged }
    // Phủ định ("the app is wrong", "không phải số cũ"): không tự chọn (Devin #972).
    let negated = negations.contains { t.contains(" \($0) ") }
    if numbers.isEmpty, !negated, wordsStated != wordsLogged { return wordsStated ? .stated : .logged }
    return .unclear
  }

  static let statedCues = [
    "so moi", "so toi vua noi", "cai toi vua noi", "toi vua noi", "toi noi dung", "loi toi", "cai moi",
    "the new one", "what i said", "what i just said", "mine", "my number", "i m right", "im right",
    "lo que dije", "el nuevo", "el mio", "mi numero",
  ]
  static let loggedCues = [
    "so cu", "so da ghi", "cai da ghi", "app ghi dung", "app dung", "giu nguyen", "cai cu",
    "the logged one", "app is right", "keep it", "the old one", "what s logged is right", "whats logged is right",
    "lo registrado", "el de la app", "el anterior", "dejalo",
  ]
  static let negations = [
    "khong", "sai", "chua dung", "not", "don t", "dont", "wrong", "isn t", "isnt", "incorrect", "no es", "mal", "incorrecto",
  ]

  // MARK: - Nhận diện

  public static func detect(_ raw: String, hour: Int) -> [Detected] {
    let t = " " + CoachQuickReply.fold(raw).replacingOccurrences(of: ",", with: ".") + " "
    // Mục tiêu / lời khuyên: không phải lời kể.
    if notReport.contains(where: { t.contains(" \($0) ") }) { return [] }
    let question = raw.contains("?") || questionCues.contains(where: { t.contains(" \($0) ") })
    var out: [Detected] = []

    // KOA-T34: câu HỎI về chính con số ("ngủ 7 tiếng có đủ không?", "did I sleep 7 hours?") không
    // phải lời kể. Xét theo vế chứa số — "Tôi ngủ 7 tiếng, vậy có đủ không?" vẫn là lời kể + câu hỏi.
    let clauses = clauses(raw)
    func reported<T>(_ read: (String) -> T?) -> T? {
      for c in clauses {
        let ct = " " + CoachQuickReply.fold(c.text).replacingOccurrences(of: ",", with: ".") + " "
        guard let v = read(ct) else { continue }
        return c.asks || clauseCues.contains(where: { ct.contains(" \($0) ") }) ? nil : v
      }
      return nil
    }
    if let m = reported(sleepMinutes) { out.append(Detected(kind: .sleep, value: m)) }
    if let ml = reported(waterMl) { out.append(Detected(kind: .water, value: ml)) }
    if let kg = reported(weightKg) { out.append(Detected(kind: .weight, value: kg)) }
    // Không có số thì phải là câu kể, không phải câu hỏi.
    if !question, didWorkout(t) { out.append(Detected(kind: .workout, value: workoutMinutes(t))) }
    if !question, didEat(t) { out.append(Detected(kind: .meal, meal: meal(t, hour: hour))) }
    return out
  }

  static let notReport = [
    // "nên" một mình hay là liên từ ("ngủ ít nên mệt") — chỉ chặn khi nó hỏi lời khuyên.
    "co nen", "toi nen", "minh nen", "nen ngu", "nen tap", "nen an", "nen uong", "muc tieu", "can phai", "should", "goal", "target", "need to", "debo", "deberia",
    "meta", "objetivo", "bao nhieu la du", "how much should",
  ]
  /// Vế câu: tách ở `, ;` (theo sau là khoảng trắng — "7,5" giữ nguyên) và `. ! ? xuống dòng`
  /// (không phải dấu thập phân). `asks`: vế kết thúc bằng dấu hỏi.
  static func clauses(_ raw: String) -> [(text: String, asks: Bool)] {
    var out: [(String, Bool)] = []
    var cur = ""
    let chars = Array(raw)
    for (i, ch) in chars.enumerated() {
      let next = i + 1 < chars.count ? chars[i + 1] : " "
      let ends = (",;".contains(ch) && next.isWhitespace) || ("!?\n¿".contains(ch))
        || (ch == "." && !next.isNumber)
      if ends {
        if ch == "¿" { if !cur.isEmpty { out.append((cur, false)) }; cur = ""; continue }
        out.append((cur, ch == "?"))
        cur = ""
      } else {
        cur.append(ch)
      }
    }
    if !cur.trimmingCharacters(in: .whitespaces).isEmpty { out.append((cur, false)) }
    return out
  }
  /// Từ hỏi chắc chắn về con số (không gồm "không" / "gì" — hay là phủ định / liên từ).
  static let clauseCues = [
    "bao nhieu", "co phai", "phai khong", "dung khong", "co du", "du khong", "how much", "how many", "did i",
    "do i", "am i", "is it", "is that", "cuanto", "cuanta", "cuantos", "cuantas", "es suficiente",
  ]
  static let questionCues = [
    "bao nhieu", "the nao", "sao", "khong", "gi", "how", "what", "why", "cuanto", "que", "como", "por que",
  ]

  /// Compiled patterns, built once per pattern (patterns are fixed literals in this file).
  ///
  /// Mẫu đã dịch, giữ lại theo chuỗi mẫu (03/12, soát hiệu năng): Coach chat phân tích câu hỏi trong
  /// `body` — trước đây mỗi phím gõ / mỗi đoạn trả lời đổ về đều dịch lại mọi mẫu. `NSRegularExpression`
  /// bất biến, dùng chung nhiều luồng được.
  private static let compiled = KoaMemo<String, Compiled>(capacity: 128)
  private struct Compiled: @unchecked Sendable { let re: NSRegularExpression? }

  static func regex(_ pattern: String) -> NSRegularExpression? {
    compiled.value(pattern) { Compiled(re: try? NSRegularExpression(pattern: pattern)) }.re
  }

  static func first(_ t: String, _ pattern: String) -> [String]? {
    guard let r = regex(pattern),
      let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t))
    else { return nil }
    return (0..<m.numberOfRanges).map { i in
      Range(m.range(at: i), in: t).map { String(t[$0]) } ?? ""
    }
  }

  static func has(_ t: String, _ words: [String]) -> Bool { words.contains { t.contains(" \($0) ") } }

  static func sleepMinutes(_ t: String) -> Double? {
    guard has(t, ["ngu", "slept", "sleep", "dormi", "dormido", "dorm"]) else { return nil }
    guard let g = first(t, #"(\d+(?:\.\d+)?)\s*(tieng|gio|h|hours?|hrs?|horas?)\b(\s*ruoi)?(?:\s*(\d+)\s*(?:phut|p|min|mins|minutes|minutos))?"#),
      let h = Double(g[1])
    else {
      // Chỉ phút ("ngủ 450 phút") — KOA-T34.
      guard let g = first(t, #"(\d+)\s*(?:phut|p|min|mins|minutes|minutos)\b"#), let m = Double(g[1]) else { return nil }
      return (60...16 * 60).contains(m) ? m : nil
    }
    var minutes = h * 60
    if !g[3].isEmpty { minutes += 30 }
    if let extra = Double(g[4]) { minutes += extra }
    return (60...16 * 60).contains(minutes) ? minutes : nil
  }

  static func waterMl(_ t: String) -> Double? {
    guard has(t, ["uong", "drank", "drink", "bebi", "tome"]) else { return nil }
    guard let g = first(t, #"(\d+(?:\.\d+)?)\s*(ml|l|lit|liter|litre|liters|litres|litros?|coc|ly|glass|glasses|vasos?|oz|fl oz|ounces?|onzas?)\b"#),
      let n = Double(g[1])
    else { return nil }
    let ml: Double
    switch g[2] {
    case "ml": ml = n
    case "coc", "ly", "glass", "glasses", "vaso", "vasos": ml = n * 250
    case "oz", "fl oz", "ounce", "ounces", "onza", "onzas": ml = n * Water.mlPerFloz
    default: ml = n * 1000
    }
    return (100...6000).contains(ml) ? ml : nil
  }

  static func weightKg(_ t: String) -> Double? {
    guard has(t, ["nang", "can", "weigh", "weighed", "weight", "peso", "pese"]) else { return nil }
    guard let g = first(t, #"(\d+(?:\.\d+)?)\s*(kg|ky|ki|kilo|kilos|kilograms?|lb|lbs|pounds?|libras?)\b"#),
      let n = Double(g[1])
    else { return nil }
    // Pound → kg (KOA-T34): tài khoản lb nói "I weigh 150 lb".
    let kg = ["lb", "lbs", "pound", "pounds", "libra", "libras"].contains(g[2]) ? WeightUnit.lbs.toKg(n) : n
    return (25...300).contains(kg) ? kg : nil
  }

  static let workoutWords = [
    "tap", "tap gym", "workout", "worked out", "trained", "gym", "entrene", "entreno", "chay bo", "ran", "corri",
    "squat", "deadlift",
  ]
  static let doneMarkers = [
    "da", "vua", "xong", "roi", "hom nay", "sang nay", "trua nay", "chieu nay", "toi nay", "toi qua", "just", "today", "this morning",
    "finished", "hoy", "ya", "acabo de", "esta manana",
  ]

  static func didWorkout(_ t: String) -> Bool { has(t, workoutWords) && has(t, doneMarkers) }

  static func workoutMinutes(_ t: String) -> Double? {
    guard let g = first(t, #"(\d+)\s*(phut|p|min|mins|minutes|minutos)\b"#), let m = Double(g[1]) else {
      if let g = first(t, #"(\d+(?:\.\d+)?)\s*(tieng|gio|h|hours?|horas?)\b"#), let h = Double(g[1]) {
        return (0.25...5).contains(h) ? h * 60 : nil
      }
      return nil
    }
    return (5...300).contains(m) ? m : nil
  }

  static func didEat(_ t: String) -> Bool {
    // "had" chỉ tính khi đi với một bữa ("had salad for dinner").
    let meals = ["for lunch", "for dinner", "for breakfast"]
    return (has(t, ["an", "ate", "eaten", "comi", "desayune", "almorce", "cene"]) && has(t, doneMarkers + meals))
      || (has(t, ["had"]) && has(t, meals))
  }

  static func meal(_ t: String, hour: Int) -> String {
    if has(t, ["sang", "an sang", "breakfast", "desayune", "desayuno"]) { return "breakfast" }
    if has(t, ["trua", "lunch", "almorce", "almuerzo"]) { return "lunch" }
    // "tối" bỏ dấu trùng "tôi" — chỉ nhận theo cụm.
    if has(t, ["bua toi", "an toi", "toi nay", "dinner", "cene", "cena"]) { return "dinner" }
    switch hour {
    case 4..<11: return "breakfast"
    case 11..<15: return "lunch"
    case 15..<17: return "snack"
    default: return "dinner"
    }
  }
}
