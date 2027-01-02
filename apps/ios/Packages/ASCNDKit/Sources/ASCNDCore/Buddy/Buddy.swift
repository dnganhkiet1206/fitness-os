public import Foundation

/// A training buddy: what they share with me, and what I share with them. Parsed from one row of `buddy_list()`.
///
/// Bạn tập (Kiệt 02/01/2027). Hai bên tự bật chia sẻ; máy chủ đã lọc, nên trường nào không được xem thì là `nil` ở đây.
public struct Buddy: Sendable, Hashable, Identifiable {
  /// One exercise of the shared workout, without weights.
  public struct Item: Sendable, Hashable {
    public let name: String
    public let sets: Int
    public let reps: Int
    public init(name: String, sets: Int, reps: Int) {
      self.name = name
      self.sets = sets
      self.reps = reps
    }
  }

  /// The buddy's current or latest shared workout.
  public struct Live: Sendable, Hashable {
    public let session: String
    public let workout: String
    public let exercise: String
    public let set: Int
    public let sets: Int
    public let done: Int
    public let total: Int
    /// `nil` = không chia sẻ mức tạ.
    public let kg: Double?
    public let reps: String?
    /// Giây kể từ lúc bắt đầu của từng set đã xong.
    public let marks: [Int]
    public let plan: [Item]
    public let startedAt: EpochMillis
    /// Đang tập. `false` = đã xong, hay lâu quá không có set mới.
    public let active: Bool
  }

  public let id: String
  /// Rỗng = người ấy chưa đặt tên.
  public let name: String
  public var shareLive: Bool
  public var shareWeights: Bool
  public var notify: Bool
  /// Người ấy có chia sẻ với mình không.
  public let theyShare: Bool
  /// Số buổi trong 7 ngày của người ấy; `nil` = không chia sẻ.
  public let week: Int?
  public let live: Live?

  public init?(json: JSONValue) {
    guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
    self.id = id
    name = json["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    shareLive = json["share_live"]?.boolValue ?? false
    shareWeights = json["share_weights"]?.boolValue ?? false
    notify = json["notify"]?.boolValue ?? false
    theyShare = json["they_share"]?.boolValue ?? false
    week = json["week"]?.intValue
    live = json["live"].flatMap(Live.init(json:))
  }

  public var isTraining: Bool { live?.active == true }
}

extension Buddy.Live {
  init?(json: JSONValue) {
    guard let session = json["session"]?.stringValue,
      let started = json["started_at"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
    else { return nil }
    self.session = session
    startedAt = started
    workout = json["workout"]?.stringValue ?? ""
    exercise = json["exercise"]?.stringValue ?? ""
    set = json["set"]?.intValue ?? 0
    sets = json["sets"]?.intValue ?? 0
    done = json["done"]?.intValue ?? 0
    total = json["total"]?.intValue ?? 0
    kg = json["kg"]?.doubleValue
    reps = json["reps"]?.stringValue
    marks = (json["marks"]?.arrayItems ?? []).compactMap(\.intValue)
    plan = (json["plan"]?.arrayItems ?? []).compactMap { v in
      guard let name = v["n"]?.stringValue, !name.isEmpty else { return nil }
      return Buddy.Item(name: name, sets: min(20, max(1, v["s"]?.intValue ?? 1)), reps: min(500, max(0, v["r"]?.intValue ?? 0)))
    }
    active = json["active"]?.boolValue ?? false
  }

  /// Sets the buddy had finished at this point of their workout.
  public func done(at seconds: Int) -> Int { marks.count { $0 <= seconds } }
}

extension JSONValue {
  var arrayItems: [JSONValue] { if case .array(let a) = self { a } else { [] } }
}

/// Ready-made cheers: there is no free text, so nothing needs moderation.
public enum BuddyCheer: String, Sendable, Hashable, CaseIterable {
  case go, strong, almost
}

/// A cheer that arrived with my last set.
public struct ReceivedCheer: Sendable, Hashable, Identifiable {
  public let id = UUID()
  public let name: String
  public let kind: BuddyCheer
}

public enum BuddyFailure: Error, Sendable, Hashable {
  case offline
  /// Máy chủ chưa có bạn tập (migration chưa chạy): ẩn cả mục.
  case unavailable
  /// Mã sai, hết hạn hay đã dùng; hoặc người ấy không còn đang tập.
  case gone
  case ownInvite
  case full
  case server
}

/// What my phone sends after each set.
public struct BuddyStatus: Sendable, Hashable {
  public var session: String
  public var startedAt: EpochMillis
  public var workout: String
  public var exercise: String
  public var exerciseId: String?
  public var set: Int
  public var sets: Int
  public var done: Int
  public var total: Int
  public var kg: Double?
  public var reps: String?
  public var plan: [Buddy.Item]
  public var ended: Bool
}

extension BuddyStatus {
  /// `nil`: buổi chưa tập set nào nên chưa có gì để chia sẻ.
  @MainActor public init?(_ s: WorkoutSessionController) {
    guard let started = s.startedAt else { return nil }
    let rows = s.rows.filter { !WorkoutDay.isWarmup($0, s.progress) }
    let finished = rows.filter { s.progress.done[$0.key] == true }
    guard !finished.isEmpty, let row = WorkoutFocus.next(s.rows, s.progress) ?? finished.last else { return nil }
    session = s.key
    startedAt = started
    workout = s.plan.templateName
    exercise = row.exerciseName
    exerciseId = row.exerciseId
    let group = rows.filter { WorkoutFocus.exerciseKey($0) == WorkoutFocus.exerciseKey(row) }
    sets = group.count
    set = min(group.count, group.count { s.progress.done[$0.key] == true } + 1)
    done = finished.count
    total = rows.count
    let now = s.performed(row)
    kg = now.weightKg
    reps = now.durationSec.map { "\($0)s" } ?? "\(now.reps)"
    var order: [String] = [], items: [String: Buddy.Item] = [:]
    for r in rows {
      let key = WorkoutFocus.exerciseKey(r)
      if items[key] == nil { order.append(key) }
      items[key] = Buddy.Item(name: String(r.exerciseName.prefix(80)), sets: (items[key]?.sets ?? 0) + 1, reps: r.reps)
    }
    plan = order.prefix(40).compactMap { items[$0] }
    ended = s.isLogged
  }
}

public protocol BuddyRemote: Sendable {
  func list() async throws -> [JSONValue]
  func invite(share: Bool) async throws -> String
  /// `nil` = mã không dùng được.
  func peek(code: String) async throws -> JSONValue?
  func accept(code: String, share: Bool) async throws
  func set(friend: String, share: Bool, weights: Bool, notify: Bool) async throws
  func remove(friend: String) async throws
  /// Trả về lời cổ vũ đang chờ.
  func publish(_ status: BuddyStatus, marks: [Int]) async throws -> JSONValue
  func hide() async throws
  func cheer(friend: String, _ kind: BuddyCheer) async throws
}
