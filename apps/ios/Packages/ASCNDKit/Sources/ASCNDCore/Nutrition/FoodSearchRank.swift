import Foundation

// Tìm món khi ghi bữa — cùng cách với tìm bài tập (`ExerciseSearch`, Kiệt 15/11 + 29/11), 03/12 #527.
//
// Trước đây ô tìm của màn ghi bữa chỉ hỏi server `ilike %chữ%`: mất mạng là không ra gì, "pho bo"
// không ra "Phở bò" nếu món chưa có chữ tìm, gõ sai một chữ ("chiken") là trống, và kết quả xếp theo
// tên (ABC) chứ không theo độ khớp. Ở đây:
// 1. chuẩn hoá: bỏ dấu (đ → d), chữ thường, bỏ dấu câu, bỏ từ nối (và / với / with / de / con…),
//    số nhiều về số ít (eggs → egg, huevos → huevo);
// 2. tên cả ba thứ tiếng đều tìm được ("trứng", "egg", "huevo" cùng ra một món);
// 3. GIỮ nghĩa của dấu khi người dùng gõ dấu: "bò" xếp "Phở bò" trên "Bơ" (bỏ dấu cùng là "bo"),
//    gõ không dấu "bo" thì hai món ngang nhau;
// 4. mỗi từ gõ khớp một từ của món: đúng, đầu từ, hoặc sai chính tả theo độ dài từ (như bài tập:
//    < 4 chữ phải đúng — "ga", "bo", "com" ngắn, sai một chữ là món khác);
// 5. gõ Telex mà không bật bộ gõ ("phowr bof", "trungws") vẫn ra;
// 6. điểm = độ khớp + cụm liền + tên gọn + thói quen (món đã ăn, yêu thích, món đã chọn sau khi
//    tìm chữ này — `FoodSearchMemory`);
// 7. không ra gì thì sửa chính tả ("Có phải bạn muốn…") theo từ điển là chính tên các món.

extension FoodSearch {
  /// One searchable food: what to add to the meal plus every name it can be found by.
  ///
  /// Một món tìm được: món để thêm + mọi tên của nó (tên hiện trước, rồi tên các thứ tiếng khác).
  public struct Candidate: Sendable, Hashable {
    /// Nguồn của món — để gộp trùng và để món riêng của người dùng nhích lên.
    public enum Kind: Int, Sendable, Hashable {
      /// Món riêng của người dùng (`food_items.user_id` = mình).
      case own
      /// Database trong app (`FoodDatabase`).
      case database
      /// Hàng thư viện chung từ server không có trong database của app.
      case server
      /// Món đã ăn gần đây (không có trong các nguồn trên — vd. món nhập tay).
      case recent
    }

    public var food: MealLog.Food
    public let names: [String]
    public let kind: Kind

    public init(food: MealLog.Food, names: [String] = [], kind: Kind) {
      self.food = food
      var all = [food.name]
      for n in names where !n.trimmingCharacters(in: .whitespaces).isEmpty && !all.contains(n) { all.append(n) }
      self.names = all
      self.kind = kind
    }
  }

  /// Khoá so tên: bỏ dấu, chữ thường, gộp khoảng trắng — "Phở  Bò" = "pho bo".
  public static func nameKey(_ name: String) -> String {
    CoachQuickReply.fold(name).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// Một món đã chuẩn hoá sẵn để chấm nhanh mỗi lần gõ.
  struct Prepared: Sendable {
    var candidate: Candidate
    /// Từ đã bỏ dấu của mọi tên (không trùng, giữ thứ tự).
    let tokens: [String]
    /// Từ còn dấu (chỉ từ có dấu) — để "bò" thắng "bơ".
    let accented: Set<String>
    /// Mỗi tên một dòng từ đã chuẩn hoá — để so cụm liền.
    let lines: [String]
    /// Số từ của tên đang hiện — để tên gọn thắng tên dài. (Không lấy tên ngắn nhất của mọi thứ tiếng:
    /// "Balut" một từ làm "Trứng vịt lộn" thắng "Trứng vịt" khi tìm "trứng".)
    let shortest: Int
    /// Thương hiệu (món riêng).
    let brand: [String]
    /// `nameKey` của mọi tên — khoá gộp trùng / thói quen.
    let keys: [String]

    init(_ c: Candidate) {
      candidate = c
      var toks: [String] = []
      var acc = Set<String>()
      var lines: [String] = []
      var shortest = Int.max
      for n in c.names {
        let t = FoodText.tokens(n)
        guard !t.isEmpty else { continue }
        for w in t where !toks.contains(w.folded) { toks.append(w.folded) }
        for w in t { if let a = w.accented { acc.insert(a) } }
        lines.append(t.map(\.folded).joined(separator: " "))
        if shortest == .max { shortest = t.count }
      }
      tokens = toks
      accented = acc
      self.lines = lines
      self.shortest = shortest == .max ? 1 : shortest
      brand = FoodText.tokens(c.food.brand ?? "").map(\.folded)
      keys = c.names.map(FoodSearch.nameKey)
    }
  }

  /// Danh sách món đã chuẩn hoá — dựng MỘT lần (database + món của người dùng), mỗi lần gõ chỉ chấm.
  public struct Index: Sendable {
    var entries: [Prepared] {
      didSet { vocab = Set(entries.flatMap(\.tokens)) }
    }
    /// Every word of every food name (folded). A typed word that is itself a real word here is never
    /// treated as a typo of another word — "banh" stays "bánh", not "canh" (Kiệt 20/12).
    ///
    /// Mọi từ của mọi tên món (bỏ dấu): từ gõ CÓ trong đây thì không coi là gõ sai của từ khác.
    private(set) var vocab: Set<String> = []

    public init(_ candidates: [Candidate]) {
      var list: [Prepared] = []
      var seen = Set<String>()
      for c in candidates {
        let key = FoodSearch.nameKey(c.food.name)
        guard !key.isEmpty, seen.insert(key).inserted else { continue }
        list.append(Prepared(c))
      }
      entries = list
      vocab = Set(list.flatMap(\.tokens))
    }

    public var count: Int { entries.count }

    /// Gộp thêm món (từ server, món gần đây): món đã có (trùng một tên bất kỳ) thì
    /// - hàng server có id thay món của database (ghi bữa giữ được `food_item_id`), giữ tên ba thứ tiếng;
    /// - món riêng của người dùng thay mọi nguồn khác cùng tên;
    /// - còn lại bỏ. Món chưa có thì thêm vào cuối.
    public func merging(_ more: [Candidate]) -> Index {
      var out = self
      var at: [String: Int] = [:]
      for (i, e) in out.entries.enumerated() { for k in e.keys where at[k] == nil { at[k] = i } }
      for c in more {
        let keys = c.names.map(FoodSearch.nameKey).filter { !$0.isEmpty }
        guard !keys.isEmpty else { continue }
        if let i = keys.lazy.compactMap({ at[$0] }).first {
          let old = out.entries[i].candidate
          if c.kind == .own, old.kind != .own {
            out.entries[i] = Prepared(Candidate(food: c.food, names: c.names + old.names, kind: .own))
          } else if c.kind == .server, old.kind == .database, old.food.foodItemId == nil {
            var kept = old
            kept.food = MealLog.Food(
              id: c.food.id, foodItemId: c.food.foodItemId, name: old.food.name, brand: c.food.brand, kcal: c.food.kcal,
              protein: c.food.protein, carbs: c.food.carbs, fat: c.food.fat, fiber: c.food.fiber,
              portion: old.food.portion ?? c.food.portion, isEstimate: c.food.isEstimate)
            out.entries[i].candidate = kept
          }
          continue
        }
        let p = Prepared(c)
        out.entries.append(p)
        for k in p.keys where at[k] == nil { at[k] = out.entries.count - 1 }
      }
      return out
    }
  }

  /// Thói quen của người dùng cho việc xếp hạng; khoá là `nameKey` của tên món.
  public struct Habits: Sendable, Hashable {
    /// Số lần đã ăn mỗi món (từ món gần đây).
    public var eaten: [String: Int]
    /// Món có sao.
    public var favorites: Set<String>
    /// Số lần đã chọn mỗi món sau khi tìm chữ đang gõ (`FoodSearchMemory.picks`).
    public var picks: [String: Int]

    public init(eaten: [String: Int] = [:], favorites: Set<String> = [], picks: [String: Int] = [:]) {
      self.eaten = eaten
      self.favorites = favorites
      self.picks = picks
    }
  }

  /// Đếm số lần ăn theo `nameKey` từ hàng `meal_entry_items` gần đây (`food_name`).
  public static func eatenCounts(_ rows: [JSONValue]) -> [String: Int] {
    var out: [String: Int] = [:]
    for r in rows {
      guard let n = r["food_name"]?.stringValue else { continue }
      let k = nameKey(n)
      if !k.isEmpty { out[k, default: 0] += 1 }
    }
    return out
  }

  /// Một từ gõ khớp các từ của món: 1 đúng, 0,85 đầu từ, 0,7 sai chính tả, 0,6 gõ dở sai chính tả.
  /// Người dùng gõ có dấu mà món chỉ trùng khi bỏ dấu ("bò" với "Bơ"): 0,75 / 0,65.
  static func tokenScore(
    _ q: FoodText.Word, _ tokens: [String], accented: Set<String>, last: Bool, realWord: Bool = false
  ) -> Double {
    var best = 0.0
    // Từ gõ là từ có thật trong danh sách món → không đoán gõ sai (chỉ đúng / đầu từ).
    let budget = realWord ? 0 : ExerciseText.typoBudget(q.folded.count)
    for t in tokens {
      if t == q.folded {
        guard let a = q.accented else { return 1 }
        if accented.contains(a) { return 1 }
        best = max(best, 0.75)
      } else if t.hasPrefix(q.folded) {
        if let a = q.accented, !accented.contains(where: { $0.hasPrefix(a) }) {
          best = max(best, 0.65)
        } else {
          best = max(best, 0.85)
        }
      } else if budget > 0, best < 0.7 {
        if abs(t.count - q.folded.count) <= budget, ExerciseText.editDistance(q.folded, t) <= budget {
          best = 0.7
        } else if last, t.count > q.folded.count,
          ExerciseText.editDistance(q.folded, String(t.prefix(q.folded.count))) <= 1
        {
          best = max(best, 0.6)
        }
      }
    }
    return best
  }

  /// Điểm của một món; `nil` = không khớp. Cùng cấu trúc với `ExerciseSearch.score`:
  /// - độ khớp (0…1): trung bình từng từ gõ, MỌI từ phải khớp (thương hiệu × 0,85);
  /// - cụm liền: một tên bắt đầu bằng cụm gõ +0,35, chứa cụm gõ +0,2;
  /// - gọn: từ gõ / từ của tên ngắn nhất × 0,25 — "Trứng gà luộc" trước "Bánh mì trứng gà ốp la";
  /// - món riêng +0,1; đã ăn tới +0,3; yêu thích +0,8; đã chọn sau khi tìm chữ này tới +1,2 — thói
  ///   quen thắng độ khớp hình thức, nhưng không kéo món không khớp vào kết quả.
  static func score(_ e: Prepared, query: [FoodText.Word], habits: Habits, vocab: Set<String> = []) -> Double? {
    guard !query.isEmpty else { return nil }
    var sum = 0.0
    for (i, q) in query.enumerated() {
      let last = i == query.count - 1
      var s = tokenScore(q, e.tokens, accented: e.accented, last: last, realWord: vocab.contains(q.folded))
      if s == 0, !e.brand.isEmpty { s = tokenScore(q, e.brand, accented: [], last: last) * 0.85 }
      guard s > 0 else { return nil }
      sum += s
    }
    var score = sum / Double(query.count)
    let phrase = query.map(\.folded).joined(separator: " ")
    if e.lines.contains(where: { $0.hasPrefix(phrase) }) {
      score += 0.35
    } else if e.lines.contains(where: { (" " + $0).contains(" " + phrase) }) {
      score += 0.2
    }
    score += 0.25 * min(1, Double(query.count) / Double(max(e.shortest, 1)))
    if e.candidate.kind == .own { score += 0.1 }
    let eaten = e.keys.map { habits.eaten[$0] ?? 0 }.max() ?? 0
    if eaten > 0 { score += min(0.3, 0.1 * log2(Double(eaten) + 1)) }
    if e.keys.contains(where: habits.favorites.contains) { score += 0.8 }
    let picked = e.keys.map { habits.picks[$0] ?? 0 }.max() ?? 0
    if picked > 0 { score += min(1.2, 0.6 * log2(Double(picked) + 1)) }
    return score
  }

  /// Lọc + xếp theo điểm, tối đa `limit` món. Chữ gõ không có từ nào mang nghĩa → rỗng.
  /// Cùng điểm giữ thứ tự của danh sách (món riêng / database trước).
  public static func rank(_ index: Index, query: String, habits: Habits = Habits(), limit: Int = rankLimit)
    -> [MealLog.Food]
  {
    let variants = FoodText.variants(query)
    guard let first = variants.first else { return [] }
    let raw = nameKey(query)
    return index.entries.enumerated()
      .compactMap { i, e -> (s: Double, i: Int, f: MealLog.Food)? in
        var best: Double?
        for (n, v) in variants.enumerated() {
          // Bản gỡ Telex là đoán: thua bản gõ thẳng một chút khi cùng khớp.
          guard let s = score(e, query: v, habits: habits, vocab: index.vocab).map({ n == 0 ? $0 : $0 * 0.95 }) else { continue }
          best = max(best ?? s, s)
        }
        if let best { return (best, i, e.candidate.food) }
        // Lưới an toàn: chữ thô (bỏ dấu) vẫn nằm trong tên ("7up", "3/4") thì không mất món.
        guard !first.isEmpty, raw.count >= MealLog.searchMinLength, e.keys.contains(where: { $0.contains(raw) })
        else { return nil }
        return (0.3, i, e.candidate.food)
      }
      .sorted { $0.s != $1.s ? $0.s > $1.s : $0.i < $1.i }
      .prefix(limit)
      .map(\.f)
  }

  /// Near matches when no food matches every typed word (YouTube-style "close enough" results):
  /// a food qualifies when it matches one of two words, or at least 60% of three or more, scored by how many
  /// words match, plus the same brevity and habit bonuses as `score`.
  ///
  /// Kết quả gần giống (Kiệt 20/12, "tìm kiếm thông minh như YouTube"): không món nào khớp ĐỦ mọi
  /// từ gõ thì vẫn hiện món khớp được phần lớn số từ — "banh can tom" ra "Bánh canh cua"
  /// thay vì trống hay bị sửa chính tả thành món canh. Chỉ dùng khi gõ từ hai từ trở lên.
  public static func rankPartial(_ index: Index, query: String, habits: Habits = Habits(), limit: Int = rankLimit)
    -> [MealLog.Food]
  {
    let words = FoodText.tokens(query)
    guard words.count >= 2 else { return [] }
    // Hai từ: một từ khớp là đủ; từ ba từ: ít nhất 60% số từ (3 từ → 2, 4–5 từ → 3).
    let need = words.count == 2 ? 1 : Int((Double(words.count) * 0.6).rounded(.up))
    return index.entries.enumerated()
      .compactMap { i, e -> (s: Double, i: Int, f: MealLog.Food)? in
        var sum = 0.0
        var matched = 0
        for (n, q) in words.enumerated() {
          let s = tokenScore(q, e.tokens, accented: e.accented, last: n == words.count - 1)
          // Gần giống chỉ tính từ khớp ĐÚNG hoặc ĐẦU TỪ (từ gõ ≥ 3 chữ) — sai chính tả ở đây kéo vào
          // món chẳng liên quan ("khong" ≈ "phong", "co" = đầu "cơm").
          if s >= 0.85 || (s >= 0.65 && q.folded.count >= 3 && e.tokens.contains { $0.hasPrefix(q.folded) }) {
            matched += 1
            sum += s
          }
        }
        guard matched >= need else { return nil }
        var score = sum / Double(words.count)
        // Khớp từ ĐẦU tên ("banh …" với "Bánh canh cua") hơn khớp giữa tên.
        if let first = words.first, e.lines.contains(where: { $0.hasPrefix(first.folded) }) { score += 0.15 }
        score += 0.25 * min(1, Double(matched) / Double(max(e.shortest, 1)))
        if e.keys.contains(where: habits.favorites.contains) { score += 0.4 }
        let picked = e.keys.map { habits.picks[$0] ?? 0 }.max() ?? 0
        if picked > 0 { score += min(0.6, 0.3 * log2(Double(picked) + 1)) }
        return (score, i, e.candidate.food)
      }
      .sorted { $0.s != $1.s ? $0.s > $1.s : $0.i < $1.i }
      .prefix(limit)
      .map(\.f)
  }

  /// Search-as-you-type completions (YouTube-style suggestion chips): food names that START with
  /// what was typed, cut to the typed words plus one more ("banh" → "bánh mì", "bánh cuốn"…), most
  /// common first. Tapping one replaces the query. Empty when nothing would narrow the search.
  ///
  /// Gợi ý khi gõ (chip như YouTube): tên món BẮT ĐẦU bằng chữ đang gõ, cắt tới số từ đã gõ + 1
  /// ("banh" → "bánh mì", "bánh canh"…), cụm nhiều món / món hay ăn lên trước. Chạm là tìm cụm ấy.
  public static func completions(_ index: Index, query: String, habits: Habits = Habits(), limit: Int = 6) -> [String] {
    let typed = nameKey(query).split(separator: " ").map(String.init)
    guard let lastTyped = typed.last, !lastTyped.isEmpty else { return [] }
    var weight: [String: Double] = [:]
    var display: [String: String] = [:]
    for e in index.entries {
      let words = e.candidate.food.name.lowercased()
        .split { !($0.isLetter || $0.isNumber) }.map(String.init)
      guard words.count > typed.count - 1 else { continue }
      let folded = words.map(CoachQuickReply.fold)
      guard zip(folded, typed.dropLast()).allSatisfy({ $0 == $1 }),
        folded[typed.count - 1].hasPrefix(lastTyped)
      else { continue }
      // Từ cuối gõ dở → gợi ý hoàn tất từ ấy; gõ đủ từ → gợi ý thêm một từ.
      let take = folded[typed.count - 1] == lastTyped ? typed.count + 1 : typed.count
      guard words.count >= take else { continue }
      let phrase = words.prefix(take).joined(separator: " ")
      let key = nameKey(phrase)
      guard key != typed.joined(separator: " ") else { continue }
      let eaten = e.keys.map { habits.eaten[$0] ?? 0 }.max() ?? 0
      weight[key, default: 0] += 1 + Double(eaten) + (e.keys.contains(where: habits.favorites.contains) ? 2 : 0)
      if display[key] == nil { display[key] = phrase }
    }
    return weight.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
      .prefix(limit)
      .compactMap { display[$0.key] }
  }

  /// Số kết quả tối đa mỗi lần tìm — một màn cuộn, không phải cả database.
  public static let rankLimit = 30

  /// "Có phải bạn muốn…": chữ gõ đã sửa từng từ theo từ điển là tên các món, hoặc `nil` khi không
  /// sửa được gì. Ngân sách lỗi như bài tập (`ExerciseSearch.correctionBudget`): 3 chữ được 1 lỗi.
  public static func correction(_ query: String, in index: Index) -> String? {
    let words = FoodText.tokens(query).map(\.folded)
    guard !words.isEmpty else { return nil }
    var vocab: [String: Double] = [:]
    for e in index.entries { for t in e.tokens { vocab[t, default: 0] += 1 } }
    var changed = false
    var out: [String] = []
    for (i, w) in words.enumerated() {
      let last = i == words.count - 1
      if vocab[w] != nil || (last && vocab.keys.contains { $0.hasPrefix(w) }) {
        out.append(w)
        continue
      }
      let budget = ExerciseSearch.correctionBudget(w.count)
      var best: (d: Int, weight: Double, word: String)?
      if budget > 0 {
        for (t, weight) in vocab where abs(t.count - w.count) <= budget {
          let d = ExerciseText.editDistance(w, t)
          guard d <= budget else { continue }
          if best == nil || d < best!.d || (d == best!.d && (weight > best!.weight || (weight == best!.weight && t < best!.word))) {
            best = (d, weight, t)
          }
        }
      }
      if let best {
        out.append(best.word)
        changed = true
      } else {
        out.append(w)
      }
    }
    return changed ? out.joined(separator: " ") : nil
  }
}

/// Normalises food names and queries into words — folded (no diacritics) plus the accented original.
///
/// Chuẩn hoá tên món / chữ gõ thành từ: bản bỏ dấu + bản còn dấu (nếu có dấu).
public enum FoodText {
  public struct Word: Sendable, Hashable {
    public let folded: String
    /// Chữ thường còn dấu; `nil` khi từ không có dấu.
    public let accented: String?
  }

  /// Từ nối (đã bỏ dấu) của ba thứ tiếng — không mang nghĩa món.
  static let stopWords: Set<String> = ["va", "voi", "with", "and", "or", "of", "the", "an", "de", "con", "y"]

  /// Viết tắt / cách viết khác → từ chuẩn (sau khi bỏ dấu).
  static let aliases: [String: [String]] = [
    "bm": ["banh", "mi"], "yoghurt": ["yogurt"], "yoghurts": ["yogurt"], "donut": ["doughnut"], "donuts": ["doughnut"],
    "ketchup": ["catsup"], "veggie": ["vegetable"], "veggies": ["vegetable"],
  ]

  /// Tên / chữ gõ → các từ, giữ thứ tự, không trùng.
  public static func tokens(_ s: String) -> [Word] {
    let lower = s.lowercased()
    let words = lower.split { !($0.isLetter || $0.isNumber) }.map(String.init)
    var out: [Word] = []
    for w in words {
      let f = CoachQuickReply.fold(w)
      let accented = f == w ? nil : w
      for x in aliases[f] ?? [ExerciseText.singular(f)] where !stopWords.contains(x) && !out.contains(where: { $0.folded == x }) {
        out.append(Word(folded: x, accented: aliases[f] == nil ? accented : nil))
      }
    }
    return out
  }

  /// Các cách đọc chữ gõ: chữ thẳng; chữ gõ Telex mà chưa bật bộ gõ ("phowr bof" → "pho bo");
  /// chữ tiếng Anh bị bộ gõ Telex đổi ("chícken" → "chicksen" — như bài tập). Bỏ bản trùng / rỗng.
  static func variants(_ query: String) -> [[Word]] {
    var out: [[Word]] = []
    func add(_ w: [Word]) { if !w.isEmpty, !out.contains(w) { out.append(w) } }
    add(tokens(query))
    add(tokens(rawTelex(query)))
    add(tokens(ExerciseText.untelex(query)))
    return out
  }

  /// Gõ Telex khi bàn phím chưa bật bộ gõ: "phowr" → "pho", "bof" → "bo", "ddaauf" → "dau",
  /// "trungws" → "trung". Chỉ bỏ chữ dấu thanh ở CUỐI từ khi trước nó là nguyên âm / phụ âm cuối hợp lệ
  /// của tiếng Việt — đủ cho tên món, không cố giải mọi luật Telex.
  static func rawTelex(_ s: String) -> String {
    let vowels = Set("aeiouy")
    let finals = ["ch", "nh", "ng", "c", "m", "n", "p", "t"]
    return s.lowercased().split(separator: " ", omittingEmptySubsequences: true).map { part -> String in
      var w = String(part)
      guard w.allSatisfy({ $0.isASCII && $0.isLetter }), w.count >= 2 else { return w }
      if let last = w.last, "sfrxj".contains(last) {
        let stem = String(w.dropLast())
        let base = stem.replacingOccurrences(of: "w", with: "")
        if let end = base.last, vowels.contains(end) || finals.contains(where: { base.hasSuffix($0) }),
          base.contains(where: vowels.contains)
        {
          w = stem
        }
      }
      for (from, to) in [("dd", "d"), ("aa", "a"), ("aw", "a"), ("ee", "e"), ("oo", "o"), ("ow", "o"), ("uw", "u")] {
        w = w.replacingOccurrences(of: from, with: to)
      }
      // Tiếng Việt không có chữ "w": "w" còn lại là dấu móc gõ sau ("trungw" = "trưng").
      return w.contains(where: vowels.contains) ? w.replacingOccurrences(of: "w", with: "") : w
    }.joined(separator: " ")
  }
}
