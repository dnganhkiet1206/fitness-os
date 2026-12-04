public import Foundation
public import Observation

/// Where one account's food-search memory is kept (app: UserDefaults, on device only). Data is JSON.
///
/// Nơi giữ bộ nhớ tìm món của một tài khoản (app: UserDefaults, chỉ trên máy).
public protocol FoodSearchMemoryStore: Sendable {
  func load(userId: String) -> Data?
  func save(userId: String, _ data: Data)
}

/// Recent food searches and the food picked after each search — the same learning-from-habits model as
/// `ExerciseSearchMemory` (Kiệt 29/11): type the same words again and the food you picked comes first.
///
/// Lịch sử tìm món + món đã chọn sau mỗi lần tìm (03/12). Gõ lại chữ ấy (hay đầu của nó) thì món đã
/// chọn lên đầu. Khoá chữ tìm và khoá món đều bỏ dấu (`FoodSearch.nameKey`).
@MainActor @Observable
public final class FoodSearchMemory {
  /// Số lần tìm gần đây giữ lại.
  public static let recentLimit = 8
  /// Số chữ tìm nhớ lựa chọn.
  public static let pickQueryLimit = 60

  struct Snapshot: Codable, Equatable {
    var recent: [String] = []
    /// Khoá chữ tìm → khoá món → số lần chọn.
    var picks: [String: [String: Int]] = [:]
    /// Khoá trong `picks`, dùng gần nhất trước — để bỏ cái cũ nhất.
    var pickOrder: [String] = []
  }

  public let userId: String
  /// Chữ tìm gần đây, mới trước, đúng như người dùng gõ (đã cắt khoảng trắng).
  public private(set) var recent: [String]
  @ObservationIgnored private var snapshot: Snapshot
  @ObservationIgnored private let store: any FoodSearchMemoryStore

  public init(userId: String, store: any FoodSearchMemoryStore) {
    self.userId = userId.lowercased()
    self.store = store
    let loaded = store.load(userId: userId.lowercased()).flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) }
    snapshot = loaded ?? Snapshot()
    recent = snapshot.recent
  }

  /// Khoá so sánh của một chữ tìm: từ đã chuẩn hoá ("Phở  Bò " = "pho bo"). Rỗng khi không có từ mang nghĩa.
  public static func queryKey(_ query: String) -> String {
    FoodText.tokens(query).map(\.folded).joined(separator: " ")
  }

  /// Ghi một lần tìm. Trùng khoá thì đưa lên đầu, giữ cách viết mới nhất.
  public func recordSearch(_ query: String) {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = Self.queryKey(text)
    guard !key.isEmpty else { return }
    var list = snapshot.recent.filter { Self.queryKey($0) != key }
    list.insert(text, at: 0)
    snapshot.recent = Array(list.prefix(Self.recentLimit))
    persist()
  }

  /// Ghi: sau khi tìm `query`, người dùng thêm món `foodName` vào bữa.
  public func recordPick(query: String, foodName: String) {
    let key = Self.queryKey(query)
    let food = FoodSearch.nameKey(foodName)
    guard !key.isEmpty, !food.isEmpty else { return }
    recordSearch(query)
    snapshot.picks[key, default: [:]][food, default: 0] += 1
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

  /// Xoá lịch sử tìm (cả lựa chọn đã học).
  public func clear() {
    snapshot = Snapshot()
    persist()
  }

  /// Món đã chọn cho chữ đang gõ (khoá món → số lần). Gộp chữ cũ mà chữ đang gõ là đầu của nó
  /// ("ph" → nhớ lần tìm "pho"), và chữ cũ là đầu của chữ đang gõ ("pho" → "pho bo").
  public func picks(for query: String) -> [String: Int] {
    let key = Self.queryKey(query)
    guard !key.isEmpty else { return [:] }
    var out: [String: Int] = [:]
    for (k, m) in snapshot.picks where k.hasPrefix(key) || key.hasPrefix(k) {
      for (f, n) in m { out[f, default: 0] += n }
    }
    return out
  }

  private func persist() {
    recent = snapshot.recent
    if let data = try? JSONEncoder().encode(snapshot) { store.save(userId: userId, data) }
  }
}
