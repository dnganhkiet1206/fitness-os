/// Phòng thí nghiệm của Koa (29/11, Kiệt chọn; mock `docs/design/mocks/koa-lab.html` bản 2 — CHỜ DUYỆT, phần
/// giao diện chưa làm). Koa tự so vài cặp thói quen → kết quả hôm sau trên dữ liệu đã có, ngay trên máy (dữ liệu
/// sức khoẻ không rời máy, không gọi AI). Không có màn chọn câu hỏi, không nút "bắt đầu".
///
/// Chỉ nói khi đủ chắc: mỗi nhóm ("có" / "không") ≥ `minDaysPerGroup` ngày trong `windowDays` ngày gần nhất, và
/// trung vị chênh ≥ `minPercent` %. Tối đa MỘT phát hiện (cặp chênh nhiều nhất). Luôn là "đi kèm", không phải
/// "gây ra"; không lời khuyên y tế. "Ẩn phát hiện này" = không nói lại cặp đó trong `hideDays` ngày.
public enum KoaLab {
  public static let windowDays = 28
  public static let minDaysPerGroup = 5
  public static let minPercent = 3
  public static let hideDays = 28
  /// "Ngủ sớm" = vào giấc trước giờ này (phút tính từ nửa đêm).
  public static let earlyBedtimeMinute = 23 * 60

  /// Các cặp cố định, theo thứ tự ưu tiên khi chênh bằng nhau.
  public enum Pair: String, Sendable, Hashable, CaseIterable {
    /// Ngủ trước 23 giờ → khối lượng tập hôm sau.
    case earlySleepVolume
    /// Đủ đạm → điểm sẵn sàng hôm sau.
    case proteinReadiness
    /// Đi bộ vào ngày nghỉ → HRV hôm sau.
    case restWalkHRV
  }

  /// Một ngày: điều kiện của ngày ấy, và kết quả của HÔM SAU.
  public struct Sample: Sendable, Hashable {
    public let date: LocalDate
    public let condition: Bool
    public let outcome: Double
    public init(date: LocalDate, condition: Bool, outcome: Double) {
      self.date = date
      self.condition = condition
      self.outcome = outcome
    }
  }

  public struct Finding: Sendable, Hashable {
    public let pair: Pair
    /// Số ngày mỗi nhóm.
    public let daysWith: Int
    public let daysWithout: Int
    /// Chênh của trung vị nhóm "có" so với nhóm "không", %, làm tròn; âm = thấp hơn.
    public let percent: Int
  }

  /// Ghép điều kiện ngày `d` với kết quả ngày `d + 1`. Ngày thiếu một trong hai không vào nhóm nào.
  public static func samples(conditions: [LocalDate: Bool], outcomes: [LocalDate: Double]) -> [Sample] {
    conditions.compactMap { d, c in outcomes[d.adding(days: 1)].map { Sample(date: d, condition: c, outcome: $0) } }
      .sorted { $0.date < $1.date }
  }

  /// Phát hiện đáng nói nhất hôm nay; `nil` = chưa đủ chắc (không hiện gì).
  /// - Parameter hidden: cặp → ngày người dùng chọn "Ẩn phát hiện này".
  public static func finding(_ data: [Pair: [Sample]], today: LocalDate, hidden: [Pair: LocalDate] = [:]) -> Finding? {
    var best: Finding?
    for pair in Pair.allCases {
      if let at = hidden[pair], today.daysSinceEpoch - at.daysSinceEpoch < hideDays { continue }
      guard let f = evaluate(pair, data[pair] ?? [], today: today) else { continue }
      if abs(f.percent) > abs(best?.percent ?? 0) { best = f }
    }
    return best
  }

  /// Một cặp: trong cửa sổ (kết quả hôm sau phải đã có, nên ngày điều kiện ≤ hôm qua).
  static func evaluate(_ pair: Pair, _ samples: [Sample], today: LocalDate) -> Finding? {
    let from = today.adding(days: -windowDays)
    var byDay: [LocalDate: Sample] = [:]
    for s in samples where s.date >= from && s.date < today && s.outcome.isFinite { byDay[s.date] = s }
    let with = byDay.values.filter(\.condition).map(\.outcome)
    let without = byDay.values.filter { !$0.condition }.map(\.outcome)
    guard with.count >= minDaysPerGroup, without.count >= minDaysPerGroup else { return nil }
    let a = median(with), b = median(without)
    guard b > 0 else { return nil }
    let percent = Int(((a - b) / b * 100).rounded())
    guard abs(percent) >= minPercent else { return nil }
    return Finding(pair: pair, daysWith: with.count, daysWithout: without.count, percent: percent)
  }

  static func median(_ xs: [Double]) -> Double {
    let s = xs.sorted()
    guard !s.isEmpty else { return 0 }
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
  }
}
