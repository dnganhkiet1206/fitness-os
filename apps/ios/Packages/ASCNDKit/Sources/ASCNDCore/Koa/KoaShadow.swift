/// Koa shadow mode: Koa silently predicts whether the user will train on a day, then scores itself.
///
/// Chế độ bóng của Koa (E2, 30/11 — `docs/research/LAB_REPORT_02.md`): Koa dự đoán ÂM THẦM "ngày `d` người dùng có tập
/// không", rồi được chấm điểm bằng chính thực tế. Chưa hiện gì cho người dùng. Chỉ khi dự đoán tốt hơn rõ rệt cách đoán
/// ngây thơ "cứ theo lịch" thì Koa mới được phép đề xuất đổi kế hoạch (lớp niềm tin của Evidence Engine).
///
/// Mô hình cố ý đơn giản, giải thích được: tỷ lệ tập theo (thứ trong tuần × có lịch / không) trong `lookbackDays` ngày,
/// làm trơn Beta về mức chung, nhân với hệ số "đang trượt" khi đã nhiều ngày không tập. Hàm thuần.
public enum KoaShadow {
  public static let lookbackDays = 56
  /// Độ mạnh của làm trơn (số "ngày giả" kéo về mức chung).
  public static let prior = 2.0
  /// Khoảng nghỉ tối thiểu để coi là đang trượt (và gấp đôi nhịp nghỉ thường của người ấy).
  public static let slipDays = 5
  public static let slipFactor = 0.5

  /// Xác suất tập vào `day`, chỉ dùng dữ liệu TRƯỚC `day`.
  public static func probability(on day: LocalDate, trained: Set<LocalDate>, week: KoaGains.Week) -> Double {
    let window = (1...lookbackDays).map { day.adding(days: -$0) }
    let planned = week.isPlanned(day)
    let same = window.filter { $0.mondayIndex == day.mondayIndex && week.isPlanned($0) == planned }
    let similar = window.filter { week.isPlanned($0) == planned }
    let base = rate(similar.filter(trained.contains).count, similar.count, prior: 0.5)
    var p = rate(same.filter(trained.contains).count, same.count, prior: base)
    // Đang trượt = khoảng nghỉ hiện tại dài hơn hẳn nhịp riêng của người này (người tập 1 buổi / tuần nghỉ 7 ngày là
    // bình thường, không phải trượt).
    let past = window.filter(trained.contains)
    let gaps = zip(past, past.dropFirst()).map { $0.daysSinceEpoch - $1.daysSinceEpoch }.sorted()
    let typical = gaps.isEmpty ? slipDays : gaps[gaps.count / 2]
    let gap = past.first.map { day.daysSinceEpoch - $0.daysSinceEpoch } ?? .max
    if gap > max(slipDays, 2 * typical) { p *= slipFactor }
    return min(0.99, max(0.01, p))
  }

  static func rate(_ hits: Int, _ n: Int, prior mean: Double) -> Double {
    (Double(hits) + prior * mean) / (Double(n) + prior)
  }

  /// Cách đoán ngây thơ: có lịch thì tập, không lịch thì nghỉ.
  public static func naive(on day: LocalDate, week: KoaGains.Week) -> Double { week.isPlanned(day) ? 0.95 : 0.05 }

  public struct Score: Sendable, Hashable {
    public let days: Int
    /// Brier: trung bình (p − thực tế)², thấp là tốt.
    public let model: Double
    public let naive: Double
    /// Tỷ lệ đoán đúng (ngưỡng 0,5) — câu dễ hiểu cho người dùng: "Koa đoán đúng 78 % ngày".
    public let accuracy: Double
    /// Mô hình tốt hơn cách ngây thơ ít nhất `minGain` (tương đối) — điều kiện để Koa được đề xuất đổi kế hoạch.
    public var earnsTrust: Bool { days >= minScoredDays && model <= naive * (1 - minGain) }
  }

  public static let minScoredDays = 28
  public static let minGain = 0.1

  /// Chấm điểm trên các ngày `from` ..< `to`, mỗi ngày chỉ nhìn quá khứ của nó.
  public static func backtest(trained: Set<LocalDate>, week: KoaGains.Week, from: LocalDate, to: LocalDate) -> Score {
    var m = 0.0, n = 0.0, hit = 0, count = 0
    var d = from
    while d < to {
      let y = trained.contains(d) ? 1.0 : 0.0
      let p = probability(on: d, trained: trained, week: week)
      m += (p - y) * (p - y)
      let q = naive(on: d, week: week)
      n += (q - y) * (q - y)
      if (p >= 0.5) == (y == 1) { hit += 1 }
      count += 1
      d = d.adding(days: 1)
    }
    let c = Double(max(1, count))
    return Score(days: count, model: m / c, naive: n / c, accuracy: Double(hit) / c)
  }
}
