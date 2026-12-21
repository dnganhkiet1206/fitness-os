import Foundation

/// Readiness score inputs and engine (HRV / resting HR baselines per day, ≥ 7 days).
///
/// Điểm sẵn sàng — gốc `lib/readiness-engine.ts` @ fac9ac2; từ 24/10 KHÁC RN ở nền
/// HRV / nhịp tim nghỉ (theo ngày, ≥ 7 ngày, mức nền = 75, HRV thang ln) và đau cơ
/// (không còn là chấn thương). Các nhánh còn lại giữ nguyên.
///
/// Bốn chiều (HRV, nhịp tim nghỉ, giấc ngủ, tải tập), chiều nào không đo được
/// thì bỏ và chia lại trọng số. Những gì `daily_logs` lưu (điểm, trạng thái,
/// `explainToken`, `recommendationKey`, ACWR) đều ở đây; câu chữ tiếng Việt RN
/// dựng kèm (`explain`, `recommendation`) KHÔNG port — RN cũng không lưu
/// chúng, UI dịch từ token / key (render-by-key).
public struct ReadinessInput: Sendable, Hashable {
  public var hrvToday: Double?
  public var rhrToday: Double?
  public var sleepMinLastNight: Double
  public var sleepTargetMin: Double
  public var sleepDebt7dMin: Double
  public var trainingLoad7d: Double
  public var trainingLoad28d: Double
  /// Số ngày cửa sổ 28 ngày thật sự phủ; `nil` = cả cửa sổ (28).
  public var trainingDays28d: Double?
  public var sorenessToday: Double?
  public var illness: Bool
  public var painFlagMax: Double?
  public var hrvHistory28d: [Double]
  public var rhrHistory28d: [Double]
  /// Số ngày lịch sử Apple Health đọc được tới ngày chấm (iOS 27: cửa sổ giới
  /// hạn). `nil` = không biết (iOS < 27, SDK cũ, hoặc không giới hạn) — khi ấy
  /// engine không ghi cờ gì, hành vi như trước. Chỉ dùng để GHI CỜ, không bao
  /// giờ đổi điểm: điểm vẫn chia lại trọng số theo chiều đo được như cũ.
  public var readableHistoryDays: Int?

  public init(
    hrvToday: Double?, rhrToday: Double?, sleepMinLastNight: Double, sleepTargetMin: Double,
    sleepDebt7dMin: Double, trainingLoad7d: Double, trainingLoad28d: Double, trainingDays28d: Double?,
    sorenessToday: Double?, illness: Bool, painFlagMax: Double?, hrvHistory28d: [Double], rhrHistory28d: [Double],
    readableHistoryDays: Int? = nil
  ) {
    self.hrvToday = hrvToday
    self.rhrToday = rhrToday
    self.sleepMinLastNight = sleepMinLastNight
    self.sleepTargetMin = sleepTargetMin
    self.sleepDebt7dMin = sleepDebt7dMin
    self.trainingLoad7d = trainingLoad7d
    self.trainingLoad28d = trainingLoad28d
    self.trainingDays28d = trainingDays28d
    self.sorenessToday = sorenessToday
    self.illness = illness
    self.painFlagMax = painFlagMax
    self.hrvHistory28d = hrvHistory28d
    self.rhrHistory28d = rhrHistory28d
    self.readableHistoryDays = readableHistoryDays
  }
}

public struct ReadinessResult: Sendable, Hashable {
  public enum Status: String, Sendable, Hashable { case green, yellow, red }
  public enum Confidence: String, Sendable, Hashable { case high, medium, low }
  public let score: Double
  public let status: Status
  /// `hrv:62|sleep:80|…` — sub-score đã làm tròn, thấp trước (`readiness_explain`).
  public let explainToken: String
  public let recommendationKey: String
  public let subscores: [String: Double]
  /// Làm tròn 2 chữ số; `nil` khi không có nền 28 ngày.
  public let acwr: Double?
  public let confidence: Confidence
  /// Lịch sử Apple Health bị cắt dưới nền tối thiểu 7 ngày (iOS 27, cửa sổ
  /// giới hạn): điểm vẫn tính đúng theo chiều đo được, nhưng nền HRV / nhịp
  /// tim nghỉ chưa đủ ngày vì hệ thống không cho đọc thêm — không phải vì
  /// người dùng không đeo đồng hồ. Mặc định `false` để code cũ dựng kết quả
  /// trực tiếp (test, Daily Plan) không đổi hành vi.
  public let limitedHistory: Bool

  /// Init tường minh như `ReadinessInput`: init memberwise tổng hợp không
  /// nhận tham số `limitedHistory` (CI báo `extra argument`), nên phải khai
  /// rõ — `limitedHistory` mặc định `false` để code cũ không đổi.
  public init(
    score: Double, status: Status, explainToken: String, recommendationKey: String, subscores: [String: Double],
    acwr: Double?, confidence: Confidence, limitedHistory: Bool = false
  ) {
    self.score = score
    self.status = status
    self.explainToken = explainToken
    self.recommendationKey = recommendationKey
    self.subscores = subscores
    self.acwr = acwr
    self.confidence = confidence
    self.limitedHistory = limitedHistory
  }
}

public enum ReadinessEngine {
  static func median(_ a: [Double]) -> Double {
    if a.isEmpty { return 0 }
    // `sort((a, b) => a - b)`; dữ liệu đã lọc `null`, NaN không vào tới đây
    // trừ khi cột hỏng — khi ấy thứ tự của JS cũng không xác định.
    let s = a.sorted()
    let mid = s.count / 2
    return s.count % 2 != 0 ? s[mid] : (s[mid - 1] + s[mid]) / 2
  }

  static func mad(_ a: [Double]) -> Double {
    let med = median(a)
    return median(a.map { abs($0 - med) })
  }

  static func robustZ(_ x: Double, _ med: Double, _ madVal: Double, _ floor: Double) -> Double {
    (x - med) / (1.4826 * JS.max(madVal, floor) + 1e-6)
  }

  /// Số NGÀY nền tối thiểu trước khi HRV / nhịp tim nghỉ được chấm (24/10):
  /// Apple chờ khoảng bảy đêm, Oura tới hai tuần. Trước đây là 5 MẪU — đồng hồ
  /// ghi nhiều mẫu một ngày nên nền "đủ" chỉ sau một, hai ngày.
  public static let baselineDays = 7

  /// Đúng mức nền của chính mình = 75 (ngưỡng xanh), không phải 50 (24/10).
  /// Với 50, ngày bình thường đủ dữ liệu ra ~71 (vàng) trong khi người không đeo
  /// đồng hồ cùng ngày ra ~92 — đeo đồng hồ làm điểm thấp đi. Oura: bằng / trên
  /// mức nền là phục hồi tốt. Lệch 2 độ lệch chuẩn (z = −2) → 50.
  static let onBaseline = 75.0

  /// HRV theo thang log (ln) — HRV lệch phải, hướng dẫn AIS / Plews dùng ln rMSSD.
  /// Sàn MAD 0,05 ln ≈ 5 %: nền quá đều không biến một chút dao động thành z lớn.
  static func hrvScore(_ hrv: Double, _ history: [Double]) -> Double? {
    let logs = history.filter { $0 > 0 }.map { Foundation.log($0) }
    guard logs.count >= baselineDays, hrv > 0 else { return nil }
    let z = JS.clamp(robustZ(Foundation.log(hrv), median(logs), mad(logs), 0.05), -3, 3)
    return JS.clamp(onBaseline + 12.5 * z, 0, 100)
  }

  static func rhrScore(_ rhr: Double, _ history: [Double]) -> Double? {
    if history.count < baselineDays { return nil }
    let z = JS.clamp(robustZ(rhr, median(history), mad(history), 1), -3, 3)
    return JS.clamp(onBaseline - 10 * z, 0, 100)
  }

  static let overGraceH = 1.0
  static let overPerH = 20.0
  static let overMax = 40.0

  static func sleepScore(_ sleepMin: Double?, _ targetMin: Double, _ debtMin: Double) -> Double? {
    guard let sleepMin, !(sleepMin <= 0) else { return nil }
    let target = JS.truthy(targetMin) ? targetMin : 480
    let ratio = sleepMin / target
    var score: Double
    if ratio >= 1.0 {
      let overH = (sleepMin - target) / 60
      score = 100 - JS.clamp((overH - overGraceH) * overPerH, 0, overMax)
    } else if ratio >= 0.85 {
      score = 60 + ((ratio - 0.85) / 0.15) * 40
    } else {
      score = 20 + (ratio / 0.85) * 40
    }
    score -= JS.clamp((debtMin / 60) * 5, 0, 15)
    return JS.clamp(score, 0, 100)
  }

  /// Days the rated-load history must cover (oldest rated session → now, `chronicDaysCovered`) before
  /// load is scored: 8 = at least one rated session older than the 7-day acute window.
  public static let loadMinChronicDays = 8.0

  static func acwr(_ load7d: Double, _ load28d: Double, _ chronicDays: Double) -> Double {
    let acute = load7d / 7
    let chronic = load28d / JS.max(chronicDays, 7)
    return acute / (chronic + 1e-6)
  }

  static func loadScore(_ load7d: Double, _ load28d: Double, _ chronicDays: Double) -> Double? {
    if load28d <= 0 { return nil }
    let a = acwr(load7d, load28d, chronicDays)
    var score: Double
    if a >= 0.8 && a <= 1.3 {
      score = 80
    } else if a >= 0.65 && a < 0.8 {
      score = 65
    } else if a > 1.3 && a <= 1.6 {
      score = 55
    } else if a < 0.65 {
      score = 45
    } else {
      score = 35
    }
    return JS.clamp(score, 0, 100)
  }

  /// Self-reported soreness adjustment, independent of training load (RDY-02).
  ///
  /// Đau cơ tự báo trừ thẳng vào điểm tổng, KHÔNG còn trừ vào điểm tải:
  /// trước đây user chưa có tải đo được (`loadScore` = `nil`) thì đau 10/10
  /// cũng không đổi điểm — nhập liệu mà không thấy hệ quả. Luật: ≤ 4 không
  /// trừ (đau nhẹ là bình thường sau buổi tập, chữ trên chip nói rõ); trên 4
  /// trừ 3 điểm mỗi mức (vừa 5 → −3, nhiều 8 → −12, 10 → −18); từ 7 điểm
  /// không bao giờ xanh (trần 74, cùng họ trần ốm 35 / ngủ ngắn 40) vì
  /// `TrainingCaution` đã hạ cường độ ở ngưỡng ấy — điểm xanh cạnh lời khuyên
  /// tập nhẹ là hai tiếng nói ngược nhau. Chỉ trừ MỘT lần (đã gỡ khỏi
  /// `loadScore`). Giá trị ngoài thang 1–10 / không hữu hạn: kẹp / bỏ, không
  /// để cột hỏng kéo điểm âm. Đau cơ một mình không tạo điểm: không chiều đo
  /// nào thì vẫn `nil` (thiếu dữ liệu ≠ điểm), kế hoạch vẫn nhẹ đi qua
  /// `TrainingCaution`. Đây là điều chỉnh buổi tập theo tự báo, không chẩn đoán.
  static func sorenessAdjustment(_ soreness: Double?) -> (penalty: Double, cap: Double?) {
    guard let soreness, soreness.isFinite, soreness >= 1 else { return (0, nil) }
    let s = JS.min(soreness, 10)
    return (JS.max(0, s - 4) * 3, s >= 7 ? 74 : nil)
  }

  public static func confidence(_ dimensions: Int) -> ReadinessResult.Confidence {
    if dimensions >= 3 { return .high }
    if dimensions == 2 { return .medium }
    return .low
  }

  /// Ba chiều đo PHỤC HỒI (`RECOVERY_COMPONENTS`); tải tập không phải.
  static let recoveryComponents: Set<String> = ["hrv", "rhr", "sleep"]

  public static func compute(_ input: ReadinessInput) -> ReadinessResult? {
    let hasHRV = (input.hrvToday?.isFinite ?? false) && input.hrvHistory28d.count >= baselineDays
    let hrv = hasHRV ? hrvScore(input.hrvToday!, input.hrvHistory28d) : nil
    let rhr = input.rhrToday.flatMap { JS.truthy($0) ? rhrScore($0, input.rhrHistory28d) : nil }
    let sleep = sleepScore(input.sleepMinLastNight, input.sleepTargetMin, input.sleepDebt7dMin)
    let chronicDays = input.trainingDays28d ?? 28
    // Load is only judged once some rated session predates the 7-day acute window. Before that the
    // acute and chronic windows hold the same sessions, so the ratio is 1.0 by construction and
    // would read as "optimal" from a single session.
    //
    // Chưa có buổi tự chấm nào cũ hơn 7 ngày thì tuần này = thói quen, ACWR luôn ra 1 ("tối ưu")
    // từ một buổi — trấn an sai (Kiệt 20/12, "còn chỗ nào sai k"). Không chấm tải cho tới khi ấy.
    let judgedLoad = chronicDays >= Self.loadMinChronicDays
    let load = judgedLoad ? loadScore(input.trainingLoad7d, input.trainingLoad28d, chronicDays) : nil
    let ratio = judgedLoad && input.trainingLoad28d > 0 ? acwr(input.trainingLoad7d, input.trainingLoad28d, chronicDays) : nil

    var present: [(w: Double, score: Double)] = []
    func add(_ w: Double, _ s: Double?) { if let s { present.append((w, s)) } }
    if hrv != nil && sleep != nil && load != nil {
      add(0.30, hrv); add(0.20, rhr); add(0.30, sleep); add(0.20, load)
    } else if hrv == nil && sleep != nil && load != nil {
      add(0.25, rhr); add(0.45, sleep); add(0.30, load)
    } else {
      add(0.30, hrv); add(0.20, rhr); add(0.30, sleep); add(0.20, load)
    }
    if present.isEmpty { return nil }

    let totalWeight = present.reduce(0) { $0 + $1.w }
    var raw = present.reduce(0) { $0 + $1.w * $1.score } / (JS.truthy(totalWeight) ? totalWeight : 1)
    // Đau cơ (RDY-02): trừ độc lập với tải — không tải vẫn trừ, có tải chỉ trừ một lần.
    let soreness = sorenessAdjustment(input.sorenessToday)
    raw -= soreness.penalty
    if let cap = soreness.cap { raw = JS.min(raw, cap) }
    if input.illness { raw = JS.min(raw, 35) }
    if let pain = input.painFlagMax, pain >= 7 { raw = JS.min(raw, 45) }
    if sleep != nil && input.sleepMinLastNight < 240 { raw = JS.min(raw, 40) }

    let score = JS.round(JS.clamp(raw, 0, 100))
    let status: ReadinessResult.Status = score >= 75 ? .green : score >= 50 ? .yellow : .red

    var factors: [(key: String, score: Double)] = []
    if let hrv { factors.append(("hrv", hrv)) }
    if let rhr { factors.append(("rhr", rhr)) }
    if let sleep { factors.append(("sleep", sleep)) }
    if let load { factors.append(("load", load)) }
    // `Array.prototype.sort` ổn định: bằng điểm thì giữ thứ tự thêm vào.
    factors = factors.enumerated()
      .sorted { $0.element.score != $1.element.score ? $0.element.score < $1.element.score : $0.offset < $1.offset }
      .map(\.element)
    let explainToken = factors.map { "\($0.key):\(Self.jsString(JS.round($0.score)))" }.joined(separator: "|")
    // `hasRecoverySignal(explainToken)`: token đọc lại, phần nào số hợp lệ.
    let recovery = factors.contains { recoveryComponents.contains($0.key) && !JS.round($0.score).isNaN }

    let key: String
    if status == .green && ratio == nil {
      key = "green_no_load"
    } else if status == .green, let ratio, ratio <= 1.2 {
      key = "green_optimal"
    } else if status == .green {
      key = "green_watch"
    } else if status == .yellow, let sleep, sleep < 50 {
      key = "yellow_sleep"
    } else if status == .yellow {
      key = "yellow_reduce"
    } else if status == .red, let rhr, rhr < 40, let sleep, sleep < 40 {
      key = "red_rest"
    } else if status == .red && recovery {
      key = "red_recover"
    } else if status == .red {
      key = "red_load_only"
    } else {
      key = "listen"
    }

    var subscores: [String: Double] = [:]
    if let hrv { subscores["hrv"] = JS.round(hrv) }
    if let rhr { subscores["rhr"] = JS.round(rhr) }
    if let sleep { subscores["sleep"] = JS.round(sleep) }
    if let load { subscores["load"] = JS.round(load) }

    // Lịch sử bị cắt (iOS 27): điểm KHÔNG đổi — chia lại trọng số theo chiều
    // đo được đã đúng — nhưng kết quả phải ghi rõ khi nền thiếu ngày VÌ cửa sổ
    // hệ thống. Chỉ cửa sổ ngắn thì chưa đủ: lịch sử đã lưu từ lần cấp quyền
    // trước vẫn có thể lấp đầy nền — cờ chỉ bật khi cửa sổ ngắn HƠN nền tối
    // thiểu VÀ ít nhất một nền (HRV / nhịp tim nghỉ) thật sự thiếu ngày, theo
    // đúng điều kiện hai hàm chấm dùng để bỏ chiều. Khi cờ bật, độ tin cậy
    // không được "cao": điểm dựa trên nền không tái tạo được từ Health.
    let windowShort = input.readableHistoryDays.map { $0 < baselineDays } ?? false
    let hrvHistoryDays = input.hrvHistory28d.filter { $0 > 0 }.count
    let baselineShort = hrvHistoryDays < baselineDays || input.rhrHistory28d.count < baselineDays
    let limitedHistory = windowShort && baselineShort
    let baseConfidence = confidence(present.count)
    let cappedConfidence: ReadinessResult.Confidence =
      limitedHistory && baseConfidence == .high ? .medium : baseConfidence

    return ReadinessResult(
      score: score, status: status, explainToken: explainToken, recommendationKey: key, subscores: subscores,
      acwr: ratio.map { JS.round($0 * 100) / 100 }, confidence: cappedConfidence, limitedHistory: limitedHistory)
  }

  /// `String(n)` của JS cho số nguyên đã làm tròn (`-0` → "0", NaN → "NaN").
  static func jsString(_ x: Double) -> String {
    if x.isNaN { return "NaN" }
    if x == 0 { return "0" }
    if x == x.rounded(), abs(x) < 1e15 { return String(Int(x)) }
    return String(x)
  }
}
