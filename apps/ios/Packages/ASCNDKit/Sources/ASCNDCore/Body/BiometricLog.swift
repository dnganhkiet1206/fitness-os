public import Foundation
public import Observation

/// Rule for "this number was measured by Apple Health" (shared by biometrics and sleep logging).
///
/// Luật "số này do Apple Health đo" — `lib/health-owned.ts` @ fac9ac2, dùng
/// chung cho màn nhập sinh trắc và màn ghi giấc ngủ.
public enum HealthOwned {
  /// `MANUAL_SOURCE` (`biometric-source.ts:29`).
  static let manualSource = "manual"

  /// `fromHealth(row)`: `source` (bỏ khoảng trắng) có chữ và khác `manual`.
  public static func fromHealth(_ row: JSONValue?) -> Bool {
    guard case .string(let s)? = row?["source"] else { return false }
    let t = RepEntry.trimJS(s)
    return !t.isEmpty && t != manualSource
  }

  /// `healthValues(row, fields)`: chỉ hàng của Health; số hữu hạn > 0.
  public static func values(_ row: JSONValue?, _ fields: [String]) -> [String: Double] {
    guard fromHealth(row), let row else { return [:] }
    var out: [String: Double] = [:]
    for f in fields {
      let v = row[f] == nil ? Double.nan : JS.number(row[f])
      if v.isFinite, v > 0 { out[f] = v }
    }
    return out
  }

  /// `overriddenFields(owned, typed).length`: ô có số hữu hạn khác số của Health.
  public static func overridden(_ owned: [String: Double], typed: [String: Double?]) -> Int {
    owned.reduce(0) { n, kv in
      guard let t = typed[kv.key] ?? nil, t.isFinite else { return n }
      return t != kv.value ? n + 1 : n
    }
  }
}

/// Logging biometrics (resting HR, HRV, …): form rules, same-day replace and offline write.
///
/// Nhập chỉ số sinh trắc (#527) — `app/log-biometrics.tsx` + `useLogBiometrics`
/// (`hooks/use-biometrics.ts:76`) + `useTodayBiometrics` + `biometricRowToReplace`
/// + `case 'biometrics'` của `offline-write.ts`. Golden THẬT: `BiometricLogGoldenTests`.
///
/// RN behavior (giữ nguyên):
/// - năm ô (nhịp tim nghỉ, HRV RMSSD, SpO₂, VO₂max, nhịp thở), mỗi ô trống
///   hoặc đúng dạng số trong cận `plausible`; cộng câu hỏi buổi sáng: đau nhức
///   1…10 (chạm lại để bỏ) và "hôm nay bị ốm";
/// - lưu được khi có ô có chữ (kể cả chỉ dấu cách — như RN), hoặc đã trả lời
///   câu hỏi buổi sáng, và không ô nào sai;
/// - số của Apple Health hôm nay (nhịp tim, SpO₂, nhịp thở) điền sẵn MỘT lần;
///   đổi số ấy thì hỏi lại "N thứ sẽ thay số của Health";
/// - một bộ số mỗi ngày: hàng `manual` mới nhất của ngày ấy được SỬA, không có
///   thì thêm (`source: 'manual'`, `confidence: 0.7`, giờ lúc chạm); rồi dựng
///   lại `daily_logs` của ngày ấy; mất mạng xếp hàng `kind: 'biometrics'`.
///
/// Khác RN có chủ đích: ghi ĐÈ hàng cần sửa (RN
/// `ignoreDuplicates: true` bỏ qua đúng hàng ấy — nhập lại trong ngày không đổi
/// gì, cả khi có mạng vì RN đi qua cùng `applyOfflineWrite`).
public enum BiometricLog {
  public static let kind = "biometrics"

  /// Năm ô, đúng thứ tự màn.
  public enum Field: String, Sendable, Hashable, CaseIterable {
    case hr = "hr_bpm"
    case hrv = "hrv_rmssd_ms"
    case spo2 = "spo2_pct"
    case vo2 = "vo2max_mlkgmin"
    case resp = "resp_rate_rpm"

    /// `BOUNDS` (`plausible.ts:105-131`).
    public var bounds: ClosedRange<Double> {
      switch self {
      case .hr: 20...250
      case .hrv: 1...500
      case .spo2: 50...100
      case .vo2: 10...100
      case .resp: 4...60
      }
    }
  }

  /// `HEALTH_OWNED_BIOMETRICS`.
  public static let healthOwned = ["hr_bpm", "spo2_pct", "resp_rate_rpm"]

  /// `outOfRangeMessage(q, text, …) != null`: có chữ mà sai dạng / ngoài cận.
  public static func bad(_ field: Field, _ text: String) -> Bool {
    let t = RepEntry.trimJS(text)
    return !t.isEmpty && FitnessCalc.readStat(t, field.bounds) == nil
  }

  /// `num(v)`: trống (sau trim) → `nil`, không thì `Number(v)`.
  public static func value(_ text: String) -> Double? {
    RepEntry.trimJS(text).isEmpty ? nil : JS.number(.string(text))
  }

  /// `hasAnyInput`: một ô có chữ (chưa trim — như RN), hoặc đã trả lời câu hỏi.
  public static func hasAnyInput(_ texts: [Field: String], soreness: Int?, ill: Bool) -> Bool {
    Field.allCases.contains { !(texts[$0] ?? "").isEmpty } || soreness != nil || ill
  }

  public static func canSave(_ texts: [Field: String], soreness: Int?, ill: Bool) -> Bool {
    hasAnyInput(texts, soreness: soreness, ill: ill) && !Field.allCases.contains { bad($0, texts[$0] ?? "") }
  }

  /// Bao nhiêu số của Health sẽ bị thay.
  public static func healthChanges(_ healthRow: JSONValue?, texts: [Field: String]) -> Int {
    let owned = HealthOwned.values(healthRow, healthOwned)
    var typed: [String: Double?] = [:]
    for f in [Field.hr, .spo2, .resp] { typed[f.rawValue] = value(texts[f] ?? "") }
    return HealthOwned.overridden(owned, typed: typed)
  }

  /// Ô điền sẵn từ Health (`String(owned.x)`).
  public static func prefill(_ healthRow: JSONValue?) -> [Field: String] {
    let owned = HealthOwned.values(healthRow, healthOwned)
    var out: [Field: String] = [:]
    for f in [Field.hr, .spo2, .resp] { if let v = owned[f.rawValue] { out[f] = Units.text(v) } }
    return out
  }

  /// Ô điền sẵn từ hàng ghi tay của hôm nay.
  public static func prefillManual(_ row: JSONValue?) -> [Field: String] {
    let columns: [Field: String] = [
      .hr: "hr_bpm", .hrv: "hrv_rmssd_ms", .spo2: "spo2_pct", .resp: "resp_rate_rpm", .vo2: "vo2max_mlkgmin",
    ]
    return columns.compactMapValues { row?[$0]?.doubleValue.map(Units.text) }
  }

  /// Hàng `biometric_samples` của `case 'biometrics'`. Số không hữu hạn (ô
  /// sai không bao giờ tới đây) ghi `null` như `JSON.stringify`.
  public static func row(
    id: String, userId: String, at: EpochMillis, texts: [Field: String], soreness: Int?, ill: Bool
  ) -> [String: JSONValue] {
    func n(_ f: Field) -> JSONValue { value(texts[f] ?? "").map(JS.json) ?? .null }
    return [
      "id": .string(id), "user_id": .string(userId), "source": .string(HealthOwned.manualSource),
      "confidence": .number(0.7), "date_time": .string(WorkoutSessionRecord.iso8601(at)),
      "hr_bpm": n(.hr), "hrv_sdnn_ms": .null, "hrv_rmssd_ms": n(.hrv), "spo2_pct": n(.spo2),
      "resp_rate_rpm": n(.resp), "vo2max_mlkgmin": n(.vo2),
      "soreness_1_10": soreness.map { .number(Double($0)) } ?? .null, "illness_flag": .bool(ill),
    ]
  }

  /// `useTodayBiometrics`: hàng mới nhất có `date_time` trong ngày.
  public static func todayQuery(userId: String, day: LocalDate, in tz: TimeZone) -> RowQuery {
    let r = DailyLog.dayRange(day, in: tz)
    return RowQuery(
      table: "biometric_samples", columns: "*",
      filters: [.eq("user_id", .string(userId)), .gte("date_time", .string(r.start)), .lt("date_time", .string(r.end))],
      order: .init(column: "date_time", ascending: false), limit: 1)
  }

  /// `biometricRowToReplace`: hàng `manual` mới nhất trong ngày địa phương của `at`.
  public static func replaceQuery(userId: String, at: EpochMillis, in tz: TimeZone) -> RowQuery {
    let r = DailyLog.dayRange(LocalDate(at, in: tz), in: tz)
    return RowQuery(
      table: "biometric_samples", columns: "id",
      filters: [
        .eq("user_id", .string(userId)), .eq("source", .string(HealthOwned.manualSource)),
        .gte("date_time", .string(r.start)), .lt("date_time", .string(r.end)),
      ],
      order: .init(column: "date_time", ascending: false), limit: 1)
  }

  /// Mọi hàng sinh trắc của hôm nay, mới trước — cho chip đau cơ / ốm một
  /// chạm (RDY-02) đọc trạng thái đã trả lời và hàng `manual` cần giữ số.
  public static func checkInQuery(userId: String, day: LocalDate, in tz: TimeZone) -> RowQuery {
    let r = DailyLog.dayRange(day, in: tz)
    return RowQuery(
      table: "biometric_samples",
      columns: "id, source, date_time, hr_bpm, hrv_sdnn_ms, hrv_rmssd_ms, spo2_pct, resp_rate_rpm, vo2max_mlkgmin, soreness_1_10, illness_flag",
      filters: [.eq("user_id", .string(userId)), .gte("date_time", .string(r.start)), .lt("date_time", .string(r.end))],
      order: .init(column: "date_time", ascending: false))
  }

  /// Hàng `manual` mới nhất trong các hàng của ngày (mới trước), nếu có.
  public static func newestManual(_ rows: [JSONValue]) -> JSONValue? {
    rows.first { $0["source"]?.stringValue == HealthOwned.manualSource }
  }

  /// Row for a one-tap check-in that PRESERVES the day's manual measurements.
  ///
  /// Hàng cho chip một chạm (RDY-02): ghi đè hàng `manual` hôm nay nhưng giữ
  /// nguyên mọi số đo đã ghi tay (nhịp tim, HRV, SpO₂…) — chỉ đau cơ / ốm đổi.
  /// Dùng `row(texts: [:], …)` ở đây sẽ xoá sạch số đo của ngày. Chưa có hàng
  /// tay thì các ô đo là `null` như form.
  public static func checkInRow(
    existing: JSONValue?, id: String, userId: String, at: EpochMillis, soreness: Int?, ill: Bool
  ) -> [String: JSONValue] {
    func kept(_ column: String) -> JSONValue {
      guard let v = existing?[column], JS.present(v) else { return .null }
      return v
    }
    return [
      "id": .string(id), "user_id": .string(userId), "source": .string(HealthOwned.manualSource),
      "confidence": .number(0.7), "date_time": .string(WorkoutSessionRecord.iso8601(at)),
      "hr_bpm": kept("hr_bpm"), "hrv_sdnn_ms": kept("hrv_sdnn_ms"), "hrv_rmssd_ms": kept("hrv_rmssd_ms"),
      "spo2_pct": kept("spo2_pct"), "resp_rate_rpm": kept("resp_rate_rpm"),
      "vo2max_mlkgmin": kept("vo2max_mlkgmin"),
      "soreness_1_10": soreness.map { .number(Double($0)) } ?? .null, "illness_flag": .bool(ill),
    ]
  }

  public static let measuredColumns = ["hr_bpm", "hrv_sdnn_ms", "hrv_rmssd_ms", "spo2_pct", "resp_rate_rpm", "vo2max_mlkgmin"]

  /// Leaves out measurements that carry no value, so an upsert onto an existing row keeps what is stored there.
  ///
  /// Bỏ cột đo trống khỏi hàng ghi: ghi đè lên hàng đã có thì số cũ còn nguyên. Đau cơ và ốm giữ đúng như đã gửi
  /// (bỏ chọn đau cơ là một câu trả lời).
  public static func omittingBlanks(_ row: [String: JSONValue]) -> [String: JSONValue] {
    row.filter { !measuredColumns.contains($0.key) || JS.present($0.value) }
  }

  /// Hàng outbox `biometrics` dùng được: chính chủ, có id, giờ đọc được, nguồn tay.
  public static func isRow(_ e: OutboxEntry) -> Bool {
    guard e.kind == kind, case .object(let o) = e.payload,
      o["user_id"]?.stringValue?.lowercased() == e.userId.lowercased(),
      let id = o["id"]?.stringValue, !id.isEmpty, o["source"] == .string(HealthOwned.manualSource),
      SleepLog.millis(o["date_time"]) != nil
    else { return false }
    return true
  }

  /// `rebuildAfterReplay(userId, localDateStr(new Date(w.dateTime)))`.
  public static func day(_ e: OutboxEntry, in tz: TimeZone) -> LocalDate? {
    SleepLog.millis(e.payload["date_time"]).map { LocalDate(EpochMillis($0), in: tz) }
  }
}

/// The biometrics logging screen of ONE user, on `RowStore` + outbox.
///
/// Màn nhập sinh trắc của MỘT người, trên `RowStore` + outbox.
@MainActor @Observable
public final class BiometricLogger {
  public enum Outcome: Sendable, Hashable {
    case saved, queued, invalid, failed, unavailable
  }

  public let userId: String
  /// Hàng hôm nay nếu do Apple Health ghi; `nil` khi không có / chưa đọc.
  public private(set) var healthRow: JSONValue?
  /// Hàng ghi tay của hôm nay mà lần lưu này sẽ thay; `nil` khi chưa có hay chưa đọc được.
  public private(set) var manualRow: JSONValue?
  public private(set) var loaded = false
  public private(set) var submitting = false
  public private(set) var done = false

  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let outbox: (any PlanWriteStore)?
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private let makeId: @Sendable () -> String
  @ObservationIgnored private let onEnqueued: @MainActor (OutboxEntry) -> Void
  @ObservationIgnored private var closed = false

  public init(
    userId: String, store: any RowStore, outbox: (any PlanWriteStore)?,
    clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent,
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in }
  ) {
    self.userId = userId
    self.store = store
    self.outbox = outbox
    self.clock = clock
    self.timeZone = timeZone
    self.makeId = makeId
    self.onEnqueued = onEnqueued
  }

  public func close() { closed = true }

  /// `useTodayBiometrics`; chỉ giữ khi là hàng của Health. Đọc hỏng: như không có.
  public func load() async {
    guard !closed else { return }
    let now = clock.nowMillis()
    let rows = try? await store.select(
      BiometricLog.todayQuery(userId: userId, day: LocalDate(now, in: timeZone), in: timeZone))
    guard !closed else { return }
    let row = rows?.first
    healthRow = HealthOwned.fromHealth(row) ? row : nil
    // Lưu là thay hàng ghi tay của hôm nay, nên màn phải mở ra với đúng những gì hàng ấy đang có (22/12: mở trống, gõ
    // mỗi HRV rồi lưu là mất nhịp tim, đau cơ và báo ốm đã ghi buổi sáng).
    let day = LocalDate(now, in: timeZone)
    let all = try? await store.select(BiometricLog.checkInQuery(userId: userId, day: day, in: timeZone))
    guard !closed else { return }
    manualRow = all.flatMap(BiometricLog.newestManual)
    if let report = all.map(DailyLog.selfReport) { checkIn = (soreness: report.soreness, ill: report.illness) }
    loaded = true
  }

  /// Hôm nay đã có hàng ghi tay thì lưu được cả khi màn trống: bỏ hết những gì đã ghi cũng là một lần sửa.
  public func canSave(_ texts: [BiometricLog.Field: String], soreness: Int?, ill: Bool) -> Bool {
    BiometricLog.canSave(texts, soreness: soreness, ill: ill)
      || (manualRow != nil && !BiometricLog.Field.allCases.contains { BiometricLog.bad($0, texts[$0] ?? "") })
  }

  /// Nút Lưu (sau hộp hỏi lại nếu có). Có mạng: tìm hàng `manual` hôm nay, ghi
  /// đè theo id ấy hay id mới, rồi dựng lại ngày. Mất mạng: xếp hàng.
  public func submit(texts: [BiometricLog.Field: String], soreness: Int?, ill: Bool, online: Bool) async -> Outcome {
    guard !closed, !submitting, !done else { return .unavailable }
    guard canSave(texts, soreness: soreness, ill: ill) else { return .invalid }
    let now = clock.nowMillis()
    let id = makeId().lowercased()
    var row = BiometricLog.row(id: id, userId: userId, at: now, texts: texts, soreness: soreness, ill: ill)
    if !online { return await enqueue(row, id: id, at: now) }
    submitting = true
    defer { if !closed { submitting = false } }
    // Đọc hỏng không phải là "hôm nay chưa ghi gì" (22/12): hàng mới sẽ nằm che hàng đã có. Màn đã thấy hàng cũ thì
    // vẫn thay đúng hàng ấy; chưa từng đọc được thì báo để thử lại. Mất hẳn mạng thì đi tiếp, vào hàng chờ như thường.
    var target: String?
    do throws(RowStoreError) {
      target = try await store.select(BiometricLog.replaceQuery(userId: userId, at: now, in: timeZone))
        .first?["id"]?.stringValue
    } catch {
      let at = manualRow?["date_time"]?.stringValue.flatMap { EpochMillis(iso8601: $0) }
      if let at, LocalDate(at, in: timeZone) == LocalDate(now, in: timeZone) { target = manualRow?["id"]?.stringValue }
      if target == nil, checkIn == nil, !error.neverSent { return .failed }
    }
    if let replace = target {
      row["id"] = .string(replace)
      // Chưa đọc được hàng cũ lúc mở màn nên người dùng không thấy nó: chỉ ghi thứ họ vừa nhập.
      if manualRow == nil {
        row = BiometricLog.omittingBlanks(row)
        if soreness == nil { row["soreness_1_10"] = nil }
        if !ill { row["illness_flag"] = nil }
      }
    }
    do throws(RowStoreError) {
      try await store.upsert("biometric_samples", [row], onConflict: "id")
    } catch {
      // Chưa hề tới máy chủ (audit 28/10): vào hàng chờ (upsert theo id — gửi lại
      // không nhân đôi), không mất lần đo.
      if error.neverSent, outbox != nil {
        submitting = false
        return await enqueue(row, id: row["id"]?.stringValue ?? id, at: now)
      }
      return .failed
    }
    try? await DailyLog.recompute(userId: userId, date: LocalDate(now, in: timeZone), store: store, now: now, in: timeZone)
    if !closed { done = true }
    return .saved
  }

  /// Today's self-report for the one-tap chip (RDY-02); `nil` = not read yet
  /// or the read failed (the chip shows a retry instead of asking blind).
  public private(set) var checkIn: (soreness: Double?, ill: Bool)?

  /// Đọc trạng thái chip hôm nay: đã trả lời thì thẻ không hỏi lặp.
  public func loadCheckIn() async {
    guard !closed else { return }
    let now = clock.nowMillis()
    let rows = try? await store.select(
      BiometricLog.checkInQuery(userId: userId, day: LocalDate(now, in: timeZone), in: timeZone))
    guard !closed, let rows else { return }
    let report = DailyLog.selfReport(rows)
    checkIn = (soreness: report.soreness, ill: report.illness)
  }

  /// One tap on the soreness / illness chip: merge into today's manual row
  /// (measurements preserved), recompute the day, queue offline like the form.
  ///
  /// Một chạm chip (RDY-02): nửa còn lại của tự báo hôm nay được giữ nguyên
  /// (`SorenessCheckIn.applying`). Có mạng: đọc hàng hôm nay, ghi đè hàng
  /// `manual` mới nhất với số đo giữ nguyên, dựng lại `daily_logs` để điểm /
  /// kế hoạch đổi ngay. Mất mạng (hoặc đọc hỏng): xếp hàng một hàng `manual`
  /// MỚI chỉ mang đau cơ / ốm — hàng cũ không bị xoá số đo, và
  /// `DailyLog.selfReport` đọc hàng mới nhất nên tín hiệu vẫn thắng khi đồng bộ.
  /// Không dùng cờ `done` của form: đổi mức trong ngày vẫn ghi được.
  public func submitCheckIn(_ action: SorenessCheckIn.Action, online: Bool) async -> Outcome {
    guard !closed, !submitting else { return .unavailable }
    let now = clock.nowMillis()
    let day = LocalDate(now, in: timeZone)
    submitting = true
    defer { if !closed { submitting = false } }
    var existing: JSONValue?
    var current = checkIn ?? (soreness: nil, ill: false)
    if online, let rows = try? await store.select(BiometricLog.checkInQuery(userId: userId, day: day, in: timeZone)) {
      existing = BiometricLog.newestManual(rows)
      let report = DailyLog.selfReport(rows)
      current = (soreness: report.soreness, ill: report.illness)
    }
    let next = SorenessCheckIn.applying(action, soreness: current.soreness, ill: current.ill)
    let id = existing?["id"]?.stringValue ?? makeId().lowercased()
    let row = BiometricLog.checkInRow(
      existing: existing, id: id, userId: userId, at: now, soreness: next.soreness, ill: next.ill)
    if !online {
      // Hàng mới (id mới) khi chưa đọc được hàng cũ: không ghi đè số đo.
      let queued = existing == nil
        ? BiometricLog.checkInRow(
          existing: nil, id: makeId().lowercased(), userId: userId, at: now,
          soreness: next.soreness, ill: next.ill)
        : row
      let outcome = await enqueue(queued, id: queued["id"]?.stringValue ?? id, at: now)
      if outcome == .queued, !closed { checkIn = (next.soreness.map(Double.init), next.ill) }
      return outcome
    }
    do throws(RowStoreError) {
      try await store.upsert("biometric_samples", [row], onConflict: "id")
    } catch {
      if error.neverSent, outbox != nil {
        let outcome = await enqueue(row, id: id, at: now)
        if outcome == .queued, !closed { checkIn = (next.soreness.map(Double.init), next.ill) }
        return outcome
      }
      return .failed
    }
    try? await DailyLog.recompute(userId: userId, date: day, store: store, now: now, in: timeZone)
    if !closed { checkIn = (next.soreness.map(Double.init), next.ill) }
    return .saved
  }

  private func enqueue(_ row: [String: JSONValue], id: String, at now: EpochMillis) async -> Outcome {
    guard let outbox else { return .unavailable }
    let entry = OutboxEntry(id: id, userId: userId, kind: BiometricLog.kind, payload: .object(row), createdAt: now)
    do {
      try await outbox.enqueue([entry])
    } catch {
      return .failed
    }
    done = true
    onEnqueued(entry)
    return .queued
  }
}
