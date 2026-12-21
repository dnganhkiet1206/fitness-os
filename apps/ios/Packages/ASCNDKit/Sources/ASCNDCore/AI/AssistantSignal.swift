public import Foundation
public import Observation

/// `useAssistantSignal` @ fac9ac2: hôm nay dưới dạng `suggestionsFor` đọc —
/// hàng `daily_logs` của hôm nay, hồ sơ (mục tiêu calo / đạm) và buổi tập gần
/// nhất. Thẻ chip của Trợ lý và màn chat trống dùng CÙNG một tín hiệu, nên
/// cùng bốn chip.
extension AssistantSuggestions.Signal {
  /// Dựng từ ba lượt đọc (thiếu hàng nào thì như RN: `undefined`).
  public static func from(
    log: JSONValue?, profile: JSONValue?, lastWorkoutAt: JSONValue?, today: LocalDate, in tz: TimeZone,
    hasRecovery recovery: (String?) -> Bool = { _ in false }
  ) -> Self {
    let kcalTarget = MacroTargets.calorieTarget(text(profile?["tdee_target_kcal"]))
    // `macroTargetsFor(profile).protein`: đạm đã đặt, không thì 27 % calo / 4.
    let protein = MacroTargets.stored(text(profile?["macro_protein_g"])) ?? MacroTargets.defaultProtein(kcal: kcalTarget)
    // `daysSince`: ngày lịch, không phải mili giây; chưa ghi buổi nào → nil.
    var days: Int?
    if let last = lastWorkoutAt, JS.truthyValue(last) {
      let ms = DailyLog.millis(last)
      // Ngày hỏng: JS ra NaN, không luật nào bắn — ở đây là `nil`.
      days = ms.isFinite ? max(0, today.daysSinceEpoch - LocalDate(EpochMillis(Int64(ms)), in: tz).daysSinceEpoch) : nil
    }
    var score: Int?
    if JS.present(log?["readiness_score"]) {
      let v = JS.round(JS.number(log?["readiness_score"]))
      score = v.isFinite ? Int(v) : nil
    }
    return Self(
      readiness: score,
      status: log?["readiness_status"]?.stringValue,
      acwr: JS.present(log?["acwr"]) ? JS.number(log?["acwr"]) : nil,
      sleepMin: or0(JS.number(log?["sleep_duration_min"])),
      kcal: JS.round(or0(JS.number(log?["kcal"]))),
      kcalTarget: kcalTarget,
      proteinG: or0(JS.number(log?["protein_g"])),
      proteinTarget: protein,
      steps: or0(JS.number(log?["steps"])),
      daysSinceWorkout: days,
      // `typeof profile?.name === 'string' ? profile.name.trim() : ''`.
      name: profile?["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      hasRecovery: recovery(log?["readiness_explain"]?.stringValue),
      // Ô trống / null là chưa ghi; chỉ số > 0 mới là đã ghi (KOA-T03).
      hasNutrition: or0(JS.number(log?["kcal"])) > 0 || or0(JS.number(log?["protein_g"])) > 0)
  }

  /// `Number(x) || 0`.
  private static func or0(_ x: Double) -> Double { JS.truthy(x) ? x : 0 }

  /// Ô hồ sơ → chữ cho `stored` (số hoặc chuỗi số đều được, như `Number(v)`).
  private static func text(_ v: JSONValue?) -> String {
    switch v {
    case .number(let n)?: ReadinessEngine.jsString(n)
    case .string(let s)?: s
    default: ""
    }
  }
}

extension JS {
  /// Tính "truthy" của một ô JSON (`if (last)`).
  static func truthyValue(_ v: JSONValue) -> Bool {
    switch v {
    case .null: false
    case .string(let s): !s.isEmpty
    case .number(let n): truthy(n)
    case .bool(let b): b
    default: true
    }
  }
}

/// Today's signals of ONE account for suggestion chips (read failures still show four generic chips).
///
/// Tín hiệu hôm nay của MỘT tài khoản cho chip gợi ý. Đọc hỏng → không có
/// tín hiệu → chip vẫn có (bốn câu chung), như RN khi query chưa có dữ liệu.
@MainActor @Observable
public final class AssistantSignalBook {
  public let userId: String
  public private(set) var today: LocalDate
  public private(set) var signal = AssistantSuggestions.Signal()
  /// Nhịp tim của mẫu sinh trắc MỚI NHẤT hôm nay (`useTodayBiometrics`); `nil`
  /// khi chưa có mẫu hoặc mẫu ấy không có nhịp tim — ô hiện "—", không phải 0.
  public private(set) var heartRate: Int?
  /// Dấu "đã ghi ngủ / đã ăn / đã tập" của hôm nay cho insight
  /// (`SmartNudges.stamp`); `nil` khi chưa đọc xong lượt nào.
  public private(set) var nudgeStamp: String?
  /// Hôm nay đã ghi gì — để Koa chỉ gợi ý ghi thứ còn thiếu (`CoachLogPrompt`).
  /// `nil` khi chưa đọc xong.
  public private(set) var logged: CoachLogPrompt.LoggedToday?
  /// Bảy ngày trước hôm nay cho thẻ Insight (trung bình); `nil` khi chưa đọc / hỏng.
  public private(set) var week: InsightHighlight.Week?
  /// Nước hôm nay + mục tiêu ngủ / nước của hồ sơ (8 giờ, 2500 ml khi chưa đặt).
  public private(set) var waterMl: Double = 0
  public private(set) var sleepTargetMin: Double = 480
  public private(set) var waterTargetMl: Double = 2500

  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let tz: TimeZone
  @ObservationIgnored private let copy: ReadinessCard.Copy?
  @ObservationIgnored private var closed = false

  /// `copy`: bảng chữ sẵn sàng để đọc `readiness_explain` (`hasRecoverySignal`);
  /// không có thì coi như không có tín hiệu hồi phục — lời tóm tắt nói về khả
  /// năng tập, không khẳng định gì về hồi phục.
  public init(userId: String, today: LocalDate, store: any RowStore, in tz: TimeZone, copy: ReadinessCard.Copy? = nil) {
    self.userId = userId
    self.today = today
    self.store = store
    self.tz = tz
    self.copy = copy
  }

  /// Lời chào + tóm tắt của hôm nay (`briefFor`).
  public func brief(hour: Int) -> AssistantBrief.Brief { AssistantBrief.brief(for: signal, hour: hour) }

  public func close() { closed = true }

  public var suggestions: [AssistantSuggestions.Suggestion] { AssistantSuggestions.suggestions(for: signal) }

  public func move(to day: LocalDate) async {
    today = day
    await load()
  }

  public func load() async {
    let store = self.store
    let user = JSONValue.string(userId)
    let day = today
    async let log = Self.read(
      store,
      RowQuery(
        table: "daily_logs", columns: "*", filters: [.eq("user_id", user), .eq("date", .string(day.description))],
        mode: .maybeSingle))
    async let profile = Self.read(
      store,
      RowQuery(
        table: "profiles", columns: "name, tdee_target_kcal, macro_protein_g, sleep_target_hours, water_target_ml", filters: [.eq("user_id", user)],
        mode: .maybeSingle))
    async let last = Self.read(
      store,
      RowQuery(
        table: "workout_sessions", columns: "date_time", filters: [.eq("user_id", user)],
        order: RowQuery.Order(column: "date_time", ascending: false), limit: 1))
    let window = DailyLog.dayRange(day, in: tz)
    async let bio = Self.read(
      store,
      RowQuery(
        table: "biometric_samples", columns: "date_time, hr_bpm",
        filters: [.eq("user_id", user), .gte("date_time", .string(window.start)), .lt("date_time", .string(window.end))],
        order: RowQuery.Order(column: "date_time", ascending: false), limit: 1, mode: .maybeSingle))
    async let meals = Self.readAll(
      store,
      RowQuery(
        table: "meal_entries", columns: "meal_type",
        filters: [.eq("user_id", user), .gte("date_time", .string(window.start)), .lt("date_time", .string(window.end))]))
    async let weighed = Self.read(
      store,
      RowQuery(
        table: "weight_logs", columns: "date, weight_kg",
        filters: [.eq("user_id", user), .eq("date", .string(day.description))], limit: 1))
    async let history = Self.readAll(
      store,
      RowQuery(
        table: "daily_logs", columns: InsightHighlight.Week.columns,
        filters: [.eq("user_id", user)] + AverageWindow.dateFilters(before: day)))
    let (l, p, w, b) = await (log, profile, last, bio)
    let past = await history
    let (m, wt) = await (meals, weighed)
    guard !closed, day == today else { return }
    // Đọc bữa hỏng thì không biết hôm nay đã ghi gì — không gợi ý (`logged` nil).
    // `l` nil = hôm nay chưa có dòng nào (mọi số 0).
    if let m {
      let kg = JS.number(wt?["weight_kg"])
      logged = CoachLogPrompt.LoggedToday(
        sleepMin: max(0, JS.number(l?["sleep_duration_min"])),
        workout: JS.number(l?["workout_count"]) > 0,
        waterMl: max(0, JS.number(l?["water_ml"])),
        weightKg: kg > 0 ? kg : nil,
        meals: Set(m.compactMap { $0["meal_type"]?.stringValue }))
    } else {
      logged = nil
    }
    // `bio?.hr_bpm != null ? Math.round(Number(bio.hr_bpm)) : null`.
    if JS.present(b?["hr_bpm"]) {
      let v = JS.round(JS.number(b?["hr_bpm"]))
      heartRate = v.isFinite ? Int(v) : nil
    } else {
      heartRate = nil
    }
    week = past.map { InsightHighlight.week($0, today: day) }
    waterMl = max(0, JS.number(l?["water_ml"]))
    let hours = JS.number(p?["sleep_target_hours"])
    sleepTargetMin = hours.isFinite && hours > 0 ? hours * 60 : 480
    let water = JS.number(p?["water_target_ml"])
    waterTargetMl = water.isFinite && water > 0 ? water : 2500
    nudgeStamp = SmartNudges.stamp(l)
    let copy = self.copy
    signal = .from(
      log: l, profile: p, lastWorkoutAt: w?["date_time"], today: day, in: tz,
      hasRecovery: { explain in copy.map { ReadinessCard.hasRecoverySignal(explain, copy: $0) } ?? false })
  }

  /// Mọi dòng; hỏng → `nil`.
  nonisolated private static func readAll(_ store: any RowStore, _ q: RowQuery) async -> [JSONValue]? {
    try? await store.select(q)
  }

  /// Một lượt đọc; hỏng → `nil` (RN: `data` của query là `undefined`).
  nonisolated private static func read(_ store: any RowStore, _ q: RowQuery) async -> JSONValue? {
    guard let rows = try? await store.select(q) else { return nil }
    return rows.first
  }
}
