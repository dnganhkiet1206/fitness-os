public import Foundation

/// Builds the Koa's Lab data pairs from tables the app already reads.
///
/// Dữ liệu cho Phòng thí nghiệm của Koa (29/11, Kiệt duyệt mock bản 2): dựng ba cặp `KoaLab.Pair` từ các bảng
/// app đã đọc sẵn. Hàm thuần — mọi ngày thiếu số đều BỎ (không đoán, không coi là 0).
///
/// - Ngủ sớm → khối lượng hôm sau: đêm của ngày `d` = giờ vào giấc (`sleep_logs.bedtime`) từ 18 giờ ngày `d` tới
///   trước 6 giờ sáng hôm sau; "sớm" = trước `KoaLab.earlyBedtimeMinute`. Kết quả: `daily_logs.volume_load` của
///   ngày `d + 1`, chỉ ngày có tập (> 0) — ngày nghỉ không phải "tập ít hơn".
/// - Đủ đạm → sẵn sàng hôm sau: `daily_logs.protein_g` ≥ mục tiêu đạm; kết quả `readiness_score` hôm sau.
/// - Đi bộ ngày nghỉ → HRV hôm sau: chỉ ngày KHÔNG có buổi nặng / cardio và không có buổi trong lịch; "có" = có
///   buổi đi bộ (`KoaGains.Kind.walk`). Kết quả: HRV (rmssd) trung bình của hôm sau từ `biometric_samples`.
public enum KoaLabData {
  public static let lateBedtimeCutoffHour = 6
  public static let eveningStartHour = 18

  public struct Rows: Sendable {
    /// `daily_logs`: `date, protein_g, volume_load, readiness_score`.
    public var dailyLogs: [JSONValue]
    /// `sleep_logs`: `bedtime`.
    public var sleeps: [JSONValue]
    /// `biometric_samples`: `hrv_rmssd_ms, date_time`.
    public var biometrics: [JSONValue]
    public init(dailyLogs: [JSONValue], sleeps: [JSONValue], biometrics: [JSONValue]) {
      self.dailyLogs = dailyLogs
      self.sleeps = sleeps
      self.biometrics = biometrics
    }
  }

  /// Ba lượt đọc, cửa sổ `KoaLab.windowDays + 2` ngày (thêm một ngày kết quả và một đêm trước).
  public static func queries(userId: String, today: LocalDate) -> (daily: RowQuery, sleeps: RowQuery, bio: RowQuery) {
    let from = today.adding(days: -(KoaLab.windowDays + 2))
    let me = RowQuery.Filter.eq("user_id", .string(userId))
    return (
      RowQuery(
        table: "daily_logs", columns: "date, protein_g, volume_load, readiness_score",
        filters: [me, .gte("date", .string(from.description))]),
      RowQuery(table: "sleep_logs", columns: "bedtime", filters: [me, .gte("bedtime", .string(from.description))]),
      RowQuery(
        table: "biometric_samples", columns: "hrv_rmssd_ms, date_time",
        filters: [me, .gte("date_time", .string(from.description))])
    )
  }

  public static func samples(
    _ rows: Rows, gains: [KoaGains.Day], week: KoaGains.Week, proteinTargetG: Double?, in tz: TimeZone
  ) -> [KoaLab.Pair: [KoaLab.Sample]] {
    var volume: [LocalDate: Double] = [:], protein: [LocalDate: Double] = [:], readiness: [LocalDate: Double] = [:]
    for r in rows.dailyLogs {
      guard let d = r["date"]?.stringValue.flatMap({ LocalDate(String($0.prefix(10))) }) else { continue }
      if let v = r["volume_load"]?.doubleValue, v.isFinite, v > 0 { volume[d] = v }
      // 0 g = chưa ghi bữa, không phải "không ăn đạm" (E3, 04/12): ngày ấy không biết điều kiện.
      if let p = r["protein_g"]?.doubleValue, p.isFinite, p > 0 { protein[d] = p }
      if let s = r["readiness_score"]?.doubleValue, s.isFinite, s > 0 { readiness[d] = s }
    }
    var out: [KoaLab.Pair: [KoaLab.Sample]] = [:]
    out[.earlySleepVolume] = KoaLab.samples(conditions: earlyNights(rows.sleeps, in: tz), outcomes: volume)
    if let target = proteinTargetG, target > 0 {
      out[.proteinReadiness] = KoaLab.samples(conditions: protein.mapValues { $0 >= target }, outcomes: readiness)
    }
    out[.restWalkHRV] = KoaLab.samples(conditions: restWalks(gains, week: week), outcomes: hrvMeans(rows.biometrics, in: tz))
    return out
  }

  /// Đêm của ngày nào và có "ngủ sớm" không. Nhiều bản ghi một đêm: lấy giờ vào giấc sớm nhất.
  static func earlyNights(_ rows: [JSONValue], in tz: TimeZone) -> [LocalDate: Bool] {
    var minute: [LocalDate: Int] = [:]
    for r in rows {
      guard let ms = SleepLog.millis(r["bedtime"]) else { continue }
      let at = EpochMillis(ms)
      let c = SleepLog.clock(at, in: tz)
      let day = LocalDate(at, in: tz)
      // 18:00–23:59 thuộc đêm của chính ngày ấy; 00:00–05:59 là đêm của hôm trước (muộn); còn lại là ngủ ngày.
      let night: LocalDate, m: Int
      if c.hour >= eveningStartHour {
        night = day
        m = c.hour * 60 + c.minute
      } else if c.hour < lateBedtimeCutoffHour {
        night = day.adding(days: -1)
        m = 24 * 60 + c.hour * 60 + c.minute
      } else {
        continue
      }
      minute[night] = min(minute[night] ?? .max, m)
    }
    return minute.mapValues { $0 < KoaLab.earlyBedtimeMinute }
  }

  /// Ngày nghỉ thật (không buổi nặng / cardio, không buổi trong lịch) trong lịch sử Gains: có đi bộ không. Chỉ
  /// những ngày từ buổi đầu tiên tới buổi cuối cùng có trong lịch sử (ngoài khoảng ấy không biết).
  static func restWalks(_ days: [KoaGains.Day], week: KoaGains.Week) -> [LocalDate: Bool] {
    guard let first = days.map(\.date).min(), let last = days.map(\.date).max() else { return [:] }
    let active = Set(days.filter { $0.kind.active }.map(\.date))
    let walked = Set(days.filter { $0.kind == .walk }.map(\.date))
    var out: [LocalDate: Bool] = [:]
    var d = first
    while d <= last {
      if !active.contains(d), !week.isPlanned(d) { out[d] = walked.contains(d) }
      d = d.adding(days: 1)
    }
    return out
  }

  static func hrvMeans(_ rows: [JSONValue], in tz: TimeZone) -> [LocalDate: Double] {
    var sums: [LocalDate: (Double, Double)] = [:]
    for r in rows {
      guard let v = r["hrv_rmssd_ms"]?.doubleValue, v.isFinite, v > 0, let ms = SleepLog.millis(r["date_time"]) else { continue }
      let d = LocalDate(EpochMillis(ms), in: tz)
      let s = sums[d] ?? (0, 0)
      sums[d] = (s.0 + v, s.1 + 1)
    }
    return sums.mapValues { $0.0 / $0.1 }
  }
}
