/// Gains journey projection (UI pending owner review).
///
/// Mô phỏng hành trình Gains (29/11, Kiệt chọn; mock `docs/design/mocks/gains-projection.html` bản 2 — CHỜ
/// DUYỆT, phần giao diện chưa làm): "còn X Gains tới <hạng> · khoảng N tuần nếu giữ nhịp", và "thêm 1 buổi /
/// tuần thì sớm hơn bao lâu".
///
/// Hàm thuần, KHÔNG có công thức riêng: giả lập các buổi tương lai theo lịch tuần thật rồi chạy đúng
/// `KoaGains.compute`, nên mọi luật (thưởng đủ tuần, ngày nghỉ +3, ngày thứ 7 liền = 0…) tự áp. Không đoán kỷ lục
/// hay tăng tải (dè dặt). Chỉ nói về Gains và hạng của Koa, không nói về cơ thể.
///
/// Không hiện gì (`nil`) khi: chưa có lịch, dữ liệu dưới `minDataDays`, nhịp 4 tuần gần nhất làm tròn về 0, hay
/// mốc quá `horizonWeeks`.
public enum GainsProjection {
  /// Cần ít nhất 2 tuần kể từ buổi đầu tiên để nói về "nhịp".
  public static let minDataDays = 14
  /// Nhịp = trung bình số ngày tập (nặng / cardio) mỗi tuần trong 4 tuần gần nhất.
  public static let paceWindowDays = 28
  /// Mốc hạng xa hơn chừng này tuần thì nói bậc kế tiếp: mục tiêu gần mới có sức kéo.
  public static let rankHorizonWeeks = 26
  /// Không giả lập xa hơn.
  public static let horizonWeeks = 104
  /// "+1 buổi" chỉ hiện khi sớm hơn ít nhất chừng này tuần.
  public static let minWeeksSaved = 1

  public enum Goal: Sendable, Hashable {
    /// Hạng kế tiếp (chỉ số trong `MascotRules.ranks`).
    case rank(Int)
    /// Bậc kế tiếp (`KoaGains.Tier`).
    case tier(rank: Int, tier: Int)
  }

  public struct Projection: Sendable, Hashable {
    public let goal: Goal
    /// Gains của mốc.
    public let target: Int
    /// Gains còn thiếu (tính từ hôm nay).
    public let remaining: Int
    /// Số buổi mỗi tuần đang giữ.
    public let pace: Int
    /// Số tuần (tính cả tuần này) tới mốc nếu giữ nhịp.
    public let weeks: Int
    /// Số tuần nếu thêm một buổi mỗi tuần; `nil` = không sớm hơn đủ `minWeeksSaved` hay không xếp được.
    public let weeksWithOneMore: Int?
    /// Gains cuối mỗi tuần, tuần 0 = hôm nay, cho biểu đồ.
    public let curve: [Int]
    public let curveWithOneMore: [Int]
  }

  public static func project(_ days: [KoaGains.Day], week: KoaGains.Week, today: LocalDate) -> Projection? {
    guard !week.planned.isEmpty, let first = days.map(\.date).min(), first <= today else { return nil }
    let span = today.daysSinceEpoch - first.daysSinceEpoch + 1
    guard span >= minDataDays else { return nil }
    let from = today.adding(days: -(paceWindowDays - 1))
    let recent = Set(days.filter { $0.kind.active && $0.date >= from && $0.date <= today }.map(\.date)).count
    let weeksOfData = Double(min(span, paceWindowDays)) / 7
    let pace = min(KoaGains.maxActiveStreak, Int((Double(recent) / weeksOfData).rounded()))
    guard pace >= 1 else { return nil }

    let now = KoaGains.compute(days, week: week, today: today).points
    let next = KoaGains.tier(now)
    var goal: Goal, target: Int
    if KoaGains.rank(now) + 1 < KoaGains.thresholds.count {
      goal = .rank(KoaGains.rank(now) + 1)
      target = KoaGains.thresholds[KoaGains.rank(now) + 1]
    } else {
      goal = .tier(rank: next.next.rank, tier: next.next.tier)
      target = next.ceiling
    }
    // mốc hạng ≥ mốc bậc, nên giả lập tới mốc hạng là đủ cho cả hai
    let base = simulate(days, week: week, today: today, perWeek: pace, until: target)
    var weeks = crossing(base, target)
    if weeks.map({ $0 > rankHorizonWeeks }) ?? true, case .rank = goal, next.ceiling < target {
      goal = .tier(rank: next.next.rank, tier: next.next.tier)
      target = next.ceiling
      weeks = crossing(base, target)
    }
    guard let weeks else { return nil }
    let more = pace < 7 ? simulate(days, week: week, today: today, perWeek: pace + 1, until: target) : base
    let faster = crossing(more, target).flatMap { weeks - $0 >= minWeeksSaved ? $0 : nil }
    return Projection(
      goal: goal, target: target, remaining: target - now, pace: pace, weeks: weeks, weeksWithOneMore: faster,
      curve: Array(base.prefix(weeks + 1)), curveWithOneMore: Array(more.prefix((faster ?? weeks) + 1)))
  }

  /// Tuần đầu tiên (từ 1) mà Gains cuối tuần đạt `target`; `nil` = không tới trong tầm.
  static func crossing(_ curve: [Int], _ target: Int) -> Int? {
    curve.indices.dropFirst().first { curve[$0] >= target }
  }

  /// Gains cuối mỗi tuần (chủ nhật) khi tập `perWeek` ngày mỗi tuần từ ngày mai; phần tử 0 = hôm nay, tuần 1 kết
  /// thúc chủ nhật đầu tiên sau hôm nay. Dừng khi đạt `until` hay hết `horizonWeeks`.
  static func simulate(
    _ days: [KoaGains.Day], week: KoaGains.Week, today: LocalDate, perWeek: Int, until target: Int = .max,
    placed: (KoaGains.Day) -> Void = { _ in }
  ) -> [Int] {
    var all = days
    var active = Set(days.filter { $0.kind.active }.map(\.date))
    var curve = [KoaGains.compute(days, week: week, today: today).points]
    var monday = today.adding(days: 1).weekStart
    for _ in 0..<horizonWeeks where curve.last! < target {
      let dates = (0..<7).map { monday.adding(days: $0) }
      var left = perWeek - dates.filter { $0 <= today && active.contains($0) }.count
      for d in candidates(dates.filter { $0 > today }, week: week) where left > 0 && streak(with: d, active) <= KoaGains.maxActiveStreak {
        let day = KoaGains.Day(date: d, personalRecord: false)
        all.append(day)
        placed(day)
        active.insert(d)
        left -= 1
      }
      let sunday = monday.adding(days: 6)
      curve.append(KoaGains.compute(all, week: week, today: sunday).points)
      monday = monday.adding(days: 7)
    }
    return curve
  }

  /// Thứ tự chọn ngày tập: ngày có buổi trong lịch, rồi ngày trống, cuối cùng ngày nghỉ đã đặt.
  static func candidates(_ dates: [LocalDate], week: KoaGains.Week) -> [LocalDate] {
    dates.filter { week.isPlanned($0) } + dates.filter { !week.isPlanned($0) && !week.isRest($0) }
      + dates.filter { !week.isPlanned($0) && week.isRest($0) }
  }

  /// Độ dài đoạn ngày tập liền chứa `d` nếu `d` thành ngày tập.
  static func streak(with d: LocalDate, _ active: Set<LocalDate>) -> Int {
    var n = 1
    var x = d.adding(days: -1)
    while active.contains(x) { n += 1; x = x.adding(days: -1) }
    x = d.adding(days: 1)
    while active.contains(x) { n += 1; x = x.adding(days: 1) }
    return n
  }
}
