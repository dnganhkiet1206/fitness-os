public import Foundation

/// Personal order of the "Your day" tiles (sleep, meal, water, workout), from the user's own
/// schedule (wake time, workout time) and the real clock. Pure: the caller decides WHEN to apply
/// a new order (only while the user is not looking, so a tile never jumps under their finger).
///
/// Rules (Kiệt, 30/11/2026):
/// 1. Wake → wake + 30 min: sleep, meal, water, workout (log last night first).
/// 2. After that: meal, water, sleep, workout.
/// 3. Around the planned workout (1 h before → 3 h after): meal, water, workout, sleep —
///    an unfed user still eats and drinks before training.
/// 4. Bedtime (from `bedtimeLead` hours before bed until the next wake): an unlogged sleep tile
///    goes last — sleep is logged after waking, never pushed at bedtime (Kiệt 03/12/2026).
/// 5. "Settled" tiles go after open ones, keeping the phase order among themselves, but each
///    sort re-checks whether a logged tile is really settled: water behind the pace of its
///    target, or meals behind the pace of the calorie target, stay open. Rest day goes last.
///
/// Thứ tự thẻ "Hôm nay của bạn" theo lịch riêng và giờ thực (Kiệt 30/11/2026, thay luật
/// "giờ quen" 17/11). Hàm thuần — UI chỉ áp thứ tự mới khi người dùng không nhìn (rời trang,
/// đổi tab, app vào nền, lần mở sau), để thẻ không nhảy ngay dưới tay.
public enum DayTileOrder {
  /// Default wake hour when neither a sleep habit nor a saved profile wake time exists
  /// (`SleepLog.defaultWake`, 7:00). Giờ dậy mặc định khi app chưa biết.
  public static let defaultWakeHour = 7.0
  /// Default workout hour when a session is planned but no learned workout hour exists (18:00).
  /// Giờ tập mặc định khi hôm nay có buổi nhưng chưa học được giờ tập quen.
  public static let defaultWorkoutHour = 18.0
  /// Rule 1 lasts this long after waking (30 min). Khung "vừa dậy".
  public static let morningWindow = 0.5
  /// Workout window: from this many hours before the workout hour… Khung giờ tập: trước…
  public static let workoutLead = 1.0
  /// …to this many hours after it. …và sau giờ tập.
  public static let workoutTail = 3.0
  /// Hours awake in a day, for pacing water and meals (wake 7:00 → bed 23:00).
  public static let awakeHours = 16.0
  /// Water should be fully drunk this many hours after waking (2 h before bed).
  public static let waterDoneByHours = 14.0
  /// Bedtime starts this many hours before bed (`awakeHours` after waking: 21:00 for wake 7:00).
  /// Từ đây tới giờ dậy hôm sau, thẻ Giấc ngủ chưa ghi xuống cuối (Kiệt 03/12: không ưu tiên ghi ngủ
  /// vào giờ đi ngủ).
  public static let bedtimeLead = 2.0
  /// A logged tile counts as settled when at least this share of its paced amount is reached.
  public static let paceSlack = 0.7

  public struct Context: Sendable, Hashable {
    /// Current clock hour, 0…24. Giờ hiện tại.
    public var now: Double
    /// Wake hour, 0…24. Giờ dậy.
    public var wake: Double
    /// Workout hour, 0…24; `nil` = unknown (uses `defaultWorkoutHour` when a session is planned).
    public var workout: Double?
    public var states: [DayCheckIn.Item: DayCheckIn.State]
    public var waterMl: Double
    public var waterTargetMl: Double
    /// Calories eaten today and the daily target; `kcalTarget <= 0` = no meal pacing.
    public var kcal: Double
    public var kcalTarget: Double

    public init(
      now: Double, wake: Double = DayTileOrder.defaultWakeHour, workout: Double? = nil,
      states: [DayCheckIn.Item: DayCheckIn.State], waterMl: Double = 0, waterTargetMl: Double = 0,
      kcal: Double = 0, kcalTarget: Double = 0
    ) {
      self.now = now
      self.wake = wake
      self.workout = workout
      self.states = states
      self.waterMl = waterMl
      self.waterTargetMl = waterTargetMl
      self.kcal = kcal
      self.kcalTarget = kcalTarget
    }
  }

  public enum Phase: Sendable, Hashable { case justWoke, day, workout }

  /// Hours since waking, 0…24 (wraps: 3:00 with wake 7:00 = 20 h, i.e. late night).
  public static func awake(_ c: Context) -> Double { UserRhythm.forward(c.wake, c.now) }

  public static func phase(_ c: Context) -> Phase {
    let t = awake(c)
    if t < morningWindow { return .justWoke }
    let planned = (c.states[.workout] ?? .todo) != .rest
    if planned, t < awakeHours {
      let w = c.workout ?? defaultWorkoutHour
      if UserRhythm.forward(c.now, w) <= workoutLead || UserRhythm.forward(w, c.now) <= workoutTail { return .workout }
    }
    return .day
  }

  static func phaseOrder(_ p: Phase) -> [DayCheckIn.Item] {
    switch p {
    case .justWoke: [.sleep, .meal, .water, .workout]
    case .day: [.meal, .water, .sleep, .workout]
    case .workout: [.meal, .water, .workout, .sleep]
    }
  }

  /// Water the user should have drunk by now (ml), linear from waking to `waterDoneByHours`.
  public static func waterPaceMl(_ c: Context) -> Double {
    let t = awake(c)
    guard t < awakeHours else { return c.waterTargetMl }
    return c.waterTargetMl * min(1, t / waterDoneByHours)
  }

  /// Share of the day's calories expected by now: breakfast, lunch (wake + 5 h), dinner (wake + 11 h).
  public static func mealShare(_ c: Context) -> Double {
    let t = awake(c)
    if t >= awakeHours { return 1 }
    return t < 5 ? 0.25 : t < 11 ? 0.6 : 1
  }

  /// A tile that is logged AND not behind its pace. Đã ghi và không tụt sau nhịp của mục tiêu.
  public static func settled(_ item: DayCheckIn.Item, _ c: Context) -> Bool {
    // đã ghi mà chưa đủ mục tiêu (`.partial`) vẫn xét theo nhịp trong ngày
    guard [.done, .partial].contains(c.states[item] ?? .todo) else { return false }
    switch item {
    case .water:
      guard c.waterTargetMl > 0 else { return true }
      return c.waterMl >= c.waterTargetMl || c.waterMl >= paceSlack * waterPaceMl(c)
    case .meal:
      guard c.kcalTarget > 0 else { return true }
      return c.kcal >= paceSlack * mealShare(c) * c.kcalTarget
    case .sleep, .workout:
      return true
    }
  }

  /// Open tiles in phase order, then settled ones in phase order, then a rest-day workout.
  public static func order(_ c: Context) -> [DayCheckIn.Item] {
    let base = phaseOrder(phase(c))
    let rest = base.filter { c.states[$0] == .rest }
    let live = base.filter { c.states[$0] != .rest }
    let open = live.filter { !settled($0, c) }
    // Giờ đi ngủ: thẻ ngủ chưa ghi đứng sau cả việc đã xong — kể cả khi nó là việc duy nhất còn mở.
    let lateSleep = bedtime(c) ? open.filter { $0 == .sleep } : []
    return open.filter { !lateSleep.contains($0) } + live.filter { settled($0, c) } + lateSleep + rest
  }

  /// From `bedtimeLead` hours before bed until the next wake. Giờ đi ngủ → sáng hôm sau.
  public static func bedtime(_ c: Context) -> Bool { awake(c) >= awakeHours - bedtimeLead }

  // MARK: - Workout hour of a weekday (learned from logged sessions)

  /// Weeks of workout history read to learn the workout hour of each weekday.
  public static let workoutHistoryWeeks = 8
  /// Sessions on the same weekday needed before that weekday has its own workout hour.
  public static let weekdayMinSessions = 2

  /// Recent workout sessions (time, and what tells a walk from a session), for `workoutHour(sessions:on:in:)`.
  /// Thời điểm các buổi tập gần đây (8 tuần) — học giờ tập riêng từng thứ trong tuần, vì lịch tuần
  /// và Daily Plan không có giờ trong ngày (thêm cột cần migration).
  public static func workoutHistoryQuery(userId: String, today: LocalDate, in tz: TimeZone) -> RowQuery {
    let since = DailyLog.dayRange(today.adding(days: -7 * workoutHistoryWeeks), in: tz).start
    return RowQuery(
      table: "workout_sessions", columns: "date_time, source, template_name",
      filters: [.eq("user_id", .string(userId)), .gte("date_time", .string(since))],
      order: .init(column: "date_time", ascending: false), limit: 120)
  }

  /// The hour (0…24) this person usually trains on `day`'s weekday: circular mean of the local
  /// start hours of past sessions on that weekday. `nil` with fewer than `weekdayMinSessions`
  /// sessions or when they are too scattered (`UserRhythm.minR`). Walks do not count: a daily walk at noon must not
  /// move the training hour.
  ///
  /// Giờ tập quen của đúng thứ trong tuần (ví dụ thứ Ba 6:30, thứ Năm 18:00): trung bình vòng
  /// của giờ các buổi đã ghi vào thứ ấy; ít hơn 2 buổi hay quá tản mát → `nil`.
  public static func workoutHour(sessions rows: [JSONValue], on day: LocalDate, in tz: TimeZone) -> Double? {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    // 1970-01-01 là thứ Năm (`weekday` 5, Chủ nhật = 1).
    let weekday = ((day.daysSinceEpoch + 4) % 7 + 7) % 7 + 1
    var stat = UserRhythm.HourStat.empty
    for r in rows where KoaGainsSync.kind(r).active {
      guard let ms = SleepLog.millis(r["date_time"]) else { continue }
      let at = EpochMillis(ms).date
      guard cal.component(.weekday, from: at) == weekday else { continue }
      let c = cal.dateComponents([.hour, .minute], from: at)
      stat = UserRhythm.observeHour(stat, Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60)
    }
    guard stat.n >= Double(weekdayMinSessions) else { return nil }
    let r = (stat.sin * stat.sin + stat.cos * stat.cos).squareRoot() / stat.n
    guard r.isFinite, r >= UserRhythm.minR else { return nil }
    let angle = atan2(stat.sin, stat.cos)
    return UserRhythm.wrap24(angle / (2 * Double.pi) * 24)
  }

  /// Hour (0…24) of a `HH:MM[:SS]` clock string, or `nil`.
  public static func hour(_ clock: String?) -> Double? {
    ReminderTiming.parseClock(clock).map { Double($0) / 60 }
  }

  /// Minutes after midnight of a `HH:MM[:SS]` clock string, or `nil`.
  public static func minutes(_ clock: String?) -> Int? {
    ReminderTiming.parseClock(clock)
  }

  /// The workout time the user planned for `day`'s weekday in the weekly template
  /// (`routine_days.start_time`), as an hour 0…24; `nil` when not set or the day is a rest day.
  /// Giờ tập người dùng đặt cho thứ của `day` trong lịch tuần.
  public static func plannedWorkoutHour(_ library: TemplateSnapshot?, on day: LocalDate) -> Double? {
    guard library?.override(on: day)?.isRest != true,
      let row = library?.day(WorkoutPlanning.routineIndex(day)), !row.isRest, let m = row.startMinute
    else {
      return nil
    }
    return Double(m) / 60
  }
}
