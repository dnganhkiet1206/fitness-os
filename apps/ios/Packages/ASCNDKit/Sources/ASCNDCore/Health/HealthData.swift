public import Foundation

/// Apple Health sync — the pure part: HealthKit samples come in here and all arithmetic on them happens
/// here.
///
/// Đồng bộ Apple Health — phần thuần của `lib/health.ts`, `step-days.ts`,
/// `health-days.ts` (RN), port nguyên văn. Lớp đọc HealthKit thật (chỉ iOS)
/// đưa mẫu vào đây; mọi phép gom / làm tròn / lọc nằm ở đây và khoá bằng
/// golden sinh từ chính mã RN chạy trên HealthKit giả (`HealthGoldenTests`).
public enum HealthData {
  public static let appleSource = "apple_health"
  /// Khoảng thức dài hơn chừng này tách hai giấc (`NIGHT_GAP_MIN`).
  public static let nightGapMinutes = 90
  /// Số ngày lịch sử bước điền lại (`STEP_HISTORY_DAYS`).
  public static let stepHistoryDays = 14
  /// RDY-01: 28-day HRV / resting-HR / sleep history backfilled once on
  /// permission grant, so the baseline is ready on day one with zero taps.
  ///
  /// Lịch sử HRV / nhịp tim nghỉ / giấc ngủ bù một lần khi cấp quyền
  /// (và khi cửa sổ quyền mở rộng) — đủ cửa sổ nền 28 ngày của engine ngay
  /// lần đồng bộ đầu, 0 chạm, thay vì chờ ≥7 ngày tích luỹ từng mẫu mới nhất.
  public static let backfillDays = 28

  // MARK: - Giấc ngủ

  /// Một mẫu `HKCategoryTypeIdentifierSleepAnalysis`.
  public struct SleepSample: Sendable, Hashable {
    public let start: EpochMillis
    public let end: EpochMillis
    /// `HKCategoryValueSleepAnalysis`: 0 inBed, 1 asleepUnspecified, 2 awake,
    /// 3 core, 4 deep, 5 REM.
    public let value: Int
    /// Metadata `HKExternalUUID` (mẫu app tự ghi mang `ascnd:`).
    public let externalUUID: String?
    public init(start: EpochMillis, end: EpochMillis, value: Int, externalUUID: String?) {
      self.start = start
      self.end = end
      self.value = value
      self.externalUUID = externalUUID
    }
  }

  public struct Sleep: Sendable, Hashable {
    public let externalId: String
    public let bedtime: String
    public let waketime: String
    public let asleepMin: Int
    public let deepMin: Int?
    public let lightMin: Int?
    public let remMin: Int?
  }

  /// `getLastNightSleep`: bỏ mẫu app tự ghi; giấc CUỐI = chuỗi mẫu liền nhau
  /// (khoảng thức ≤ 90') tính ngược từ mẫu muộn nhất; inBed / awake không
  /// tính; giai đoạn chỉ có khi đồng hồ có ghi giai đoạn.
  public static func lastNight(_ samples: [SleepSample]) -> Sleep? {
    // Semantics cũ giữ nguyên (golden): chỉ cụm CUỐI — cụm cuối không có
    // phút ngủ nào thì `nil`, không lùi về đêm trước.
    clusters(samples).last.flatMap { sleep(fromCluster: $0) }
  }

  /// RDY-01 backfill: every night in the samples, one row per night with a
  /// stable external id; missing nights stay absent, never zero-minute sleep.
  ///
  /// Mọi đêm trong mẫu, tách theo khoảng thức > 90′ (cùng
  /// luật `lastNight`), mỗi đêm một hàng, `externalId` ổn định theo giờ bắt
  /// đầu cụm nên đồng bộ lại là upsert cùng hàng — không nhân đôi. Đêm thiếu
  /// dữ liệu thì VẮNG MẶT trong kết quả, không bao giờ thành giấc 0 phút.
  public static func nights(_ samples: [SleepSample]) -> [Sleep] {
    var byId: [String: Sleep] = [:]
    var order: [String] = []
    for cluster in clusters(samples) {
      guard let night = sleep(fromCluster: cluster) else { continue }
      if byId[night.externalId] == nil { order.append(night.externalId) }
      // Cùng một đêm đọc hai lần (hai nguồn chồng nhau): giữ bản ngủ dài hơn.
      if let kept = byId[night.externalId], kept.asleepMin >= night.asleepMin { continue }
      byId[night.externalId] = night
    }
    return order.compactMap { byId[$0] }.sorted { $0.bedtime < $1.bedtime }
  }

  /// Tách mẫu thành các cụm cách nhau khoảng thức > 90′ (bỏ mẫu app tự ghi).
  private static func clusters(_ samples: [SleepSample]) -> [[SleepSample]] {
    let foreign = samples.filter { !($0.externalUUID?.hasPrefix("ascnd:") ?? false) }
    let sorted = foreign.enumerated()
      .sorted { $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset }
      .map(\.element)
    var clusters: [[SleepSample]] = []
    var clusterEnd: Int64 = .min
    for sample in sorted {
      // Khoảng thức đo từ điểm kết thúc XA NHẤT của cụm (nguồn chồng nhau:
      // mẫu ngắn nằm trong mẫu dài không được cắt đêm thành hai).
      if !clusters.isEmpty,
        sample.start.millis - clusterEnd <= Int64(nightGapMinutes) * 60_000
      {
        clusters[clusters.count - 1].append(sample)
        clusterEnd = max(clusterEnd, sample.end.millis)
      } else {
        clusters.append([sample])
        clusterEnd = sample.end.millis
      }
    }
    return clusters
  }

  /// Một cụm mẫu liền nhau → một đêm. `nil` khi cụm không có phút ngủ nào
  /// (chỉ inBed/awake) — thiếu dữ liệu không thành giấc 0 phút.
  private static func sleep(fromCluster nightSamples: [SleepSample]) -> Sleep? {
    let asleep = unionMinutes(nightSamples, values: [1, 3, 4, 5])
    if asleep < 1 { return nil }
    var deep = unionMinutes(nightSamples, values: [4])
    var light = unionMinutes(nightSamples, values: [3])
    var rem = unionMinutes(nightSamples, values: [5])
    // Conflicting sources can overlap different stage labels too. Preserve the
    // relative stage mix while ensuring stage minutes never exceed total sleep.
    let stageTotal = deep + light + rem
    if stageTotal > asleep, stageTotal > 0 {
      let scale = asleep / stageTotal
      deep *= scale
      light *= scale
      rem *= scale
    }
    let asleepRounded = Int(JS.round(asleep))
    var deepRounded = Int(JS.round(deep))
    var lightRounded = Int(JS.round(light))
    var remRounded = Int(JS.round(rem))
    while deepRounded + lightRounded + remRounded > asleepRounded {
      if deepRounded >= lightRounded && deepRounded >= remRounded && deepRounded > 0 {
        deepRounded -= 1
      } else if lightRounded >= remRounded && lightRounded > 0 {
        lightRounded -= 1
      } else if remRounded > 0 {
        remRounded -= 1
      } else {
        break
      }
    }
    // Bed/wake describe sleep itself, so awake/in-bed samples at either end
    // must not stretch the reported span. The external id deliberately keeps
    // the legacy outer-boundary basis so re-syncing a night already stored by
    // an older build updates that row instead of creating a duplicate;
    // HealthSync additionally reuses an existing row's id when boundaries move.
    let asleepSamples = nightSamples.filter { [1, 3, 4, 5].contains($0.value) && $0.end.millis > $0.start.millis }
    guard let bed = asleepSamples.min(by: { $0.start.millis < $1.start.millis })?.start,
      let wake = asleepSamples.max(by: { $0.end.millis < $1.end.millis })?.end,
      let legacyBed = nightSamples.min(by: { $0.start.millis < $1.start.millis })?.start
    else { return nil }
    let staged = stageTotal > 0
    return Sleep(
      externalId: "sleep:\(WorkoutSessionRecord.iso8601(legacyBed))",
      bedtime: WorkoutSessionRecord.iso8601(bed),
      waketime: WorkoutSessionRecord.iso8601(wake),
      asleepMin: asleepRounded, deepMin: staged ? deepRounded : nil,
      lightMin: staged ? lightRounded : nil, remMin: staged ? remRounded : nil)
  }

  /// Union duration for the selected sleep-stage values. Intervals are half-open;
  /// overlapping or touching samples contribute only once.
  private static func unionMinutes(_ samples: [SleepSample], values: Set<Int>) -> Double {
    let intervals = samples
      .filter { values.contains($0.value) && $0.end.millis > $0.start.millis }
      .sorted { $0.start.millis < $1.start.millis }
    guard let first = intervals.first else { return 0 }
    var start = first.start.millis
    var end = first.end.millis
    var total: Int64 = 0
    for interval in intervals.dropFirst() {
      if interval.start.millis <= end {
        end = max(end, interval.end.millis)
      } else {
        total += end - start
        start = interval.start.millis
        end = interval.end.millis
      }
    }
    total += end - start
    return Double(total) / 60_000
  }

  // MARK: - Sinh trắc

  /// Mẫu mới nhất (trong 7 ngày) của một loại.
  public struct Reading: Sendable, Hashable {
    public let value: Double
    public let at: EpochMillis
    public let uuid: String
    public init(value: Double, at: EpochMillis, uuid: String) {
      self.value = value
      self.at = at
      self.uuid = uuid
    }
  }

  public struct Biometrics: Sendable, Hashable {
    public let hrBpm: Int?
    public let hrvSdnnMs: Int?
    public let spo2Pct: Int?
    public let respRateRpm: Int?
    public let dateTime: String
    public let externalId: String?
  }

  /// A HealthKit value rounded to `Int`, or `nil` when it is not finite or outside `Int` range. HealthKit
  /// quantities are `Double`s from other apps: a `NaN` / infinite / absurd value must drop that reading,
  /// never trap the sync or be clamped into a plausible-looking number.
  ///
  /// Số HealthKit không hữu hạn / ngoài tầm `Int` thì bỏ mẫu ấy — không sập đồng bộ, không kẹp thành số hợp lý.
  static func roundedInt(_ v: Double) -> Int? {
    guard v.isFinite else { return nil }
    return Int(exactly: JS.round(v))
  }

  /// SpO₂ HealthKit trả dạng phân số (0.97) hoặc phần trăm (97) tuỳ nguồn.
  public static func asPercent(_ v: Double) -> Int? {
    if v > 1 && v <= 100 { return Int(JS.round(v)) }
    if v > 0 && v <= 1 { return Int(JS.round(v * 100)) }
    return nil
  }

  /// One `biometric_samples` row per HealthKit reading, each stamped with ITS OWN observation time and sample id.
  ///
  /// Replaces `latestBiometrics` in the app (Evidence-Based Planning E1, 04/12/2026): packing the four latest
  /// readings into one row stamped with the newest time made a 5-day-old HRV look like today's. With one row per
  /// reading, readiness only treats a value as "today" when it was measured today, and re-syncing the same sample
  /// upserts the same row (`external_id` = `hk:<uuid>`).
  /// Mỗi mẫu một hàng, giờ thật của mẫu — HRV cũ không còn mang giờ của nhịp tim mới.
  public static func biometricRows(hr: Reading?, hrv: Reading?, spo2: Reading?, resp: Reading?) -> [Biometrics] {
    func row(_ r: Reading, hr: Int? = nil, hrv: Int? = nil, spo2: Int? = nil, resp: Int? = nil) -> Biometrics {
      Biometrics(
        hrBpm: hr, hrvSdnnMs: hrv, spo2Pct: spo2, respRateRpm: resp, dateTime: WorkoutSessionRecord.iso8601(r.at),
        externalId: r.uuid.isEmpty ? nil : "hk:\(r.uuid)")
    }
    var out: [Biometrics] = []
    if let r = hr, let v = roundedInt(r.value) { out.append(row(r, hr: v)) }
    if let r = hrv, let v = roundedInt(r.value) { out.append(row(r, hrv: v)) }
    if let r = spo2, let v = asPercent(r.value) { out.append(row(r, spo2: v)) }
    if let r = resp, let v = roundedInt(r.value) { out.append(row(r, resp: v)) }
    // Không có uuid thì không upsert an toàn được (khoá `user_id,external_id`): bỏ, không đoán.
    return out.filter { $0.externalId != nil }
  }

  /// RDY-01 backfill: every HRV / resting-HR sample in the window, one row
  /// per sample, deduped by sample id; invalid or missing values are dropped,
  /// never scored as zero. A denied kind is simply an empty array.
  ///
  /// Mọi mẫu HRV / nhịp tim nghỉ trong cửa sổ, mỗi mẫu một
  /// hàng với `external_id` = `hk:<uuid>` ổn định — đồng bộ lại upsert cùng
  /// hàng, không nhân đôi. Mẫu trùng uuid, thiếu uuid, hoặc giá trị không
  /// hữu hạn / ≤ 0 bị BỎ (thiếu dữ liệu là vắng mặt, không phải số 0 được
  /// chấm). Loại nào bị từ chối quyền thì mảng của loại ấy rỗng và loại còn
  /// lại vẫn chảy — HealthKit không nói ai bị từ chối, nên không khẳng định.
  public static func biometricHistoryRows(hr: [Reading], hrv: [Reading]) -> [Biometrics] {
    var seen = Set<String>()
    var out: [Biometrics] = []
    func add(_ readings: [Reading], hr isHr: Bool) {
      for r in readings where !r.uuid.isEmpty && r.value.isFinite && r.value > 0 {
        guard seen.insert(r.uuid).inserted else { continue }
        guard let v = roundedInt(r.value), v > 0 else { continue }
        out.append(
          Biometrics(
            hrBpm: isHr ? v : nil, hrvSdnnMs: isHr ? nil : v, spo2Pct: nil, respRateRpm: nil,
            dateTime: WorkoutSessionRecord.iso8601(r.at), externalId: "hk:\(r.uuid)"))
      }
    }
    add(hr, hr: true)
    add(hrv, hr: false)
    return out.sorted { $0.dateTime < $1.dateTime }
  }

  /// Legacy RN parity only (golden tests): stamps all four readings with the NEWEST time; the app uses
  /// `biometricRows`. `getLatestBiometrics`: thời điểm và `external_id` lấy từ mẫu MỚI NHẤT
  /// trong bốn loại (bằng nhau thì mẫu đứng trước).
  public static func latestBiometrics(hr: Reading?, hrv: Reading?, spo2: Reading?, resp: Reading?) -> Biometrics? {
    let readings = [hr, hrv, spo2, resp].compactMap { $0 }
    guard var newest = readings.first else { return nil }
    for r in readings.dropFirst() where r.at > newest.at { newest = r }
    return Biometrics(
      hrBpm: hr.flatMap { roundedInt($0.value) }, hrvSdnnMs: hrv.flatMap { roundedInt($0.value) },
      spo2Pct: spo2.flatMap { asPercent($0.value) }, respRateRpm: resp.flatMap { roundedInt($0.value) },
      dateTime: WorkoutSessionRecord.iso8601(newest.at), externalId: newest.uuid.isEmpty ? nil : "hk:\(newest.uuid)")
  }

  // MARK: - Buổi tập từ đồng hồ

  public struct WorkoutSample: Sendable, Hashable {
    public let uuid: String
    public let start: EpochMillis
    public let durationSec: Double?
    public let kcal: Double?
    public let activityType: Int
    public let externalUUID: String?
    public init(uuid: String, start: EpochMillis, durationSec: Double?, kcal: Double?, activityType: Int, externalUUID: String?) {
      self.uuid = uuid
      self.start = start
      self.durationSec = durationSec
      self.kcal = kcal
      self.activityType = activityType
      self.externalUUID = externalUUID
    }
  }

  public struct Workout: Sendable, Hashable {
    public let externalId: String
    public let dateTime: String
    public let minutes: Int
    public let kcal: Int?
    public let activityType: Int
  }

  /// `getRecentWorkouts`: bỏ buổi app tự ghi, phút làm tròn, < 5 phút bỏ.
  public static func workouts(_ samples: [WorkoutSample]) -> [Workout] {
    samples
      .filter { !($0.externalUUID?.hasPrefix("ascnd:") ?? false) }
      .compactMap { sample -> Workout? in
        guard let minutes = roundedInt((sample.durationSec ?? 0) / 60) else { return nil }
        return Workout(
          externalId: "hk:\(sample.uuid)", dateTime: WorkoutSessionRecord.iso8601(sample.start),
          minutes: minutes, kcal: sample.kcal.flatMap { roundedInt($0) },
          activityType: sample.activityType)
      }
      .filter { $0.minutes >= 5 }
  }

  /// Tên hoạt động theo ngôn ngữ (`ACTIVITY_NAMES`); mã lạ → "Buổi tập".
  /// Tên hoạt động theo mã HealthKit (`HKWorkoutActivityType.rawValue`), ba ngôn ngữ.
  static let activityNames: [Int: (vi: String, en: String, es: String)] = [
    13: ("Đạp xe", "Cycling", "Ciclismo"),
    16: ("Máy elliptical", "Elliptical", "Elíptica"),
    20: ("Tập chức năng", "Functional strength", "Fuerza funcional"),
    24: ("Đi bộ đường dài", "Hiking", "Senderismo"),
    35: ("Chèo thuyền", "Rowing", "Remo"),
    37: ("Chạy bộ", "Running", "Carrera"),
    44: ("Leo cầu thang", "Stair climbing", "Subir escaleras"),
    46: ("Bơi", "Swimming", "Natación"),
    50: ("Tập tạ", "Strength training", "Entrenamiento de fuerza"),
    52: ("Đi bộ", "Walking", "Caminata"),
    59: ("Tập core", "Core training", "Entrenamiento de core"),
    63: ("HIIT", "HIIT", "HIIT"),
    3000: ("Buổi tập", "Workout", "Entrenamiento"),
  ]

  public static func activityName(_ type: Int, lang: String) -> String {
    let hit = activityNames[type] ?? activityNames[3000]!
    switch lang {
    case "vi": return hit.vi
    case "es": return hit.es
    default: return hit.en
    }
  }

  /// Mã hoạt động từ tên buổi Health đã lưu (`HealthSync.workoutTitle`: "<tên> · <phút>′…"),
  /// tên ở bất kỳ ngôn ngữ nào; tên lạ → `nil`.
  public static func activityType(fromTitle title: String) -> Int? {
    let head = title.components(separatedBy: " · ").first?.trimmingCharacters(in: .whitespaces) ?? ""
    return activityNames.first { [$0.value.vi, $0.value.en, $0.value.es].contains(head) }?.key
  }

  // MARK: - Tổng hôm nay, bước theo ngày, ngày bị chạm

  /// Tổng hôm nay (`todayTotal`): làm tròn; không có số → `nil`.
  public static func total(_ sum: Double?) -> Int? { sum.flatMap { roundedInt($0) } }

  public struct StepBucket: Sendable, Hashable {
    public let start: EpochMillis
    public let sum: Double?
    public init(start: EpochMillis, sum: Double?) {
      self.start = start
      self.sum = sum
    }
  }

  /// `dailyStepsFrom`: một số mỗi ngày địa phương TRƯỚC hôm nay (hôm nay đi
  /// đường khác), làm tròn, theo ngày tăng dần.
  public static func dailySteps(_ buckets: [StepBucket], today: LocalDate, in tz: TimeZone) -> [(date: LocalDate, steps: Int)] {
    var out: [LocalDate: Int] = [:]
    for b in buckets {
      guard let q = b.sum, let steps = roundedInt(q) else { continue }
      let date = LocalDate(b.start, in: tz)
      if date >= today { continue }
      out[date] = steps
    }
    return out.keys.sorted().map { ($0, out[$0]!) }
  }

  /// Days whose `daily_logs` row must be rebuilt after a sync: each reading's real day, plus today
  /// whenever anything was touched — an older reading still enters today's 7/28-day windows, so
  /// rebuilding only its own day leaves today's score stale. Rebuilding today is idempotent.
  ///
  /// `touchedDays`: ngày thật của từng mẫu, cộng hôm nay khi có ngày bị chạm — mẫu cũ vẫn vào cửa sổ
  /// 7/28 ngày của hôm nay, dựng lại chỉ ngày của mẫu thì điểm hôm nay cũ. Dựng lại hôm nay là idempotent.
  public static func touchedDays(
    bio: [Biometrics], sleep: Sleep?, workouts: [Workout], today: LocalDate, in tz: TimeZone,
    sleepHistory: [Sleep] = []
  ) -> [LocalDate] {
    var days = Set<LocalDate>()
    // Ngày thật của từng mẫu sinh trắc (không còn gán hết vào hôm nay).
    for b in bio { if let t = EpochMillis(iso8601: b.dateTime) { days.insert(LocalDate(t, in: tz)) } }
    for night in sleepHistory + [sleep].compactMap({ $0 }) {
      if let w = EpochMillis(iso8601: night.waketime) { days.insert(LocalDate(w, in: tz)) }
    }
    for w in workouts {
      if let t = EpochMillis(iso8601: w.dateTime) { days.insert(LocalDate(t, in: tz)) }
    }
    if !days.isEmpty { days.insert(today) }
    return days.sorted()
  }

  // MARK: - Cửa sổ truy vấn HealthKit

  public struct Windows: Sendable, Hashable {
    /// Giấc ngủ: 36 giờ qua tới bây giờ.
    public let sleepSince: EpochMillis
    /// Sinh trắc, buổi tập: 7 ngày qua.
    public let weekAgo: EpochMillis
    /// Tổng hôm nay: từ nửa đêm địa phương.
    public let todayStart: EpochMillis
    /// Lịch sử bước: neo nửa đêm hôm nay, bắt đầu 13 ngày trước đó.
    public let stepHistoryStart: EpochMillis
    /// RDY-01 backfill sinh trắc: nửa đêm của ngày đầu cửa sổ 28 ngày
    /// (hôm nay + 27 ngày trước — đúng cửa sổ nền của `DailyLog`).
    public let backfillSince: EpochMillis
    /// RDY-01 backfill giấc ngủ: sớm hơn một ngày để đêm dậy vào ngày đầu
    /// cửa sổ (đi ngủ tối hôm trước) không bị cắt cụt.
    public let backfillSleepSince: EpochMillis
  }

  public static func windows(now: EpochMillis, in tz: TimeZone) -> Windows {
    let today = LocalDate(now, in: tz)
    let backfillSince = DailyLog.midnight(today.adding(days: -(backfillDays - 1)), tz)
    return Windows(
      sleepSince: now - 36 * 3_600_000, weekAgo: now - 7 * 86_400_000, todayStart: DailyLog.midnight(today, tz),
      stepHistoryStart: DailyLog.midnight(today.adding(days: -(stepHistoryDays - 1)), tz),
      backfillSince: backfillSince, backfillSleepSince: backfillSince - 86_400_000)
  }
}
