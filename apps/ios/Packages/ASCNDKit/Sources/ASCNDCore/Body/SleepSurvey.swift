import Foundation

/// A three-tap sleep check-in turned into a 1–10 quality score by fixed, explainable rules.
///
/// The questions follow the Consensus Sleep Diary (time to fall asleep, night wakings, how rested
/// on waking). The score is never guessed: until all three are answered there is no score, and
/// the night is saved with `quality = null`. Sleep stages are never estimated from the answers —
/// only a wearable (Apple Health) provides them.
///
/// Ba câu chạm thay cho năm biểu tượng không chữ (Kiệt duyệt 05/12, mock
/// `docs/design/mocks/sleep-log-and-plans.html`). Luật cố định, không AI:
/// bắt đầu 10, trừ theo từng câu trả lời, ngủ dưới 6 giờ trừ thêm 1, giữ
/// trong 1…10. Màn ghi hiện luôn bảng trừ điểm để người dùng hiểu con số.
public struct SleepSurvey: Sendable, Hashable {
  /// "Bao lâu mới ngủ được?"
  public enum Latency: Int, Sendable, Hashable, CaseIterable {
    case under15, from15to30, from30to60, over60

    public var penalty: Int {
      switch self {
      case .under15: 0
      case .from15to30: 1
      case .from30to60: 2
      case .over60: 3
      }
    }
  }

  /// "Thức giấc giữa đêm?"
  public enum Wakings: Int, Sendable, Hashable, CaseIterable {
    case never, oneOrTwo, threePlus

    public var penalty: Int {
      switch self {
      case .never: 0
      case .oneOrTwo: 1
      case .threePlus: 3
      }
    }
  }

  /// "Sáng dậy thấy?"
  public enum Rested: Int, Sendable, Hashable, CaseIterable {
    case veryTired, tired, okay, fresh

    public var penalty: Int {
      switch self {
      case .veryTired: 4
      case .tired: 3
      case .okay: 1
      case .fresh: 0
      }
    }
  }

  /// The word shown next to a score.
  ///
  /// Nhãn đi cùng điểm: 1–4 kém, 5–6 trung bình, 7–8 khá, 9–10 tốt.
  public enum Band: Sendable, Hashable, CaseIterable {
    case poor, fair, good, great

    public init(score: Int) {
      switch score {
      case ...4: self = .poor
      case 5...6: self = .fair
      case 7...8: self = .good
      default: self = .great
      }
    }

    /// Điểm thấp nhất / cao nhất của nhãn — để màn chú thích in thang điểm.
    public var range: ClosedRange<Int> {
      switch self {
      case .poor: 1...4
      case .fair: 5...6
      case .good: 7...8
      case .great: 9...10
      }
    }
  }

  /// One line of the score breakdown.
  ///
  /// Một dòng trong bảng trừ điểm.
  public enum Deduction: Sendable, Hashable {
    case latency(Latency)
    case wakings(Wakings)
    case rested(Rested)
    case shortNight

    public var points: Int {
      switch self {
      case .latency(let l): l.penalty
      case .wakings(let w): w.penalty
      case .rested(let r): r.penalty
      case .shortNight: SleepSurvey.shortNightPenalty
      }
    }
  }

  public static let start = 10
  public static let range = 1...10
  /// Dưới 6 giờ ngủ thì trừ thêm 1.
  public static let shortNightMinutes = 360
  public static let shortNightPenalty = 1

  public var latency: Latency?
  public var wakings: Wakings?
  public var rested: Rested?

  public init(latency: Latency? = nil, wakings: Wakings? = nil, rested: Rested? = nil) {
    self.latency = latency
    self.wakings = wakings
    self.rested = rested
  }

  /// Bao nhiêu câu đã trả lời (0…3).
  public var answered: Int { [latency != nil, wakings != nil, rested != nil].filter { $0 }.count }
  public static let questions = 3

  /// Every deduction that applies, only those worth > 0 points, in question order.
  ///
  /// Những dòng trừ điểm đang áp dụng (bỏ dòng 0 điểm), theo thứ tự câu hỏi.
  public func deductions(minutes: Int) -> [Deduction] {
    var out: [Deduction] = []
    if let latency, latency.penalty > 0 { out.append(.latency(latency)) }
    if let wakings, wakings.penalty > 0 { out.append(.wakings(wakings)) }
    if let rested, rested.penalty > 0 { out.append(.rested(rested)) }
    if minutes < Self.shortNightMinutes { out.append(.shortNight) }
    return out
  }

  /// The 1–10 score, or `nil` until all three questions are answered (never a default).
  ///
  /// Điểm 1…10, hoặc `nil` khi chưa trả lời đủ ba câu — không bao giờ có điểm mặc định.
  public func score(minutes: Int) -> Int? {
    guard answered == Self.questions else { return nil }
    let raw = Self.start - deductions(minutes: minutes).reduce(0) { $0 + $1.points }
    return min(Self.range.upperBound, max(Self.range.lowerBound, raw))
  }
}
