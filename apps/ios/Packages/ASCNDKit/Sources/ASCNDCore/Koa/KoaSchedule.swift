/// Koa follows the training schedule (rest-day and training-day states).
///
/// Koa sống theo lịch tập (#527 đợt 2, Kiệt duyệt 20/10
/// `docs/design/mocks/koa-wave2-schedule.html`).
///
/// Hai trạng thái đè lên Koa của ngày (thẻ Hôm nay, widget — qua Koa của Hôm nay — và phòng linh vật;
/// KOA-T30 19/11: phòng trước đây chưa dùng):
/// - `pump`: tối đa 2 giờ sau buổi tập;
/// - `waiting`: hôm nay có buổi trong lịch, chưa tập, đang trong `waitingMinutes` phút kể từ giờ tập của hôm nay
///   (`TrainingClock`), chưa tới giờ cuối trước giờ ngủ. Quá khung ấy Koa thôi đợi, không nhắc nữa (22/12).
/// "Mất pump" và "tụt hạng" đã bỏ (Kiệt 21/10, duyệt GĐ1): Koa không phạt việc
/// nghỉ; người quay lại được chào đón (`DailyPlan` luật ④). Ngoài hai trạng thái
/// ấy Koa vẫn như cũ (`KoaMood`). Không bao giờ trách móc.
public enum KoaSchedule {
  public enum Phase: Sendable, Hashable {
    case pump
    case waiting
  }

  public static let pumpMillis: Double = 2 * 60 * 60 * 1000
  /// Chưa có giờ quen tập (`HabitHours`) thì coi 18h là giờ tập.
  public static let defaultHabitHour = 18
  /// Koa waits for the session this long after its hour, then lets it go: an evening of "time to train" is nagging.
  public static let waitingMinutes = 3 * 60

  public static func phase(
    gains: KoaGains.State, lastSessionAt: EpochMillis?, now: EpochMillis, trainedToday: Bool,
    plannedToday: Bool, hour: Int, habitHour: Int?, minute: Int = 0, sleep: KoaMood.SleepWindow = .standard,
    habitMinute: Int = 0
  ) -> Phase? {
    if let last = lastSessionAt {
      let gap = Double(now.millis - last.millis)
      if gap >= 0, gap <= pumpMillis { return .pump }
    }
    if trainedToday { return nil }
    // Giờ ngủ của người này Koa ngủ như Koa của ngày (`KoaMood.night`) — không đợi tập,
    // không nhắc lỡ lịch lúc nửa đêm (20/10, chủ dự án: "11h27 tối còn đòi tập").
    // Vừa tập xong (`pump`) vẫn được khoe, ở trên.
    if sleep.contains(hour: hour, minute: minute) { return nil }
    // Giờ cuối trước giờ ngủ thì thôi đợi (21/12): Koa buồn ngủ rồi. Trừ người quen tập đúng vào giờ ấy.
    let habit = habitHour ?? defaultHabitHour
    if sleep.winding(hour: hour, minute: minute, lead: KoaMood.windDownLead),
      !sleep.winding(hour: habit, lead: KoaMood.windDownLead)
    {
      return nil
    }
    let clock = ReminderClock(hour: habit, minute: habitMinute)
    return plannedToday && isTrainingHour(clock, hour: hour, minute: minute) ? .waiting : nil
  }

  /// It is time to train: from the training clock, for `waitingMinutes`. Koa's waiting face and the "next thing" of
  /// Today and the widget both use this, so they start and stop together.
  ///
  /// Mặt "đợi tập" của Koa và "việc kế tiếp" ở Hôm nay, widget cùng bắt đầu, cùng thôi.
  public static func isTrainingHour(_ clock: ReminderClock, hour: Int, minute: Int) -> Bool {
    (0..<waitingMinutes).contains(hour * 60 + minute - (clock.hour * 60 + clock.minute))
  }

  /// Minute of the day (0…1440) at which "time to train" ends: after `waitingMinutes`, or when Koa starts to wind down,
  /// whichever comes first. The widget needs it ahead of time, because it does not run when the app is closed.
  ///
  /// Lúc thôi hỏi buổi tập, để widget tự đổi câu dù app không mở.
  public static func askEnds(_ clock: ReminderClock, sleep: KoaMood.SleepWindow = .standard) -> Int {
    let start = clock.hour * 60 + clock.minute
    let end = min(start + waitingMinutes, 1440)
    let winds = (start..<end).first { sleep.winding(hour: $0 / 60, minute: $0 % 60, lead: KoaMood.windDownLead) }
    // người quen tập đúng vào giờ cuối trước khi ngủ: Koa vẫn đợi như thường (`phase`)
    return winds.flatMap { $0 > start ? $0 : nil } ?? end
  }

  /// Một đợt quay lại (≥ 3 ngày nghỉ), khoá theo ngày tập cuối — để đo một lần
  /// cho mỗi đợt (`comeback_shown`). `nil` = không phải đang quay lại.
  public static func comebackKey(_ gains: KoaGains.State) -> String? {
    guard gains.missedDays >= KoaGains.comebackDays, let last = gains.lastSession else { return nil }
    return last.description
  }

  /// Ngày thứ mấy lỡ lịch vào ngày `day` sau hôm nay, nếu từ giờ tới đó không tập:
  /// cộng các ngày không phải ngày nghỉ đã đặt. Dùng cho câu của thông báo.
  public static func missedOn(dayOffset: Int, missedToday: Int, todayWeekday: Int, rest: Set<Int>) -> Int {
    guard dayOffset > 0 else { return missedToday }
    var n = missedToday
    for d in 1...dayOffset where !rest.contains((todayWeekday + d) % 7) { n += 1 }
    return n
  }
}
