/// The one hour Koa, Today and the room mean by "time to train".
///
/// Order: the time set in the weekly plan for this weekday, the user's own cue ("if it is 18:00, then…"), the hour
/// they usually train on this weekday, their usual training hour on any day, then 18:00.
///
/// Một đồng hồ tập chung (22/12/2026). Trước đó có bốn cách hiểu "giờ tập": giờ đặt trong lịch tuần chỉ dùng để xếp
/// thẻ nên Koa không biết, và Koa dùng mép muộn của thói quen (`UserRhythm.lateClock`), quấn qua nửa đêm: người hay
/// tập 21 giờ có thể thành 0 giờ 30, tức là bị báo "tới giờ tập" cả ngày.
public enum TrainingClock {
  public static let fallback = ReminderClock(hour: KoaSchedule.defaultHabitHour, minute: 0)

  /// - Parameters:
  ///   - planned: hour 0…24 from the weekly plan (`DayTileOrder.plannedWorkoutHour`).
  ///   - cue: the user's own training cue (`TrainingCue.clock`).
  ///   - weekday: learned hour of this weekday (`DayTileOrder.workoutHour`).
  ///   - habit: learned hour of any day (`HabitHours`); its centre, not its late edge.
  public static func clock(
    planned: Double? = nil, cue: ReminderClock? = nil, weekday: Double? = nil, habit: UserRhythm.Habit? = nil
  ) -> ReminderClock {
    if let c = planned.flatMap(at) { return c }
    if let cue { return cue }
    return weekday.flatMap(at) ?? habit.flatMap { at($0.hour) } ?? fallback
  }

  /// When to nudge someone who trains by habit: the late edge of the habit (they had their chance), but never past
  /// midnight, where the nudge would land in the small hours of the wrong day.
  ///
  /// Giờ nhắc theo thói quen: mép muộn, trừ khi quấn qua nửa đêm thì lấy giờ quen (22/12: người tập 21 giờ bị nhắc lúc
  /// 0 giờ 30).
  public static func nudge(_ habit: UserRhythm.Habit?) -> ReminderClock? {
    guard let habit, let late = UserRhythm.lateClock(habit) else { return nil }
    return Double(late.hour) + Double(late.minute) / 60 < habit.hour ? at(habit.hour) : late
  }

  /// `18.5` → 18:30; `nil` for a value that is not an hour of the day.
  static func at(_ hour: Double) -> ReminderClock? {
    guard hour.isFinite, hour >= 0, hour <= 24 else { return nil }
    let m = Int((hour * 60).rounded()) % 1440
    return ReminderClock(hour: m / 60, minute: m % 60)
  }
}
