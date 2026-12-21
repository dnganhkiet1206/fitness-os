/// Koa's mood engine: Today's face changes with the user's REAL day.
///
/// Bộ máy cảm xúc của Koa (#527, Koa đợt 1, Kiệt duyệt 19/10) — Koa ở Hôm nay
/// đổi nét mặt theo ngày THẬT của người dùng, chỉ dùng 11 biểu cảm × 6 tư thế đã vẽ.
///
/// Gốc là `baseEmotion` của RN (`lib/mascot-emotion.ts` @ fac9ac2): đêm → ngủ,
/// sinh nhật → mũ, chuỗi sắp đứt vào buổi tối CỦA người này → lo, rồi phản chiếu
/// ngày. Native thêm những gì RN chưa có hình để nói (không theo RN, xem
/// `rn-parity-not-required`):
/// - xong hết nhiệm vụ đang tính → mừng rỡ;
/// - buổi sáng sau một đêm đã ghi: ngủ đủ → tươi tỉnh, mũ len; ngủ ít → mệt;
/// - đã tập → tự đắc; đã ăn → vui.
///
/// Evidence-Based Planning (04/12/2026, D5): Koa is the FACE of the DailyPlan result, never a second recommendation.
/// When the plan is a recovery day (rest day, pause, illness) Koa rests with the user (`recovery`); when the plan
/// welcomes the user back after a break Koa is glad to see them (`welcomeBack`, no guilt). Without a plan (not read
/// yet) Koa behaves as before. Invariant (tested): Koa never shows "waiting to train" or a training face on a day the
/// plan says recover.
///
/// Evidence-Based Planning (04/12/2026, D9 / E2): Koa no longer reacts to calories ("ate too much" — built on
/// incomplete food logs and against "Koa does not punish") and no longer looks tired because nothing was LOGGED
/// by midday (no log is not "didn't eat"). Both reasons are gone; a quiet day is just `calm`.
///
/// Như RN: ngày chưa đọc được là `idle`, không bao giờ là mặt buồn — một truy vấn
/// chưa về không phải là lời nhận xét về người dùng. Không có cảm xúc nào dựa
/// trên độ dài chuỗi để "buồn hơn" (RN đã bỏ cơ chế tội lỗi ấy và lý do vẫn đúng).
public enum KoaMood {
  /// `RISK_HOUR`: sàn của "buổi tối" khi người này chưa có giờ quen.
  public static let riskHour = 18.0
  /// Giờ ngủ khi người dùng chưa đặt: từ 22:00 tới trước 06:00.
  public static let nightFrom = 22
  public static let morningFrom = 6
  /// Buổi sáng (5 giờ đầu sau giờ dậy, chưa đặt giờ thì trước 11 giờ) mới nói về giấc ngủ đêm qua.
  public static let morningUntil = 11
  /// Ngủ đủ / ngủ ít (phút).
  public static let restedMinutes = 7 * 60.0
  public static let shortSleepMinutes = 6 * 60.0

  /// Khoảng Koa ngủ trong ngày, phút kể từ 0 giờ, vắt qua nửa đêm được. Koa ngủ theo giờ người
  /// dùng đặt trong hồ sơ; chưa đặt thì `standard`.
  public struct SleepWindow: Sendable, Hashable, Codable {
    public let bed: Int
    public let wake: Int

    public static let standard = SleepWindow(uncheckedBed: nightFrom * 60, wake: morningFrom * 60)

    init(uncheckedBed bed: Int, wake: Int) {
      self.bed = bed
      self.wake = wake
    }

    /// Giờ dạng "HH:mm" hay "HH:mm:ss". `nil` khi không đọc được, hay hai giờ trùng nhau.
    public init?(bed: String, wake: String) {
      func minutes(_ s: String) -> Int? {
        let p = s.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
      }
      guard let b = minutes(bed), let w = minutes(wake), b != w else { return nil }
      self.init(uncheckedBed: b, wake: w)
    }

    /// Giờ người dùng TỰ đặt (`sleep_target_*_set`, như màn Nhắc nhở): cột giờ có mặc định trong
    /// DB, không có cờ thì không phải giờ của họ. Thiếu một trong hai giờ thì dùng `standard`.
    public init(profile: Profile?) {
      if let p = profile, p.sleepTargetBedtimeSet == true, p.sleepTargetWaketimeSet == true,
        let b = p.sleepTargetBedtime, let w = p.sleepTargetWaketime, let s = SleepWindow(bed: b, wake: w)
      {
        self = s
      } else {
        self = .standard
      }
    }

    public func contains(minute m: Int) -> Bool {
      let m = ((m % 1440) + 1440) % 1440
      return bed < wake ? m >= bed && m < wake : m >= bed || m < wake
    }

    public func contains(hour: Int, minute: Int = 0) -> Bool { contains(minute: hour * 60 + minute) }

    /// Số phút từ giờ dậy gần nhất, ca đêm dậy buổi chiều cũng đúng.
    public func minutesAwake(hour: Int, minute: Int = 0) -> Int {
      ((hour * 60 + minute - wake) % 1440 + 1440) % 1440
    }

    public func isMorning(hour: Int, minute: Int = 0) -> Bool {
      minutesAwake(hour: hour, minute: minute) < (morningUntil - morningFrom) * 60
    }

    /// Sắp tới giờ ngủ (trong `lead` phút) hoặc đang ngủ: Koa trầm dần.
    public func winding(hour: Int, minute: Int = 0, lead: Int = 60) -> Bool {
      contains(minute: hour * 60 + minute + lead) || contains(hour: hour, minute: minute)
    }
  }

  /// Vì sao Koa có nét mặt này — câu của Koa đọc từ đây.
  public enum Reason: String, Sendable, Hashable, CaseIterable {
    case unread, night, birthday, allDone, rested, shortSleep, trained, fed, calm
    /// The plan says recover today (rest day, pause, illness). Kế hoạch là ngày hồi phục.
    case recovery
    /// The plan welcomes the user back after a break. Kế hoạch chào người quay lại.
    case welcomeBack
  }

  public struct Read: Sendable, Hashable {
    public let emotion: KoaEmotion.Emotion
    public let reason: Reason
    public init(emotion: KoaEmotion.Emotion, reason: Reason) {
      self.emotion = emotion
      self.reason = reason
    }
  }

  public struct Input: Sendable, Hashable {
    /// Tín hiệu hôm nay (đã gộp nước trên máy); `nil` = chưa đọc được.
    public var signals: DailySignals?
    public var stepsGoal: Int
    /// Giờ địa phương 0…23.
    public var hour: Int
    /// Phút địa phương 0…59 (giờ ngủ không tròn giờ).
    public var minute: Int
    /// Giờ ngủ của người này.
    public var sleep: SleepWindow
    public var streak: Int
    /// Hôm nay đã nằm trong chuỗi (`Streak.Value.loggedToday`).
    public var loggedToday: Bool
    /// Giờ muộn của người này (`UserRhythm.lateHour(habit(.meal), floor: 18)`).
    public var riskHour: Double
    /// Unused since 04/12/2026 (Koa no longer reacts to calories); kept so callers compile unchanged.
    public var kcalTarget: Double?
    public var isBirthday: Bool
    /// Tháng 1…12 của hôm nay; `nil` = không xét mùa (áo ấm, KOA-T29).
    public var month: Int?
    /// Today's DailyPlan result for the same user and day; `nil` = not read yet (Koa then mirrors the day only).
    public var plan: DailyPlan.Result?

    public init(
      signals: DailySignals?, stepsGoal: Int = DailySignals.defaultStepsGoal, hour: Int, streak: Int = 0,
      loggedToday: Bool = false, riskHour: Double = KoaMood.riskHour, kcalTarget: Double? = nil,
      isBirthday: Bool = false, minute: Int = 0, sleep: SleepWindow = .standard, month: Int? = nil,
      plan: DailyPlan.Result? = nil
    ) {
      self.plan = plan
      self.month = month
      self.signals = signals
      self.stepsGoal = stepsGoal
      self.hour = hour
      self.minute = minute
      self.sleep = sleep
      self.streak = streak
      self.loggedToday = loggedToday
      self.riskHour = riskHour
      self.kcalTarget = kcalTarget
      self.isBirthday = isBirthday
    }
  }

  /// Tháng lạnh (miền Bắc): Koa khoác áo ấm buổi sáng (`coat`).
  public static let coldMonths: Set<Int> = [12, 1, 2]

  /// The plan says recover today: nothing may suggest training (schedule "waiting" face, workout nudges).
  public static func planRests(_ plan: DailyPlan.Result?) -> Bool {
    if case .recovery = plan?.action { return true }
    return false
  }

  // "Chuỗi sắp mất" (`streakInDanger` / lý do `worry`) gỡ ở KOA-T13 (Kiệt 21/11): Koa không lo vì chuỗi
  // ngày nữa (02/11, Koa Ecosystem V2) — ngày trống chỉ là ngày trống.

  /// Nét mặt của Koa, theo thứ tự ưu tiên ở đầu tệp.
  public static func read(_ i: Input) -> Read {
    // Birthday and night depend on the clock alone, so they come before the day's signals (21/12/2026): before, an unread day
    // at night was `idle`, Koa greeted the viewer, then went to bed once the signals arrived — and the room's
    // bedtime scene could play twice. Đêm chỉ cần giờ, không chờ số liệu trong ngày.
    if i.isBirthday { return Read(emotion: .hat, reason: .birthday) }
    if i.sleep.contains(hour: i.hour, minute: i.minute) { return Read(emotion: .sleep, reason: .night) }
    guard let s = i.signals else { return Read(emotion: .idle, reason: .unread) }
    // Koa không lo vì chuỗi ngày nữa (Koa Ecosystem V2, 02/11): ngày trống chỉ là ngày trống.
    func done(_ q: MascotRules.Quest) -> Bool { s.done(q, stepsGoal: i.stepsGoal) }
    // `activeDefs`: nhiệm vụ bước không tính khi chưa từng có số bước.
    // Hồi phục chỉ thay buổi tập vào ngày nghỉ — không là điều kiện của "xong hết".
    let active = MascotRules.dailyQuests.map(\.key).filter { $0 != .recovery && ($0 != .steps || s.stepsEverRecorded) }
    if active.allSatisfy(done) { return Read(emotion: .celebrate, reason: .allDone) }
    // Koa là gương mặt của kế hoạch (D5): ngày hồi phục thì Koa nghỉ cùng; quay lại thì Koa mừng, không trách.
    if let plan = i.plan {
      if case .recovery = plan.action { return Read(emotion: .rested, reason: .recovery) }
      if case .comeback = plan.action, !done(.workout) { return Read(emotion: .happy, reason: .welcomeBack) }
    }
    if i.sleep.isMorning(hour: i.hour, minute: i.minute), let min = s.sleepMinutes, min > 0 {
      if min >= restedMinutes { return Read(emotion: .rested, reason: .rested) }
      if min < shortSleepMinutes { return Read(emotion: .tired, reason: .shortSleep) }
    }
    if done(.workout) { return Read(emotion: .proud, reason: .trained) }
    if done(.meal) { return Read(emotion: .happy, reason: .fed) }
    // sáng sớm tháng 12 → 2: ngày yên thì Koa khoác áo ấm (KOA-T29, Kiệt 21/11)
    if let m = i.month, coldMonths.contains(m), i.sleep.isMorning(hour: i.hour, minute: i.minute) {
      return Read(emotion: .coat, reason: .calm)
    }
    return Read(emotion: .idle, reason: .calm)
  }

}
