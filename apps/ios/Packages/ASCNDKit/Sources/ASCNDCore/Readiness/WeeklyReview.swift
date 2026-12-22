public import Foundation
public import Observation

/// Weekly review: the computed part (numbers, charts, recommendations), locked by golden tests.
///
/// Tổng kết tuần (#527) — phần tính của `app/weekly-review.tsx` @ fac9ac2.
/// Golden: `weekly-golden.json` (`tools/insights-golden/gen-weekly.mjs`, chép
/// nguyên văn biểu thức của màn + CHÍNH `nutrition-mean.ts`, `readiness-week.ts`,
/// `training-card.ts`).
///
/// Như RN: trung bình kcal / protein / nước tính trên ĐÚNG những ngày có số
/// (`metricMean`), giấc ngủ là `asleepMinutes` của từng đêm, ACWR là số engine
/// đã ghi (`latestAcwr`, không tự tính lại), tuần deload chỉ khi điểm thấp
/// ĐƯỢC đo bằng tín hiệu hồi phục (`deloadWarranted`).
///
/// Khác RN (có chủ ý, Kiệt giao E tự chốt): lời khuyên ACWR theo đúng các
/// băng của `acwrZone` (0.65 / 0.8 / 1.3 / 1.6) — thứ thẻ sẵn sàng trên Hôm
/// nay tô màu — thay vì bộ ngưỡng riêng của màn (0.6 / 0.8 / 1.3 / 1.5). Bộ
/// riêng ấy nói "giảm 15–20%" ở 1.55, chỗ thẻ Hôm nay vẫn tô vàng "tăng nhanh",
/// và im lặng ở 0.6–0.65, chỗ thẻ tô đỏ "mất nền". Một số, một lời.
public enum WeeklyReview {
  // MARK: - Đọc

  public struct Reads: Sendable {
    public let daily: RowQuery
    public let workouts: RowQuery
    public let sleep: RowQuery
    public let previous: RowQuery
    public let volumeHistory: RowQuery
    public let profile: RowQuery
  }

  static let dailyColumns =
    "date, kcal, protein_g, volume_load, readiness_score, readiness_explain, acwr, sleep_duration_min, sleep_quality, supplement_taken, supplement_planned, water_ml"

  /// Sáu lệnh đọc của màn cho tuần bắt đầu `weekStart` (Thứ Hai).
  public static func reads(userId: String, weekStart: LocalDate, in tz: TimeZone) -> Reads {
    let me = RowQuery.Filter.eq("user_id", .string(userId))
    let end = weekStart.adding(days: 7)
    func days(_ from: LocalDate, _ to: LocalDate) -> [RowQuery.Filter] {
      [.gte("date", .string(from.description)), .lt("date", .string(to.description))]
    }
    let start = DailyLog.dayRange(weekStart, in: tz).start
    let stop = DailyLog.dayRange(end, in: tz).start
    return Reads(
      daily: RowQuery(
        table: "daily_logs", columns: dailyColumns, filters: [me] + days(weekStart, end),
        order: RowQuery.Order(column: "date", ascending: true)),
      workouts: RowQuery(
        table: "workout_sessions", columns: "id, date_time",
        filters: [me, .gte("date_time", .string(start)), .lt("date_time", .string(stop))]),
      sleep: RowQuery(
        table: "sleep_logs", columns: "bedtime, waketime, asleep_min, deep_min, rem_min, light_min",
        filters: [me, .gte("waketime", .string(start)), .lt("waketime", .string(stop))]),
      previous: RowQuery(
        table: "daily_logs", columns: "kcal, protein_g, volume_load",
        filters: [me] + days(weekStart.adding(days: -7), weekStart)),
      volumeHistory: RowQuery(
        table: "daily_logs", columns: "date, volume_load", filters: [me] + days(weekStart.adding(days: -84), weekStart)),
      profile: RowQuery(
        table: "profiles", columns: "tdee_target_kcal, macro_protein_g, sleep_target_hours, water_target_ml",
        filters: [me], mode: .maybeSingle))
  }

  /// Hàng đã đọc của một tuần.
  public struct Input: Sendable, Hashable {
    public var dailyLogs: [JSONValue]
    public var workouts: [JSONValue]
    public var sleepLogs: [JSONValue]
    public var prevLogs: [JSONValue]
    public var volumeHistory: [JSONValue]
    public var profile: JSONValue?

    public init(
      dailyLogs: [JSONValue], workouts: [JSONValue], sleepLogs: [JSONValue], prevLogs: [JSONValue],
      volumeHistory: [JSONValue], profile: JSONValue?
    ) {
      self.dailyLogs = dailyLogs
      self.workouts = workouts
      self.sleepLogs = sleepLogs
      self.prevLogs = prevLogs
      self.volumeHistory = volumeHistory
      self.profile = profile
    }
  }

  // MARK: - Kết quả

  /// Một lời khuyên: màn dịch `id` (khoá chữ `wr.rec.<id>`), chèn `args`.
  public struct Recommendation: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable { case success, warning, info }
    public let kind: Kind
    public let id: String
    public let args: [String]
  }

  /// Một ô số: giá trị và mẫu số đã viết sẵn (chữ số + đơn vị, không ngôn ngữ),
  /// phần trăm so với tuần trước (`nil` khi tuần trước không có số).
  public struct Card: Sendable, Hashable {
    public let value: String
    public let sub: String
    public let delta: Int?
  }

  public struct Cards: Sendable, Hashable {
    public let kcal: Card
    public let protein: Card
    public let sleep: Card
    /// `sub` là số buổi tập — màn viết "n buổi".
    public let volume: Card
    public let sessions: Int
    public let readiness: Card
    /// `nil` khi tuần không có kế hoạch thực phẩm bổ sung.
    public let supplements: Card?
    public let water: Card
  }

  /// Một ngày trên biểu đồ (`chartData`).
  public struct Day: Sendable, Hashable {
    public let date: LocalDate
    public let kcal: Double
    public let protein: Double
    public let sleepHours: Double
    public let volume: Double
    public let readiness: Double
  }

  /// Một tuần của đường khối lượng 12 tuần, đơn vị tấn (`/1000`, làm tròn).
  public struct VolumeWeek: Sendable, Hashable {
    public let weekStart: LocalDate
    public let tonnes: Double
  }

  public struct Summary: Sendable, Hashable {
    /// Số hàng `daily_logs` của tuần — 0 thì màn chỉ nói "chưa có dữ liệu".
    public let daysWithData: Int
    /// Ngày có kcal, khối lượng hoặc điểm (`daysLogged`).
    public let daysLogged: Int
    public let avgKcal: Double
    public let avgProtein: Double
    public let proteinDays: Int
    /// Số ngày có số đo của từng dòng; 0 thì màn ghi "—", không ghi "0".
    public let kcalDays: Int
    public let waterDays: Int
    public let sleepDays: Int
    public let avgWaterMl: Double
    public let avgSleepHours: Double
    public let totalVolume: Double
    public let workoutCount: Int
    public let supplementAdherence: Int?
    /// Số ngày có kế hoạch thực phẩm bổ sung (mẫu số của `supplementAdherence`).
    public let supplementDays: Int
    public let readinessDays: Int
    public let avgReadiness: Double
    public let prevAvgKcal: Double
    public let prevAvgProtein: Double
    public let prevTotalVolume: Double
    /// The running week is compared with the same stretch of last week, not with all of it, so the
    /// volume card can say so.
    ///
    /// Tuần đang chạy so với đúng đoạn ấy của tuần trước (22/12: thứ Ba từng báo "↓ 67%" vì so với trọn tuần).
    public let volumeComparedSoFar: Bool
    public let acwr: Double?
    /// Mục tiêu (kcal / protein theo hồ sơ, mặc định 2200 / 140; giờ ngủ, mặc định 8;
    /// nước, mặc định 2500 ml). Màn tự định dạng theo ngôn ngữ / đơn vị (lỗi 21/10:
    /// "1950", "1.4L" lệch với "2.508", oz của người dùng).
    public let kcalTarget: Double
    public let proteinTarget: Double
    public let sleepTargetHours: Double
    public let waterTargetMl: Double
    public let cards: Cards
    public let days: [Day]
    public let volumeWeeks: [VolumeWeek]
    /// Lời khuyên theo thứ tự hiện: ACWR trước, rồi phục hồi, ngủ, protein, khối lượng.
    public let recommendations: [Recommendation]
  }

  /// Ít nhất bấy nhiêu ngày đo được phục hồi mới có điểm sẵn sàng tuần và lời khuyên
  /// tăng tải — như `deloadWarranted`. Lỗi 21/10: "92" và "+2.5kg" từ MỘT ngày, trái
  /// quy tắc V1 "thiếu dữ liệu thì nói thiếu".
  public static let minReadinessDays = 3

  // MARK: - Tính

  /// `today`: tuần đang chạy thì các TRUNG BÌNH (kcal, đạm, nước, ngủ, sẵn sàng) bỏ hôm
  /// nay — ngày chưa xong (Kiệt 27/10, như `AverageWindow`). Tổng (khối lượng, số buổi) và
  /// biểu đồ ngày vẫn gồm hôm nay. `nil` = như RN (mọi ngày của tuần).
  public static func summarize(
    _ input: Input, weekStart: LocalDate, in tz: TimeZone, copy: ReadinessCard.Copy, today: LocalDate? = nil
  ) -> Summary {
    let logs = input.dailyLogs
    let finished = { (day: String?) -> Bool in
      guard let today, let d = day.flatMap(LocalDate.init) else { return true }
      return d < today
    }
    let averaged = logs.filter { finished($0["date"]?.stringValue) }
    let averagedSleep = input.sleepLogs.filter { finished(DailyLog.localDay($0["waketime"], tz)) }
    let profile = input.profile
    let kcalTarget = coalesce(profile?["tdee_target_kcal"], 2200)
    let proteinTarget = coalesce(profile?["macro_protein_g"], 140)
    let sleepRaw = JS.number(profile?["sleep_target_hours"])
    let sleepTarget = JS.truthy(sleepRaw) ? sleepRaw : 8

    let kcal = metricMean(averaged, "kcal")
    let protein = metricMean(averaged, "protein_g")
    let water = metricMean(averaged, "water_ml")
    // Sleep is averaged per DAY (the main sleep of each wake day, as `DailyLog.sleepDebt`), not per
    // row: a nap or a second source's row for the same night is not another night, and counting it
    // as one drags the week's average toward the nap.
    // Ngủ tính theo NGÀY (giấc chính của ngày thức dậy), không theo hàng: giấc trưa / hàng nguồn thứ
    // hai của cùng một đêm không phải một đêm nữa.
    var sleepByDay: [String: [JSONValue]] = [:]
    for row in averagedSleep { sleepByDay[DailyLog.localDay(row["waketime"], tz), default: []].append(row) }
    let mainSleepMin = sleepByDay.values.compactMap { rows -> Double? in
      guard let night = DailyLog.mainSleep(rows) else { return nil }
      let minutes = DailyLog.asleepMinutes(night)
      return minutes.isFinite && minutes > 0 ? minutes : nil
    }
    let avgSleepMin = avg(mainSleepMin)
    let avgSleepH = avgSleepMin / 60
    let totalVolume = logs.reduce(0.0) { $0 + orZero(JS.number($1["volume_load"])) }
    let workoutCount = input.workouts.count

    let suppDays = logs.filter { JS.number($0["supplement_planned"]) > 0 }
    // Ô hỏng (chuỗi không phải số) cho NaN — RN in "NaN%"; ở đây ẩn ô thay vì sập.
    let suppRatio = JS.round(
      suppDays.reduce(0.0) { $0 + JS.number(or0($1["supplement_taken"])) }
        / suppDays.reduce(0.0) { $0 + JS.number(or0($1["supplement_planned"])) } * 100)
    let supp: Int? = suppDays.isEmpty ? nil : Int(exactly: suppRatio)

    // Trung bình tuần chỉ tính ngày có chiều phục hồi (19/10): ngày chỉ có tải
    // tập là "chưa đủ dữ liệu để chấm" ở mọi màn, không trộn vào trung bình.
    let scored = averaged.filter {
      truthy($0["readiness_score"]) && ReadinessCard.hasRecoverySignal($0["readiness_explain"]?.stringValue, copy: copy)
    }
    let readinessDays = scored.count
    let avgReadiness = avg(scored.map { JS.number($0["readiness_score"]) })

    let prev = input.prevLogs
    let prevKcal = metricMean(prev, "kcal").mean
    let prevProtein = metricMean(prev, "protein_g").mean
    let prevVolume = prev.reduce(0.0) { $0 + orZero(JS.number($1["volume_load"])) }
    // Tuần đang chạy: tuần trước chỉ tính tới cùng ngày. Hôm nay chưa tập thì tới hôm qua: buổi của hôm
    // nay chưa diễn ra không phải là "ít hơn".
    var comparedVolume = prevVolume
    let running = today.map { $0 >= weekStart && $0 < weekStart.adding(days: 7) } ?? false
    if running, let today {
      let trainedToday = logs.contains { $0["date"]?.stringValue == today.description && JS.number($0["volume_load"]) > 0 }
      let end = today.adding(days: trainedToday ? -6 : -7)
      comparedVolume = input.volumeHistory.reduce(0.0) { sum, row in
        guard let d = row["date"]?.stringValue.flatMap(LocalDate.init), d >= weekStart.adding(days: -7), d < end else { return sum }
        return sum + orZero(JS.number(row["volume_load"]))
      }
    }

    // 12 tuần khối lượng, gom theo Thứ Hai của từng ngày.
    var byWeek: [LocalDate: Double] = [:]
    for r in input.volumeHistory {
      guard let s = r["date"]?.stringValue, let d = LocalDate(s) else { continue }
      byWeek[WeeklyChallenges.weekStart(d), default: 0] += orZero(JS.number(r["volume_load"]))
    }
    let volumeWeeks = (0..<12).reversed().map { i -> VolumeWeek in
      let w = weekStart.adding(days: -7 * i)
      return VolumeWeek(weekStart: w, tonnes: JS.round((byWeek[w] ?? 0) / 1000))
    }

    let days = (0..<7).map { i -> Day in
      let date = weekStart.adding(days: i)
      let key = date.description
      let log = logs.first { $0["date"]?.stringValue == key }
      let sleep = DailyLog.mainSleep(input.sleepLogs.filter { DailyLog.localDay($0["waketime"], tz) == key })
      let sleepMin = sleep.map(DailyLog.asleepMinutes) ?? 0
      return Day(
        date: date, kcal: orZero(JS.number(log?["kcal"])), protein: orZero(JS.number(log?["protein_g"])),
        sleepHours: Double(JS.fixed(sleepMin / 60, 1)) ?? 0, volume: orZero(JS.number(log?["volume_load"])),
        // Biểu đồ tuần: ngày chỉ có tải tập không chấm được → không vẽ điểm.
        readiness: ReadinessCard.hasRecoverySignal(log?["readiness_explain"]?.stringValue, copy: copy)
          ? orZero(JS.number(log?["readiness_score"])) : 0)
    }

    let acwr = ReadinessCard.latestAcwr(logs)

    var recs: [Recommendation] = []
    if let acwr, let advice = acwrAdvice(acwr) { recs.append(advice) }
    if deloadWarranted(logs, avgReadiness: avgReadiness, readinessDays: readinessDays, copy: copy) {
      recs.append(Recommendation(kind: .warning, id: "deload", args: []))
    } else if avgReadiness >= 75, readinessDays >= minReadinessDays {
      recs.append(
        Recommendation(
          kind: .success, id: recoveryBacked(logs, copy: copy) ? "overloadRecovered" : "overloadCapacity", args: []))
    }
    // Chưa ghi đêm nào thì không biết, không phải "ngủ 0.0h" (22/12).
    if !mainSleepMin.isEmpty, avgSleepH < sleepTarget - 1 {
      recs.append(
        Recommendation(kind: .warning, id: "sleepDebt", args: [JS.fixed(avgSleepH, 1), num(sleepTarget)]))
    }
    if protein.mean < JS.number(proteinTarget) * 0.8 && protein.count >= 3 {
      recs.append(
        Recommendation(
          kind: .info, id: "proteinLow", args: [num(JS.round(protein.mean)), DailyLog.jsString(proteinTarget)]))
    }
    if totalVolume > prevVolume * 1.15 && prevVolume > 0 {
      recs.append(
        Recommendation(kind: .info, id: "volumeUp", args: [num(JS.round((totalVolume / prevVolume - 1) * 100))]))
    }

    func delta(_ curr: Double, _ prev: Double) -> Int? {
      // A corrupt ratio outside `Int` range hides the delta instead of trapping the screen.
      JS.truthy(prev) ? Int(exactly: JS.round((curr - prev) / prev * 100)) : nil
    }
    let waterTargetRaw = JS.number(profile?["water_target_ml"])
    let waterTarget = JS.truthy(waterTargetRaw) ? waterTargetRaw : 2500
    let cards = Cards(
      kcal: Card(
        value: num(JS.round(kcal.mean)), sub: "/\(DailyLog.jsString(kcalTarget))", delta: delta(kcal.mean, prevKcal)),
      protein: Card(
        value: "\(num(JS.round(protein.mean)))g", sub: "/\(DailyLog.jsString(proteinTarget))g",
        delta: delta(protein.mean, prevProtein)),
      sleep: Card(value: "\(JS.fixed(avgSleepH, 1))h", sub: "/\(num(sleepTarget))h", delta: nil),
      volume: Card(
        value: "\(num(JS.round(totalVolume / 1000)))k", sub: num(Double(workoutCount)),
        delta: delta(totalVolume, comparedVolume)),
      sessions: workoutCount,
      readiness: Card(
        // Dưới `minReadinessDays` ngày đo được phục hồi (hay chỉ có tải tập): "—".
        value: readinessDays >= minReadinessDays ? num(JS.round(avgReadiness)) : "—",
        sub: acwr.map { "ACWR \(num($0))" } ?? "—", delta: nil),
      supplements: supp.map { Card(value: "\($0)%", sub: "/\(suppDays.count)d", delta: nil) },
      water: Card(value: "\(JS.fixed(water.mean / 1000, 1))L", sub: "/\(num(waterTarget / 1000))L", delta: nil))

    let daysLogged = logs.filter {
      JS.number($0["kcal"]) > 0 || JS.number($0["volume_load"]) > 0 || JS.present($0["readiness_score"])
    }.count

    return Summary(
      daysWithData: logs.count, daysLogged: daysLogged, avgKcal: kcal.mean, avgProtein: protein.mean,
      proteinDays: protein.count, kcalDays: kcal.count, waterDays: water.count, sleepDays: mainSleepMin.count,
      avgWaterMl: water.mean, avgSleepHours: avgSleepH, totalVolume: totalVolume,
      workoutCount: workoutCount, supplementAdherence: supp,
      supplementDays: suppDays.count, readinessDays: readinessDays, avgReadiness: avgReadiness,
      prevAvgKcal: prevKcal, prevAvgProtein: prevProtein, prevTotalVolume: prevVolume, volumeComparedSoFar: running, acwr: acwr,
      kcalTarget: JS.number(kcalTarget), proteinTarget: JS.number(proteinTarget), sleepTargetHours: sleepTarget,
      waterTargetMl: waterTarget, cards: cards, days: days,
      volumeWeeks: volumeWeeks, recommendations: recs)
  }

  /// Lời khuyên ACWR theo băng của `acwrZone` (xem đầu tệp): quá tải → giảm
  /// 15–20%; tăng nhanh → giảm 5–10%; mất nền → tăng dần 10–15%; tối ưu → giữ
  /// hoặc +5%; hơi thưa (0.65–0.8) → không nói gì, như vùng giữa của RN.
  public static func acwrAdvice(_ acwr: Double) -> Recommendation? {
    let shown = [num(acwr)]
    switch ReadinessCard.zone(acwr) {
    case .spike: return Recommendation(kind: .warning, id: "acwrHigh", args: shown)
    case .elevated: return Recommendation(kind: .warning, id: "acwrSlightlyHigh", args: shown)
    case .detraining: return Recommendation(kind: .info, id: "acwrLow", args: shown)
    case .optimal: return Recommendation(kind: .success, id: "acwrOptimal", args: shown)
    case .low: return nil
    }
  }

  // MARK: - `readiness-week.ts`

  /// `recoveryBacked`: ít nhất 3 ngày có điểm ĐO bằng HRV / RHR / giấc ngủ.
  public static func recoveryBacked(_ logs: [JSONValue], copy: ReadinessCard.Copy) -> Bool {
    logs.filter {
      truthy($0["readiness_score"])
        && ReadinessCard.hasRecoverySignal($0["readiness_explain"]?.stringValue, copy: copy)
    }.count >= 3
  }

  /// `deloadWarranted`: điểm trung bình < 50 trên ≥ 3 ngày, và điểm ấy đo được hồi phục.
  public static func deloadWarranted(
    _ logs: [JSONValue], avgReadiness: Double, readinessDays: Int, copy: ReadinessCard.Copy
  ) -> Bool {
    avgReadiness < 50 && readinessDays >= 3 && recoveryBacked(logs, copy: copy)
  }

  // MARK: - Phụ

  /// `metricMean`: trung bình trên những hàng có số dương hữu hạn.
  static func metricMean(_ rows: [JSONValue], _ column: String) -> (mean: Double, count: Int) {
    let values = rows.map { JS.number($0[column]) }.filter { $0.isFinite && $0 > 0 }
    return (avg(values), values.count)
  }

  static func avg(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }

  /// `Number(x) || 0`.
  static func orZero(_ x: Double) -> Double { JS.truthy(x) ? x : 0 }

  /// `x || 0` trên một ô (trước khi `Number`).
  static func or0(_ v: JSONValue?) -> JSONValue { truthy(v) ? v! : .number(0) }

  /// `x ?? fallback`: chỉ `null` / thiếu mới lấy mặc định; giữ nguyên ô (có thể là chuỗi).
  static func coalesce(_ v: JSONValue?, _ fallback: Double) -> JSONValue { JS.present(v) ? v! : .number(fallback) }

  /// Giá trị "truthy" của một ô JSON: 0 / NaN / "" / null / false là sai.
  static func truthy(_ v: JSONValue?) -> Bool {
    switch v {
    case .number(let n)?: return JS.truthy(n)
    case .string(let s)?: return !s.isEmpty
    case .bool(let b)?: return b
    case .array?, .object?: return true
    default: return false
    }
  }

  /// `${n}` của JS.
  static func num(_ x: Double) -> String { ReadinessEngine.jsString(x) }
}

/// AI analysis of one week (`ai-weekly-review`), decoded leniently — model-written text may be
/// incomplete.
///
/// Phân tích AI của một tuần (`AIAnalysis` — kết quả của `ai-weekly-review`).
///
/// Đọc khoan dung: thiếu trường thì rỗng, mục lạ bỏ qua — chữ do mô hình viết,
/// app chỉ vẽ. Biểu tượng của một nhận xét suy từ `category` (tập đóng), không
/// từ emoji mô hình tự chọn (#159).
public struct WeeklyAnalysis: Sendable, Hashable {
  public struct Insight: Sendable, Hashable {
    public enum Trend: String, Sendable, Hashable { case up, down, stable }
    /// `nutrition` / `training` / `sleep` / `recovery`; lạ thì màn dùng glyph chung.
    public let category: String
    public let title: String
    public let detail: String
    public let trend: Trend?
  }

  public struct Advice: Sendable, Hashable {
    public enum Priority: String, Sendable, Hashable { case high, medium, low }
    public let priority: Priority?
    public let action: String
    public let reason: String
  }

  public let summary: String
  /// `nil` khi mô hình không trả số.
  public let score: Double?
  public let insights: [Insight]
  public let recommendations: [Advice]

  /// `nil` khi kết quả không phải một đối tượng (RN: `res.data ?? null` → nút lại hiện).
  public init?(_ json: JSONValue?) {
    guard let json, case .object = json else { return nil }
    summary = json["summary"]?.stringValue ?? ""
    if case .number(let n)? = json["score"], n.isFinite { score = n } else { score = nil }
    var ins: [Insight] = []
    if case .array(let a)? = json["insights"] {
      for i in a {
        guard case .object = i else { continue }
        ins.append(
          Insight(
            category: i["category"]?.stringValue ?? "", title: i["title"]?.stringValue ?? "",
            detail: i["detail"]?.stringValue ?? "", trend: i["trend"]?.stringValue.flatMap(Insight.Trend.init)))
      }
    }
    insights = ins
    var recs: [Advice] = []
    if case .array(let a)? = json["recommendations"] {
      for r in a {
        guard case .object = r else { continue }
        recs.append(
          Advice(
            priority: r["priority"]?.stringValue.flatMap(Advice.Priority.init),
            action: r["action"]?.stringValue ?? "", reason: r["reason"]?.stringValue ?? ""))
      }
    }
    recommendations = recs
  }
}

/// Weekly reviews of ONE account, week by week. Closed when the session changes.
///
/// Tổng kết của MỘT tài khoản, từng tuần một. Đóng khi phiên đổi — kết quả về
/// sau không được áp.
@MainActor @Observable
public final class WeeklyReviewBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed
    case ready(WeeklyReview.Summary)
  }

  public let userId: String
  /// 0 = tuần này; −1 = tuần trước… Không đi tới tương lai.
  public private(set) var weekOffset = 0
  public private(set) var phase: Phase = .loading

  /// Trạng thái phân tích AI của tuần đang xem, theo ngôn ngữ đang hiện.
  public enum Analysis: Sendable, Hashable {
    /// Chưa hỏi — nút "Phân tích với AI".
    case idle
    case loading
    case ready(WeeklyAnalysis)
    case failed(EdgeFunction.Failure)
  }

  /// Khoá của một lần phân tích (`['weekly_review', user, week_start, lang,
  /// daysLogged]`): tuần có thêm một ngày dữ liệu thì phân tích lại được; ngoài
  /// ra một tuần đã phân tích thì hiện kết quả cũ, không tốn thêm lượt gọi.
  struct AnalysisKey: Hashable {
    let weekStart: LocalDate
    let lang: String
    let daysLogged: Int
  }

  private var analyses: [AnalysisKey: WeeklyAnalysis] = [:]
  private var analysing: AnalysisKey?
  private var analysisFailure: (key: AnalysisKey, failure: EdgeFunction.Failure)?
  private var pendingAnalysis: (key: AnalysisKey, today: LocalDate, id: UUID)?

  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let edge: (any EdgeCaller)?
  @ObservationIgnored private let copy: ReadinessCard.Copy
  @ObservationIgnored private let tz: TimeZone
  @ObservationIgnored private var today: LocalDate
  @ObservationIgnored private var closed = false
  @ObservationIgnored private var generation = 0

  public init(
    userId: String, today: LocalDate, store: any RowStore, edge: (any EdgeCaller)? = nil, copy: ReadinessCard.Copy,
    in tz: TimeZone
  ) {
    self.userId = userId
    self.today = today
    self.store = store
    self.edge = edge
    self.copy = copy
    self.tz = tz
  }

  public func close() { closed = true }

  /// Thứ Hai của tuần đang xem.
  public var weekStart: LocalDate { WeeklyChallenges.weekStart(today).adding(days: 7 * weekOffset) }

  public var canGoForward: Bool { weekOffset < 0 }

  /// Có lớp gọi AI không (thiếu cấu hình Supabase thì không có thẻ AI).
  public var canAnalyze: Bool { edge != nil }

  private func analysisKey(lang: String) -> AnalysisKey? {
    guard case .ready(let s) = phase else { return nil }
    return AnalysisKey(weekStart: weekStart, lang: lang, daysLogged: s.daysLogged)
  }

  /// Phân tích của tuần đang xem bằng `lang`.
  public func analysis(lang: String) -> Analysis {
    guard let key = analysisKey(lang: lang) else { return .idle }
    if let done = analyses[key] { return .ready(done) }
    if analysing == key { return .loading }
    if let f = analysisFailure, f.key == key { return .failed(f.failure) }
    return .idle
  }

  /// Hỏi `ai-weekly-review` cho tuần đang xem (`{ week_start, lang, today }`). Chỉ
  /// chạy khi người dùng bấm — mở màn không tốn lượt gọi.
  public func analyze(lang: String) async {
    guard let edge, let key = analysisKey(lang: lang), analyses[key] == nil, analysing != key else { return }
    analysing = key
    analysisFailure = nil
    let operationID: UUID
    if let pending = pendingAnalysis, pending.key == key, pending.today == today {
      operationID = pending.id
    } else {
      operationID = UUID()
      pendingAnalysis = (key, today, operationID)
    }
    do throws(EdgeFunction.Failure) {
      let json = try await edge.call(
        .weeklyReview,
        body: [
          "week_start": .string(key.weekStart.description), "lang": .string(lang),
          // Server bỏ hôm nay khỏi trung bình như thẻ (`summarize(today:)`).
          "today": .string(today.description),
        ], operationID: operationID)
      guard !closed else { return }
      if analysing == key { analysing = nil }
      if let result = WeeklyAnalysis(json) {
        analyses[key] = result
        pendingAnalysis = nil
      }
    } catch {
      guard !closed else { return }
      if analysing == key { analysing = nil }
      // Keep the ID only when the server may have finished (`RetryOperation`).
      if !error.mayHaveCompleted { pendingAnalysis = nil }
      analysisFailure = (key, error)
    }
  }

  /// Đổi tuần (−1 lùi, +1 tiến, không quá tuần này) rồi đọc.
  public func step(_ by: Int) async {
    let next = Swift.min(weekOffset + by, 0)
    guard next != weekOffset else { return }
    weekOffset = next
    phase = .loading
    await load()
  }

  /// Qua nửa đêm / mở lại app: tuần "này" có thể đã đổi.
  public func move(to today: LocalDate) async {
    guard today != self.today else { return }
    let before = weekStart
    self.today = today
    // Tuần đang xem đổi thì số cũ không còn là của nó.
    if weekStart != before { phase = .loading }
    await load()
  }

  /// Đọc (lại) sáu nguồn của tuần đang xem. Hỏng một nguồn là hỏng cả tuần —
  /// không vẽ số nửa vời; đọc lại hỏng khi đã có số của ĐÚNG tuần này thì giữ số.
  public func load() async {
    generation += 1
    let mine = generation
    let ws = weekStart
    let reads = WeeklyReview.reads(userId: userId, weekStart: ws, in: tz)
    let store = self.store
    do {
      async let daily = store.select(reads.daily)
      async let workouts = store.select(reads.workouts)
      async let sleep = store.select(reads.sleep)
      async let prev = store.select(reads.previous)
      async let history = store.select(reads.volumeHistory)
      async let profile = store.select(reads.profile)
      let input = try await WeeklyReview.Input(
        dailyLogs: daily, workouts: workouts, sleepLogs: sleep, prevLogs: prev, volumeHistory: history,
        profile: profile.first)
      guard !closed, mine == generation else { return }
      phase = .ready(WeeklyReview.summarize(input, weekStart: ws, in: tz, copy: copy, today: today))
    } catch {
      guard !closed, mine == generation else { return }
      if case .ready = phase { return }
      phase = .failed
    }
  }
}
