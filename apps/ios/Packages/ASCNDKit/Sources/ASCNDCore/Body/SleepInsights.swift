public import Foundation
public import Observation

/// Sleep insights: 7 nights of sleep logs, averages and deletion.
///
/// Giấc ngủ (#527) — `app/sleep-insights.tsx`, `useSleepHistory`
/// (`use-today-data.ts`), `useDeleteSleepLog` (`use-fitness-data.ts`) @ fac9ac2.
///
/// Như RN: 7 ngày `sleep_logs` (theo `waketime`), độ dài một đêm là
/// `asleepMinutes` (ưu tiên `asleep_min` của HealthKit, không thì thức − ngủ);
/// tầng ngủ chỉ tính trên những đêm CÓ đo tầng (đêm ghi tay không phải "0 giờ
/// ngủ sâu"); mục tiêu = `sleep_target_hours` của hồ sơ, không có thì 8; lời
/// khuyên (thiếu ngủ / deep < 1h / REM < 1.2h / nợ > 5h / chất lượng ≥ 7);
/// trục biểu đồ chừa 15 % trên mục tiêu; danh sách mới → cũ, xoá một đêm phải
/// chạm ≥ 1 hàng rồi dựng lại `daily_logs` của ngày đó và hôm nay.
///
/// Khác RN: nợ ngủ tính trên SỐ ĐÊM ĐÃ GHI (RN: mục tiêu × 7 — hai đêm được ghi
/// thành "nợ 42 giờ"); có tiếng Tây Ban Nha.
public enum SleepInsights {
  public typealias Text3 = AssistantSuggestions.Text3

  public struct Night: Sendable, Hashable, Identifiable {
    public let id: String
    public let bedtime: EpochMillis?
    public let waketime: EpochMillis?
    /// `asleepMinutes`.
    public let minutes: Double
    public let deepH: Double
    public let remH: Double
    public let lightH: Double
    public let stagesKnown: Bool
    public let quality: Double

    public var totalH: Double { minutes / 60 }
  }

  public struct Stats: Sendable, Hashable {
    public let avgTotal: Double
    public let avgQuality: Double
    /// Average of the nights that have a real 1–10 score (`quality > 0`); `nil` when none do.
    ///
    /// Trung bình chỉ của đêm có điểm thật (05/12): đêm chưa trả lời (`null`) hay đêm Health
    /// ghi `0` không kéo điểm xuống. `avgQuality` giữ cách tính RN cho golden.
    public let avgRated: Double?
    public let avgDeep: Double?
    public let avgRem: Double?
    public let debt: Double
  }

  public static let days = 7

  /// `useSleepHistory(7)`: `waketime >= bây giờ − 7 ngày lịch`, cũ → mới. Native đọc từ
  /// nửa đêm ngày đầu của `AverageWindow` (hôm nay − 7) để đủ đêm cho trung bình.
  public static func query(userId: String, now: EpochMillis, in tz: TimeZone) -> RowQuery {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let nowDate = Date(timeIntervalSince1970: TimeInterval(now.millis) / 1000)
    let rolling = EpochMillis(cal.date(byAdding: .day, value: -days, to: nowDate) ?? nowDate)
    let from = min(rolling.millis, DailyLog.midnight(AverageWindow.first(before: LocalDate(now, in: tz)), tz).millis)
    return RowQuery(
      table: "sleep_logs", columns: "*",
      filters: [.eq("user_id", .string(userId)), .gte("waketime", .string(WorkoutSessionRecord.iso8601(EpochMillis(from))))],
      order: RowQuery.Order(column: "waketime", ascending: true))
  }

  public static func profileQuery(userId: String) -> RowQuery {
    RowQuery(
      table: "profiles", columns: "sleep_target_hours", filters: [.eq("user_id", .string(userId))], mode: .maybeSingle)
  }

  /// `Number(profile?.sleep_target_hours) || 8`.
  public static func targetHours(_ profile: JSONValue?) -> Double {
    let v = JS.number(profile?["sleep_target_hours"])
    return JS.truthy(v) ? v : 8
  }

  public static func night(_ row: JSONValue) -> Night? {
    guard let id = row["id"]?.stringValue else { return nil }
    let deep = JS.number(row["deep_min"])
    let rem = JS.number(row["rem_min"])
    let light = JS.number(row["light_min"])
    let ms = { (k: String) -> EpochMillis? in
      let v = DailyLog.millis(row[k])
      return v.isFinite ? EpochMillis(Int64(v)) : nil
    }
    return Night(
      id: id, bedtime: ms("bedtime"), waketime: ms("waketime"), minutes: DailyLog.asleepMinutes(row),
      deepH: deep / 60, remH: rem / 60, lightH: light / 60, stagesKnown: deep + rem + light > 0,
      quality: JS.number(row["quality"]))
  }

  /// Đêm của khung trung bình (Kiệt 27/10): ngày THỨC dậy nằm trong `AverageWindow` (bảy
  /// ngày trước hôm nay) — cùng ngày với `daily_logs.sleep_duration_min` mà Tiến bộ đọc.
  /// Đêm dậy sáng nay vẫn ở biểu đồ / danh sách, không vào trung bình.
  public static func inWindow(_ nights: [Night], today: LocalDate, in tz: TimeZone) -> [Night] {
    nights.filter { n in n.waketime.map { AverageWindow.contains(LocalDate($0, in: tz), before: today) } ?? false }
  }

  /// One main sleep per day of waking (the longest), as Progress and the weekly review count it: a nap is not a night.
  ///
  /// Mỗi ngày thức dậy một giấc chính (dài nhất): giấc trưa không phải một đêm, không kéo trung bình và "nợ ngủ" sai đi.
  public static func mainNights(_ nights: [Night], in tz: TimeZone) -> [Night] {
    var best: [LocalDate: Night] = [:]
    for n in nights {
      guard let day = n.waketime.map({ LocalDate($0, in: tz) }) else { continue }
      if let have = best[day], have.totalH >= n.totalH { continue }
      best[day] = n
    }
    let keep = Set(best.values.map(\.id))
    return nights.filter { keep.contains($0.id) }
  }

  public static func stats(_ nights: [Night], targetHours: Double) -> Stats? {
    guard !nights.isEmpty else { return nil }
    let n = Double(nights.count)
    let sumTotal = nights.reduce(0) { $0 + $1.totalH }
    let staged = nights.filter(\.stagesKnown)
    let avgDeep = staged.isEmpty ? nil : staged.reduce(0) { $0 + $1.deepH } / Double(staged.count)
    let avgRem = staged.isEmpty ? nil : staged.reduce(0) { $0 + $1.remH } / Double(staged.count)
    let rated = nights.map(\.quality).filter { $0.isFinite && $0 > 0 }
    return Stats(
      avgTotal: sumTotal / n, avgQuality: nights.reduce(0) { $0 + $1.quality } / n,
      avgRated: rated.isEmpty ? nil : rated.reduce(0, +) / Double(rated.count), avgDeep: avgDeep, avgRem: avgRem,
      debt: max(0, targetHours * n - sumTotal))
  }

  private static func h(_ x: Double) -> String { ReadinessEngine.jsString(x) }

  /// Decimal comma for Vietnamese and Spanish, so the tips match the "7,4h" on the card above.
  ///
  /// Dấu thập phân phẩy cho vi / es (Kiệt 20/12: thẻ ghi "7,4h" mà câu dưới ghi "0.6h").
  static func comma(_ x: String) -> String { x.replacingOccurrences(of: ".", with: ",") }

  /// Hours as "7h26", the way every other sleep number in the app is written.
  ///
  /// "7h26", như mọi số giấc ngủ khác (22/12): trước màn này ghi "7,4h" còn Tiến bộ và cột biểu đồ ghi "7h26".
  public static func clock(_ hours: Double) -> String { duration(JS.round(hours * 60)) }

  /// The sleep goal as written on labels: "8h", or "7h30" when it is not a whole hour (it used to be rounded to "8h").
  ///
  /// Mục tiêu ngủ trên nhãn: giờ lẻ viết đủ phút, không làm tròn (22/12).
  public static func goal(_ hours: Double) -> String {
    let text = clock(hours)
    return text.hasSuffix("h00") ? String(text.dropLast(2)) : text
  }

  /// A gap in hours, in minutes when it is under an hour ("34 phút"), never "0 phút".
  ///
  /// Khoảng thiếu: dưới một giờ thì nói bằng phút.
  static func gap(_ hours: Double) -> Text3 {
    let m = max(1, JS.round(hours * 60))
    guard m < 60 else { return Text3(vi: duration(m), en: duration(m), es: duration(m)) }
    return Text3(vi: "\(Int(m)) phút", en: "\(Int(m)) min", es: "\(Int(m)) min")
  }

  public static func insights(_ s: Stats, targetHours: Double) -> [Text3] {
    var out: [Text3] = []
    if s.avgTotal < targetHours - 0.5 {
      let avg = clock(s.avgTotal)
      let short = gap(targetHours - s.avgTotal)
      out.append(
        Text3(
          vi: "Bạn ngủ trung bình \(avg), thiếu \(short.vi) so với mục tiêu.",
          en: "You sleep \(avg) on average, \(short.en) short of your target.",
          es: "Duermes \(avg) de media, \(short.es) menos que tu objetivo."))
    }
    if let deep = s.avgDeep, deep < 1 {
      out.append(
        Text3(
          vi: "Ngủ sâu ít (dưới 1 giờ). Hãy tránh rượu và caffeine trước giờ ngủ.",
          en: "Deep sleep is low (<1h). Avoid alcohol and caffeine before bed.",
          es: "El sueño profundo es bajo (<1 h). Evita el alcohol y la cafeína antes de dormir."))
    }
    if let rem = s.avgRem, rem < 1.2 {
      out.append(
        Text3(
          vi: "Giấc REM ít. Cố gắng đi ngủ đều giờ hơn.", en: "REM sleep is low. Try to keep a consistent bedtime.",
          es: "El sueño REM es bajo. Intenta acostarte siempre a la misma hora."))
    }
    if s.debt > 5 {
      let debt = clock(s.debt)
      out.append(
        Text3(
          vi: "Nợ giấc ngủ tuần: \(debt). Cân nhắc ngủ bù cuối tuần.",
          en: "Weekly sleep debt: \(debt). Consider catching up on weekends.",
          es: "Deuda de sueño semanal: \(debt). Plantéate recuperar el fin de semana."))
    }
    // Chỉ đêm đã chấm (cùng số với ô "Chất lượng TB"), và KHÔNG khen khi đang ngủ thiếu
    // (Kiệt 20/12): "giữ vững thói quen" với 2,7h mỗi đêm là lời khuyên sai.
    if let rated = s.avgRated, rated >= 7, s.avgTotal >= targetHours - 0.5 {
      out.append(
        Text3(
          vi: "Chất lượng giấc ngủ tốt! Giữ vững thói quen.", en: "Sleep quality is good! Keep it up.",
          es: "¡Buena calidad de sueño! Sigue así."))
    }
    return out
  }

  /// Dòng dưới số giờ trung bình.
  public static func caption(_ s: Stats, targetHours: Double) -> Text3 {
    let t = h(targetHours)
    if s.avgTotal >= targetHours {
      return Text3(vi: "Đạt mục tiêu \(comma(t))h", en: "Meeting your \(t)h target", es: "Cumples tu objetivo de \(comma(t)) h")
    }
    let short = gap(targetHours - s.avgTotal)
    return Text3(
      vi: "Thiếu \(short.vi) so với mục tiêu \(comma(t))h", en: "\(short.en) short of your \(t)h target",
      es: "\(short.es) por debajo de tu objetivo de \(comma(t)) h")
  }

  /// Ba ô chống lưng: chất lượng, deep ("—" khi không ai đo tầng), nợ ngủ.
  public static func metrics(_ s: Stats) -> (quality: String, deep: String, debt: String) {
    (JS.fixed(s.avgQuality, 1), s.avgDeep.map { "\(JS.fixed($0, 1))h" } ?? "—", "\(JS.fixed(s.debt, 1))h")
  }

  /// `Math.max(targetHours * 1.15, ...total_h)`.
  public static func maxH(_ nights: [Night], targetHours: Double) -> Double {
    nights.reduce(targetHours * 1.15) { max($0, $1.totalH) }
  }

  /// Số giờ trung bình của thẻ chủ (`HeroMetric` value + unit "h"): "7.2h".
  public static func hoursText(_ h: Double) -> String { "\(JS.fixed(h, 1))h" }

  /// Giờ ngủ của một hàng: "7h05".
  public static func duration(_ minutes: Double) -> String {
    let m = Int(minutes)
    let r = m % 60
    return "\(m / 60)h\(r < 10 ? "0" : "")\(r)"
  }

  /// Ngày cần dựng lại khi xoá một đêm: ngày của `waketime` và hôm nay.
  public static func rebuildDays(waketime: EpochMillis, now: EpochMillis, in tz: TimeZone) -> [LocalDate] {
    Biometrics.rebuildDays(sampleAt: waketime, now: now, in: tz)
  }
}

/// Deletes one night (`sleep_logs`), filtered by `id` AND `user_id`; returns rows touched.
///
/// Lệnh xoá một đêm (`sleep_logs`), lọc `id` VÀ `user_id`, trả số hàng đã chạm.
public protocol SleepLogRemover: Sendable {
  func deleteNight(id: String, userId: String) async throws(RowStoreError) -> Int
}

/// The sleep screen of ONE account.
///
/// Màn Giấc ngủ của MỘT tài khoản.
@MainActor @Observable
public final class SleepInsightsBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed
    /// Cũ → mới.
    case ready([SleepInsights.Night], targetHours: Double)
  }

  public typealias DeleteOutcome = BiometricsBook.DeleteOutcome

  public let userId: String
  public private(set) var phase: Phase = .loading
  public private(set) var deleting = false

  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let remover: any SleepLogRemover
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var closed = false

  public init(
    userId: String, store: any RowStore, remover: any SleepLogRemover, clock: any WallClock = SystemWallClock(),
    timeZone: TimeZone = .autoupdatingCurrent
  ) {
    self.userId = userId
    self.store = store
    self.remover = remover
    self.clock = clock
    self.timeZone = timeZone
  }

  public func close() { closed = true }

  /// Đêm vào trung bình: `SleepInsights.inWindow` theo hôm nay của sổ.
  public func averaged(_ nights: [SleepInsights.Night]) -> [SleepInsights.Night] {
    SleepInsights.mainNights(
      SleepInsights.inWindow(nights, today: LocalDate(clock.nowMillis(), in: timeZone), in: timeZone), in: timeZone)
  }

  /// Earlier nights without a log, newest first (the ones the average leaves out).
  /// Các đêm trước hôm nay chưa ghi, mới → cũ.
  public func missing(_ nights: [SleepInsights.Night]) -> [LocalDate] {
    SleepLog.missingNights(
      wakes: nights.compactMap(\.waketime), today: LocalDate(clock.nowMillis(), in: timeZone), in: timeZone)
  }

  /// Đọc (lại) đêm + mục tiêu. Đọc đêm hỏng → lỗi (RN: `LoadFailed`), không
  /// bao giờ "chưa có dữ liệu"; đọc lại hỏng khi đã có số thì giữ số. Hồ sơ
  /// hỏng thì mục tiêu 8 như RN (`profile` chưa có).
  public func load() async {
    let store = self.store
    let uid = userId
    let q = SleepInsights.query(userId: uid, now: clock.nowMillis(), in: timeZone)
    async let profile = try? await store.select(SleepInsights.profileQuery(userId: uid))
    let rows: [JSONValue]
    do {
      rows = try await store.select(q)
    } catch {
      _ = await profile
      guard !closed else { return }
      if case .ready = phase { return }
      phase = .failed
      return
    }
    let p = await profile
    guard !closed else { return }
    phase = .ready(rows.compactMap(SleepInsights.night), targetHours: SleepInsights.targetHours(p?.first))
  }

  /// Xoá một đêm rồi dựng lại ngày ấy và hôm nay; xong thì đọc lại.
  public func delete(_ night: SleepInsights.Night) async -> DeleteOutcome {
    guard !deleting, !closed else { return .failed }
    deleting = true
    defer { deleting = false }
    let touched: Int
    do {
      touched = try await remover.deleteNight(id: night.id, userId: userId)
    } catch {
      return .failed
    }
    guard touched > 0 else {
      await load()
      return .nothingWritten
    }
    let now = clock.nowMillis()
    var rebuilt = true
    if let wake = night.waketime {
      for day in SleepInsights.rebuildDays(waketime: wake, now: now, in: timeZone) {
        do {
          try await DailyLog.recompute(userId: userId, date: day, store: store, now: now, in: timeZone)
        } catch {
          rebuilt = false
          break
        }
      }
    }
    await load()
    return rebuilt ? .deleted : .rebuildFailed
  }
}
