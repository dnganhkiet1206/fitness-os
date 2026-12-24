public import Foundation

/// Gains — Koa's physique grows ONLY from training.
///
/// Gains — vóc dáng của Koa CHỈ lên nhờ tập (#527 đợt 1, Kiệt duyệt 20/10
/// `docs/design/mocks/koa-train-loop.html`). Cấp (XP) vẫn đến từ mọi thói quen;
/// Gains quyết định 6 hạng vóc dáng Newbie → Mass Monster.
///
/// Tính lại từ đầu mỗi lần, từ lịch sử buổi tập (ngày + cờ PR) và lịch tuần —
/// không có sổ riêng trên server, nên không "mua" được Gains và hai máy cùng
/// lịch sử ra cùng một số.
///
/// KHÔNG chống được giả mạo: Gains chỉ tính ở app, từ buổi tập do chính người
/// dùng ghi. Ai sửa app hay ghi buổi giả vẫn nâng được Gains, và server không
/// kiểm hạng khi mua đồ (`buy_mascot_item` chỉ kiểm giá + số dư) — hạn chế đã
/// ghi sổ (KOA-T57, `CONSTRAINTS_AND_DEFERRED.md`), xét lại trước khi phát hành.
/// Bản cũ của chú thích này ghi "không thể ghi sai" (Master Audit 28/11, P3-03).
///
/// Chống gian lận (02/11, Kiệt): chỉ buổi tạ ĐẦU TIÊN trong ngày có thưởng. Điểm buổi vốn tính một
/// lần mỗi ngày; kỷ lục và tăng tải của buổi sau cũng không cộng (`firstSessionBonus`). Buổi đi bộ
/// Health đến trước không chiếm suất của buổi tạ.
///
/// Luật (theo từng ngày, từ ngày tập đầu tiên tới hôm nay):
/// - ngày có buổi: +10 nếu thứ đó trong lịch có buổi, +6 nếu tập ngoài lịch
///   (một ngày tính một lần); buổi có kỷ lục cá nhân: +4; làm theo gợi ý tăng
///   tải: +3 (29/10, `OverloadQuest` — ngày đọc từ sổ xu `d:<ngày>:overload`);
/// - tuần (T2 → CN) đủ số buổi đã đặt: +15, cộng ngay ngày đạt;
/// - NGHỈ là một phần của tập (29/10, Kiệt): ngày tập nặng / cardio thứ 7 liền trở đi
///   được 0 Gains (không tính vào đủ tuần) tới khi có một ngày nghỉ; đi bộ là phục hồi
///   (+3, không phá ngày nghỉ); ngày nghỉ có kế hoạch không tập nặng / cardio: +3, tối đa
///   2 ngày mỗi tuần và chỉ khi tuần ấy có buổi tập. Chạy / đạp xe / bơi…: +6 như buổi
///   ngoài lịch;
/// - nghỉ KHÔNG bao giờ trừ Gains (Kiệt 21/10, duyệt GĐ1: "bỏ cơ chế tụt hạng /
///   mất tiến trình vì vắng mặt"); thành tích đã kiếm được giữ nguyên;
/// - `missedDays` chỉ để Daily Plan biết người dùng đang QUAY LẠI (không tính
///   ngày nghỉ đã đặt, kể cả ngày đổi thành nghỉ ở `plan_day_overrides`);
/// - "muscle memory" (×2 tới mức cao nhất) giữ trong mã cho Gains cũ đã tụt
///   trước 21/10 — từ nay không còn đợt tụt mới nên không phát sinh thêm.
public enum KoaGains {
  /// Mốc Gains của sáu hạng, cùng thứ tự `MascotRules.ranks`.
  ///
  /// Theo THỜI GIAN TẬP ngoài đời (Kiệt 24/10: "giai đoạn đầu thì nhanh nhưng chậm
  /// dần về sau"). Lịch 3 buổi / tuần tập đủ = 3 × 10 + 15 = 45 Gains / tuần
  /// (`weeklyReference`): Gym Rat sau ~1 tuần, Lifter ~1 tháng, Swole ~11 tuần,
  /// Beast ~5 tháng, Mass Monster ~11 tháng (29/10, có Gains ngày nghỉ). Trước đây [0, 40, 120, 260, 450, 700]:
  /// Mass Monster sau ~4 tháng, và mọi hạng cách nhau gần đều.
  public static let thresholds = [0, 40, 180, 540, 1150, 2300]
  /// Gains một tuần tập đủ lịch 3 buổi, nghỉ đúng lịch — thước đo của `thresholds`. Từ
  /// 29/10 có +3 cho tối đa 2 ngày nghỉ (45 → 51): mọi hạng tới sớm hơn ~12% (Kiệt chọn).
  public static let weeklyReference = 3 * plannedSession + fullWeek + restPerWeek * plannedRest

  public static let plannedSession = 10
  public static let offPlanSession = 6
  public static let personalRecord = 4
  public static let fullWeek = 15
  /// Làm theo gợi ý tăng tải (`OverloadQuest.gains`).
  public static let overload = OverloadQuest.gains
  /// Số ngày tập (nặng / cardio) liền còn được Gains; ngày thứ 7 liền → 0 (29/10, Kiệt).
  public static let maxActiveStreak = 6
  /// Buổi cardio (chạy, đạp xe, bơi…) — như buổi ngoài lịch.
  public static let cardioSession = offPlanSession
  /// Buổi đi bộ — phục hồi chủ động.
  public static let walkSession = 3
  /// Thưởng quay lại (29/11 dựng thành thí nghiệm `missed_bonus`; Kiệt 18/12 bật cho mọi người): buổi trong lịch đầu tiên sau ĐÚNG một buổi lỡ — "đừng lỡ hai
  /// lần" (Milkman và cộng sự, Nature 2021). Nhỏ hơn giá trị một buổi để không ai lợi khi cố tình lỡ.
  public static let comebackAfterMiss = 3
  /// The comeback bonus is on for everyone from this day (Kiệt 18/12); earlier sessions keep their Gains.
  ///
  /// Kiệt 18/12 bật cho mọi người (chưa có người dùng thật nên chia nhóm chưa đo được gì). Khi
  /// `Experiments.missedBonus` được bật lại thành A/B thì nhóm đối chứng không có thưởng.
  public static let comebackBonusLaunch = LocalDate("2026-12-18")!
  /// First week (a Monday) in which pauses can no longer turn one session into a full week, see `Week.target(week:paused:active:)`.
  public static let pauseRuleFrom = LocalDate("2026-12-28")!

  /// Từ ngày nào người này có thưởng quay lại: theo thí nghiệm nếu đang chạy, không thì `comebackBonusLaunch`.
  public static func comebackBonusFrom(userId: String?, experiment e: Experiments.Experiment = Experiments.missedBonus) -> LocalDate? {
    e.active ? Experiments.comebackBonusFrom(userId: userId, experiment: e) : comebackBonusLaunch
  }
  /// Số ngày nhìn lại để tìm hai buổi trong lịch trước đó.
  static let comebackLookback = 14
  /// Ngày nghỉ có kế hoạch mà không tập nặng / cardio.
  public static let plannedRest = 3
  /// Ngày nghỉ được Gains tối đa trong một tuần.
  public static let restPerWeek = 2
  /// Ngày nghỉ liền trước để coi là "quay lại" (`DailyPlan.comebackDays`).
  public static let comebackDays = 3
  /// Không có lịch tuần: đích tuần mặc định.
  public static let defaultWeeklyTarget = 3

  /// Loại buổi, nhẹ tới nặng — một ngày lấy buổi nặng nhất.
  public enum Kind: Int, Sendable, Hashable, Comparable {
    /// Đi bộ / đi bộ đường dài: phục hồi, không phá ngày nghỉ.
    case walk
    /// Chạy, đạp xe, bơi, chèo, leo cầu thang… (và buổi Health không rõ loại).
    case cardio
    /// Buổi tạ ghi trong app, hay Tập tạ / Tập chức năng / Core / HIIT từ Health.
    case heavy

    public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }

    /// Từ mã hoạt động HealthKit.
    public static func health(_ type: Int?) -> Kind {
      switch type {
      case 50, 20, 59, 63: .heavy
      case 52, 24: .walk
      default: .cardio
      }
    }

    /// Phá chuỗi ngày nghỉ (nặng / cardio).
    public var active: Bool { self != .walk }
  }

  /// Một ngày có tập.
  public struct Day: Sendable, Hashable {
    public let date: LocalDate
    public let personalRecord: Bool
    /// Hôm ấy đã tăng tải theo gợi ý (nhận thưởng `d:<ngày>:overload`).
    public let overload: Bool
    public let kind: Kind
    /// Giờ của buổi: biết buổi nào đến trước trong ngày.
    public let at: EpochMillis?
    public init(date: LocalDate, personalRecord: Bool, overload: Bool = false, kind: Kind = .heavy, at: EpochMillis? = nil) {
      self.date = date
      self.personalRecord = personalRecord
      self.overload = overload
      self.kind = kind
      self.at = at
    }
  }

  /// Trước giờ `at`, ngày ấy đã có buổi tạ chưa. Có thì buổi này không có thưởng.
  public static func hasEarlierSession(_ days: [Day], on date: LocalDate, before at: EpochMillis) -> Bool {
    days.contains { $0.date == date && $0.kind == .heavy && ($0.at.map { $0 < at } ?? false) }
  }

  /// Bỏ cờ kỷ lục của các buổi tạ sau buổi đầu trong ngày.
  public static func firstSessionBonus(_ days: [Day]) -> [Day] {
    var first: [LocalDate: EpochMillis] = [:]
    for d in days where d.kind == .heavy {
      guard let at = d.at else { continue }
      if first[d.date].map({ at < $0 }) ?? true { first[d.date] = at }
    }
    return days.map { d in
      guard d.kind == .heavy, let at = d.at, let f = first[d.date], at != f, d.personalRecord else { return d }
      return Day(date: d.date, personalRecord: false, overload: d.overload, kind: d.kind, at: d.at)
    }
  }

  /// Lịch tuần, theo `WorkoutPlanning.routineIndex` (T2 = 0 … CN = 6).
  public struct Week: Sendable, Hashable {
    public let planned: Set<Int>
    public let rest: Set<Int>
    /// Đổi lịch theo ngày (GĐ1) — thắng `planned` / `rest` cho đúng ngày.
    public let overrides: [LocalDate: DayOverride]
    /// Các đợt Tạm nghỉ (KOA-T20, Kiệt 21/11: một luật đủ tuần): ngày theo lịch mà đang Tạm nghỉ và
    /// không tập thì không tính vào đích tuần — cùng luật với `KoaWeek` (+50 xu).
    public var pauses: KoaPauseLog
    /// Thí nghiệm `missed_bonus` (`Experiments.comebackBonusFrom`): từ ngày này, buổi trong lịch đầu tiên
    /// sau đúng một buổi lỡ được `comebackAfterMiss`. `nil` = tắt (mặc định; không ai được thưởng). Chỉ áp
    /// cho buổi từ ngày bật trở đi, nên bật lên không đổi Gains quá khứ.
    public var comebackBonusFrom: LocalDate? = nil
    public init(planned: Set<Int>, rest: Set<Int>, overrides: [LocalDate: DayOverride] = [:], pauses: KoaPauseLog = KoaPauseLog()) {
      self.planned = planned
      self.rest = rest
      self.overrides = overrides
      self.pauses = pauses
    }
    public static let none = Week(planned: [], rest: [])
    /// Đích tuần theo lịch mẫu. Dời buổi trong tuần không đổi số buổi; dời qua
    /// tuần khác thì tuần ấy vẫn giữ đích của lịch mẫu (một buổi dư không thưởng thêm).
    public var target: Int { planned.isEmpty ? KoaGains.defaultWeeklyTarget : planned.count }

    /// Đích của tuần bắt đầu `monday` (KOA-T20): `target` trừ ngày theo lịch đang Tạm nghỉ mà KHÔNG có
    /// buổi nặng / cardio (`active`). Có thể về 0 — tuần nghỉ trọn thì không có thưởng đủ tuần.
    public func target(week monday: LocalDate, active: (LocalDate) -> Bool) -> Int {
      guard !pauses.spells.isEmpty else { return target }
      return target(week: monday, paused: { pauses.contains($0) }, active: active)
    }

    /// The week's goal once paused days are taken out. Every screen and both rewards (Gains and coins) use this one rule.
    ///
    /// A pause protects someone who is ill or away; it must not turn one session into a full week, every week. So from
    /// `pauseRuleFrom` a partly paused week still asks for at least half of the schedule, and from the third partly paused
    /// week in a row the goal is no longer lowered. A fully paused week keeps a goal of 0: no reward, nothing lost.
    ///
    /// Kiệt 23/12: "kiểm lại việc nếu người liên tục sử dụng tạm nghỉ để cheat". Trước đó tập 1 buổi rồi tạm nghỉ phần còn lại
    /// là đủ tuần (+15 Gains, +50 xu), tuần nào cũng làm được. Tuần trước ngày áp dụng giữ luật cũ, nên Gains đã có không tụt.
    public func target(week monday: LocalDate, paused: (LocalDate) -> Bool, active: (LocalDate) -> Bool) -> Int {
      let excused = plannedDays(monday).filter { paused($0) && !active($0) }.count
      let lowered = max(0, target - excused)
      guard excused > 0, lowered > 0, monday >= KoaGains.pauseRuleFrom else { return lowered }
      if usesUpPauses(before: monday, paused: paused) { return target }
      return max(lowered, (target + 1) / 2)
    }

    /// The two weeks before `monday` were both partly paused, so another partly paused week does not lower the goal.
    ///
    /// Tuần nghỉ trọn không tính: ốm hai tuần rồi quay lại giữa tuần thứ ba vẫn được hạ đích.
    public func usesUpPauses(before monday: LocalDate, paused: (LocalDate) -> Bool) -> Bool {
      [-7, -14].allSatisfy { back in
        let days = plannedDays(monday.adding(days: back))
        let off = days.filter(paused).count
        return off > 0 && off < days.count
      }
    }

    private func plannedDays(_ monday: LocalDate) -> [LocalDate] {
      (0..<7).map { monday.adding(days: $0) }.filter(isPlanned)
    }

    public func isPlanned(_ date: LocalDate) -> Bool {
      if let o = overrides[date] { return !o.isRest && o.templateId != nil }
      return planned.contains(WorkoutPlanning.routineIndex(date))
    }

    public func isRest(_ date: LocalDate) -> Bool {
      overrides[date]?.isRest ?? rest.contains(WorkoutPlanning.routineIndex(date))
    }

    public init(_ snapshot: TemplateSnapshot) {
      var planned: Set<Int> = [], rest: Set<Int> = []
      for d in snapshot.routine {
        if d.isRest {
          rest.insert(d.dayOfWeek)
        } else if let id = d.templateId, snapshot.templates.contains(where: { $0.id == id }) {
          planned.insert(d.dayOfWeek)
        }
      }
      // Buổi trỏ vào mẫu đã mất = ngày chưa lên lịch, như lịch mẫu.
      var byDate: [LocalDate: DayOverride] = [:]
      for o in snapshot.overrides {
        let known = o.templateId.map { id in snapshot.templates.contains { $0.id == id } } ?? true
        byDate[o.date] = known ? o : DayOverride(date: o.date, templateId: nil, isRest: false)
      }
      self.init(planned: planned, rest: rest, overrides: byDate)
    }
  }

  public struct State: Sendable, Hashable {
    public var points: Int
    /// Mức cao nhất từng đạt — đích của "muscle memory".
    public var peak: Int
    /// 0 … 5, chỉ số trong `MascotRules.ranks`.
    public var rank: Int { KoaGains.rank(points) }
    /// Ngày không tập liên tiếp tính tới hôm nay (bỏ ngày nghỉ đã đặt).
    public var missedDays: Int
    /// Đang quay lại sau ≥ 3 ngày nghỉ (không tính ngày nghỉ đã đặt).
    public var returning: Bool { missedDays >= KoaGains.comebackDays }
    /// Đang lên lại sau một đợt tụt cũ (Gains ×2).
    public var rebuilding: Bool { points < peak }
    public var lastSession: LocalDate?
    /// Ngày buổi TẠ (heavy) gần nhất — khác `lastSession` (mọi hoạt động, kể
    /// cả đi bộ/cardio Health). Mất tập sức mạnh đo từ đây; Gains và
    /// `missedDays` vẫn tính mọi hoạt động như cũ.
    public var lastStrengthSession: LocalDate?
    /// The last day with a real session (weights or cardio); a walk does not count. Known together with
    /// `lastStrengthSession` (`strengthHistoryKnown`).
    ///
    /// Ngày gần nhất có buổi tạ hay cardio — đi bộ không tính (22/12).
    public var lastActiveSession: LocalDate?
    /// `compute` đã xét lịch sử buổi tạ: `lastStrengthSession == nil` nghĩa
    /// CHƯA TỪNG tập tạ (không phải "chưa biết"). State dựng tay/legacy không
    /// có cờ này thì `calendarDaysOff` fallback `lastSession` như trước.
    public var strengthHistoryKnown = false
    /// Ngày của `lastSession` có kỷ lục cá nhân.
    public var lastRecord = false
    /// Hôm nay là ngày nghỉ đã đặt.
    public var restToday = false

    /// `missedDays` không tính hôm nay: buổi hôm nay chưa tập chưa phải là đã lỡ.
    public func missedBefore(_ today: LocalDate) -> Int {
      max(0, missedDays - (lastSession != today && !restToday ? 1 : 0))
    }

    public static let zero = State(points: 0, peak: 0, missedDays: 0, lastSession: nil, strengthHistoryKnown: true)
  }

  public static func rank(_ points: Int) -> Int { thresholds.lastIndex { points >= $0 } ?? 0 }

  /// Gains còn thiếu tới hạng kế; `nil` khi đã ở hạng cao nhất.
  public static func toNext(_ points: Int) -> (have: Int, need: Int)? {
    let r = rank(points)
    guard r + 1 < thresholds.count else { return nil }
    return (points - thresholds[r], thresholds[r + 1] - thresholds[r])
  }

  // MARK: - Bậc trong hạng (10/11, Kiệt duyệt `docs/design/mocks/koa-rank-tiers.html`)

  /// Số bậc của từng hạng trừ hạng cuối. Mốc hạng (`thresholds`) không đổi; mỗi hạng chia đều
  /// để người tập đủ lịch 3 buổi luôn có một mốc cách không quá ~3 tuần (trước: tới 22,5 tuần).
  /// Lịch 2 buổi đi chậm hơn ~1,4 lần (bậc của Beast ~4 tuần), Kiệt chấp nhận.
  public static let tierCounts = [1, 2, 3, 5, 8]
  /// Hạng cuối không có trần: cứ ngần này Gains lên một bậc.
  public static let openTierSize = 150

  /// Bậc đang đứng, tính lại từ Gains như hạng: không có bảng riêng, chỉ đi lên vì Gains không
  /// bao giờ bị trừ (21/10).
  public struct Tier: Sendable, Hashable {
    /// 0 … 5, chỉ số trong `MascotRules.ranks`.
    public let rank: Int
    /// 1 … `count`; hạng không chia bậc thì luôn là 1.
    public let tier: Int
    /// Số bậc của hạng; `nil` = không giới hạn (hạng cuối).
    public let count: Int?
    /// Gains ở đầu bậc này và ở mốc kế (bậc kế hoặc hạng kế).
    public let floor: Int
    public let ceiling: Int
    public let points: Int

    /// Thứ tự của bậc trên cả hành trình: Newbie = 0, Gym Rat I = 1, Gym Rat II = 2, Lifter I = 3…
    public var step: Int { KoaGains.step(rank: rank, tier: tier) }
    /// Gains còn thiếu tới mốc kế.
    public var remaining: Int { max(0, ceiling - points) }
    /// 0 … 1 trong bậc đang đứng.
    public var progress: Double { Double(points - floor) / Double(max(1, ceiling - floor)) }
    /// Số buổi trong lịch (không kỷ lục, không thưởng tuần) để tới mốc kế: ước lượng dè dặt.
    public var sessions: Int { (remaining + KoaGains.plannedSession - 1) / KoaGains.plannedSession }
    /// Mốc kế là hạng mới (bậc I của hạng sau) hay bậc kế trong cùng hạng.
    public var next: (rank: Int, tier: Int) { count.map { tier >= $0 } ?? false ? (rank + 1, 1) : (rank, tier + 1) }
    /// Hạng có chia bậc (Newbie thì không).
    public var tiered: Bool { count != 1 }
  }

  /// Gains ở đầu bậc `tier` (từ 1) của hạng `rank`. Chia đều, phần lẻ làm tròn xuống.
  public static func tierFloor(rank: Int, tier: Int) -> Int {
    let lo = thresholds[rank]
    guard rank + 1 < thresholds.count else { return lo + (tier - 1) * openTierSize }
    return lo + (thresholds[rank + 1] - lo) * (tier - 1) / tierCounts[rank]
  }

  public static func tier(_ points: Int) -> Tier {
    let r = rank(points)
    guard r + 1 < thresholds.count else {
      let t = (points - thresholds[r]) / openTierSize + 1
      return Tier(
        rank: r, tier: t, count: nil, floor: tierFloor(rank: r, tier: t), ceiling: tierFloor(rank: r, tier: t + 1),
        points: points)
    }
    let n = tierCounts[r]
    let t = (1...n).last { points >= tierFloor(rank: r, tier: $0) } ?? 1
    return Tier(
      rank: r, tier: t, count: n, floor: tierFloor(rank: r, tier: t), ceiling: tierFloor(rank: r, tier: t + 1),
      points: points)
  }

  public static func step(rank: Int, tier: Int) -> Int {
    rank == 0 ? 0 : tierCounts[1..<rank].reduce(0, +) + tier
  }

  /// Ngược của `step`: bậc thứ mấy của hạng nào.
  public static func tier(step: Int) -> (rank: Int, tier: Int) {
    var left = max(0, step)
    guard left > 0 else { return (0, 1) }
    for r in 1..<tierCounts.count {
      if left <= tierCounts[r] { return (r, left) }
      left -= tierCounts[r]
    }
    return (thresholds.count - 1, left)
  }

  /// Phần Gains của một ngày, đúng như `compute` đã cộng: màn tổng kết đọc ở đây thay vì tự đoán,
  /// nên dòng "+10 buổi trong lịch · tuần đủ buổi" luôn khớp số Gains thật.
  public struct Breakdown: Sendable, Hashable {
    public var planned = false
    public var personalRecord = false
    public var overload = false
    public var fullWeek = false
    /// Thưởng quay lại sau đúng một buổi lỡ (thí nghiệm `missed_bonus`).
    public var comeback = false
    /// Ngày tập liền thứ mấy; quá `maxActiveStreak` thì buổi không có Gains.
    public var streak = 0
    public var points = 0
    /// Tổng Gains sau ngày này.
    public var total = 0
    public init() {}
  }

  /// Mọi ngày có buổi, theo thứ tự, kèm phần Gains của ngày ấy: nguồn cho hành trình (`KoaJourney`).
  public static func ledger(_ days: [Day], week: Week, today: LocalDate) -> [(LocalDate, Breakdown)] {
    var out: [(LocalDate, Breakdown)] = []
    _ = walk(days, week: week, today: today) { out.append(($0, $1)) }
    return out
  }

  /// Phần Gains của `day` khi tính lại từ đầu; `nil` = ngày ấy không có buổi nào.
  public static func breakdown(_ days: [Day], week: Week, on day: LocalDate) -> Breakdown? {
    var out: Breakdown?
    _ = walk(days, week: week, today: day) { d, b in if d == day { out = b } }
    return out
  }

  /// Tính lại từ đầu, từ ngày tập đầu tiên tới `today`.
  public static func compute(_ days: [Day], week: Week, today: LocalDate) -> State {
    walk(days, week: week, today: today) { _, _ in }
  }

  private static func walk(
    _ days: [Day], week: Week, today: LocalDate, inspect: (LocalDate, Breakdown) -> Void
  ) -> State {
    var pr: [LocalDate: Bool] = [:]
    var kinds: [LocalDate: Kind] = [:]
    var overloaded: Set<LocalDate> = []
    for d in days where d.date <= today {
      pr[d.date] = (pr[d.date] ?? false) || d.personalRecord
      kinds[d.date] = max(kinds[d.date] ?? d.kind, d.kind)
      if d.overload { overloaded.insert(d.date) }
    }
    guard let first = kinds.keys.min() else {
      return State(
        points: 0, peak: 0, missedDays: 0, lastSession: nil, strengthHistoryKnown: true,
        restToday: week.isRest(today))
    }
    // Tuần (theo ngày T2) có buổi nặng / cardio — ngày nghỉ của tuần ấy mới được Gains.
    let trainedWeeks = Set(kinds.filter { $0.value.active }.keys.map(monday))
    func isActive(_ d: LocalDate) -> Bool { kinds[d]?.active ?? false }
    var s = State.zero
    s.strengthHistoryKnown = true
    var weekSessions = 0
    var weekPaid = false
    var weekRests = 0
    var weekComebackPaid = false
    var streak = 0
    var day = first
    while day <= today {
      if WorkoutPlanning.routineIndex(day) == 0 {
        weekSessions = 0
        weekPaid = false
        weekRests = 0
        weekComebackPaid = false
      }
      let kind = kinds[day]
      var gain = 0
      var b = Breakdown()
      if let kind, kind.active {
        streak += 1
        b.streak = streak
        if streak <= maxActiveStreak {
          if kind == .heavy {
            b.planned = week.isPlanned(day)
            b.personalRecord = pr[day] == true
            b.overload = overloaded.contains(day)
            gain = b.planned ? plannedSession : offPlanSession
            if b.personalRecord { gain += personalRecord }
            if b.overload { gain += overload }
            if b.planned, let from = week.comebackBonusFrom, day >= from, !weekComebackPaid,
              returnsAfterOneMiss(day, week: week, isActive: isActive)
            {
              gain += comebackAfterMiss
              b.comeback = true
              weekComebackPaid = true
            }
          } else {
            gain = cardioSession
          }
        }
        // KOA-T20: buổi thứ 7 tập liền không có Gains riêng nhưng vẫn tính cho "đủ tuần" (như Tuần của Koa).
        weekSessions += 1
        // Đích tuần TẠI ngày này: chỉ biết buổi đã tập tới hôm nay. Ngày Tạm nghỉ phía sau mà chưa tập
        // vẫn được trừ, như lúc người dùng thật sự ở ngày này. Thưởng đủ tuần vì vậy khoá vào ngày đã
        // nhận: tập thêm vào một ngày Tạm nghỉ sau đó không dời thưởng sang ngày mới (Kiệt 29/11,
        // "khoá vào ngày đã nhận"; phát hiện của test thuộc tính #1031).
        let weekTarget = week.target(week: monday(day), active: { $0 <= day && isActive($0) })
        if !weekPaid, weekTarget > 0, weekSessions >= weekTarget {
          gain += fullWeek
          weekPaid = true
          b.fullWeek = true
        }
      } else {
        streak = 0
        if kind == .walk { gain += walkSession }
        if week.isRest(day), weekRests < restPerWeek, trainedWeeks.contains(monday(day)) {
          gain += plannedRest
          weekRests += 1
        }
      }
      if gain > 0 {
        let before = s.points
        s.points = add(gain, to: s.points, peak: s.peak)
        s.peak = max(s.peak, s.points)
        b.points = s.points - before
      }
      b.total = s.points
      if kind != nil { inspect(day, b) }
      if kind != nil {
        s.missedDays = 0
        s.lastSession = day
        if kind == .heavy { s.lastStrengthSession = day }
        if kind?.active == true { s.lastActiveSession = day }
        s.lastRecord = pr[day] == true
      } else if !week.isRest(day) {
        // Chỉ đếm — nghỉ không trừ Gains (21/10).
        s.missedDays += 1
      }
      day = day.adding(days: 1)
    }
    s.restToday = week.isRest(today)
    return s
  }

  static func monday(_ d: LocalDate) -> LocalDate { d.weekStart }

  /// Buổi trong lịch ngay trước `day` bị lỡ, còn buổi trong lịch trước nữa đã tập: quay lại sau ĐÚNG một
  /// lần lỡ. Ngày Tạm nghỉ không phải ngày trong lịch (nghỉ có chủ ý, không phải lỡ). Chỉ nhìn lại
  /// `comebackLookback` ngày; không đủ hai buổi trong lịch thì không thưởng.
  static func returnsAfterOneMiss(_ day: LocalDate, week: Week, isActive: (LocalDate) -> Bool) -> Bool {
    let planned = (1...comebackLookback).map { day.adding(days: -$0) }
      .filter { week.isPlanned($0) && !week.pauses.contains($0) }
    guard planned.count >= 2 else { return false }
    return !isActive(planned[0]) && isActive(planned[1])
  }

  /// Ngày tập nặng / cardio liền tính tới `day` (gồm `day`) — từ `maxActiveStreak + 1` thì
  /// buổi hôm ấy không có Gains (màn tổng kết buổi tập nói ra).
  public static func activeStreak(_ days: [Day], through day: LocalDate) -> Int {
    let active = Set(days.filter { $0.kind.active && $0.date <= day }.map(\.date))
    var n = 0
    var d = day
    while active.contains(d) {
      n += 1
      d = d.adding(days: -1)
    }
    return n
  }

  /// Cộng `gain`; dưới mức cao nhất từng đạt thì gấp đôi cho tới mức ấy.
  static func add(_ gain: Int, to points: Int, peak: Int) -> Int {
    guard points < peak else { return points + gain }
    let doubled = points + gain * 2
    if doubled <= peak { return doubled }
    // phần vượt `peak` tính thường: (peak − points) / 2 điểm gốc đã được nhân đôi
    let usedRaw = (peak - points + 1) / 2
    return peak + max(0, gain - usedRaw)
  }

  /// Gains một buổi mới hôm nay sẽ mang lại (cho màn kết thúc buổi tập).
  public static func preview(
    _ days: [Day], week: Week, today: LocalDate, personalRecord: Bool
  ) -> (before: State, after: State) {
    let before = compute(days, week: week, today: today)
    let after = compute(days + [Day(date: today, personalRecord: personalRecord)], week: week, today: today)
    return (before, after)
  }
}

/// Reads training history for Gains: every session, date and record flag only.
///
/// Đọc lịch sử tập cho Gains: mọi buổi của người dùng, chỉ ngày + cờ kỷ lục.
public enum KoaGainsSync {
  /// Một trang đọc. KOA-T52: bản cũ đọc MỘT lần `limit 2000` — vượt trần `max_rows` của PostgREST (thường
  /// 1000) thì bị cắt LẶNG LẼ, và người tập lâu năm mất các buổi cũ nhất → Gains thấp đi. Nay đọc từng trang
  /// tới hết.
  public static let pageSize = 1000
  /// Trần an toàn: 50 trang = 50 000 buổi. Chạm trần thì `Loaded.truncated` báo ra, không im lặng.
  public static let maxPages = 50
  /// Giữ tên cũ cho chỗ gọi đọc một trang.
  public static var limit: Int { pageSize }

  public static func query(userId: String, page: Int = 0) -> RowQuery {
    RowQuery(
      table: "workout_sessions", columns: "id, date_time, pr_detected, source, template_name",
      filters: [.eq("user_id", .string(userId))], order: .init(column: "date_time", ascending: false),
      limit: pageSize, offset: page * pageSize)
  }

  /// Đọc mọi trang (mới → cũ). Một hàng mới chen vào giữa hai trang làm lệch offset nên có thể đọc lặp
  /// một hàng — bỏ trùng theo `id` (hàng không có `id` giữ nguyên). Ném lỗi nếu một trang hỏng.
  public static func readAll(
    _ store: any RowStore, _ page: (Int) -> RowQuery
  ) async throws -> (rows: [JSONValue], truncated: Bool) {
    var out: [JSONValue] = []
    var seen = Set<String>()
    for p in 0..<maxPages {
      let rows = try await store.select(page(p))
      for r in rows {
        if let id = r["id"]?.stringValue, !seen.insert(id).inserted { continue }
        out.append(r)
      }
      if rows.count < pageSize { return (out, false) }
    }
    return (out, true)
  }

  /// Hàng `workout_sessions` → ngày tập theo giờ địa phương.
  public static func days(_ rows: [JSONValue], in tz: TimeZone) -> [KoaGains.Day] {
    KoaGains.firstSessionBonus(
      rows.compactMap { row in
        guard let at = row["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) }) else { return nil }
        return KoaGains.Day(
          date: LocalDate(at, in: tz), personalRecord: row["pr_detected"]?.boolValue == true, kind: kind(row), at: at)
      })
  }

  /// How many rows are walks and how many are real sessions, for one day of `workout_sessions` rows
  /// (`source`, `template_name`).
  public static func count(_ rows: [JSONValue]) -> (sessions: Int, walks: Int) {
    let walks = rows.filter { !kind($0).active }.count
    return (rows.count - walks, walks)
  }

  /// Buổi ghi trong app = tập nặng; buổi Apple Health theo tên hoạt động đã lưu.
  public static func kind(_ row: JSONValue) -> KoaGains.Kind {
    guard row["source"]?.stringValue == HealthData.appleSource else { return .heavy }
    return .health(row["template_name"]?.stringValue.flatMap(HealthData.activityType(fromTitle:)))
  }

  /// Ngày đã nhận thưởng tăng tải (`d:<ngày>:overload`) trong sổ xu. Giá trị trong
  /// `or=` có `:` (ký tự dành riêng của PostgREST) nên bọc ngoặc kép.
  /// Mới → cũ như `cleanQuery`: trần chỉ giữ các ngày gần nhất.
  public static func overloadQuery(userId: String) -> RowQuery {
    RowQuery(
      table: "mascot_transactions", columns: "ref_key",
      filters: [.eq("user_id", .string(userId)), .or("ref_key.like.\"*\(OverloadQuest.suffix)\"")],
      order: .init(column: "created_at", ascending: false), limit: pageSize, offset: 0)
  }

  public static func overloadQuery(userId: String, page: Int) -> RowQuery {
    RowQuery(
      table: "mascot_transactions", columns: "id, ref_key",
      filters: [.eq("user_id", .string(userId)), .or("ref_key.like.\"*\(OverloadQuest.suffix)\"")],
      order: .init(column: "created_at", ascending: false), limit: pageSize, offset: page * pageSize)
  }

  public static func overloadDays(_ rows: [JSONValue]) -> Set<LocalDate> {
    Set(rows.compactMap { $0["ref_key"]?.stringValue.flatMap(OverloadQuest.day(of:)) })
  }

  /// Gắn cờ tăng tải lên các ngày có tập.
  public static func mark(_ days: [KoaGains.Day], overload: Set<LocalDate>) -> [KoaGains.Day] {
    guard !overload.isEmpty else { return days }
    return days.map {
      .init(
        date: $0.date, personalRecord: $0.personalRecord, overload: $0.overload || overload.contains($0.date), kind: $0.kind,
        at: $0.at)
    }
  }

  /// `nil` khi đọc hỏng — giữ Gains cũ. KOA-T52: sổ tăng tải hỏng cũng là đọc hỏng (trước đây tính như
  /// chưa có ngày nào và CÔNG BỐ Gains thấp hơn — người dùng thấy Gains tụt rồi lại lên).
  /// `pauses`: sổ Tạm nghỉ trên máy (KOA-T20) — hợp với toàn bộ sổ trên server; đọc server hỏng thì dùng
  /// sổ trên máy (không coi là đọc hỏng Gains: sổ nghỉ chỉ có thể làm đích nhỏ đi).
  public static func load(
    userId: String, store: any RowStore, plans: TemplateSnapshot?, now: EpochMillis, in tz: TimeZone,
    pauses: KoaPauseLog = KoaPauseLog()
  ) async -> Loaded? {
    guard let sessions = try? await readAll(store, { query(userId: userId, page: $0) }),
      let overload = try? await readAll(store, { overloadQuery(userId: userId, page: $0) })
    else { return nil }
    let days = mark(days(sessions.rows, in: tz), overload: overloadDays(overload.rows))
    var week = plans.map(KoaGains.Week.init) ?? .none
    week.comebackBonusFrom = KoaGains.comebackBonusFrom(userId: userId)
    let server = (try? await store.select(KoaPauseLogSync.queryAll(userId: userId))).map(KoaPauseLogSync.decodeAll)
    week.pauses = KoaPauseLogSync.merged(server ?? KoaPauseLog(), pauses)
    return Loaded(
      days: days, week: week, state: KoaGains.compute(days, week: week, today: LocalDate(now, in: tz)),
      lastSessionAt: lastSessionAt(sessions.rows), truncated: sessions.truncated || overload.truncated)
  }

  public struct Loaded: Sendable {
    public let days: [KoaGains.Day]
    public let week: KoaGains.Week
    public let state: KoaGains.State
    /// Giờ của buổi tạ / cardio gần nhất — cho trạng thái "pump" (2 giờ sau buổi tập). Đi bộ không tính (22/12).
    public let lastSessionAt: EpochMillis?
    /// Chạm trần `maxPages` — lịch sử dài hơn mức đọc được (KOA-T52: nói ra, không cắt lặng lẽ).
    public var truncated = false

    public init(days: [KoaGains.Day], week: KoaGains.Week, state: KoaGains.State, lastSessionAt: EpochMillis?, truncated: Bool = false) {
      self.days = days; self.week = week; self.state = state; self.lastSessionAt = lastSessionAt; self.truncated = truncated
    }
  }

  /// When the last weights or cardio session was. Walks are left out: a 15-minute walk from Apple Health made Koa
  /// shout "Pump!" (22/12/2026).
  public static func lastSessionAt(_ rows: [JSONValue]) -> EpochMillis? {
    rows.filter { kind($0).active }.compactMap { $0["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) } }.max()
  }
}
