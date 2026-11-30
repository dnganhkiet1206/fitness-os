public import Foundation

/// State of a user's running Koa trial, stored on device (JSON).
///
/// Trạng thái thí nghiệm có chủ đích đang chạy của một người (E1, Kiệt duyệt mock `koa-trial.html` 30/11). Lưu trên máy
/// (JSON), một thí nghiệm một lúc. Hàm thuần: app chỉ đọc / ghi và vẽ.
public struct KoaTrialState: Sendable, Hashable, Codable {
  public let pair: KoaLab.Pair
  public let start: LocalDate
  public let days: Int
  public let seed: UInt64
  /// Người dùng tự trả lời "hôm ấy có làm không" (ngày → có / không). Thắng dữ liệu tự đọc.
  public var answers: [LocalDate: Bool]

  public init(pair: KoaLab.Pair, start: LocalDate, days: Int = KoaTrial.defaultDays, seed: UInt64, answers: [LocalDate: Bool] = [:]) {
    self.pair = pair
    self.start = start
    self.days = days
    self.seed = seed
    self.answers = answers
  }

  /// Bắt đầu từ NGÀY MAI (hôm nay người dùng chưa biết phải làm gì từ sáng).
  public static func begin(_ pair: KoaLab.Pair, today: LocalDate, seed: UInt64) -> KoaTrialState {
    KoaTrialState(pair: pair, start: today.adding(days: 1), seed: seed)
  }

  public var plan: KoaTrial.Plan { KoaTrial.plan(pair, start: start, days: days, seed: seed) }

  /// Ngày thứ mấy (1…days) của `today`; `nil` khi chưa bắt đầu hay đã hết.
  public func dayNumber(_ today: LocalDate) -> Int? {
    let i = today.daysSinceEpoch - start.daysSinceEpoch
    return (0..<days).contains(i) ? i + 1 : nil
  }

  /// Hôm qua thuộc kỳ, chưa có câu trả lời và dữ liệu tự đọc không biết → hỏi một câu sáng nay.
  public func needsAnswer(today: LocalDate, known: [LocalDate: Bool]) -> LocalDate? {
    let y = today.adding(days: -1)
    guard plan.assigned(y) != nil, answers[y] == nil, known[y] == nil else { return nil }
    return y
  }

  /// Kết luận, gộp câu trả lời (thắng) với điều kiện tự đọc được, kết quả hôm sau từ `KoaLabData`.
  public func verdict(samples: [KoaLab.Sample], known: [LocalDate: Bool], outcomes extra: [LocalDate: Double] = [:], today: LocalDate)
    -> KoaTrial.Verdict
  {
    var did = known
    for (d, v) in answers { did[d] = v }
    var outcomes = extra
    for s in samples { outcomes[s.date.adding(days: 1)] = s.outcome }
    return KoaTrial.verdict(plan, did: did, outcomes: outcomes, today: today)
  }
}
