public import Foundation
public import Observation

// Tìm kiếm học theo người dùng + sửa chính tả (Kiệt 29/11: "ưu tiên thói quen của người dùng,
// các bài nổi bật… viết sai thì bài họ cần tìm vẫn hiện ra như cách YouTube hay Instagram").
//
// Hai phần, cùng cách các bộ máy tìm kiếm lớn làm:
// 1. **Bộ nhớ tìm kiếm** (`ExerciseSearchMemory`) — như lịch sử tìm của YouTube / Instagram:
//    các lần tìm gần đây (gợi ý khi chạm vào ô trống), và bài người dùng CHỌN sau mỗi lần
//    tìm. Lần sau gõ lại chữ ấy (hay đầu của nó), bài đã chọn lên đầu — tín hiệu "nhấp"
//    mà Instagram gọi là dự đoán thứ bạn thấy giá trị nhất. Chỉ lưu trên máy, theo tài khoản.
// 2. **Sửa chính tả** (`ExerciseSearch.correction`) — kiểu SymSpell / "Có phải bạn muốn":
//    khi chữ gõ không ra bài nào, so từng từ với từ điển là chính các từ trong thư viện, ngân
//    sách lỗi rộng hơn bộ tìm thường một bậc, chọn từ gần nhất rồi phổ biến nhất. Màn hình
//    tự tìm theo chữ đã sửa và nói rõ "Đang hiện kết quả cho …".

/// Nơi giữ bộ nhớ tìm kiếm của một tài khoản (app: UserDefaults). Dữ liệu là JSON.
public protocol ExerciseSearchMemoryStore: Sendable {
  func load(userId: String) -> Data?
  func save(userId: String, _ data: Data)
}

/// Lịch sử tìm + lựa chọn sau tìm của một tài khoản.
@MainActor @Observable
public final class ExerciseSearchMemory {
  /// Số lần tìm gần đây giữ lại (YouTube hiện ~8–10 dòng gợi ý).
  public static let recentLimit = 8
  /// Số chữ tìm nhớ lựa chọn — đủ cho thói quen, không phình mãi.
  public static let pickQueryLimit = 60

  struct Snapshot: Codable, Equatable {
    var recent: [String] = []
    /// Khoá chữ tìm (`queryKey`) → khoá bài (`PersonalRecords.exerciseKey`) → số lần chọn.
    var picks: [String: [String: Int]] = [:]
    /// Thứ tự dùng gần nhất của các khoá trong `picks` (mới trước) — để bỏ cái cũ nhất.
    var pickOrder: [String] = []
  }

  public let userId: String
  /// Chữ tìm gần đây, mới trước, đúng như người dùng gõ (đã cắt khoảng trắng).
  public private(set) var recent: [String]
  @ObservationIgnored private var snapshot: Snapshot
  @ObservationIgnored private let store: any ExerciseSearchMemoryStore

  public init(userId: String, store: any ExerciseSearchMemoryStore) {
    self.userId = userId.lowercased()
    self.store = store
    let loaded = store.load(userId: userId.lowercased()).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    snapshot = loaded ?? Snapshot()
    recent = snapshot.recent
  }

  /// Khoá so sánh của một chữ tìm: token đã chuẩn hoá ("Squát " = "squat", "DB curl" =
  /// "dumbbell curl"). Rỗng khi chữ không có từ nào mang nghĩa.
  public static func queryKey(_ query: String) -> String {
    ExerciseText.tokens(query).joined(separator: " ")
  }

  /// Ghi một lần tìm (bấm Tìm trên bàn phím, hay chọn một kết quả). Trùng khoá thì đưa lên đầu
  /// và giữ cách viết mới nhất.
  public func recordSearch(_ query: String) {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = Self.queryKey(text)
    guard !key.isEmpty else { return }
    var list = snapshot.recent.filter { Self.queryKey($0) != key }
    list.insert(text, at: 0)
    snapshot.recent = Array(list.prefix(Self.recentLimit))
    persist()
  }

  /// Ghi: sau khi tìm `query`, người dùng chọn bài `exerciseName`.
  public func recordPick(query: String, exerciseName: String) {
    let key = Self.queryKey(query)
    guard !key.isEmpty else { return }
    recordSearch(query)
    let ex = PersonalRecords.exerciseKey(exerciseName)
    snapshot.picks[key, default: [:]][ex, default: 0] += 1
    snapshot.pickOrder.removeAll { $0 == key }
    snapshot.pickOrder.insert(key, at: 0)
    for old in snapshot.pickOrder.dropFirst(Self.pickQueryLimit) { snapshot.picks[old] = nil }
    snapshot.pickOrder = Array(snapshot.pickOrder.prefix(Self.pickQueryLimit))
    persist()
  }

  public func removeRecent(_ query: String) {
    let key = Self.queryKey(query)
    snapshot.recent.removeAll { Self.queryKey($0) == key }
    persist()
  }

  /// Xoá lịch sử tìm (cả lựa chọn đã học) — người dùng làm chủ dữ liệu của mình.
  public func clear() {
    snapshot = Snapshot()
    persist()
  }

  /// Bài đã chọn cho chữ đang gõ: số lần chọn theo khoá bài. Gộp mọi chữ tìm cũ mà chữ đang gõ
  /// là ĐẦU của nó (đang gõ "squ" → nhớ lần tìm "squat"), và chữ cũ là đầu của chữ đang gõ
  /// ("bench" → "bench press") — gõ dở hay gõ dài hơn đều được nhắc.
  public func picks(for query: String) -> [String: Int] {
    let key = Self.queryKey(query)
    guard !key.isEmpty else { return [:] }
    var out: [String: Int] = [:]
    for (k, m) in snapshot.picks where k.hasPrefix(key) || key.hasPrefix(k) {
      for (ex, n) in m { out[ex, default: 0] += n }
    }
    return out
  }

  private func persist() {
    recent = snapshot.recent
    if let data = try? JSONEncoder().encode(snapshot) { store.save(userId: userId, data) }
  }
}

extension ExerciseSearch {
  /// Từ điển của bộ sửa chính tả: từ (đã chuẩn hoá) → trọng số (số bài có từ ấy + độ phổ biến).
  /// Hai từ liền nhau trong tên cũng thành một mục viết dính ("benchpress" → "bench press").
  static func vocabulary(_ list: [LibraryExercise]) -> [String: (display: String, weight: Double)] {
    var out: [String: (display: String, weight: Double)] = [:]
    for e in list {
      let p = Entry(e).primary
      let w = 1 + 2 * popularity(of: e)
      for t in p { out[t, default: (t, 0)].weight += w }
      for i in p.indices.dropLast() {
        let glued = p[i] + p[i + 1]
        out[glued, default: (p[i] + " " + p[i + 1], 0)].weight += w
      }
    }
    return out
  }

  /// Ngân sách lỗi của bộ sửa: rộng hơn bộ tìm một bậc (từ 3 chữ được 1 lỗi, 6 chữ 2 lỗi,
  /// 10 chữ 3 lỗi) — chỉ chạy khi chữ gõ không ra bài nào, nên nới được mà không làm nhiễu
  /// kết quả thường.
  static func correctionBudget(_ length: Int) -> Int { length < 3 ? 0 : length < 6 ? 1 : length < 10 ? 2 : 3 }

  /// "Có phải bạn muốn…": chữ gõ đã sửa từng từ theo từ điển của thư viện, hoặc `nil` khi không
  /// sửa được gì (mọi từ đã có trong thư viện, hay không từ nào đủ gần).
  public static func correction(_ query: String, in list: [LibraryExercise]) -> String? {
    let words = ExerciseText.tokens(query)
    guard !words.isEmpty else { return nil }
    let vocab = vocabulary(list)
    var changed = false
    var out: [String] = []
    for (i, w) in words.enumerated() {
      let last = i == words.count - 1
      if vocab[w] != nil || (last && vocab.keys.contains { $0.hasPrefix(w) }) {
        out.append(vocab[w]?.display ?? w)
        continue
      }
      let budget = correctionBudget(w.count)
      guard budget > 0 else {
        out.append(w)
        continue
      }
      var best: (d: Int, weight: Double, display: String)?
      for (t, v) in vocab where abs(t.count - w.count) <= budget {
        let d = ExerciseText.editDistance(w, t)
        guard d <= budget else { continue }
        if best == nil || d < best!.d || (d == best!.d && v.weight > best!.weight) {
          best = (d, v.weight, v.display)
        }
      }
      // Lớp cuối — gõ thiếu nhiều chữ ("delif" cho deadlift, bàn phím Telex nuốt "dd" của
      // "dedlif" thành "đ"): các chữ gõ nằm ĐÚNG THỨ TỰ trong từ, cùng chữ đầu, phủ ≥ 55% độ
      // dài từ. Như tìm mờ kiểu fzf / Sublime; chỉ dùng khi lỗi chính tả không bắt được.
      if best == nil {
        for (t, v) in vocab where t.first == w.first && Double(w.count) / Double(t.count) >= 0.55
          && isSubsequence(w, of: t) && (best == nil || v.weight > best!.weight)
        {
          best = (t.count - w.count, v.weight, v.display)
        }
      }
      if let best {
        out.append(best.display)
        changed = true
      } else {
        out.append(w)
      }
    }
    if changed { return out.joined(separator: " ") }
    // Chữ có dấu do bàn phím Telex ("củl" = curl): thử lại trên bản gỡ Telex.
    let untelexed = ExerciseText.untelex(query)
    if untelexed != query.lowercased(), ExerciseText.tokens(untelexed) != words {
      return correction(untelexed, in: list) ?? ExerciseText.tokens(untelexed).joined(separator: " ")
    }
    return nil
  }

  /// `a` là dãy con (giữ thứ tự, có thể cách quãng) của `b`.
  static func isSubsequence(_ a: String, of b: String) -> Bool {
    var it = b.makeIterator()
    return a.allSatisfy { c in
      while let x = it.next() { if x == c { return true } }
      return false
    }
  }
}
