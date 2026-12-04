import ASCNDCore
import Foundation

/// Lịch sử tìm món lưu trên máy theo tài khoản (`food.search.<uid>`), không gửi lên server.
struct DefaultsFoodSearchMemoryStore: FoodSearchMemoryStore {
  static func key(_ userId: String) -> String { "food.search.\(userId.lowercased())" }
  func load(userId: String) -> Data? { UserDefaults.standard.data(forKey: Self.key(userId)) }
  func save(userId: String, _ data: Data) { UserDefaults.standard.set(data, forKey: Self.key(userId)) }
}

/// Một `FoodSearchMemory` cho mỗi tài khoản (mọi lần mở màn ghi bữa dùng chung), và danh sách món của
/// database trong app theo ngôn ngữ (dựng một lần, không dựng lại mỗi lần mở màn).
@MainActor
enum FoodSearchShared {
  private static var books: [String: FoodSearchMemory] = [:]
  private static var database: (lang: String, list: [FoodSearch.Candidate])?

  static func memory(for userId: String) -> FoodSearchMemory {
    let key = userId.lowercased()
    if let hit = books[key] { return hit }
    let book = FoodSearchMemory(userId: key, store: DefaultsFoodSearchMemoryStore())
    books[key] = book
    return book
  }

  static func candidates() -> [FoodSearch.Candidate] {
    let lang = FoodNames.lang
    if let database, database.lang == lang { return database.list }
    let list = FoodDatabase.candidates(lang: lang)
    database = (lang, list)
    return list
  }
}
