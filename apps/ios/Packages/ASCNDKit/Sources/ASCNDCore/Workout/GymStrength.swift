public import Foundation

/// How strong the user is, measured only from the sets they logged themselves.
///
/// Every number is an estimated one-rep max (Epley, at most 10 reps) of a compound lift, so a photo can be read next to
/// something real. Lifts are only ever compared with the same lift of the same person: there is no table of
/// "beginner / advanced" levels, because the app has no data of its own to back one.
///
/// Sức mạnh phòng gym (Kiệt 23/12: "ảnh tiến trình … thêm gym strength"): lấy từ chính các set đã ghi, đặt cạnh ảnh
/// tiến trình. Chỉ so một bài với chính nó, không xếp hạng "người mới / nâng cao" vì app không có số liệu làm căn cứ.
public enum GymStrength {
  /// The four barbell lifts everybody compares; they come first when the user trains them.
  ///
  /// Bốn bài tạ đòn quen thuộc: đứng đầu nếu có tập, và chỉ các bài này mới so với cân nặng cơ thể.
  public enum Main: Int, Sendable, CaseIterable { case squat, bench, deadlift, press }

  public struct Lift: Sendable, Hashable, Identifiable {
    public let key: String
    public let name: String
    public let main: Main?
    /// Số buổi có ước tính trong dữ liệu đang xét.
    public let sessions: Int
    /// Tốt nhất trong `freshDays` ngày tới ngày đang xem (kg).
    public let best: Double
    /// Buổi đầu tiên của dữ liệu, khi cách buổi tốt nhất ít nhất `minSpanDays` ngày (kg).
    public let first: Double?
    /// Số lần cân nặng cơ thể, chỉ cho bài tạ đòn chính.
    public let perBodyweight: Double?
    public var id: String { key }
    public var change: Double? { first.map { best - $0 } }
    public var changePct: Double? { first.flatMap { $0 > 0 ? (best - $0) / $0 * 100 : nil } }
  }

  /// Như cân nặng ở tấm so sánh ảnh: số cũ quá 30 ngày thì không còn là "lúc chụp".
  public static let freshDays = 30
  /// Hai buổi sát nhau hơn mức này thì chênh lệch chỉ là hôm khoẻ hôm mệt.
  public static let minSpanDays = 14

  /// Which main lift a name is, or `nil`. Machines, dumbbells and one-leg versions are other lifts.
  ///
  /// Máy, tạ đơn, một chân… là bài khác, số tạ không so được với tạ đòn.
  public static func main(_ name: String) -> Main? {
    let words = Set(name.lowercased().split { !$0.isLetter }.map(String.init))
    let other: Set<String> = [
      "dumbbell", "db", "machine", "smith", "cable", "kettlebell", "goblet", "split", "bulgarian", "leg", "single", "one",
      "hack", "incline", "decline", "close", "jump", "band", "landmine", "seated", "belt", "sissy", "pistol", "romanian",
      "stiff", "deficit", "rack", "press",
    ]
    func has(_ w: String..., allow: Set<String> = []) -> Bool {
      w.allSatisfy(words.contains) && words.isDisjoint(with: other.subtracting(allow))
    }
    if has("squat") || has("squats") { return .squat }
    if has("bench", "press", allow: ["press"]) { return .bench }
    if has("deadlift") || has("deadlifts") { return .deadlift }
    if has("overhead", "press", allow: ["press"]) || has("military", "press", allow: ["press"]) { return .press }
    return nil
  }

  /// The user's lifts as of `day`: main lifts first, then the ones trained most often.
  public static func lifts(_ performances: [ExercisePerformance], on day: LocalDate) -> [Lift] {
    let from = day.adding(days: -freshDays)
    var byKey: [String: [ExercisePerformance]] = [:]
    for p in performances where p.kind == .compound && p.date <= day && (p.bestE1rmKg ?? 0) > 0 {
      byKey[p.exerciseKey, default: []].append(p)
    }
    let all = byKey.compactMap { key, unsorted -> Lift? in
      let rows = unsorted.sorted { $0.at < $1.at }
      guard let top = rows.filter({ $0.date >= from }).max(by: { $0.bestE1rmKg! < $1.bestE1rmKg! }), let start = rows.first
      else { return nil }
      let main = main(top.exerciseName)
      return Lift(
        key: key, name: top.exerciseName, main: main, sessions: rows.count, best: top.bestE1rmKg!,
        first: start.date.adding(days: minSpanDays) <= top.date ? start.bestE1rmKg : nil,
        perBodyweight: main == nil ? nil : top.bodyweightKg.flatMap { $0 > 0 ? top.bestE1rmKg! / $0 : nil })
    }
    // Hai bài cùng loại chính (hai kiểu squat): chỉ bài tập nhiều nhất được đứng đầu.
    let often = all.sorted { ($0.sessions, $0.best, $1.key) > ($1.sessions, $1.best, $0.key) }
    var taken = Set<Main>()
    var lead: [Lift] = [], rest: [Lift] = []
    for l in often {
      if let m = l.main, taken.insert(m).inserted { lead.append(l) } else { rest.append(l) }
    }
    return lead.sorted { $0.main!.rawValue < $1.main!.rawValue } + rest
  }

  /// Average change of the lifts that have a starting point, in percent. `nil` when none has.
  ///
  /// Trung bình phần trăm của từng bài, để bài tạ nặng không lấn bài tạ nhẹ.
  public static func change(_ lifts: [Lift]) -> Double? {
    let pct = lifts.compactMap(\.changePct)
    return pct.isEmpty ? nil : pct.reduce(0, +) / Double(pct.count)
  }

  /// The lift worth telling about: the one that grew most, and by at least `pct` percent.
  ///
  /// Bài đáng kể ra: tiến bộ nhiều nhất và ít nhất `pct` phần trăm, để Koa không khen một dao động nhỏ.
  public static func grown(_ lifts: [Lift], by pct: Double = 5) -> Lift? {
    lifts.filter { ($0.changePct ?? 0) >= pct }.max { ($0.changePct ?? 0) < ($1.changePct ?? 0) }
  }

  public struct Pair: Sendable, Hashable, Identifiable {
    public let key: String
    public let name: String
    public let before: Double?
    public let after: Double?
    public var id: String { key }
  }

  /// Lifts to show under two photos: those known at both dates first, then those known at one.
  ///
  /// Bài có số ở cả hai ảnh đứng trước; bài chỉ có ở một ảnh vẫn hiện nếu còn chỗ, bên kia ghi "Chưa có".
  public static func pairs(
    _ performances: [ExercisePerformance], before: LocalDate, after: LocalDate, limit: Int = 3
  ) -> [Pair] {
    let old = lifts(performances, on: before), new = lifts(performances, on: after)
    let olds = Dictionary(uniqueKeysWithValues: old.map { ($0.key, $0) })
    let news = Set(new.map(\.key))
    let all = new.map { Pair(key: $0.key, name: $0.name, before: olds[$0.key]?.best, after: $0.best) }
      + old.filter { !news.contains($0.key) }.map { Pair(key: $0.key, name: $0.name, before: $0.best, after: nil) }
    return Array((all.filter { $0.before != nil && $0.after != nil } + all.filter { $0.before == nil || $0.after == nil }).prefix(limit))
  }
}
