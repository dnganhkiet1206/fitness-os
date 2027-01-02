import Foundation

/// Two people sharing one phone and one bar: who lifts next, and with what. The phone's owner logs as usual; the partner
/// only needs one tap per set. The turn is derived from the owner's logged sets, so an undone set gives the turn back.
///
/// Tập hai người trên một máy (Kiệt duyệt 02/01/2027). Chủ máy ghi set như thường; bạn tập một chạm mỗi set. Lượt suy ra
/// từ số set chủ máy đã xong, không lưu riêng: bỏ tích một set thì lượt tự quay về.
///
/// Chỉ nằm trên máy này. Set của bạn tập không vào lịch sử, kỷ lục hay số liệu của chủ máy.
public struct DuoWorkout: Sendable, Hashable, Codable {
  /// Mức tạ (kg) và chữ ở ô reps ("8", "45s").
  public struct Load: Sendable, Hashable, Codable {
    public var kg: Double
    public var reps: String
    public init(kg: Double, reps: String) {
      self.kg = kg
      self.reps = reps
    }
  }

  /// Một lượt của bạn tập. `load == nil`: bỏ lượt, hay set làm trước khi có bạn tập.
  public struct Turn: Sendable, Hashable, Codable {
    public let exercise: String
    public let load: Load?
  }

  /// Tên bạn tập; rỗng = chưa đặt.
  public var name = ""
  /// Khoá của buổi đang tập hai người (`WorkoutSessionController.key`).
  public private(set) var workout: String?
  /// Các lượt theo thứ tự đã làm.
  public private(set) var turns: [Turn] = []
  /// Mức của bạn tập ở lần gần nhất, theo `memoryKey`: lần sau điền sẵn.
  public private(set) var loads: [String: Load] = [:]
  /// Mức của những người từng tập cùng, theo tên: đổi sang người khác thì không dùng nhầm mức tạ.
  public private(set) var others: [String: [String: Load]]?

  public init() {}

  public func isOn(_ workout: String) -> Bool { self.workout == workout }

  /// Bắt đầu. Set đã xong từ trước không tính là bạn tập còn nợ.
  public mutating func start(_ workout: String, rows: [PlannedSet], progress: DayProgress) {
    self.workout = workout
    turns = rows.filter { progress.done[$0.key] == true }
      .map { Turn(exercise: WorkoutFocus.exerciseKey($0), load: nil) }
  }

  public mutating func stop() {
    workout = nil
    turns = []
  }

  /// Set tới lượt bạn tập: hàng chủ máy đã xong mà bạn tập chưa làm. `nil` = lượt chủ máy.
  public func owed(_ rows: [PlannedSet], _ progress: DayProgress) -> PlannedSet? {
    var left = counts
    for row in rows where progress.done[row.key] == true {
      let key = WorkoutFocus.exerciseKey(row)
      if left[key, default: 0] == 0 { return row }
      left[key, default: 0] -= 1
    }
    return nil
  }

  private var counts: [String: Int] { turns.reduce(into: [:]) { $0[$1.exercise, default: 0] += 1 } }

  /// Mức điền sẵn: lượt trước hôm nay hay lần tập trước của bạn tập; lần đầu thì theo mức chủ máy vừa làm.
  public func load(for memory: String, mine: Load) -> Load { loads[memory] ?? mine }

  /// Khoá nhớ mức tạ: theo bài thật (bài thêm giữa buổi có khoá ngẫu nhiên mỗi lần), set khởi động nhớ riêng.
  public static func memoryKey(_ row: PlannedSet, warmup: Bool) -> String {
    (row.exerciseId?.lowercased() ?? "n:" + PersonalRecords.exerciseKey(row.exerciseName)) + (warmup ? "|w" : "")
  }

  /// Mức bạn tập vừa dùng ở lượt ngay trước của bài này. `nil`: bỏ lượt ấy hay chưa tập, thanh đòn còn tạ của chủ máy.
  public func last(_ exercise: String) -> Load? { turns.last { $0.exercise == exercise }?.load }

  public mutating func finish(_ exercise: String, _ load: Load, memory: String) {
    turns.append(Turn(exercise: exercise, load: load))
    loads[memory] = load
  }

  /// Đổi tên. Chưa tập set nào trong buổi mà đổi từ tên này sang tên khác là đổi người: cất mức cũ theo tên, lấy lại mức
  /// của người mới nếu từng tập cùng. Đang tập dở thì là sửa chữ, giữ nguyên mức.
  public mutating func rename(_ new: String) {
    let to = String(new.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
    defer { name = to }
    guard to.lowercased() != name.lowercased(), !to.isEmpty else { return }
    let known = others?[to.lowercased()]
    guard !name.isEmpty, doneSets == 0 else {
      if let known { loads = known.merging(loads) { _, now in now } }
      return
    }
    others = (others ?? [:]).merging([name.lowercased(): loads]) { _, now in now }
    loads = known ?? [:]
  }

  public mutating func skip(_ exercise: String) { turns.append(Turn(exercise: exercise, load: nil)) }

  /// Trả lại lượt vừa xong của bạn tập (bấm nhầm).
  public var canUndo: Bool { turns.last?.load != nil }
  public mutating func undo() { if canUndo { turns.removeLast() } }

  /// Số set bạn tập đã làm trong buổi.
  public var doneSets: Int { turns.count { $0.load != nil } }
}
