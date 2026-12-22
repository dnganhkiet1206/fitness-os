/// Koa's mood engine: Today's face changes with the user's REAL day.
///
/// Bộ máy cảm xúc của Koa (#527, Koa đợt 1, Kiệt duyệt 19/10) — Koa ở Hôm nay
/// đổi nét mặt theo ngày THẬT của người dùng, chỉ dùng 11 biểu cảm × 6 tư thế đã vẽ.
///
/// Gốc là `baseEmotion` của RN (`lib/mascot-emotion.ts` @ fac9ac2): đêm → ngủ,
/// sinh nhật → mắt sao, rồi phản chiếu ngày. Native thêm những gì RN chưa có hình để nói (không theo RN, xem
/// `rn-parity-not-required`):
/// - giờ cuối trước giờ ngủ của người này → buồn ngủ dần (21/12), kể cả khi đã xong hết việc (22/12);
/// - xong hết nhiệm vụ đang tính (`MascotRules.counts`, cùng luật với phòng) → mừng rỡ trong `celebrateMinutes`
///   đầu, rồi về mặt vui thường (22/12);
/// - buổi sáng sau một đêm đã ghi: ngủ đủ → tươi tỉnh; ngủ ít → mệt — tập rồi thì thôi nói chuyện giấc ngủ (22/12);
/// - đã tập → tự đắc; đi bộ → vui, không tính là một buổi (22/12); đã ăn → vui.
///
/// Every face that is not the everyday smile has a line that explains it (`KoaTalk.explains`, `KoaToday.line`) —
/// Koa never looks tired, sleepy or excited without saying why (Kiệt 21/12/2026).
///
/// Evidence-Based Planning (04/12/2026, D5): Koa is the FACE of the DailyPlan result, never a second recommendation.
/// When the plan is a recovery day Koa rests with the user, and says WHICH kind of rest it is: a planned rest day
/// (`recovery`), a pause (`paused`, with the return date) or illness (`ill`, never "muscles grow while you rest");
/// when the plan welcomes the user back after a break Koa is glad to see them (`welcomeBack`, no guilt). Without a plan (not read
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

    /// Bedtime is near (or has come) and the user will not be awake again before the calendar day changes: what is
    /// still planned for today can only be moved. Not true for a day sleeper at 7 am, nor after midnight, when "today"
    /// is already the next date.
    ///
    /// Sắp ngủ và hôm nay không còn lúc nào thức nữa: việc còn lại chỉ có thể dời sang mai.
    public func dayIsEnding(hour: Int, minute: Int = 0, lead: Int = 60) -> Bool {
      winding(hour: hour, minute: minute, lead: lead) && hour * 60 + minute >= wake
    }

    /// Sắp tới giờ ngủ (trong `lead` phút) hoặc đang ngủ: Koa trầm dần.
    public func winding(hour: Int, minute: Int = 0, lead: Int = 60) -> Bool {
      contains(minute: hour * 60 + minute + lead) || contains(hour: hour, minute: minute)
    }
  }

  /// Vì sao Koa có nét mặt này — câu của Koa đọc từ đây.
  public enum Reason: String, Sendable, Hashable, CaseIterable {
    case unread, night, birthday, allDone, rested, shortSleep, trained, fed, calm
    /// Everything was already done a while ago: the party is over, Koa is simply content.
    /// Đã xong hết từ lâu: hết lượt ăn mừng, Koa vui bình thường.
    case doneEarlier
    /// Today is a planned rest day. Ngày nghỉ theo lịch.
    case recovery
    /// The user logged illness today. Người dùng ghi ốm hôm nay.
    case ill
    /// The user paused training (`DailyPlan.Reason.paused`). Đang tạm nghỉ.
    case paused
    /// Only a walk so far: praised, but it is not a training session. Mới đi bộ: khen, không tính là một buổi.
    case walked
    /// A session was started and not finished (`DailyPlan.Action.resume`). Buổi hôm nay còn dở.
    case midSession
    /// The plan welcomes the user back after a break. Kế hoạch chào người quay lại.
    case welcomeBack
    /// The hour before this person's bedtime. Sắp tới giờ ngủ của người này.
    case windDown
    /// `KoaSchedule.Phase`: a session is planned and its usual hour has come / a session just ended.
    /// Tới giờ tập quen mà chưa tập / vừa tập xong.
    case waiting, pump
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
    /// Unused since 21/12/2026 (no coat by month); kept so callers compile unchanged.
    public var month: Int?
    /// Today's DailyPlan result for the same user and day; `nil` = not read yet (Koa then mirrors the day only).
    public var plan: DailyPlan.Result?
    /// What kind of day today is for quests: decides what "all done" means (`MascotRules.counts`).
    public var questDay: QuestDay
    /// Minutes since everything was first seen done today; `nil` = just now.
    public var doneMinutes: Int?

    public init(
      signals: DailySignals?, stepsGoal: Int = DailySignals.defaultStepsGoal, hour: Int, streak: Int = 0,
      loggedToday: Bool = false, riskHour: Double = KoaMood.riskHour, kcalTarget: Double? = nil,
      isBirthday: Bool = false, minute: Int = 0, sleep: SleepWindow = .standard, month: Int? = nil,
      plan: DailyPlan.Result? = nil, questDay: QuestDay = .unscheduled, doneMinutes: Int? = nil
    ) {
      self.questDay = questDay
      self.doneMinutes = doneMinutes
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

  /// Minutes before bedtime in which Koa gets drowsy and stops asking for things.
  public static let windDownLead = 60

  /// How long Koa celebrates a finished day before going back to a plain happy face.
  public static let celebrateMinutes = 60

  /// The day's face with the training schedule laid over it: one place for Today, the widget and the room
  /// (before, the room skipped the recovery check, so Koa lifted weights there on a day the plan said rest).
  ///
  /// Order (22/12/2026): bedtime beats everything, an unfinished session beats the schedule, a finished day keeps its
  /// one hour of celebration, then "just trained", then "time to train".
  ///
  /// Mặt cuối cùng = mặt của ngày + pha theo lịch tập. Ngày kế hoạch bảo nghỉ thì không mặt tập; sáng ngủ ít và
  /// ngày sinh nhật thì Koa không giục tập; đêm và giờ sắp ngủ thì vừa tập xong cũng để Koa ngủ.
  public static func resolve(_ day: Read, phase: KoaSchedule.Phase?, plan: DailyPlan.Result?) -> Read {
    if [.night, .windDown].contains(day.reason) { return day }
    if case .resume = plan?.action { return Read(emotion: .idle, reason: .midSession) }
    guard let phase, !planRests(plan) else { return day }
    switch phase {
    case .pump:
      return [.allDone, .doneEarlier].contains(day.reason) ? day : Read(emotion: .proud, reason: .pump)
    case .waiting:
      if [.unread, .shortSleep, .birthday, .recovery, .ill, .paused, .allDone, .doneEarlier].contains(day.reason) {
        return day
      }
      return planTrained(plan) ? day : Read(emotion: .curl, reason: .waiting)
    }
  }

  /// A new journey milestone may take over the face and the line only when nothing more urgent is being said: not at
  /// bedtime, not on a rest, sick or paused day, not after a short night, not in the middle of a session.
  ///
  /// Mốc mới không đè lên đêm, ngày nghỉ, ốm, ngủ ít hay buổi đang dở (22/12: trước đè lên tất cả).
  public static func milestoneMayLead(_ reason: Reason) -> Bool {
    switch reason {
    case .unread, .night, .windDown, .recovery, .ill, .paused, .shortSleep, .midSession, .birthday, .allDone: false
    case .calm, .fed, .trained, .walked, .rested, .doneEarlier, .welcomeBack, .waiting, .pump: true
    }
  }

  /// Every quest that counts today is done — the ONE meaning of "all done" for Koa's face, the widget and the room
  /// (`MascotRules.counts`). A rest day never asks for a workout.
  ///
  /// A session just finished on this phone counts at once (`planTrained`), like the tiles.
  ///
  /// "Xong hết": một luật chung, ngày nghỉ không đòi buổi tập; buổi vừa chốt trên máy tính ngay.
  public static func dayDone(
    _ s: DailySignals?, stepsGoal: Int, questDay: QuestDay, plan: DailyPlan.Result? = nil
  ) -> Bool {
    guard let s else { return false }
    return MascotRules.dailyQuests.map(\.key)
      .filter { MascotRules.counts($0, day: questDay, stepsEverRecorded: s.stepsEverRecorded) }
      .allSatisfy { s.done($0, stepsGoal: stepsGoal) || ($0 == .workout && planTrained(plan)) }
  }

  /// The plan says recover today: nothing may suggest training (schedule "waiting" face, workout nudges).
  public static func planRests(_ plan: DailyPlan.Result?) -> Bool {
    if case .recovery = plan?.action { return true }
    return false
  }

  /// The plan already knows a session was finished today — true the moment it ends on this phone, before the server
  /// has the row (offline too). Buổi vừa xong trên máy tính ngay, không chờ server (22/12).
  public static func planTrained(_ plan: DailyPlan.Result?) -> Bool {
    guard let plan else { return false }
    if plan.trainedToday { return true }
    switch (plan.action, plan.reason) {
    case (.postWorkoutMeal, _), (.progress, _), (_, .anotherSession): return true
    default: return false
    }
  }

  /// The plan says the user is sick or on a pause, whatever face Koa wears right now (bedtime and a birthday come first
  /// in `read`). Ốm hay tạm nghỉ, kể cả lúc mặt Koa đang nói chuyện khác.
  public static func planUnwell(_ plan: DailyPlan.Result?) -> Bool {
    guard planRests(plan) else { return false }
    switch plan?.reason {
    case .ill, .paused: return true
    default: return false
    }
  }

  /// The user is sick or on a pause: nothing about muscles, streaks of work or coming back is said.
  public static let unwell: Set<Reason> = [.ill, .paused]

  // "Chuỗi sắp mất" (`streakInDanger` / lý do `worry`) gỡ ở KOA-T13 (Kiệt 21/11): Koa không lo vì chuỗi
  // ngày nữa (02/11, Koa Ecosystem V2) — ngày trống chỉ là ngày trống.

  /// Nét mặt của Koa, theo thứ tự ưu tiên ở đầu tệp.
  public static func read(_ i: Input) -> Read {
    // Birthday and night depend on the clock alone, so they come before the day's signals (21/12/2026): before, an unread day
    // at night was `idle`, Koa greeted the viewer, then went to bed once the signals arrived — and the room's
    // bedtime scene could play twice. Đêm chỉ cần giờ, không chờ số liệu trong ngày.
    // Đêm trước sinh nhật: 2 giờ sáng ngày sinh nhật Koa vẫn ngủ (21/12; trước thức cả đêm).
    if i.sleep.contains(hour: i.hour, minute: i.minute) { return Read(emotion: .sleep, reason: .night) }
    // giờ cuối trước giờ ngủ: Koa buồn ngủ dần, thôi nhắc việc (21/12; trước đang tươi thì tới giờ là ngủ ngay).
    // 22/12: trước cả "xong hết" — xong từ 10 giờ sáng thì mắt sao tới 22 giờ rồi ngủ phụt.
    if i.sleep.winding(hour: i.hour, minute: i.minute, lead: windDownLead) {
      return Read(emotion: .drowsy, reason: .windDown)
    }
    if i.isBirthday { return Read(emotion: .hat, reason: .birthday) }
    guard let s = i.signals else { return Read(emotion: .idle, reason: .unread) }
    // Koa không lo vì chuỗi ngày nữa (Koa Ecosystem V2, 02/11): ngày trống chỉ là ngày trống.
    func done(_ q: MascotRules.Quest) -> Bool { s.done(q, stepsGoal: i.stepsGoal) }
    let trained = done(.workout) || planTrained(i.plan)
    // Ốm / tạm nghỉ đứng trước "xong hết": người ốm ghi đủ việc thì Koa cũng không ăn mừng.
    if case .recovery = i.plan?.action {
      switch i.plan?.reason {
      case .ill: return Read(emotion: .recover, reason: .ill)
      case .paused: return Read(emotion: .recover, reason: .paused)
      default: break
      }
    }
    if dayDone(s, stepsGoal: i.stepsGoal, questDay: i.questDay, plan: i.plan) {
      return (i.doneMinutes ?? 0) < celebrateMinutes
        ? Read(emotion: .celebrate, reason: .allDone) : Read(emotion: .happy, reason: .doneEarlier)
    }
    // Koa là gương mặt của kế hoạch (D5): ngày hồi phục thì Koa nghỉ cùng; quay lại thì Koa mừng, không trách.
    if let plan = i.plan {
      if case .recovery = plan.action { return Read(emotion: .recover, reason: .recovery) }
      if case .comeback = plan.action, !trained { return Read(emotion: .happy, reason: .welcomeBack) }
    }
    if !trained, i.sleep.isMorning(hour: i.hour, minute: i.minute), let min = s.sleepMinutes, min > 0 {
      if min >= restedMinutes { return Read(emotion: .rested, reason: .rested) }
      if min < shortSleepMinutes { return Read(emotion: .tired, reason: .shortSleep) }
    }
    if trained { return Read(emotion: .proud, reason: .trained) }
    if s.walks > 0 { return Read(emotion: .happy, reason: .walked) }
    if done(.meal) { return Read(emotion: .happy, reason: .fed) }
    return Read(emotion: .idle, reason: .calm)
  }

}
