public import Foundation


/// The "day" block of Today: sleep / meals / water / workout / steps progress, all read from the same
/// day data.
///
/// Khối "ngày" của tab Hôm nay (#527, bản thiết kế `docs/design/today`, phương
/// án C): năm ống ngủ / bữa / nước / buổi tập / bước, và việc Koa chỉ là "kế
/// tiếp" — đọc từ CÙNG một `DailySignals` mà vòng năng lượng và nhiệm vụ ngày
/// đọc, để Koa, ống và danh sách "Your day" không bao giờ nói ngược nhau.
public enum TodayDay {
  /// Thứ tự ống trên màn (bản thiết kế): ngủ, bữa, nước, buổi tập, bước.
  public static let order: [MascotRules.Quest] = [.sleep, .meal, .water, .workout, .steps]

  public struct Tube: Sendable, Hashable, Identifiable {
    public let quest: MascotRules.Quest
    /// Phần ống được tô, 0…1. Ngủ / bữa / buổi tập: 0 hoặc 1; nước và bước: theo
    /// tiến độ.
    public let fill: Double
    public let done: Bool
    /// Số đo dưới ống: phút ngủ, kcal, ml nước, số buổi, số bước.
    public let amount: Double
    public var id: MascotRules.Quest { quest }
  }

  /// Năm ống; chưa đọc được tín hiệu thì mọi ống rỗng.
  public static func tubes(_ s: DailySignals?, stepsGoal: Int) -> [Tube] {
    order.map { q in
      let done = s?.done(q, stepsGoal: stepsGoal) ?? false
      let fill: Double
      let amount: Double
      switch q {
      case .sleep:
        fill = done ? 1 : 0
        amount = s?.sleepMinutes ?? 0
      case .meal:
        fill = done ? 1 : 0
        amount = s?.kcal ?? 0
      case .workout:
        fill = done ? 1 : 0
        amount = s?.workoutCount ?? 0
      case .water:
        let target = waterTarget(s)
        amount = s?.waterMl ?? 0
        fill = target > 0 ? min(max(amount / target, 0), 1) : 0
      case .steps:
        amount = s?.steps ?? 0
        fill = stepsGoal > 0 ? min(max(amount / Double(stepsGoal), 0), 1) : 0      case .recovery:  // không phải một ống
        amount = 0
        fill = 0
      }
      return Tube(quest: q, fill: done ? 1 : fill, done: done, amount: amount)
    }
  }

  /// Tín hiệu của server cộng phần nước đã ghi trên máy mà server chưa thấy
  /// (lần uống còn trong outbox). `localWaterMl` là tổng của sổ nước hôm nay —
  /// gồm cả hàng server lẫn hàng chờ gửi — nên lấy số lớn hơn: chạm "+250 ml"
  /// thì ống đầy lên NGAY, không đợi một vòng đồng bộ.
  public static func merging(_ s: DailySignals?, localWaterMl: Int?, pending: Pending? = nil) -> DailySignals? {
    guard var s else { return nil }
    if let local = localWaterMl { s.waterMl = max(s.waterMl, Double(local)) }
    if let pending {
      // Giấc / bữa ghi lúc mất mạng (còn trong hàng chờ) đã là "xong" — audit 28/10:
      // ghi giấc ngủ offline xong thẻ vẫn "Chưa ghi" tới khi đồng bộ.
      if let m = pending.sleepMinutes {
        s.hasSleepRow = true
        s.sleepMinutes = max(s.sleepMinutes ?? 0, m)
      }
      if pending.mealKcal > 0 { s.kcal = (s.kcal ?? 0) + pending.mealKcal }
    }
    return s
  }

  /// Phần của hôm nay còn nằm trong hàng chờ (chưa vào `daily_logs`).
  public struct Pending: Sendable, Hashable {
    /// Giấc dài nhất thức dậy trong hôm nay.
    public var sleepMinutes: Double?
    /// Tổng kcal các bữa hôm nay còn chờ gửi.
    public var mealKcal: Double

    public init(sleepMinutes: Double? = nil, mealKcal: Double = 0) {
      self.sleepMinutes = sleepMinutes
      self.mealKcal = mealKcal
    }
  }

  /// Đọc hàng chờ của `userId`: giấc thức dậy trong `today` và bữa có giờ trong
  /// `today` (qua `MealLog.pendingMeals`, cùng đường với sổ ăn).
  public static func pending(_ entries: [OutboxEntry], userId: String, today: LocalDate, in tz: TimeZone) -> Pending {
    let window = DailyLog.window(endingOn: today, days: 1, in: tz)
    var out = Pending()
    if let start = EpochMillis(iso8601: window.start), let end = EpochMillis(iso8601: window.end) {
      for e in entries where e.kind == SleepLog.kind && e.userId.lowercased() == userId.lowercased() {
        guard case .object(let o) = e.payload, let bed = SleepLog.millis(o["bedtime"]), let wake = SleepLog.millis(o["waketime"]),
          wake >= start.millis, wake < end.millis, wake > bed
        else { continue }
        let minutes = Double(wake - bed) / 60_000
        out.sleepMinutes = max(out.sleepMinutes ?? 0, minutes)
      }
    }
    out.mealKcal = MealLog.pendingTotals(entries, userId: userId, window: window).reduce(0) { $0 + $1.kcal }
    return out
  }

  /// Mục tiêu nước: của hồ sơ, không có thì 2.500 ml (như nhiệm vụ nước).
  public static func waterTarget(_ s: DailySignals?) -> Double {
    guard let t = s?.waterTargetMl, t > 0 else { return DailySignals.defaultWaterTargetMl }
    return t
  }

  /// Ngày cho `MascotLine`. "Xong" theo đúng luật của nhiệm vụ ngày (bữa = có
  /// kcal, ngủ = có hàng ngủ hoặc phút ngủ); nước truyền nguyên phần trăm để
  /// `mascotLine` tự áp ngưỡng 50 % của nó. Chưa đọc được → `nil` cả ngày.
  public static func mascotDay(_ s: DailySignals?, hour: Int) -> MascotLine.Day {
    guard let s else { return MascotLine.Day(sleepMin: nil, meals: nil, waterPct: nil, workouts: nil, hour: hour) }
    let sleep = s.done(.sleep) ? max(s.sleepMinutes ?? 0, 1) : 0
    return MascotLine.Day(
      sleepMin: sleep, meals: s.done(.meal) ? 1 : 0, waterPct: s.waterMl / waterTarget(s) * 100,
      workouts: s.workoutCount ?? 0, hour: hour)
  }

  /// What Koa must not ask for right now: a workout on a rest, sick or paused day, when a session is under way or done,
  /// outside the training hour, or while Koa himself is asking to take it easy (`mood`).
  ///
  /// Kế hoạch bảo nghỉ, buổi đang dở, đã tập, chưa tới (đã qua) giờ tập, hay Koa đang khuyên nhẹ thì "việc kế tiếp"
  /// không phải là tập.
  public static func notAsked(
    plan: DailyPlan.Result?, questDay: QuestDay, clock: ReminderClock, hour: Int, minute: Int,
    mood: KoaMood.Reason? = nil
  ) -> Set<MascotLine.Thing> {
    var off = KoaMood.planRests(plan) || KoaMood.planTrained(plan) || [.rest, .extraSwap, .ill].contains(questDay)
    if case .resume = plan?.action { off = true }
    if let mood, mood == .night || KoaTalk.quietMoods.contains(mood) { off = true }
    return off || !KoaSchedule.isTrainingHour(clock, hour: hour, minute: minute) ? [.workout] : []
  }

  /// Koa's line for the day with the rules above: one call for Today, the widget and Today's accent colour.
  public static func line(
    _ s: DailySignals?, plan: DailyPlan.Result?, questDay: QuestDay, clock: ReminderClock, hour: Int, minute: Int,
    mood: KoaMood.Reason? = nil
  ) -> MascotLine.Line {
    MascotLine.line(
      mascotDay(s, hour: hour), dueFrom: [.workout: clock.hour],
      skip: notAsked(plan: plan, questDay: questDay, clock: clock, hour: hour, minute: minute, mood: mood))
  }

  /// Việc Koa hỏi → nhiệm vụ tương ứng (ống "Next").
  public static func quest(_ t: MascotLine.Thing) -> MascotRules.Quest {
    switch t {
    case .sleep: .sleep
    case .meal: .meal
    case .water: .water
    case .workout: .workout
    }
  }

  /// Số xu của một tín hiệu (`QUESTS`).
  public static func coins(_ q: MascotRules.Quest) -> Int {
    MascotRules.dailyQuests.first { $0.key == q }?.coins ?? 0
  }

  /// Cân nặng không còn là việc MỖI ngày (17/10, chủ dự án: app bắt ghi quá
  /// nhiều): dòng "Cân nặng" của Hôm nay chỉ hiện khi đã `weighInDays` ngày
  /// chưa cân (hoặc chưa cân lần nào), và vẫn hiện dấu tích nếu hôm nay vừa
  /// cân. Khác RN (`todo-card.tsx` hỏi cân mỗi ngày).
  public static let weighInDays = 7

  public static func showsWeighIn(lastWeighIn: LocalDate?, today: LocalDate) -> Bool {
    guard let last = lastWeighIn else { return true }
    if last == today { return true }
    return today.daysSinceEpoch - last.daysSinceEpoch >= weighInDays
  }
}
