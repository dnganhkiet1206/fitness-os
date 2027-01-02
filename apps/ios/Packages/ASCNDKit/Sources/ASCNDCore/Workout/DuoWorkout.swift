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
    /// Set khởi động.
    public var warmup: Bool?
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
  /// Bài đã chọn tay kiểu tập, theo `memoryKey` (set chính): `true` = cùng lúc, `false` = luân phiên.
  public private(set) var together: [String: Bool]?
  /// Buổi này mỗi người một chỗ: mọi bài đều cùng lúc. Chỉ cho buổi đang tập, buổi sau hỏi lại theo dụng cụ.
  public private(set) var allTogether: Bool?

  /// Mã phần của bạn tập trong buổi này (`BuddyHandoff`): quét hai lần vẫn là một buổi.
  public private(set) var ticket: String?

  public init() {}

  public func isOn(_ workout: String) -> Bool { self.workout == workout }

  /// Bắt đầu. Set đã xong từ trước không tính là bạn tập còn nợ.
  public mutating func start(_ workout: String, rows: [PlannedSet], progress: DayProgress) {
    self.workout = workout
    ticket = UUID().uuidString.lowercased()
    allTogether = nil
    turns = rows.filter { progress.done[$0.key] == true }
      .map { Turn(exercise: WorkoutFocus.exerciseKey($0), load: nil, warmup: nil) }
  }

  public mutating func stop() {
    workout = nil
    ticket = nil
    allTogether = nil
    turns = []
  }

  /// Set tới lượt bạn tập: hàng chủ máy đã xong mà bạn tập chưa làm. `nil` = lượt chủ máy. Superset thì chủ máy làm
  /// hết một vòng (A1, B1) rồi mới tới bạn tập: đổi người giữa vòng là không còn superset.
  public func owed(_ rows: [PlannedSet], _ progress: DayProgress) -> PlannedSet? {
    var left = counts
    for row in rows where progress.done[row.key] == true {
      let key = WorkoutFocus.exerciseKey(row)
      if left[key, default: 0] == 0 {
        let round = SetTechniques.superset(of: key, in: progress) ?? []
        if round.contains(where: { SetTechniques.skipsRest(after: $0, rows, progress) }) { continue }
        return row
      }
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
    turns.append(Turn(exercise: exercise, load: load, warmup: memory.hasSuffix("|w") ? true : nil))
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

  public mutating func skip(_ exercise: String) { turns.append(Turn(exercise: exercise, load: nil, warmup: nil)) }

  /// Hai người tập cùng lúc hay luân phiên ở bài này. Tạ đòn, máy, cáp (hay không rõ dụng cụ) thường chung một chỗ nên
  /// luân phiên; tạ đơn, không tạ, dây… mỗi người một bộ nên cùng lúc. Chọn tay thì nhớ theo bài.
  public func isTogether(_ row: PlannedSet, equipment: Equipment?) -> Bool {
    if allTogether == true { return true }
    if let chosen = together?[Self.memoryKey(row, warmup: false)] { return chosen }
    switch equipment {
    case .dumbbell, .bodyweight, .kettlebell, .band, .medicineBall, .exerciseBall, .foamRoll: return true
    case .barbell, .ezBar, .machine, .cable, nil: return false
    }
  }

  public mutating func setAllTogether(_ on: Bool) { allTogether = on }

  /// Chọn luân phiên cho một bài cũng tắt "cùng lúc cả buổi": nếu không, lựa chọn vừa bấm không có tác dụng.
  public mutating func setTogether(_ on: Bool, _ row: PlannedSet) {
    if !on { allTogether = nil }
    together = (together ?? [:]).merging([Self.memoryKey(row, warmup: false): on]) { _, new in new }
  }

  /// Ghi mức sẽ dùng của bạn tập mà chưa tính là đã làm set.
  public mutating func remember(_ load: Load, memory: String) { loads[memory] = load }

  /// Trả lại lượt vừa xong của bạn tập (bấm nhầm).
  public var canUndo: Bool { turns.last?.load != nil }
  public mutating func undo() { if canUndo { turns.removeLast() } }

  /// Số set bạn tập đã làm trong buổi.
  public var doneSets: Int { turns.count { $0.load != nil } }
}
