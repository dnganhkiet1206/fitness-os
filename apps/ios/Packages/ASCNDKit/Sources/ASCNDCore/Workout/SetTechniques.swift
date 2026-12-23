/// Intensity techniques and per-set notes in a live workout (Kiệt 16/12): drop sets, supersets,
/// FST-7 (Hany Rambod), and a free-text note per set that comes back the next time.
///
/// Kỹ thuật cường độ và ghi chú theo set (Kiệt 16/12).
///
/// Tất cả đi vào JSON của từng set trong `workout_sessions.sets` (jsonb) — không
/// cần cột / migration mới. Luật cho dữ liệu progressive overload:
/// - **Drop set**: mỗi lần hạ tạ là một set riêng mang `technique: "drop"` và
///   `dropStep` (1, 2…), đứng ngay sau set chính. Tính vào khối lượng (việc
///   thật), KHÔNG tính vào kỷ lục, set đỉnh "lần trước", e1RM — set làm khi đã
///   kiệt sức ở mức tạ thấp hơn không phải năng lực mới.
/// - **FST-7**: 7 set cùng mức tạ, nghỉ ngắn (30–45 s), cuối buổi cho một nhóm
///   cơ. Set mang `technique: "fst7"`; vẫn là set làm việc thật (tạ thật, reps
///   thật) nên tính đủ — chỉ được đánh dấu để lịch sử đọc đúng.
/// - **Superset**: hai (hoặc ba) bài làm xen kẽ, không nghỉ giữa các bài của
///   một vòng. Set mang `superset` (khoá nhóm); số liệu từng bài giữ nguyên.
/// - **Ghi chú**: `note` của set; lần tập sau, set đầu của bài nhắc lại.
public enum SetTechnique: String, Sendable, Hashable, Codable {
  case drop
  case fst7
}

/// One drop after a set: the weight and reps the user entered, as text like the main set.
///
/// Một lần hạ tạ sau set chính — chữ trong ô, như set chính.
public struct DropEntry: Sendable, Hashable, Codable {
  public var weightText: String
  public var repsText: String

  public init(weightText: String, repsText: String) {
    self.weightText = weightText
    self.repsText = repsText
  }
}

public enum SetTechniques {
  /// Số set của FST-7 ("Fascia Stretch Training", Hany Rambod).
  public static let fst7Sets = 7
  /// Nghỉ giữa các set FST-7: 30–45 s; lấy giữa khoảng.
  public static let fst7RestSeconds = 35
  /// Tối đa mấy lần hạ tạ sau một set.
  public static let maxDrops = 3
  /// Mỗi lần hạ bớt khoảng 20–25 % tạ (thường gặp nhất); làm tròn theo bước tạ.
  public static let dropFraction = 0.8
  /// Superset tối đa ba bài (giant set ngắn).
  public static let maxSupersetSize = 3
  /// Ghi chú dài nhất (ký tự).
  public static let maxNoteLength = 280

  /// Ghi chú đã làm sạch: bỏ khoảng trắng đầu cuối, cắt độ dài; rỗng = `nil`.
  public static func cleanNote(_ text: String) -> String? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return nil }
    return String(t.prefix(maxNoteLength))
  }

  /// Gợi ý tạ cho lần hạ kế tiếp: ~80 % của tạ trước, làm tròn xuống theo bước
  /// (2,5 kg / 5 lb), không dưới một bước. Tạ 0 (bodyweight) → "".
  public static func nextDropWeight(from weight: Double, unit: WeightUnit) -> String {
    guard weight > 0 else { return "" }
    let step = WorkoutFocus.weightStep(unit)
    let v = max(step, (weight * dropFraction / step).rounded(.down) * step)
    return v < weight ? NumberInput.plannedLoad(v) : NumberInput.plannedLoad(max(0, weight - step))
  }

  /// Superset chứa bài `group`, theo thứ tự các bài trong nhóm.
  public static func superset(of group: String, in progress: DayProgress) -> [String]? {
    progress.supersets.first { $0.contains(group) }
  }

  /// Khoá của một superset (để ghi vào set): bài đầu tiên của nhóm.
  public static func supersetId(of group: String, in progress: DayProgress) -> String? {
    superset(of: group, in: progress)?.first
  }

  /// Số set LÀM VIỆC đã xong của một bài.
  static func doneCount(_ group: String, _ rows: [PlannedSet], _ progress: DayProgress) -> Int {
    rows.filter {
      WorkoutFocus.exerciseKey($0) == group && progress.done[$0.key] == true && !WorkoutDay.isWarmup($0, progress)
    }.count
  }

  static func hasOpen(_ group: String, _ rows: [PlannedSet], _ progress: DayProgress) -> Bool {
    rows.contains { WorkoutFocus.exerciseKey($0) == group && progress.done[$0.key] != true }
  }

  /// Bài của superset sẽ làm kế tiếp: bài ít set xong nhất còn set mở; bằng
  /// nhau thì theo thứ tự trong nhóm. A1 → B1 → A2 → B2…
  public static func nextMember(_ members: [String], _ rows: [PlannedSet], _ progress: DayProgress) -> String? {
    members.filter { hasOpen($0, rows, progress) }
      .min { doneCount($0, rows, progress) < doneCount($1, rows, progress) }
  }

  /// Vừa xong một set của bài `group` trong superset: còn bài nào của nhóm phải
  /// làm cùng vòng không — có thì KHÔNG nghỉ (sang ngay bài kia).
  public static func skipsRest(after group: String, _ rows: [PlannedSet], _ progress: DayProgress) -> Bool {
    guard let members = superset(of: group, in: progress), let i = members.firstIndex(of: group) else { return false }
    let mine = doneCount(group, rows, progress)
    return members[(i + 1)...].contains { hasOpen($0, rows, progress) && doneCount($0, rows, progress) < mine }
  }

  /// Rest after a finished superset round: the longest rest among the round's exercises (each
  /// exercise's last finished working set), so a heavy lift paired with a light one still gets its
  /// full rest. `nil` when `group` is not in a superset.
  ///
  /// Nghỉ sau một vòng superset (17/12): giờ nghỉ DÀI NHẤT của các bài trong vòng — trước lấy
  /// giờ nghỉ của bài làm cuối, squat 120 s ghép curl 60 s thì chỉ được nghỉ 60 s.
  public static func roundRest(after group: String, _ rows: [PlannedSet], _ progress: DayProgress) -> Int? {
    guard let members = superset(of: group, in: progress) else { return nil }
    return members.compactMap { m in
      rows.last {
        WorkoutFocus.exerciseKey($0) == m && progress.done[$0.key] == true && !WorkoutDay.isWarmup($0, progress)
      }.map { WorkoutDay.restSeconds($0, progress) }
    }.max()
  }

  /// Các set lần hạ tạ của một hàng, như đã làm. Lần hạ chưa có reps bị bỏ.
  public static func performedDrops(
    _ row: PlannedSet, _ progress: DayProgress, toKg: (Double) -> Double
  ) -> [PerformedSet] {
    (progress.drops[row.key] ?? []).compactMap { d in
      // Bàn phím số tiếng Việt gõ "12,5": đọc thẳng `Double` ra nil và lần hạ bị lưu 0 kg (22/12).
      let v = Double(NumberInput.decimal(d.weightText))
      let kg = v.map { $0.isFinite && $0 > 0 ? toKg($0) : 0 } ?? 0
      let entry = RepEntry.parse(d.repsText)
      guard entry.isEntered, entry.reps > 0 || (entry.durationSec ?? 0) > 0 else { return nil }
      return PerformedSet(weightKg: kg, reps: entry.reps, durationSec: entry.durationSec)
    }
  }
}

/// A note left on a set last time, to show before the same set this time.
///
/// Ghi chú của một set ở buổi gần nhất có bài — để nhắc lại lần này.
public struct SetNote: Sendable, Hashable, Codable {
  /// Set làm việc thứ mấy của bài (1, 2…).
  public let setNumber: Int
  public let text: String

  public init(setNumber: Int, text: String) {
    self.setNumber = setNumber
    self.text = text
  }

  /// Ghi chú theo set của một bài trong một mảng `sets` (JSON), thứ tự set làm
  /// việc (bỏ khởi động và các lần hạ tạ).
  public static func notes(in sets: JSONValue?, exerciseKey key: String) -> [SetNote] {
    guard case .array(let rows)? = sets else { return [] }
    var n = 0
    var out: [SetNote] = []
    for r in rows where PersonalRecords.exerciseKey(r["exerciseName"]?.stringValue ?? "") == key {
      if r["warmup"]?.boolValue == true || r["technique"]?.stringValue == SetTechnique.drop.rawValue { continue }
      n += 1
      if let t = r["note"]?.stringValue.flatMap(SetTechniques.cleanNote) { out.append(SetNote(setNumber: n, text: t)) }
    }
    return out
  }
}
