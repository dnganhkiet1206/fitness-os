/// Koa's Lab: personal correlations from the user's own data (UI pending owner review).
///
/// Phòng thí nghiệm của Koa (29/11, Kiệt chọn; mock `docs/design/mocks/koa-lab.html` bản 2 — CHỜ DUYỆT, phần
/// giao diện chưa làm). Koa tự so vài cặp thói quen → kết quả hôm sau trên dữ liệu đã có, ngay trên máy (dữ liệu
/// sức khoẻ không rời máy, không gọi AI). Không có màn chọn câu hỏi, không nút "bắt đầu".
///
/// Chỉ nói khi đủ chắc: mỗi nhóm ("có" / "không") ≥ `minDaysPerGroup` ngày trong `windowDays` ngày gần nhất, và
/// trung vị chênh ≥ `minPercent` %, VÀ chênh vượt được may rủi (Mann–Whitney, `minZ` — thêm 30/11 sau phép đo trên
/// người dùng mô phỏng: chỉ ngưỡng 5 / 5 + 3 % thì người không có hiệu ứng vẫn có "phát hiện" 87,5 % số lần). Tối đa MỘT phát hiện (cặp chênh nhiều nhất). Luôn là "đi kèm", không phải
/// "gây ra"; không lời khuyên y tế. Nhiều cặp cùng đủ chắc: ưu tiên phát hiện TRÁI kỳ vọng (`surprising`, E3 30/11). "Ẩn phát hiện này" = không nói lại cặp đó trong `hideDays` ngày.
public enum KoaLab {
  public static let windowDays = 28
  public static let minDaysPerGroup = 5
  public static let minPercent = 3
  public static let hideDays = 28
  /// "Ngủ sớm" = vào giấc trước giờ này (phút tính từ nửa đêm).
  public static let earlyBedtimeMinute = 23 * 60

  /// Các cặp cố định, theo thứ tự ưu tiên khi chênh bằng nhau.
  public enum Pair: String, Sendable, Hashable, CaseIterable, Codable {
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

    public init(pair: Pair, daysWith: Int, daysWithout: Int, percent: Int) {
      self.pair = pair
      self.daysWith = daysWith
      self.daysWithout = daysWithout
      self.percent = percent
    }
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
      if best.map({ rank(f) > rank($0) }) ?? true { best = f }
    }
    return best
  }

  /// Chiều mà ai cũng đoán trước (E3, 30/11): ngủ sớm, đủ đạm, đi bộ ngày nghỉ đều "tốt". Một phát hiện cùng chiều chỉ
  /// xác nhận điều người dùng đã biết; ngược chiều mới là điều họ không tự thấy được.
  public static func expectedSign(_ pair: Pair) -> Int { 1 }

  /// Phát hiện trái kỳ vọng.
  public static func surprising(_ f: Finding) -> Bool { f.percent.signum() == -expectedSign(f.pair) }

  /// Thứ tự chọn MỘT dòng: trái kỳ vọng trước, rồi chênh lớn hơn; bằng nhau giữ cặp đứng trước.
  static func rank(_ f: Finding) -> (Int, Int) { (surprising(f) ? 1 : 0, abs(f.percent)) }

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
    // Chênh phải vượt được may rủi (30/11): người dùng mô phỏng không có hiệu ứng nào vẫn ra "phát hiện" 175/200 lần
    // chỉ với luật 5 / 5 + 3 %. Mann–Whitney hai phía, ngưỡng hiệu chỉnh Bonferroni cho ba cặp.
    guard abs(mannWhitneyZ(with, without)) >= minZ else { return nil }
    return Finding(pair: pair, daysWith: with.count, daysWithout: without.count, percent: percent)
  }

  /// |z| tối thiểu: hai phía α = 0,05 chia cho ba cặp (Bonferroni) → 0,0167 → z ≈ 2,394.
  public static let minZ = 2.394

  /// z của kiểm định Mann–Whitney U (xấp xỉ chuẩn, hiệu chỉnh hạng trùng), dương khi nhóm `a` cao hơn.
  static func mannWhitneyZ(_ a: [Double], _ b: [Double]) -> Double {
    let n1 = Double(a.count), n2 = Double(b.count), n = n1 + n2
    guard n1 > 0, n2 > 0 else { return 0 }
    let all = (a.map { ($0, true) } + b.map { ($0, false) }).sorted { $0.0 < $1.0 }
    var ranks = [Double](repeating: 0, count: all.count)
    var tie = 0.0
    var i = 0
    while i < all.count {
      var j = i
      while j + 1 < all.count, all[j + 1].0 == all[i].0 { j += 1 }
      let r = Double(i + j) / 2 + 1
      for k in i...j { ranks[k] = r }
      let t = Double(j - i + 1)
      tie += t * t * t - t
      i = j + 1
    }
    let r1 = zip(all, ranks).filter { $0.0.1 }.reduce(0) { $0 + $1.1 }
    let u = r1 - n1 * (n1 + 1) / 2
    let variance = n1 * n2 / 12 * ((n + 1) - tie / (n * (n - 1)))
    guard variance > 0 else { return 0 }
    return (u - n1 * n2 / 2) / variance.squareRoot()
  }

  static func median(_ xs: [Double]) -> Double {
    let s = xs.sorted()
    guard !s.isEmpty else { return 0 }
    return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
  }
}
