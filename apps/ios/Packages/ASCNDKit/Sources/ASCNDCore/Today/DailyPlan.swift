/// Today's main action (Daily Plan): pure rules, no AI — one primary action plus alternatives, chosen
/// from the schedule and recent history.
///
/// Việc chính của hôm nay (#527 GĐ1, Kiệt duyệt có điều kiện 21/10 —
/// `docs/design/mocks/daily-plan-today.html`, `docs/GD1-DAILY-PLAN.md`).
///
/// Luật thuần, không AI: MỘT hành động, lý do bằng số liệu có thật, tối đa hai
/// phương án. Today, widget và lời nhắc đọc CÙNG một kết quả. Thứ tự luật là
/// quyết định sản phẩm — dừng ở luật đầu tiên đúng:
///
/// 0. chưa đọc xong lịch / ngày → không đoán;
/// 1. có buổi đang dở → tiếp tục;
/// 2. chưa có lịch nào → lên lịch tuần;
/// 2b. ốm hôm nay (`TrainingCaution.rest`, 04/12 — D3) → hồi phục; không buổi tập, không buổi bù, không buổi thứ hai;
/// 3. còn buổi trong lịch hôm nay CHƯA tập (kể cả khi đã tập một buổi khác —
///    điều kiện 01): quay lại sau ≥ 3 ngày nghỉ (④, không nhắc mất mát) hoặc
///    bắt đầu buổi; "tập nhẹ hơn" chỉ khi phục hồi thấp ĐỦ chắc (điều kiện 02);
///    hôm qua lỡ buổi theo lịch → "đừng lỡ hai lần" (29/11, megastudy Nature 2021);
///    quay lại sau ≥ 7 ngày đúng mốc (thứ Hai, mùng 1) hay ngày hết Tạm nghỉ → "khởi đầu mới"
///    (29/11, fresh-start effect: Dai, Milkman, Riis 2014);
/// 4. đã tập hôm nay → ghi bữa sau tập nếu còn thiếu đạm, không thì xem tiến bộ;
/// 5. đang tạm nghỉ → hồi phục, nói rõ là tạm nghỉ và ngày tập lại (#796); ngày nghỉ đã
///    đặt → hồi phục;
/// 6. ngày trống: hôm qua lỡ buổi trong lịch và dời được (`Reflow`) → buổi bù, chạm Bắt đầu là dời
///    (29/11, Kiệt duyệt mock `dp-reflow-week.html` bản 2); không thì buổi kế tiếp, không thì ghi tự do.
public enum DailyPlan {
  /// Một buổi trong lịch.
  public struct Session: Sendable, Hashable {
    public let templateId: String
    public let name: String
    public let minutes: Int
    public init(templateId: String, name: String, minutes: Int) {
      self.templateId = templateId
      self.name = name
      self.minutes = minutes
    }
  }

  /// Hôm nay theo lịch (đã áp đổi lịch theo ngày).
  public enum Day: Sendable, Hashable {
    case planned([Session])
    case rest
    case empty
  }

  /// Một chỉ số phục hồi lệch khỏi mức thường của người này, kèm số thật.
  public enum Signal: Sendable, Hashable {
    /// Ngủ đêm qua (phút) so với mục tiêu (phút).
    case shortSleep(minutes: Int, target: Int)
    /// HRV thấp hơn trung bình 28 ngày, theo %.
    case lowHRV(percentBelow: Int)
    /// Nhịp tim nghỉ cao hơn trung bình 28 ngày, theo nhịp/phút.
    case highRestingHR(bpmAbove: Int)
    /// User-reported muscle soreness at/above the caution threshold (1–10).
    case highSoreness(score: Int)
  }

  /// Buổi kế tiếp trong lịch sau hôm nay.
  public struct Upcoming: Sendable, Hashable {
    public let date: LocalDate
    public let session: Session
    public init(date: LocalDate, session: Session) {
      self.date = date
      self.session = session
    }
  }

  /// Phục hồi của một ngày, đã tiêu hoá từ điểm sẵn sàng.
  public struct Recovery: Sendable, Hashable {
    public enum Level: Sendable, Hashable { case low, normal, high }
    public let date: LocalDate
    public let level: Level
    /// Điểm có đủ dữ liệu để tin không (`ReadinessResult.Confidence` ≠ low).
    public let confident: Bool
    public let signals: [Signal]
    public init(date: LocalDate, level: Level, confident: Bool, signals: [Signal]) {
      self.date = date
      self.level = level
      self.confident = confident
      self.signals = signals
    }

    /// Số chỉ số lệch tối thiểu để gợi ý tập nhẹ: MỘT chỉ số lệch không đủ.
    public static let minSignals = 2

    /// Điều kiện 02: chỉ gợi ý khi điểm thấp, đủ dữ liệu, của ĐÚNG hôm nay, và
    /// ít nhất hai chỉ số cùng lệch. Thiếu / cũ / một chỉ số → không nói gì.
    public func suggestsLighter(today: LocalDate) -> Bool {
      level == .low && confident && date == today && signals.count >= Self.minSignals
    }
  }

  /// Buổi bù đề xuất cho hôm nay (`Reflow.proposal`): buổi lỡ của ngày `from`.
  public struct MakeUp: Sendable, Hashable {
    public let from: LocalDate
    public let session: Session
    public init(from: LocalDate, session: Session) {
      self.from = from
      self.session = session
    }
  }

  public struct Input: Sendable, Hashable {
    /// Lịch và các buổi hôm nay đã đọc xong (cache cũng được).
    public var loaded: Bool
    /// Buổi đang tập dở (chưa chốt).
    public var inProgress: Session?
    /// Có ít nhất một ngày có buổi trong lịch tuần.
    public var hasSchedule: Bool
    public var today: Day
    /// Template của các buổi đã ghi hôm nay; `nil` = buổi tự do (không theo mẫu).
    public var doneToday: [String?]
    /// Ngày không tập liền trước hôm nay, không tính ngày nghỉ (`KoaGains.missedDays`).
    public var daysOff: Int
    public var recovery: Recovery?
    /// Đạm còn thiếu tới mục tiêu hôm nay (g); `nil` = chưa biết (không đoán).
    public var proteinLeftG: Int?
    public var next: Upcoming?
    /// Ghi được đổi lịch theo ngày (bảng `plan_day_overrides` có trên server).
    public var canReschedule: Bool
    /// Ngày đích nếu dời buổi hôm nay (`Reschedule.target`); `nil` = không có ngày trống.
    public var postponeTo: LocalDate?
    /// Đang tạm nghỉ (`KoaPause`): ngày tập lại; `nil` = không nghỉ.
    public var pausedUntil: LocalDate?
    /// Hôm qua có buổi trong lịch (không Tạm nghỉ) mà không tập buổi nào — "đừng lỡ hai lần".
    public var missedYesterday: Bool
    /// Hôm nay là ngày tập lại sau Tạm nghỉ (`KoaPause.returnDay`).
    public var pauseEndedToday: Bool
    /// The user logged illness today (newest manual entry, `DailyLog.selfReport`). Người dùng ghi ốm hôm nay.
    public var ill: Bool
    /// Buổi bù (`Reflow`); chỉ dùng khi hôm nay trống.
    public var makeUp: MakeUp?
    /// Last night was short (`KoaMood.shortSleepMinutes`), the same line at which Koa says "take it easy today". One
    /// signal is not enough to change the plan, only to put the lighter version within reach (22/12/2026).
    ///
    /// Đêm qua ngủ ít, cùng mốc với câu "nhẹ nhàng thôi" của Koa: việc chính không đổi, chỉ thêm nút bản nhẹ.
    public var sleptShort: Bool
    public var date: LocalDate

    /// Shared interpretation of illness and recovery for today (`TrainingCaution`).
    public var caution: TrainingCaution { TrainingCaution.assess(recovery: recovery, ill: ill, today: date) }

    public init(
      date: LocalDate, loaded: Bool, inProgress: Session? = nil, hasSchedule: Bool, today: Day,
      doneToday: [String?] = [], daysOff: Int = 0, recovery: Recovery? = nil, proteinLeftG: Int? = nil,
      next: Upcoming? = nil, canReschedule: Bool = false, postponeTo: LocalDate? = nil, pausedUntil: LocalDate? = nil,
      missedYesterday: Bool = false, pauseEndedToday: Bool = false, makeUp: MakeUp? = nil, ill: Bool = false,
      sleptShort: Bool = false
    ) {
      self.sleptShort = sleptShort
      self.ill = ill
      self.date = date
      self.loaded = loaded
      self.inProgress = inProgress
      self.hasSchedule = hasSchedule
      self.today = today
      self.doneToday = doneToday
      self.daysOff = daysOff
      self.recovery = recovery
      self.proteinLeftG = proteinLeftG
      self.next = next
      self.canReschedule = canReschedule
      self.postponeTo = postponeTo
      self.pausedUntil = pausedUntil
      self.missedYesterday = missedYesterday
      self.pauseEndedToday = pauseEndedToday
      self.makeUp = makeUp
    }
  }

  public enum Action: Sendable, Hashable {
    /// Chưa đọc xong: giữ chỗ, không nút.
    case loading
    case resume(Session)
    case setUpWeek
    case start(Session)
    /// Quay lại sau khi nghỉ — buổi trong lịch, không nhắc mất mát.
    case comeback(Session)
    case postWorkoutMeal
    case progress
    case recovery
    case nextSession(date: LocalDate, session: Session)
    case logFree

    /// Hành động mở buổi tập trong lịch hôm nay.
    public var session: Session? {
      switch self {
      case .resume(let s), .start(let s), .comeback(let s): s
      default: nil
      }
    }
  }

  /// Lý do — chỉ dựng từ số liệu có trong `Input`.
  public enum Reason: Sendable, Hashable {
    case none
    case planned
    /// Buổi thứ hai trong ngày (đã tập một buổi khác).
    case anotherSession
    case lowRecovery([Signal])
    case returning(daysOff: Int)
    /// Hôm qua lỡ một buổi trong lịch: lỡ một lần không sao, tập hôm nay là giữ được nhịp. Không nhắc
    /// mất mát, không trừ gì (29/11; Milkman và cộng sự, Nature 2021: thưởng quay lại ngay sau MỘT lần
    /// lỡ là can thiệp mạnh nhất; Lally 2010: một lần lỡ không làm hỏng thói quen).
    case missedOnce
    /// Khởi đầu mới đúng mốc (29/11): quay lại vào thứ Hai / mùng 1 sau ≥ `freshStartDays` ngày nghỉ, hay
    /// ngày hết Tạm nghỉ. Mốc thời gian làm người ta dễ bắt đầu lại hơn (Dai, Milkman, Riis 2014,
    /// "The Fresh Start Effect"). `daysOff` giữ nguyên để chọn bước quay lại như `.returning`.
    case freshStart(Landmark, daysOff: Int)
    case proteinLeft(grams: Int)
    case trainedToday
    case restDay
    /// Đang tạm nghỉ; `until` là ngày tập lại (`KoaPause.returnDay`).
    case paused(until: LocalDate)
    case noSchedule
    case nextOn(LocalDate)
    /// Buổi bù cho buổi lỡ ngày `from` (29/11): "Bù buổi thứ Tư. Tập hôm nay là tuần vẫn đủ buổi."
    case makeUp(from: LocalDate)
    /// The user logged illness today: recovery, no training suggestion anywhere (D3, 04/12/2026).
    case ill

    /// Số ngày nghỉ của lý do quay lại (`.returning` hay `.freshStart`); `nil` với lý do khác.
    public var returningDays: Int? {
      switch self {
      case .returning(let d), .freshStart(_, let d): d
      default: nil
      }
    }
  }

  /// Mốc của "khởi đầu mới".
  public enum Landmark: Sendable, Hashable {
    case pauseEnded
    case monthStart
    case weekStart
  }

  /// Nghỉ từ chừng này ngày thì thứ Hai / mùng 1 mới tính là "khởi đầu mới" (một tuần trọn).
  public static let freshStartDays = 7

  /// Mốc của hôm nay; ưu tiên hết Tạm nghỉ, rồi mùng 1, rồi thứ Hai.
  public static func landmark(_ date: LocalDate, pauseEnded: Bool) -> Landmark? {
    if pauseEnded { return .pauseEnded }
    if date.day == 1 { return .monthStart }
    if date.mondayIndex == 0 { return .weekStart }
    return nil
  }

  public enum Alternative: Sendable, Hashable {
    /// Bớt một hiệp mỗi bài cho buổi HÔM NAY; mẫu gốc giữ nguyên (điều kiện 02).
    case lighter
    /// Dời buổi hôm nay sang ngày trống kế tiếp (điều kiện 03).
    case postpone(to: LocalDate)
    /// Đổi hôm nay thành ngày nghỉ — ghi lại quyết định, không xoá buổi.
    case makeRest
    case logFree
    case viewSession
    case viewPlan
    /// Quay lại: bỏ bản nhẹ / buổi ngắn đã gợi ý, tập đủ buổi như lần trước.
    case fullSession
    /// Từ chối buổi bù: giữ lịch như cũ, không hỏi lại trong ngày.
    case keepPlan
  }

  /// Bước gợi ý khi quay lại, theo số ngày nghỉ (#527, Kiệt giao quyết 22/10).
  /// Nghiên cứu nghỉ tập: sức mạnh gần như giữ nguyên dưới 3–4 tuần (giảm rõ từ
  /// tuần thứ 4); sau ≥ 4 tuần nghỉ, hướng dẫn quay lại hay dùng khoảng 50 % khối
  /// lượng cho buổi đầu. Chỉ là GỢI Ý — luôn có nút tập đủ buổi; không giảm tạ
  /// (điều kiện 02 của Kiệt).
  public enum ComebackStep: Sendable, Hashable {
    /// 3–6 ngày: tập như lần trước.
    case asBefore
    /// 7–27 ngày: bớt một hiệp mỗi bài (`LighterSession`).
    case lighter
    /// ≥ 28 ngày: buổi ngắn — nửa số bài đầu của buổi (`ShortSession`).
    case short
  }

  public static let lighterFromDays = 7
  public static let shortFromDays = 28

  public static func comebackStep(daysOff: Int) -> ComebackStep {
    if daysOff >= shortFromDays { return .short }
    if daysOff >= lighterFromDays { return .lighter }
    return .asBefore
  }


  public struct Result: Sendable, Hashable {
    public let action: Action
    public let reason: Reason
    /// Tối đa `maxAlternatives` (thêm một khi có bản nhẹ của đêm ngủ ít: bản ấy có nút riêng, `promoted`).
    public let alternatives: [Alternative]
    /// A session was finished today, whatever the plan says next: also without a weekly schedule, or when a second
    /// session is still open. Hôm nay đã tập, kể cả khi chưa lên lịch tuần hay còn buổi thứ hai.
    public internal(set) var trainedToday = false
    public init(
      action: Action, reason: Reason, alternatives: [Alternative] = [], limit: Int = DailyPlan.maxAlternatives
    ) {
      self.action = action
      self.reason = reason
      self.alternatives = Array(alternatives.prefix(limit))
    }
  }

  public static let maxAlternatives = 2
  /// Ngày nghỉ liền trước để coi là "quay lại".
  public static let comebackDays = 3
  /// Đạm còn thiếu từ mức này thì gợi ý ghi bữa sau tập.
  public static let proteinNudgeG = 20

  public static func decide(_ i: Input) -> Result {
    var r = choose(i)
    r.trainedToday = i.loaded && !i.doneToday.isEmpty
    return r
  }

  private static func choose(_ i: Input) -> Result {
    // (Đọc diễn giải chung `TrainingCaution` — DailyPlan không tự đọc lại số đo.)
    // 0
    guard i.loaded else { return Result(action: .loading, reason: .none) }
    // 1
    if let s = i.inProgress { return Result(action: .resume(s), reason: .none) }
    // 2
    let trained = !i.doneToday.isEmpty
    guard i.hasSchedule else {
      // A break comes before "set up your week": someone resting is not asked to plan (Kiệt 01/01/2027).
      // Đang tạm nghỉ mà chưa có lịch: vẫn là nghỉ, không mời lên lịch; hết kỳ nghỉ mới mời.
      if let back = i.pausedUntil {
        return Result(
          action: trained ? .progress : .recovery, reason: trained ? .trainedToday : .paused(until: back), alternatives: [.logFree])
      }
      return Result(action: .setUpWeek, reason: .noSchedule, alternatives: [.logFree])
    }
    let caution = i.caution
    let left: Session? = if case .planned(let sessions) = i.today { remaining(sessions, done: i.doneToday).first } else { nil }
    let reschedule: [Alternative] =
      i.canReschedule ? [i.postponeTo.map { .postpone(to: $0) }, .makeRest].compactMap { $0 } : []
    // 2b — ốm: hồi phục. Còn buổi trong lịch thì cho dời / đổi thành nghỉ (ghi lại quyết định), không gợi tập.
    if caution.blocksTraining, !trained {
      return Result(action: .recovery, reason: .ill, alternatives: left != nil && !reschedule.isEmpty ? reschedule : [.logFree])
    }
    // 3 — buổi trong lịch còn lại (khớp theo template; buổi tự do không "trả" cho buổi nào). Ốm mà đã tập: không buổi thứ hai.
    if !caution.blocksTraining, let s = left {
      if !trained, i.daysOff >= comebackDays {
        let alts: [Alternative] = comebackStep(daysOff: i.daysOff) == .asBefore ? [.lighter, .viewPlan] : [.fullSession, .viewPlan]
        let mark = landmark(i.date, pauseEnded: i.pauseEndedToday)
        let reason: Reason =
          if let mark, mark == .pauseEnded || i.daysOff >= freshStartDays { .freshStart(mark, daysOff: i.daysOff) } else {
            .returning(daysOff: i.daysOff)
          }
        return Result(action: .comeback(s), reason: reason, alternatives: alts)
      }
      if case .lighter(let signals) = caution {
        return Result(action: .start(s), reason: .lowRecovery(signals), alternatives: [.lighter] + reschedule)
      }
      // Koa khuyên nhẹ thì kế hoạch có sẵn bản nhẹ (22/12): thêm lựa chọn, không đổi việc chính hay lý do.
      // Bản nhẹ có nút riêng nên không chiếm chỗ của "Đổi thành ngày nghỉ".
      let lighter: [Alternative] = i.sleptShort && !trained ? [.lighter] : []
      let options = lighter + reschedule, limit = maxAlternatives + lighter.count
      if !trained, i.pauseEndedToday {
        return Result(action: .start(s), reason: .freshStart(.pauseEnded, daysOff: i.daysOff), alternatives: options, limit: limit)
      }
      if !trained, i.missedYesterday {
        return Result(action: .start(s), reason: .missedOnce, alternatives: options, limit: limit)
      }
      return Result(action: .start(s), reason: trained ? .anotherSession : .planned, alternatives: options, limit: limit)
    }
    // 4
    if trained {
      if let left = i.proteinLeftG, left >= proteinNudgeG {
        return Result(action: .postWorkoutMeal, reason: .proteinLeft(grams: left), alternatives: [.viewSession])
      }
      return Result(action: .progress, reason: .trainedToday, alternatives: [.logFree])
    }
    // 5
    if let back = i.pausedUntil {
      return Result(action: .recovery, reason: .paused(until: back), alternatives: [.logFree])
    }
    if case .rest = i.today { return Result(action: .recovery, reason: .restDay, alternatives: [.logFree]) }
    // 6
    if case .empty = i.today, let m = i.makeUp {
      return Result(action: .start(m.session), reason: .makeUp(from: m.from), alternatives: [.keepPlan])
    }
    if let n = i.next {
      return Result(action: .nextSession(date: n.date, session: n.session), reason: .nextOn(n.date), alternatives: [.logFree])
    }
    return Result(action: .logFree, reason: .none)
  }

  /// The one alternative worth a button of its own next to "Start", so the card agrees with what Koa just said:
  /// "Move to tomorrow" in the last hour before bed, "Lighter version" when the user slept short or recovers poorly.
  /// `nil` = nothing special, all alternatives stay in the menu.
  ///
  /// Koa nói "mình nghỉ sớm nhé" hay "nhẹ nhàng thôi" ngay trên nút tập thì nút ấy phải có bạn đồng ý bên cạnh (22/12).
  /// - Parameters:
  ///   - postponeTo: ngày dời được của buổi QUAY LẠI (kế hoạch không để "Dời" trong `alternatives`); `nil` = không
  ///     dời được. Buổi bù thì không: buổi ấy vẫn nằm ở ngày cũ trong lịch, hôm nay không có gì để dời.
  ///   - lighterOn: đã chọn bản nhẹ rồi thì thôi mời.
  ///   - sleptShort: đêm qua ngủ ít: buổi quay lại cũng mời bản nhẹ.
  public static func promoted(
    _ r: Result, dayEnding: Bool, postponeTo: LocalDate? = nil, lighterOn: Bool = false, sleptShort: Bool = false
  ) -> Alternative? {
    var comeback = false
    switch r.action {
    case .start: break
    case .comeback: comeback = true
    default: return nil
    }
    if dayEnding {
      for case .postpone(let day) in r.alternatives { return .postpone(to: day) }
      if comeback, let postponeTo { return .postpone(to: postponeTo) }
    }
    if !comeback || sleptShort, r.alternatives.contains(.lighter), !lighterOn { return .lighter }
    return nil
  }

  /// Buổi trong lịch chưa có buổi ghi khớp template, theo thứ tự lịch. Mỗi buổi
  /// đã ghi "trả" cho đúng MỘT buổi cùng template.
  public static func remaining(_ planned: [Session], done: [String?]) -> [Session] {
    var pool = done.compactMap { $0 }
    return planned.filter { s in
      if let i = pool.firstIndex(of: s.templateId) {
        pool.remove(at: i)
        return false
      }
      return true
    }
  }
}
