/// One planned set — one row on the workout screen (weight, reps, rest).
///
/// Một set trong kế hoạch của ngày — một hàng trên màn tập (WS-1).
///
/// Theo `SetRow` của baseline (`day-plan.tsx:454`): kế hoạch nói tạ, reps,
/// nghỉ, RPE; người dùng có thể ghi đè từng thứ trong ngày (`DayProgress`).
public struct PlannedSet: Sendable, Hashable, Codable, Identifiable {
  /// Khoá ổn định của hàng — mọi ghi đè trong ngày neo vào nó.
  public let key: String
  public let exerciseId: String?
  public let exerciseName: String
  /// Set thứ mấy của bài này, và bài có bao nhiêu set (WS-12: đánh số lại từ
  /// 1 cho mỗi bài).
  public let ordinal: Int
  public let of: Int
  public let weightKg: Double
  public let reps: Int
  public let plannedRest: Int
  public let plannedRpe: Int
  public let warmup: Bool
  /// Hàng của một bài THÊM trong buổi (#399) — id của bài ấy, để màn đổi tên,
  /// thêm hiệp, bỏ bài. `nil` = hàng theo kế hoạch.
  public let adHoc: String?
  /// Group key of the exercise these rows were added to, when an extra exercise
  /// joins one already in the workout (same name typed again). `nil` = the row
  /// groups by its own key (`WorkoutFocus.exerciseKey`).
  ///
  /// Bài thêm trùng tên một bài đã có trong buổi: set mới gộp vào bài ấy
  /// (Kiệt 15/12) thay vì hiện hai bài cùng tên.
  public let group: String?

  /// Hàng đầu của một bài: mở thẻ mới (`heads`, `day-plan.tsx:531`).
  public var heads: Bool { ordinal == 1 }

  public var id: String { key }

  public init(
    key: String, exerciseId: String? = nil, exerciseName: String, ordinal: Int, of: Int,
    weightKg: Double, reps: Int, plannedRest: Int, plannedRpe: Int = 7, warmup: Bool = false,
    adHoc: String? = nil, group: String? = nil
  ) {
    self.adHoc = adHoc
    self.group = group
    self.key = key
    self.exerciseId = exerciseId
    self.exerciseName = exerciseName
    self.ordinal = ordinal
    self.of = of
    self.weightKg = weightKg
    self.reps = reps
    self.plannedRest = plannedRest
    self.plannedRpe = plannedRpe
    self.warmup = warmup
  }
}

/// Progress of a workout day — the resume point if the app is closed mid-session, including extra
/// exercises.
///
/// Tiến độ của một ngày tập — điểm quay lại khi app bị đóng giữa buổi.
///
/// Cùng các trường baseline lưu ở `routine-day:<ngày>:<template>`
/// (`day-plan.tsx:970`): tick, RPE, nghỉ, và hai ô nhập dưới dạng CHỮ đúng như
/// người dùng gõ. Quãng nghỉ đang chạy KHÔNG nằm ở đây (baseline cũng không
/// lưu nó) — `RestTimer` là chuyện của #227/#228 và sống ở chỗ khác.
/// Một bài thêm trong ngày (#399, `AdHoc`, `day-plan.tsx:486`): tên, và đã
/// làm bao nhiêu hiệp.
public struct AdHocExercise: Sendable, Hashable, Codable {
  public let id: String
  public var name: String
  public var sets: Int
  /// Library exercise this entry was picked from, if any.
  public var exerciseId: String?
  /// Target RPE chosen when the exercise was added; `nil` = default.
  public var targetRpe: Int?
  /// Rest in seconds chosen when the exercise was added; `nil` = default.
  public var rest: Int?
  /// Group key of an exercise already in the workout that these sets join
  /// (`PlannedSet.group`); `nil` = a separate exercise.
  public var joins: String?

  public init(
    id: String, name: String = "", sets: Int = 1, exerciseId: String? = nil, targetRpe: Int? = nil,
    rest: Int? = nil, joins: String? = nil
  ) {
    self.id = id
    self.name = name
    self.sets = sets
    self.exerciseId = exerciseId
    self.targetRpe = targetRpe
    self.rest = rest
    self.joins = joins
  }

  /// Đọc từ điểm quay lại, khoan dung như baseline (`:900`): phần tử không có
  /// `id` bị bỏ. `sets` không đọc được → 1 (RN ra `NaN` và bài biến mất — cùng
  /// lỗi đã sửa ở `TemplateExercise`, #270).
  init?(json: JSONValue) {
    guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
    self.id = id
    name = json["name"]?.stringValue ?? ""
    sets = TemplateExercise.number(json["sets"]).map(TemplateExercise.jsRound) ?? 1
    exerciseId = json["exerciseId"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
    targetRpe = TemplateExercise.number(json["targetRpe"]).map(TemplateExercise.jsRound)
    rest = TemplateExercise.number(json["rest"]).map(TemplateExercise.jsRound)
    joins = json["joins"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
  }
}

public struct DayProgress: Sendable, Hashable, Codable {
  public var done: [String: Bool] = [:]
  public var rpe: [String: Int] = [:]
  /// Explicit per-set reports entered after completion; absent on legacy drafts.
  public var rpeActual: [String: Bool] = [:]
  /// Planned RPE copied from an adopted remote session; never treated as user effort.
  public var remotePlannedRpe: [String: Int] = [:]
  /// RPE from legacy remote sets with no rpe_actual provenance flag.
  public var remoteUnknownRpe: [String: Int] = [:]
  public var rest: [String: Int] = [:]
  /// Target RPE the user set for a set before doing it, overriding the plan's.
  /// Absent on older drafts (= as planned).
  ///
  /// RPE mục tiêu đặt trong buổi (Kiệt 15/12), khác RPE thực tế (`rpe`).
  public var targetRpe: [String: Int] = [:]
  public var weightText: [String: String] = [:]
  public var repsText: [String: String] = [:]
  /// Bài thêm ngoài kế hoạch (#399), lưu cùng điểm quay lại như baseline.
  public var extra: [AdHocExercise] = []
  /// Tạ THẬT (kg) của các hàng nhận từ buổi máy khác ghi (#523, #527 1.9-A),
  /// kèm chữ đã điền vào ô. Ô còn đúng chữ ấy thì set mang đúng số kg trên
  /// server — "132.3" lb điền từ 60 kg không thành 60.01 kg khi ghi lại,
  /// nên gỡ / nối thêm khớp đúng set trên server (`SessionRevisionMerge` so
  /// theo nội dung). Không phải đơn vị theo set: chữ trong ô vẫn là của đơn
  /// vị người dùng đang xem.
  public var remoteWeight: [String: RemoteWeight] = [:]
  /// Người dùng đổi một hàng thành / khỏi set khởi động trong buổi (18/10).
  /// Không có khoá = như kế hoạch (`PlannedSet.warmup`).
  public var warmup: [String: Bool] = [:]
  /// Thứ tự bài người dùng kéo thả trong buổi (19/10, "như Apple Music"): khoá
  /// bài (`WorkoutFocus.exerciseKey`). Rỗng = theo kế hoạch.
  public var order: [String] = []
  /// Exercises the user removed from today's session (group keys,
  /// `WorkoutFocus.exerciseKey`). The plan itself is unchanged.
  ///
  /// Bài người dùng bỏ khỏi buổi hôm nay (Kiệt 16/12). Không sửa mẫu tập.
  public var removed: [String] = []
  /// Row keys hidden because their exercise was swapped mid-session (WRK-03):
  /// only the sets not done yet — done sets stay under the original exercise.
  ///
  /// Hàng bị ẩn vì bài bị thay giữa buổi (WRK-03): chỉ phần chưa tập; set đã
  /// xong ở lại dưới tên bài cũ, lịch sử không bị viết lại.
  public var replacedRows: [String] = []
  /// Group keys of exercises swapped out mid-session (WRK-03), so a finished
  /// session records them as replaced, not removed/not done.
  ///
  /// Khoá bài đã bị thay giữa buổi (WRK-03) — buổi chốt ghi "replaced",
  /// không lẫn với bỏ bài / không tập.
  public var replacedGroups: [String] = []
  /// Ghi chú theo set (Kiệt 16/12), khoá hàng → chữ. Đi vào `note` của set khi ghi.
  public var note: [String: String] = [:]
  /// Các lần hạ tạ sau set chính (drop set), khoá hàng → danh sách theo thứ tự.
  public var drops: [String: [DropEntry]] = [:]
  /// Bài đang làm theo FST-7 (khoá bài).
  public var fst7: [String] = []
  /// Bài thêm do FST-7 sinh ra để đủ 7 set: khoá bài → id `AdHocExercise`.
  public var fst7Added: [String: String] = [:]
  /// Các superset: mỗi phần tử là khoá các bài làm xen kẽ, theo thứ tự.
  public var supersets: [[String]] = []
  /// Session clock: when the first set was ticked. Sent with the finished session as
  /// `started_at` (migration 18/12) and drives `duration_sec`. `nil` = not started.
  ///
  /// Đồng hồ buổi tập (12/11, Kiệt: "đếm giờ như nhiều app"): lúc tích set đầu tiên. ~~Chỉ trên máy~~
  /// từ 18/12 gửi kèm buổi đã chốt (`started_at`). `nil` = chưa bắt đầu.
  public var startedAt: EpochMillis?

  public init() {}

  /// Drops everything typed or set for one row.
  ///
  /// Bỏ mọi thứ đã gõ hay đặt cho một hàng.
  mutating func forget(row key: String) {
    done[key] = nil
    rpe[key] = nil
    rpeActual[key] = nil
    remotePlannedRpe[key] = nil
    remoteUnknownRpe[key] = nil
    rest[key] = nil
    targetRpe[key] = nil
    weightText[key] = nil
    repsText[key] = nil
    remoteWeight[key] = nil
    warmup[key] = nil
    note[key] = nil
    drops[key] = nil
    replacedRows.removeAll { $0 == key }
  }

  /// Một blob cũ thiếu trường nào thì trường ấy là "như kế hoạch" — giống
  /// baseline (`saved.weightText ?? {}`), không cần migration.
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    done = try c.decodeIfPresent([String: Bool].self, forKey: .done) ?? [:]
    rpe = try c.decodeIfPresent([String: Int].self, forKey: .rpe) ?? [:]
    rpeActual = try c.decodeIfPresent([String: Bool].self, forKey: .rpeActual) ?? [:]
    remotePlannedRpe = try c.decodeIfPresent([String: Int].self, forKey: .remotePlannedRpe) ?? [:]
    remoteUnknownRpe = try c.decodeIfPresent([String: Int].self, forKey: .remoteUnknownRpe) ?? [:]
    rest = try c.decodeIfPresent([String: Int].self, forKey: .rest) ?? [:]
    targetRpe = (try? c.decodeIfPresent([String: Int].self, forKey: .targetRpe)) ?? [:]
    weightText = try c.decodeIfPresent([String: String].self, forKey: .weightText) ?? [:]
    repsText = try c.decodeIfPresent([String: String].self, forKey: .repsText) ?? [:]
    // Blob trước #399 không có `extra` = không có bài thêm (AH-4a).
    let raw = (try? c.decodeIfPresent([JSONValue].self, forKey: .extra)) ?? nil
    extra = (raw ?? []).compactMap(AdHocExercise.init(json:))
    remoteWeight = (try? c.decodeIfPresent([String: RemoteWeight].self, forKey: .remoteWeight)) ?? [:]
    warmup = (try? c.decodeIfPresent([String: Bool].self, forKey: .warmup)) ?? [:]
    order = (try? c.decodeIfPresent([String].self, forKey: .order)) ?? []
    removed = (try? c.decodeIfPresent([String].self, forKey: .removed)) ?? []
    replacedRows = (try? c.decodeIfPresent([String].self, forKey: .replacedRows)) ?? []
    replacedGroups = (try? c.decodeIfPresent([String].self, forKey: .replacedGroups)) ?? []
    note = (try? c.decodeIfPresent([String: String].self, forKey: .note)) ?? [:]
    drops = (try? c.decodeIfPresent([String: [DropEntry]].self, forKey: .drops)) ?? [:]
    fst7 = (try? c.decodeIfPresent([String].self, forKey: .fst7)) ?? []
    fst7Added = (try? c.decodeIfPresent([String: String].self, forKey: .fst7Added)) ?? [:]
    supersets = (try? c.decodeIfPresent([[String]].self, forKey: .supersets)) ?? []
    startedAt = try? c.decodeIfPresent(EpochMillis.self, forKey: .startedAt)
  }
}

/// A set's weight on the server and the text filled for it.
///
/// Tạ của một set trên server và chữ đã điền cho nó (`DayProgress.remoteWeight`).
public struct RemoteWeight: Sendable, Hashable, Codable {
  public var text: String
  public var kg: Double

  public init(text: String, kg: Double) {
    self.text = text
    self.kg = kg
  }
}

/// A set as performed — what is written to the session.
///
/// Một set như đã làm — thứ được ghi vào buổi tập.
public struct PerformedSet: Sendable, Hashable {
  public let weightKg: Double
  public let reps: Int
  public let durationSec: Int?

  public init(weightKg: Double, reps: Int, durationSec: Int?) {
    self.weightKg = weightKg
    self.reps = reps
    self.durationSec = durationSec
  }
}

/// The workout screen of one day: pure calculations, no UI.
///
/// Màn tập của một ngày: các phép tính thuần, không UI.
public enum WorkoutDay {
  /// Một set như đã làm: ô người dùng gõ nếu có, không thì theo kế hoạch.
  /// `toKg` đổi số trong ô tạ theo đơn vị người dùng đang xem (kg/lb) — đơn
  /// vị là cài đặt của màn, không phải của core.
  ///
  /// Theo `performed()` (`day-plan.tsx:1038`): ô tạ không phải số dương → 0
  /// (bodyweight, WS-3); ô reps không đọc được → reps của kế hoạch.
  public static func performed(_ row: PlannedSet, _ progress: DayProgress, toKg: (Double) -> Double = { $0 }) -> PerformedSet {
    let weight: Double
    if let text = progress.weightText[row.key] {
      // Ô đã có chữ thì chữ thắng kế hoạch — kể cả ô bị xoá trống: `Number("")`
      // của baseline là 0, tức bodyweight, không phải "quay về kế hoạch".
      if let remote = progress.remoteWeight[row.key], remote.text == text {
        weight = remote.kg
      } else {
        let v = Double(text.trimmingCharacters(in: .whitespaces))
        weight = v.map { $0.isFinite && $0 > 0 ? toKg($0) : 0 } ?? 0
      }
    } else {
      weight = row.weightKg
    }
    let entry = RepEntry.parse(progress.repsText[row.key] ?? String(row.reps))
    return PerformedSet(weightKg: weight, reps: entry.isEntered ? entry.reps : row.reps, durationSec: entry.durationSec)
  }

  /// Hàng đủ để tick: có tên bài và có reps hoặc thời gian giữ (`rowReady`).
  public static func isReady(_ row: PlannedSet, _ progress: DayProgress) -> Bool {
    guard !row.exerciseName.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    let p = performed(row, progress)
    return p.reps > 0 || (p.durationSec ?? 0) > 0
  }

  /// Hàng theo thứ tự bài người dùng đã kéo (`order`): các hàng của một bài
  /// đi liền nhau, bài có trong `order` theo đúng thứ tự ấy, bài chưa có (bài
  /// vừa thêm) giữ chỗ tương đối của nó ở sau. Thứ tự set trong bài giữ nguyên.
  ///
  /// Rows that joined another exercise (`group`) are always pulled next to it,
  /// even with no saved order.
  public static func ordered(_ rows: [PlannedSet], by order: [String]) -> [PlannedSet] {
    guard !order.isEmpty || rows.contains(where: { $0.group != nil }) else { return rows }
    var keys: [String] = []
    var groups: [String: [PlannedSet]] = [:]
    for r in rows {
      let k = WorkoutFocus.exerciseKey(r)
      if groups[k] == nil { keys.append(k) }
      groups[k, default: []].append(r)
    }
    let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
    let sorted = keys.enumerated().sorted { a, b in
      (rank[a.element] ?? order.count + a.offset, a.offset) < (rank[b.element] ?? order.count + b.offset, b.offset)
    }
    return sorted.flatMap { groups[$0.element] ?? [] }
  }

  /// The target RPE of a set: set in the workout, else the plan's.
  ///
  /// RPE mục tiêu của hàng: đặt trong buổi, không thì theo kế hoạch.
  public static func targetRpe(_ row: PlannedSet, _ progress: DayProgress) -> Int {
    progress.targetRpe[row.key] ?? row.plannedRpe
  }

  /// Hàng có là set khởi động không: ghi đè trong buổi, không thì theo kế hoạch.
  public static func isWarmup(_ row: PlannedSet, _ progress: DayProgress) -> Bool {
    progress.warmup[row.key] ?? row.warmup
  }

  /// Đổi một hàng thành / khỏi set khởi động. Về đúng kế hoạch thì bỏ khoá.
  public static func toggleWarmup(_ row: PlannedSet, _ progress: inout DayProgress) {
    let next = !isWarmup(row, progress)
    progress.warmup[row.key] = next == row.warmup ? nil : next
  }

  /// Số set làm việc của hàng trong bài (1, 2, 3…, bỏ qua khởi động); `nil`
  /// cho set khởi động. `rows`: các hàng của MỘT bài, đúng thứ tự.
  public static func workingNumber(_ row: PlannedSet, in rows: [PlannedSet], _ progress: DayProgress) -> Int? {
    guard !isWarmup(row, progress) else { return nil }
    var n = 0
    for r in rows where !isWarmup(r, progress) {
      n += 1
      if r.key == row.key { return n }
    }
    return nil
  }

  /// Thời gian nghỉ của hàng: ghi đè trong ngày, không thì theo kế hoạch.
  public static func restSeconds(_ row: PlannedSet, _ progress: DayProgress) -> Int {
    progress.rest[row.key] ?? row.plannedRest
  }

  /// Bài kế tiếp mà quãng nghỉ chuẩn bị cho (RT-12): hàng NGAY SAU trong danh
  /// sách, không phải `ordinal + 1` — set cuối của một bài thì set kế thuộc
  /// bài khác. Hết danh sách thì không bịa ra gì.
  public static func next(after row: PlannedSet, in rows: [PlannedSet]) -> PlannedSet? {
    guard let i = rows.firstIndex(where: { $0.key == row.key }), i + 1 < rows.count else { return nil }
    return rows[i + 1]
  }

  /// Tick / bỏ tick một hàng (`doToggle`, `day-plan.tsx:1118`).
  ///
  /// Trả về việc phải làm với quãng nghỉ:
  /// - tick BẬT một hàng có nghỉ > 0 → bắt đầu nghỉ (RT-1);
  /// - mọi trường hợp khác (bỏ tick, hoặc hàng nghỉ 0) → huỷ quãng nghỉ đang
  ///   chạy, nếu có (RT-2, RT-3: `startRest(null)` của baseline).
  @discardableResult
  public static func toggle(_ row: PlannedSet, _ progress: inout DayProgress) -> RestEvent {
    let ticked = !(progress.done[row.key] ?? false)
    progress.done[row.key] = ticked
    let secs = restSeconds(row, progress)
    return ticked && secs > 0 ? .start(seconds: secs) : .cancel
  }

  /// Set vừa xong mang tạ và reps sang set kế của CÙNG bài (Kiệt 27/10, mock
  /// 14/10 "một chạm điền sẵn"): set sau chỉ còn một chạm "Xong set", số vẫn
  /// hiện và sửa được. Như Strong / Hevy.
  ///
  /// - Đích: hàng chưa tích ĐẦU TIÊN sau `row` của cùng bài, cùng loại (khởi
  ///   động / làm việc) — tạ khởi động không sang set làm việc.
  /// - Chỉ điền ô người dùng CHƯA gõ (`nil`); ô đã gõ — kể cả xoá trống — giữ.
  /// - Tạ chỉ mang khi set vừa xong có tạ > 0: bài không tạ để ô tạ trống.
  /// - Chỉ mang chữ người dùng đã gõ: ô theo kế hoạch thì set kế cũng theo
  ///   kế hoạch của nó (kế hoạch kim tự tháp không bị san phẳng).
  public static func carryForward(from row: PlannedSet, in rows: [PlannedSet], _ progress: inout DayProgress) {
    guard progress.done[row.key] == true, let target = carryTarget(from: row, in: rows, progress) else { return }
    if progress.weightText[target.key] == nil, let w = progress.weightText[row.key], performed(row, progress).weightKg > 0 {
      progress.weightText[target.key] = w
      if let remote = progress.remoteWeight[row.key], remote.text == w {
        progress.remoteWeight[target.key] = remote
      }
    }
    if progress.repsText[target.key] == nil, let r = progress.repsText[row.key], RepEntry.parse(r).isEntered {
      progress.repsText[target.key] = r
    }
  }

  /// The set that receives the numbers of `row`: the next open set of the same exercise and the same kind (warm-up or
  /// working).
  static func carryTarget(from row: PlannedSet, in rows: [PlannedSet], _ progress: DayProgress) -> PlannedSet? {
    guard let i = rows.firstIndex(where: { $0.key == row.key }) else { return nil }
    let key = WorkoutFocus.exerciseKey(row)
    let warm = isWarmup(row, progress)
    return rows[(i + 1)...].first {
      WorkoutFocus.exerciseKey($0) == key && isWarmup($0, progress) == warm && progress.done[$0.key] != true
    }
  }

  /// Chỉnh thời gian nghỉ của một hàng (RT-16): kẹp [0, 600].
  public static func setRest(_ seconds: Int, for row: PlannedSet, _ progress: inout DayProgress) {
    progress.rest[row.key] = RestTimer.clampPlanned(seconds)
  }
}

/// Stores day progress: keys and cleanup rules.
///
/// Lưu tiến độ theo ngày: khoá và luật dọn của baseline (`local-date.ts`).
public enum DayProgressStore {
  public static let prefix = "routine-day:"
  /// Giữ hôm nay và 13 ngày trước đó.
  public static let keepDays = 14

  public static func key(date: LocalDate, templateId: String) -> String {
    "\(prefix)\(date):\(templateId)"
  }

  /// Khoá nào đã quá hạn. Ngày THỨ 14 trở về trước là ngoài cửa sổ (`<=`,
  /// không phải `<` — bản `<` từng giữ 15 ngày). Khoá có ngày không đọc được
  /// thì bỏ: đó là dạng của một bản app cũ, không còn gì để mở lại.
  public static func stale(_ keys: [String], today: LocalDate) -> [String] {
    let oldest = today.adding(days: -keepDays)
    return keys.filter { k in
      guard k.hasPrefix(prefix) else { return false }
      let rest = k.dropFirst(prefix.count)
      let datePart = rest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
      guard let date = LocalDate(datePart) else { return true }
      return date <= oldest
    }
  }
}
