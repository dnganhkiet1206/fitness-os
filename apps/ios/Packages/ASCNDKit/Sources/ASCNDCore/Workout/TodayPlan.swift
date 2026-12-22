public import Foundation

/// Kế hoạch tập của một ngày, đọc từ dữ liệu thật của người dùng (#270).
///
/// Nguồn baseline (`fac9ac2`):
/// - `routine_days` (`use-library.ts:349`): bảy hàng, `UNIQUE(user_id, day_of_week)`,
///   Thứ Hai = 0 (`routineIndex`, `local-date.ts:188`). Kế hoạch là một mẫu
///   LẶP theo tuần, không có cột ngày.
/// - `workout_templates.exercises`: JSONB tự do (`template-list.tsx:62`).
/// - `expand()` (`day-plan.tsx:547`): bài → các hàng set.
/// - `dayStateOf` (`week-strip.tsx:137`): trạng thái của một ngày.

/// One exercise in a template, sanitised.
///
/// Một bài trong template, đã làm sạch.
public struct TemplateExercise: Sendable, Hashable, Codable {
  public let exerciseId: String?
  public let exerciseName: String
  public let sets: Int
  public let reps: Int
  public let weightKg: Double
  public let rpe: Int
  public let restSeconds: Int
  /// Set khởi động trước các set làm việc (18/10, chủ dự án). Được ghi và hiện
  /// với ngọn lửa, nhưng không tính khối lượng, kỷ lục, số set, "Lần trước".
  public let warmupSets: Int

  public init(
    exerciseId: String? = nil, exerciseName: String, sets: Int, reps: Int, weightKg: Double,
    rpe: Int = WorkoutPlanning.defaultRpe, restSeconds: Int = WorkoutPlanning.defaultRest, warmupSets: Int = 0
  ) {
    self.exerciseId = exerciseId
    self.exerciseName = exerciseName
    self.sets = sets
    self.reps = reps
    self.weightKg = weightKg
    self.rpe = rpe
    self.restSeconds = restSeconds
    self.warmupSets = min(WorkoutPlanning.maxWarmupSets, max(0, warmupSets))
  }

  /// Cache cũ (trước 18/10) không có `warmupSets` → 0.
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    exerciseId = try c.decodeIfPresent(String.self, forKey: .exerciseId)
    exerciseName = try c.decode(String.self, forKey: .exerciseName)
    sets = try c.decode(Int.self, forKey: .sets)
    reps = try c.decode(Int.self, forKey: .reps)
    weightKg = try c.decode(Double.self, forKey: .weightKg)
    rpe = try c.decode(Int.self, forKey: .rpe)
    restSeconds = try c.decode(Int.self, forKey: .restSeconds)
    warmupSets = try c.decodeIfPresent(Int.self, forKey: .warmupSets) ?? 0
  }

  /// Đọc một phần tử của `workout_templates.exercises`, khoan dung như baseline:
  /// thiếu trường nào thì lấy mặc định của trường ấy.
  ///
  /// `sets` không đọc được: baseline ra `NaN`, `Math.max(1, Math.min(20, NaN))`
  /// vẫn là `NaN`, vòng `n < NaN` chạy 0 lần — **bài biến mất khỏi buổi tập**
  /// mà không có lỗi nào. Native lấy 1, như khi trường bị thiếu.
  /// (RN BUG FOUND → test `unreadableSetCountKeepsTheExercise`.)
  public init(json: JSONValue) {
    let id = json["exerciseId"]?.stringValue ?? ""
    exerciseId = id.isEmpty ? nil : id  // `exerciseId || undefined`
    exerciseName = json["exerciseName"]?.stringValue ?? ""
    sets = min(WorkoutPlanning.maxSets, max(1, Self.jsRound(Self.number(json["sets"]) ?? 1)))
    reps = Self.jsRound(Self.number(json["reps"]) ?? 0)
    weightKg = Self.number(json["weight"]) ?? 0
    rpe = Self.jsRound(Self.number(json["rpe"]) ?? Double(WorkoutPlanning.defaultRpe))
    restSeconds = Self.jsRound(Self.number(json["restSeconds"]) ?? Double(WorkoutPlanning.defaultRest))
    // Trường mới (18/10): bản web / RN không biết nó và bỏ qua khi đọc.
    let w = Self.jsRound(Self.number(json["warmupSets"]) ?? 0)
    warmupSets = min(WorkoutPlanning.maxWarmupSets, max(0, w))
  }

  /// Một phần tử của `exercises` như builder ghi (`TemplateExercise` của
  /// `use-library.ts:279`). `exerciseId` thiếu thì bỏ trường — đọc lại ra `nil`
  /// như `exerciseId || undefined`. Đọc lại bằng `init(json:)` ra đúng giá trị này.
  public var json: JSONValue {
    var o: [String: JSONValue] = [
      "exerciseName": .string(exerciseName),
      "sets": .number(Double(sets)),
      "reps": .number(Double(reps)),
      "weight": .number(WorkoutMath.round2(weightKg)),
      "rpe": .number(Double(rpe)),
      "restSeconds": .number(Double(restSeconds)),
    ]
    if let exerciseId { o["exerciseId"] = .string(exerciseId) }
    // Chỉ ghi khi có: template không khởi động giữ đúng JSON như trước.
    if warmupSets > 0 { o["warmupSets"] = .number(Double(warmupSets)) }
    return .object(o)
  }

  /// Số từ JSON: số hữu hạn, hoặc chuỗi số (JS ép kiểu chuỗi khi làm toán).
  /// `null`, thiếu, hay chữ không phải số → `nil` (dùng mặc định).
  static func number(_ v: JSONValue?) -> Double? {
    switch v {
    case .number(let n)? where n.isFinite: return n
    case .string(let s)?:
      let t = s.trimmingCharacters(in: .whitespaces)
      guard let n = Double(t), n.isFinite else { return nil }
      return n
    default: return nil
    }
  }

  /// `Math.round` của JS: nửa làm tròn LÊN (−2.5 → −2), khác `.rounded()`.
  static func jsRound(_ x: Double) -> Int {
    let r = (x + 0.5).rounded(.down)
    guard r.isFinite, abs(r) < 1e15 else { return 0 }
    return Int(r)
  }
}

public struct WorkoutTemplate: Sendable, Hashable, Codable, Identifiable {
  public let id: String
  public let name: String
  public let exercises: [TemplateExercise]
  /// `workout_templates.type` (`'custom'` khi thiếu, `use-library.ts:311`).
  /// Tuỳ chọn để cache cũ (trước #401) vẫn đọc được.
  public let type: String?
  /// `created_at` — danh sách template xếp mới trước (`newestFirst`,
  /// `template-list.tsx:155`). `nil`: cache cũ, hoặc template vừa tạo trên
  /// máy chưa có giờ của server.
  public let createdAt: EpochMillis?

  public init(
    id: String, name: String, exercises: [TemplateExercise], type: String? = nil, createdAt: EpochMillis? = nil
  ) {
    self.id = id
    self.name = name
    self.exercises = exercises
    self.type = type
    self.createdAt = createdAt
  }

  /// Was this template already there on `day`? The weekly schedule repeats backwards for ever, so without this a plan
  /// made today would show sessions "missed" earlier in the week. Unknown creation time counts as "yes".
  ///
  /// Mẫu đã có từ ngày ấy chưa. Lịch tuần lặp về quá khứ, nên lịch vừa lập hôm nay từng bị tính là đã lỡ buổi hôm qua.
  public func existed(on day: LocalDate, in tz: TimeZone = .current) -> Bool {
    createdAt.map { LocalDate($0, in: tz) <= day } ?? true
  }

  /// `exercises` không phải mảng → không có bài nào (`Array.isArray`, `day-plan.tsx:722`).
  public init(
    id: String, name: String, exercisesJSON: JSONValue?, type: String? = nil, createdAt: EpochMillis? = nil
  ) {
    var list: [TemplateExercise] = []
    if case .array(let a)? = exercisesJSON {
      list = a.map(TemplateExercise.init(json:))
    }
    self.init(id: id, name: name, exercises: list, type: type, createdAt: createdAt)
  }
}

/// One `routine_days` row.
///
/// Một hàng `routine_days`.
public struct RoutineDay: Sendable, Hashable, Codable {
  /// 0 = Thứ Hai … 6 = Chủ Nhật.
  public let dayOfWeek: Int
  public let isRest: Bool
  public let isDeload: Bool
  public let templateId: String?
  /// Planned workout time of this weekday, minutes after local midnight (`routine_days.start_time`);
  /// `nil` = not set. Giờ tập dự định của thứ này (phút từ 0:00), `nil` = chưa đặt.
  public let startMinute: Int?

  public init(dayOfWeek: Int, isRest: Bool, isDeload: Bool = false, templateId: String?, startMinute: Int? = nil) {
    self.dayOfWeek = dayOfWeek
    self.isRest = isRest
    self.isDeload = isDeload
    self.templateId = templateId
    self.startMinute = startMinute
  }
}

/// The state of a day.
///
/// Trạng thái của một ngày (`dayStateOf`).
public enum DayStatus: String, Sendable, Hashable, Codable {
  /// Có buổi, chưa tập, chưa qua.
  case todo
  case done
  /// Có buổi, ngày đã qua, không có buổi nào được ghi.
  case missed
  /// Ngày nghỉ người dùng đã chọn.
  case rest
  /// Chưa lên lịch. KHÁC ngày nghỉ: chưa quyết định (#215).
  case unplanned
}

/// The plan of one day — what Today shows and the workout screen opens.
///
/// Kế hoạch của một ngày — thứ màn Today (C-4) hiển thị và màn tập mở ra.
public struct TodayPlan: Sendable, Hashable {
  public let date: LocalDate
  public let status: DayStatus
  /// `nil` ⇔ `rest` / `unplanned`.
  public let template: WorkoutTemplate?
  /// Chỉ là huy hiệu ở baseline — không đổi tạ hay số set.
  public let isDeload: Bool

  /// Kế hoạch cho `WorkoutSessionController`, `nil` khi không có buổi.
  public var sessionPlan: WorkoutSessionController.Plan? {
    guard let template else { return nil }
    return .init(
      date: date, templateId: template.id, templateName: template.name,
      rows: WorkoutPlanning.rows(template.exercises))
  }
}

/// Data read from the server, cached as-is so the plan is available offline.
///
/// Bộ dữ liệu đọc từ server, lưu nguyên vào cache để mở app offline vẫn có kế
/// hoạch (read model local-first).
public struct TemplateSnapshot: Sendable, Hashable, Codable {
  public let routine: [RoutineDay]
  public let templates: [WorkoutTemplate]
  /// Đổi lịch theo ngày (`plan_day_overrides`, GĐ1) — thắng `routine` cho đúng ngày.
  public let overrides: [DayOverride]
  /// Server có bảng `plan_day_overrides` (đọc được lần gần nhất). Chưa có — migration
  /// chưa deploy — thì app KHÔNG cho dời / đổi ngày nghỉ: lệnh ghi sẽ bị server từ
  /// chối và kẹt trong hàng đợi.
  public let overridesSupported: Bool
  /// The server has `routine_days.start_time` (migration 20261203120000). Until it does, the app
  /// never sends the column (the upsert would be refused and stick in the outbox).
  /// Server có cột giờ tập của lịch tuần; chưa có thì app không cho đặt giờ.
  public let startTimeSupported: Bool
  public let fetchedAt: EpochMillis

  public init(
    routine: [RoutineDay], templates: [WorkoutTemplate], overrides: [DayOverride] = [], overridesSupported: Bool = false,
    startTimeSupported: Bool = false, fetchedAt: EpochMillis
  ) {
    self.routine = routine
    self.templates = templates
    self.overrides = overrides
    self.overridesSupported = overridesSupported
    self.startTimeSupported = startTimeSupported
    self.fetchedAt = fetchedAt
  }

  enum CodingKeys: String, CodingKey { case routine, templates, overrides, overridesSupported, startTimeSupported, fetchedAt }

  /// Cache cũ (trước GĐ1) không có `overrides` — đọc ra rỗng, không hỏng cache.
  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    routine = try c.decode([RoutineDay].self, forKey: .routine)
    templates = try c.decode([WorkoutTemplate].self, forKey: .templates)
    overrides = try c.decodeIfPresent([DayOverride].self, forKey: .overrides) ?? []
    overridesSupported = try c.decodeIfPresent(Bool.self, forKey: .overridesSupported) ?? false
    startTimeSupported = try c.decodeIfPresent(Bool.self, forKey: .startTimeSupported) ?? false
    fetchedAt = try c.decode(EpochMillis.self, forKey: .fetchedAt)
  }

  public func plan(for date: LocalDate, today: LocalDate, trained: Set<LocalDate> = []) -> TodayPlan {
    WorkoutPlanning.plan(
      for: date, today: today, routine: routine, templates: templates, trained: trained,
      override: override(on: date))
  }

  /// The plan as a week view shows it: a past day on which the session did not exist yet is "not scheduled", not
  /// "missed". The weekly schedule repeats backwards for ever, so `plan(for:)` alone calls Monday missed in a schedule
  /// made on Tuesday. Koa's Week and the 7-day target keep using `plan(for:)`: their target must not shrink.
  ///
  /// Kế hoạch để HIỆN trên dải tuần. Ngày đã tập, ngày đổi lịch riêng và ngày chưa tới giữ nguyên.
  public func shownPlan(
    for date: LocalDate, today: LocalDate, trained: Set<LocalDate> = [], in tz: TimeZone = .current
  ) -> TodayPlan {
    let p = plan(for: date, today: today, trained: trained)
    guard p.status == .missed, override(on: date) == nil, p.template?.existed(on: date, in: tz) == false else { return p }
    return TodayPlan(date: date, status: .unplanned, template: nil, isDeload: false)
  }
}

public enum WorkoutPlanning {
  /// `DEFAULT_REST`, `DEFAULT_RPE` (`prescription.ts:29`).
  public static let defaultRest = 90
  public static let defaultRpe = 7
  /// Trần số set mỗi bài (`expand`): JSON tự do có thể chứa 4000.
  public static let maxSets = 20
  /// Trần set khởi động mỗi bài.
  public static let maxWarmupSets = 5

  /// Thứ Hai = 0 (`(getDay() + 6) % 7`). 1970-01-01 là Thứ Năm (= 3).
  public static func routineIndex(_ date: LocalDate) -> Int {
    date.mondayIndex
  }

  /// `expand()`: mỗi bài thành `sets` hàng; khoá `"<bài>-<hiệp>"` theo VỊ TRÍ
  /// như baseline, để điểm quay lại ghi bởi bản nào cũng trỏ đúng hàng.
  ///
  /// Set khởi động (18/10) đứng trước, khoá riêng `"<bài>-w<n>"` — thêm / bớt
  /// khởi động không làm lệch khoá (và điểm quay lại) của set làm việc. Tạ tăng
  /// dần 50% → 80% tạ làm việc, làm tròn 2,5 kg; nghỉ tối đa 60 giây.
  public static func rows(_ exercises: [TemplateExercise]) -> [PlannedSet] {
    var rows: [PlannedSet] = []
    for (i, ex) in exercises.enumerated() {
      for n in 0..<ex.warmupSets {
        rows.append(PlannedSet(
          key: "\(i)-w\(n)", exerciseId: ex.exerciseId, exerciseName: ex.exerciseName,
          ordinal: n + 1, of: ex.warmupSets, weightKg: warmupWeight(ex.weightKg, set: n, of: ex.warmupSets),
          reps: ex.reps, plannedRest: min(ex.restSeconds, warmupRest), plannedRpe: warmupRpe, warmup: true))
      }
      for n in 0..<ex.sets {
        rows.append(PlannedSet(
          key: "\(i)-\(n)", exerciseId: ex.exerciseId, exerciseName: ex.exerciseName,
          ordinal: n + 1, of: ex.sets, weightKg: ex.weightKg, reps: ex.reps,
          plannedRest: ex.restSeconds, plannedRpe: ex.rpe))
      }
    }
    return rows
  }

  static let warmupRest = 60
  /// RPE ghi cho set khởi động: nhẹ có chủ đích.
  static let warmupRpe = 5

  /// Tạ set khởi động thứ `set` (0-based) trong `of` set: 50% → 80% tạ làm
  /// việc, làm tròn xuống bội 2,5 kg. Bài tay không (0 kg) → 0.
  public static func warmupWeight(_ workKg: Double, set: Int, of count: Int) -> Double {
    guard workKg > 0, count > 0 else { return 0 }
    let pct = count == 1 ? 0.5 : 0.5 + 0.3 * Double(set) / Double(count - 1)
    return ((workKg * pct) / 2.5).rounded(.down) * 2.5
  }

  /// Hàng của các bài thêm trong ngày (`adHocRows`, `day-plan.tsx:509`): cùng
  /// hình dạng với hàng theo kế hoạch, nên tick, điểm quay lại, chốt, nối
  /// thêm nhận chúng mà không cần biết chúng tồn tại. Tạ và rep kế hoạch là 0
  /// — "kế hoạch không yêu cầu" — nên ô mở trống; nghỉ / RPE theo mặc định.
  /// Khoá `"x<id>-<hiệp>"`; số hiệp kẹp [1, 20] như `expand`.
  public static func adHocRows(_ list: [AdHocExercise]) -> [PlannedSet] {
    var rows: [PlannedSet] = []
    for e in list {
      let count = min(maxSets, max(1, e.sets))
      for n in 0..<count {
        rows.append(PlannedSet(
          key: "x\(e.id)-\(n)", exerciseId: e.exerciseId, exerciseName: e.name, ordinal: n + 1, of: count,
          weightKg: 0, reps: 0, plannedRest: e.rest.map { max(0, $0) } ?? defaultRest,
          plannedRpe: e.targetRpe.map { min(10, max(1, $0)) } ?? defaultRpe, adHoc: e.id, group: e.joins))
      }
    }
    return rows
  }

  /// Kế hoạch của `date`. `trained`: các ngày đã có buổi được ghi.
  ///
  /// Có buổi ⇔ ngày có `template_id`, template ấy CÒN tồn tại, và ngày không
  /// đánh dấu nghỉ — `is_rest` thắng `template_id` (`week-plan.tsx:313`).
  public static func plan(
    for date: LocalDate, today: LocalDate, routine: [RoutineDay], templates: [WorkoutTemplate],
    trained: Set<LocalDate> = [], override: DayOverride? = nil
  ) -> TodayPlan {
    let day = routine.first { $0.dayOfWeek == routineIndex(date) }
    // Đổi lịch của riêng ngày này (GĐ1) thắng lịch mẫu.
    let isRest = override?.isRest ?? day?.isRest ?? false
    let templateId = override.map(\.templateId) ?? day?.templateId
    let template = isRest ? nil : templateId.flatMap { id in templates.first { $0.id == id } }
    let status: DayStatus
    if template == nil {
      status = isRest ? .rest : .unplanned
    } else if trained.contains(date) {
      status = .done
    } else {
      status = date < today ? .missed : .todo
    }
    return TodayPlan(date: date, status: status, template: template, isDeload: day?.isDeload ?? false)
  }
}

/// Reads the plan from the server.
///
/// Đọc kế hoạch từ server (`ASCNDBackend.SupabaseTemplateSource`).
public protocol TemplateSource: Sendable {
  func fetch(userId: String) async throws -> TemplateSnapshot
}

/// Per-user on-device cache (`ASCNDStore`). Switching accounts never shows the previous user's plan.
///
/// Cache trên máy, theo người dùng (`ASCNDStore`). Đổi tài khoản không bao giờ
/// thấy kế hoạch của người trước.
public protocol TemplateCache: Sendable {
  func load(userId: String) async throws -> TemplateSnapshot?
  func save(userId: String, _ snapshot: TemplateSnapshot) async throws
}

/// Local-first read model: `cached` returns what the device has (even offline); `refresh` asks the
/// server and overwrites the cache.
///
/// Read model local-first: `cached` trả ngay thứ đang có trên máy (kể cả lúc
/// offline); `refresh` hỏi server rồi ghi đè cache. Server hỏng thì cache cũ
/// vẫn nguyên — màn vẫn mở được buổi tập.
///
/// Cache chỉ giữ bản của SERVER. Lệnh sửa kế hoạch chưa gửi (#401) sống ở
/// outbox và được áp lên mỗi lần đọc (`pendingEdits`) — một nguồn sự thật cho
/// "máy này đã sửa gì", không có bản lạc quan thứ hai trong cache để lệch.
public struct TodayRepository: Sendable {
  private let source: any TemplateSource
  private let cache: any TemplateCache
  private let edits: (any PlanWriteStore)?

  public init(source: any TemplateSource, cache: any TemplateCache, edits: (any PlanWriteStore)? = nil) {
    self.source = source
    self.cache = cache
    self.edits = edits
  }

  /// Lệnh sửa kế hoạch còn chờ gửi, theo thứ tự hàng đợi. `nil` khi không đọc
  /// được (đĩa hỏng) — người gọi giữ thứ đang có, không coi là "không có gì".
  public func pendingEdits(userId: String) async -> [OutboxEntry]? {
    guard let edits else { return [] }
    guard let all = try? await edits.pending(userId: userId) else { return nil }
    return all.filter { $0.userId == userId && PlanEdit.kinds.contains($0.kind) }
  }

  /// Thay đổi buổi tập còn chờ gửi (#429) — để "đã tập" không tính buổi đã
  /// xoá mà lệnh xoá chưa tới server. `nil` khi đọc hỏng.
  public func pendingSessionChanges(userId: String) async -> [SessionChange]? {
    await (edits as (any PendingWrites)?).changes(userId: userId)
  }

  public func cached(userId: String) async -> TemplateSnapshot? {
    try? await cache.load(userId: userId)
  }

  public func refresh(userId: String) async throws -> TemplateSnapshot {
    let fresh = try await source.fetch(userId: userId)
    try? await cache.save(userId: userId, fresh)
    return fresh
  }
}
