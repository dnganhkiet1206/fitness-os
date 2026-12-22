public import Foundation

/// One Apple Health → server sync pass: same tables, columns and conflict keys as the server expects.
///
/// Một lượt đồng bộ Apple Health → server — `useSyncMutation` (`use-health-sync.ts`)
/// và `writeHealthSync` (`health-sync-write.ts`) của RN, cùng bảng, cùng cột,
/// cùng khoá xung đột, cùng thứ tự.
///
/// - Sinh trắc mới nhất → `biometric_samples`, MỖI MẪU MỘT HÀNG với giờ thật của mẫu (04/12, E1;
///   khoá `user_id,external_id`).
/// - Giấc ngủ đêm qua → `sleep_logs`, TRỪ khi đã có giấc ghi tay trong ±12 giờ
///   quanh giờ đi ngủ (ghi tay thắng).
/// - Buổi tập từ đồng hồ → `workout_sessions` (sets rỗng, tải 0, tên "Chạy bộ ·
///   32′ · 280 kcal"), TRỪ buổi trong ±2 giờ của một buổi ghi tay.
/// - Bước / kcal / phút hôm nay → `daily_logs` hôm nay; lịch sử bước → các
///   ngày trước; rồi dựng lại MỌI ngày bị chạm (`recomputeDailyLog`).
///
/// Mọi phần gom lỗi từng phần rồi báo một lần ("đồng bộ chưa trọn",
/// `.incomplete`): một phần hỏng không bỏ dở phần còn lại — khác RN `throw`
/// dừng lượt ở ba bước đầu (R2-SYNC-06).
public enum HealthSync {
  /// Những gì đã đọc từ HealthKit cho một lượt.
  public struct Snapshot: Sendable {
    /// One row per reading (`HealthData.biometricRows`); empty = nothing read.
    public var bio: [HealthData.Biometrics]
    public var steps: Int?
    public var activeKcal: Int?
    public var exerciseMinutes: Int?
    public var sleep: HealthData.Sleep?
    /// RDY-01: mọi đêm trong cửa sổ backfill 28 ngày (rỗng ở lượt thường).
    /// `sleep` vẫn là đêm gần nhất; hai bên trùng nhau thì dedupe theo id.
    public var sleepHistory: [HealthData.Sleep]
    public var workouts: [HealthData.Workout]
    public var stepDays: [(date: LocalDate, steps: Int)]
    /// Cân (lần mới nhất mỗi ngày) và nước đọc từ Apple Health (`HealthIntake`).
    public var weighIns: [HealthData.WeighIn]
    public var water: [HealthData.WaterRow]
    /// HealthKit read failures are distinct from a successful query returning no samples.
    public var readFailures: [String]

    public init(
      bio: [HealthData.Biometrics], steps: Int?, activeKcal: Int?, exerciseMinutes: Int?, sleep: HealthData.Sleep?,
      workouts: [HealthData.Workout], stepDays: [(date: LocalDate, steps: Int)],
      weighIns: [HealthData.WeighIn] = [], water: [HealthData.WaterRow] = [], readFailures: [String] = [],
      sleepHistory: [HealthData.Sleep] = []
    ) {
      self.sleepHistory = sleepHistory
      self.weighIns = weighIns
      self.water = water
      self.readFailures = readFailures
      self.bio = bio
      self.steps = steps
      self.activeKcal = activeKcal
      self.exerciseMinutes = exerciseMinutes
      self.sleep = sleep
      self.workouts = workouts
      self.stepDays = stepDays
    }

    /// Không có gì cả: thường là chưa cho quyền đọc, hoặc app Sức khoẻ trống.
    public var isEmpty: Bool {
      bio.isEmpty && steps == nil && activeKcal == nil && exerciseMinutes == nil && sleep == nil
        && sleepHistory.isEmpty && workouts.isEmpty
        && stepDays.isEmpty && weighIns.isEmpty && water.isEmpty && readFailures.isEmpty
    }
  }

  public enum Failure: Error, Sendable, Hashable {
    /// RN: "No health data found — open the Health app to confirm data exists".
    case noData
    /// Lượt không chạy được (vd: chưa cấp quyền HealthKit — bên gọi ném trước
    /// khi gọi `run`): khác `.incomplete` (lượt đã chạy, thiếu phần).
    case write(String)
    /// Lượt chỉ ghi được một phần (`nCxHealthSyncIncomplete`): tên từng phần
    /// hỏng (`nCxHealthSyncPart*`).
    case incomplete([String])
  }

  static let hour: Int64 = 3_600_000
  static let minute: Int64 = 60_000

  /// Do a session logged in the app and a Watch workout cover the same time? `nil` when the app session has no start
  /// time (logged by hand after the fact).
  ///
  /// Buổi ghi trong app và buổi của đồng hồ là cùng một lần tập khi khoảng giờ chồng nhau. Trước 22/12 so giờ KẾT THÚC
  /// trong app với giờ BẮT ĐẦU trên đồng hồ, nên buổi dài hơn 2 tiếng bị ghi thành hai.
  static func overlaps(_ manual: JSONValue, _ watch: HealthData.Workout) -> Bool? {
    guard let start = EpochMillis(iso8601: watch.dateTime)?.millis,
      let finished = manual["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0)?.millis }),
      let began = manual["started_at"]?.stringValue.flatMap({ EpochMillis(iso8601: $0)?.millis }), began <= finished
    else { return nil }
    return began < start + Int64(watch.minutes) * minute && finished > start
  }

  /// Luật cũ, cho buổi không có giờ bắt đầu: ghi tay trong vòng 2 giờ quanh giờ bắt đầu trên đồng hồ thì không nhập.
  static func isNearFinish(_ manual: JSONValue, _ watch: HealthData.Workout) -> Bool {
    guard let start = EpochMillis(iso8601: watch.dateTime)?.millis,
      let finished = manual["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0)?.millis })
    else { return false }
    return abs(finished - start) <= 2 * hour
  }

  /// Tên buổi tập từ đồng hồ: `"<hoạt động> · <phút>′[ · <kcal> kcal]"`.
  public static func workoutTitle(_ w: HealthData.Workout, lang: String) -> String {
    let kcal = w.kcal.flatMap { $0 != 0 ? " · \($0) kcal" : nil } ?? ""
    return "\(HealthData.activityName(w.activityType, lang: lang)) · \(w.minutes)′\(kcal)"
  }

  public static func run(
    _ s: Snapshot, userId: String, lang: String, store: any RowStore, now: EpochMillis, in tz: TimeZone,
    historyWindow: HealthHistoryWindow = .unknown, dismissed: HealthDismissals = .init()
  ) async throws(Failure) {
    if s.isEmpty { throw .noData }
    let me: JSONValue = .string(userId)
    func iso(_ t: EpochMillis) -> JSONValue { .string(WorkoutSessionRecord.iso8601(t)) }
    func int(_ v: Int?) -> JSONValue { v.map { .number(Double($0)) } ?? .null }

    // Gom lỗi từng phần như `daily_logs`: một phần hỏng không bỏ dở phần còn
    // lại; cuối lượt báo một lần (`.incomplete`).
    var failures: [String] = s.readFailures
    // Dedupe theo external_id trước khi upsert: cùng một khoá xung đột xuất
    // hiện hai lần trong một lệnh upsert là lỗi Postgres, và backfill + mẫu
    // mới nhất có thể mang cùng một mẫu.
    var bioById: [String: HealthData.Biometrics] = [:]
    for bio in s.bio {
      guard let id = bio.externalId else { continue }
      if bioById[id] == nil { bioById[id] = bio }
    }
    let bioRows = bioById.values.sorted { $0.dateTime < $1.dateTime }
    if !bioRows.isEmpty {
      do {
        try await store.upsert(
          "biometric_samples",
          bioRows.map { bio in
            [
              "user_id": me, "external_id": bio.externalId.map(JSONValue.string) ?? .null, "hr_bpm": int(bio.hrBpm),
              "hrv_sdnn_ms": int(bio.hrvSdnnMs), "spo2_pct": int(bio.spo2Pct), "resp_rate_rpm": int(bio.respRateRpm),
              "source": .string(HealthData.appleSource), "date_time": .string(bio.dateTime), "confidence": .number(1),
            ]
          }, onConflict: "user_id,external_id")
      } catch {
        failures.append("nCxHealthSyncPartBio")
      }
    }

    // Giấc ngủ: đêm gần nhất + (RDY-01) mọi đêm backfill, một lượt ghi.
    // Ghi tay thắng TỪNG đêm; hàng Apple Health đã có của cùng đêm được tái
    // dùng id khi biên đêm dịch chuyển. "Cùng đêm" là CHỒNG GIỜ nhau (22/12:
    // so giờ đi ngủ ±12 giờ thì giấc ngủ trưa đè mất đêm qua, và giấc trưa ghi
    // tay chặn cả đêm sau); hàng không có giờ dậy thì vẫn theo ±12 giờ.
    let nights = Self.dedupedNights(s.sleepHistory + [s.sleep].compactMap { $0 })
    if !nights.isEmpty {
      do {
        let beds = nights.compactMap { EpochMillis(iso8601: $0.bedtime) }
        guard let firstBed = beds.min(), let lastBed = beds.max() else {
          throw RowStoreError(code: nil, message: "sleep bedtime unreadable")
        }
        let nearby = try await store.select(
          RowQuery(
            table: "sleep_logs", columns: "id, source, external_id, bedtime, waketime",
            filters: [
              .eq("user_id", me), .gte("bedtime", iso(firstBed - 12 * hour)),
              .lte("bedtime", iso(lastBed + 12 * hour)),
            ]))
        func bedMillis(_ row: JSONValue) -> Int64? {
          row["bedtime"]?.stringValue.flatMap { EpochMillis(iso8601: $0)?.millis }
        }
        var rows: [[String: JSONValue]] = []
        var usedIds = Set<String>()
        for night in nights {
          guard let bed = EpochMillis(iso8601: night.bedtime) else { continue }
          let wake = EpochMillis(iso8601: night.waketime)
          let near = nearby.filter { row in
            guard let rowBed = bedMillis(row) else { return false }
            guard let wake, let rowWake = row["waketime"]?.stringValue.flatMap({ EpochMillis(iso8601: $0)?.millis })
            else { return abs(rowBed - bed.millis) <= 12 * hour }
            return rowBed < wake.millis && rowWake > bed.millis
          }
          if near.contains(where: { $0["source"]?.stringValue == "manual" }) { continue }
          let existingId = near
            .filter { $0["source"]?.stringValue == HealthData.appleSource }
            .min { a, b in
              abs((bedMillis(a) ?? 0) - bed.millis) < abs((bedMillis(b) ?? 0) - bed.millis)
            }?["external_id"]?.stringValue
          let externalId = existingId ?? night.externalId
          guard usedIds.insert(externalId).inserted else { continue }
          rows.append([
            "user_id": me, "bedtime": .string(night.bedtime), "waketime": .string(night.waketime),
            "asleep_min": int(night.asleepMin), "deep_min": int(night.deepMin), "light_min": int(night.lightMin),
            "rem_min": int(night.remMin), "source": .string(HealthData.appleSource),
            "external_id": .string(externalId),
          ])
        }
        if !rows.isEmpty {
          try await store.upsert("sleep_logs", rows, onConflict: "user_id,external_id")
        }
      } catch {
        failures.append("nCxHealthSyncPartSleep")
      }
    }

    do {
      // Buổi người dùng đã xoá khỏi lịch sử không quay lại ở lượt đồng bộ sau.
      let workouts = s.workouts.filter { !dismissed.covers($0) }
      let times = workouts.compactMap { EpochMillis(iso8601: $0.dateTime) }
      if let first = times.min(), let last = times.max() {
        let manuals = try await store.select(
          RowQuery(
            table: "workout_sessions", columns: "date_time, started_at",
            filters: [
              .eq("user_id", me), .eq("source", .string("manual")), .gte("date_time", iso(first - 2 * hour)),
              .lte("date_time", iso(last + 12 * hour)),
            ]))
        let fresh = workouts.filter { w in !manuals.contains { overlaps($0, w) ?? isNearFinish($0, w) } }
        // Đồng hồ được nhập TRƯỚC khi buổi trong app lên server (kết thúc sau, hay lúc mất mạng): giờ mới biết là
        // cùng một lần tập, bỏ bản của đồng hồ. Dữ liệu gốc vẫn ở app Sức khoẻ.
        // Chỉ xoá khi biết chắc giờ hai buổi chồng nhau; buổi không có giờ bắt đầu thì chỉ thôi nhập, không xoá.
        for w in workouts where manuals.contains(where: { overlaps($0, w) == true }) {
          try await store.delete(
            "workout_sessions",
            where: [
              .eq("user_id", me), .eq("source", .string(HealthData.appleSource)), .eq("external_id", .string(w.externalId)),
            ])
        }
        if !fresh.isEmpty {
          try await store.upsert(
            "workout_sessions",
            fresh.map {
              [
                "user_id": me, "date_time": .string($0.dateTime), "sets": .array([]), "volume_load": .number(0),
                "template_name": .string(workoutTitle($0, lang: lang)), "source": .string(HealthData.appleSource),
                "external_id": .string($0.externalId),
              ]
            }, onConflict: "user_id,external_id")
        }
      }
    } catch {
      failures.append("nCxHealthSyncPartWorkouts")
    }

    // `writeHealthSync`: phần `daily_logs`, gom lỗi từng phần vào chung mảng
    // `failures` với ba phần đầu.
    let today = LocalDate(now, in: tz)
    var measured: [String: JSONValue] = [:]
    if let v = s.steps { measured["steps"] = int(v) }
    if let v = s.activeKcal { measured["active_kcal"] = int(v) }
    if let v = s.exerciseMinutes { measured["active_minutes"] = int(v) }
    if !measured.isEmpty {
      var row = measured
      row["user_id"] = me
      row["date"] = .string(today.description)
      do {
        try await store.upsert("daily_logs", [row], onConflict: "user_id,date")
      } catch {
        failures.append("nCxHealthSyncPartToday")
      }
    }
    if !s.stepDays.isEmpty {
      do {
        try await store.upsert(
          "daily_logs",
          s.stepDays.map { ["user_id": me, "date": .string($0.date.description), "steps": int($0.steps)] },
          onConflict: "user_id,date")
      } catch {
        failures.append("nCxHealthSyncPartSteps")
      }
    }
    // Cân và nước (17/10): gom lỗi như `daily_logs` — một phần hỏng không bỏ dở
    // phần còn lại.
    if !s.weighIns.isEmpty {
      do throws(RowStoreError) {
        try await importWeighIns(s.weighIns, userId: userId, store: store)
      } catch {
        failures.append("nCxHealthSyncPartWeight")
      }
    }
    if !s.water.isEmpty {
      do throws(RowStoreError) {
        try await store.upsert(
          "water_logs",
          s.water.map {
            [
              "id": .string($0.id), "user_id": me, "date": .string($0.date.description),
              "amount_ml": .number(Double($0.ml)), "logged_at": iso($0.loggedAt),
            ]
          }, onConflict: "id")
      } catch {
        failures.append("nCxHealthSyncPartWater")
      }
    }
    var touched = Set(
      HealthData.touchedDays(
        bio: bioRows, sleep: s.sleep, workouts: s.workouts, today: today, in: tz, sleepHistory: nights))
    touched.formUnion(s.water.map(\.date))
    for day in touched.sorted() {
      do {
        try await DailyLog.recompute(
          userId: userId, date: day, store: store, now: now, in: tz, historyWindow: historyWindow)
      } catch {
        failures.append("nCxHealthSyncPartRebuild:\(day)")
      }
    }
    if !failures.isEmpty {
      var unique: [String] = []
      for failure in failures where !unique.contains(failure) { unique.append(failure) }
      throw .incomplete(unique)
    }
  }

  /// Chèn lần cân của những ngày CHƯA có hàng `weight_logs` (ghi tay thắng),
  /// rồi theo `syncProfileWeight`: `profiles.weight_kg` = lần cân mới nhất vừa
  /// chèn, chỉ khi không có lần cân nào sau ngày ấy.
  static func importWeighIns(_ list: [HealthData.WeighIn], userId: String, store: any RowStore) async throws(RowStoreError) {
    guard let first = list.first?.date, let last = list.last?.date else { return }
    let me: JSONValue = .string(userId)
    let existing = try await store.select(
      RowQuery(
        table: "weight_logs", columns: "date",
        filters: [.eq("user_id", me), .gte("date", .string(first.description)), .lte("date", .string(last.description))]))
    let taken = Set(existing.compactMap { $0["date"]?.stringValue.flatMap { LocalDate($0) } })
    let fresh = list.filter { !taken.contains($0.date) }
    guard let newest = fresh.last else { return }
    try await store.upsert(
      "weight_logs",
      fresh.map { w in
        var row: [String: JSONValue] = [:]
        if case .object(let o) = WeightLog.row(userId: userId, kg: w.kg, date: w.date) { row = o }
        return row
      }, onConflict: "user_id,date")
    let newer = try await store.select(
      RowQuery(
        table: "weight_logs", columns: "date",
        filters: [.eq("user_id", me), .gte("date", .string(newest.date.adding(days: 1).description))], limit: 1))
    guard newer.isEmpty else { return }
    _ = try await store.update("profiles", ["weight_kg": .number(newest.kg)], where: [.eq("user_id", me)])
  }

  /// Dedupe các đêm theo `externalId` (giữ bản ngủ dài hơn), theo giờ ngủ.
  static func dedupedNights(_ nights: [HealthData.Sleep]) -> [HealthData.Sleep] {
    var byId: [String: HealthData.Sleep] = [:]
    for night in nights {
      if let kept = byId[night.externalId], kept.asleepMin >= night.asleepMin { continue }
      byId[night.externalId] = night
    }
    return byId.values.sorted { $0.bedtime < $1.bedtime }
  }

  // MARK: - RDY-01 backfill state (permission-aware, 0 chạm)

  /// Baseline data kinds the backfill tracks. HealthKit never says which
  /// kind was denied — only which kinds have actually delivered data.
  ///
  /// Loại dữ liệu nền backfill theo dõi. HealthKit không cho biết loại nào
  /// bị từ chối — chỉ biết loại nào ĐÃ thấy dữ liệu chảy về.
  public enum BackfillKind: String, Sendable, Hashable, CaseIterable {
    case hrv, rhr, sleep
  }

  /// Per-account backfill marker: the readable window at completion plus
  /// the kinds seen delivering data. Re-runs when the permission window
  /// expands or a previously unseen kind starts delivering.
  ///
  /// Dấu "đã backfill" của một tài khoản trên máy này: cửa sổ đọc được lúc
  /// ấy (mili giây ngày sớm nhất; 0 = không giới hạn/không biết) + các loại
  /// đã thấy dữ liệu. Backfill chạy lại khi: chưa từng chạy; cửa sổ quyền
  /// MỞ RỘNG (ngày sớm nhất lùi lại, hoặc hết giới hạn); hoặc một loại chưa
  /// từng thấy dữ liệu nay xuất hiện ở lượt thường (người dùng vừa cấp thêm
  /// quyền trong Cài đặt) — xem `needsBackfill(afterSeeing:)`.
  public struct BackfillState: Sendable, Hashable {
    public var earliestMillis: Int64
    public var kinds: Set<BackfillKind>
    public init(earliestMillis: Int64, kinds: Set<BackfillKind>) {
      self.earliestMillis = earliestMillis
      self.kinds = kinds
    }
    public var encoded: String {
      "v1:\(earliestMillis):" + BackfillKind.allCases.filter { kinds.contains($0) }.map(\.rawValue).joined(separator: ",")
    }
    public init?(encoded: String) {
      let parts = encoded.split(separator: ":", omittingEmptySubsequences: false)
      guard parts.count == 3, parts[0] == "v1", let ms = Int64(parts[1]) else { return nil }
      earliestMillis = ms
      kinds = Set(parts[2].split(separator: ",").compactMap { BackfillKind(rawValue: String($0)) })
    }
  }

  /// Có cần backfill ở lượt này không. `state == nil` = chưa từng (kể cả
  /// người dùng cũ chỉ từng đồng bộ mẫu mới nhất). Cửa sổ thu hẹp lại thì
  /// không chạy lại — dữ liệu đã lưu không bị xoá, và không xin đọc phần
  /// hệ thống không cho.
  public static func shouldBackfill(state: BackfillState?, currentEarliestMillis: Int64?) -> Bool {
    guard let state else { return true }
    guard state.earliestMillis > 0 else { return false }
    guard let current = currentEarliestMillis else { return true }
    return current < state.earliestMillis
  }

  /// Các loại nền một snapshot cho thấy đang chảy dữ liệu.
  public static func backfillKinds(in s: Snapshot) -> Set<BackfillKind> {
    var kinds: Set<BackfillKind> = []
    if s.bio.contains(where: { $0.hrvSdnnMs != nil }) { kinds.insert(.hrv) }
    if s.bio.contains(where: { $0.hrBpm != nil }) { kinds.insert(.rhr) }
    if s.sleep != nil || !s.sleepHistory.isEmpty { kinds.insert(.sleep) }
    return kinds
  }

  /// Lượt thường thấy loại dữ liệu mà lần backfill trước chưa từng thấy →
  /// quyền vừa được cấp thêm; lượt kế tiếp phải backfill lại cho loại ấy.
  public static func needsBackfill(state: BackfillState?, afterSeeing kinds: Set<BackfillKind>) -> Bool {
    guard let state else { return true }
    return !kinds.isSubset(of: state.kinds)
  }

  /// Bước chân từ cảm biến iPhone (`CMPedometer`) khi KHÔNG kết nối Apple Health
  /// (18/10, chủ dự án: không bắt dùng thêm app): ghi số bước hôm nay vào
  /// `daily_logs` đúng như phần bước của một lượt Health (`steps`, khoá
  /// `user_id,date`). Số âm / không hữu hạn thì bỏ.
  public static func phoneSteps(
    _ steps: Int, userId: String, store: any RowStore, now: EpochMillis, in tz: TimeZone
  ) async throws(RowStoreError) {
    guard steps >= 0 else { return }
    let today = LocalDate(now, in: tz)
    try await store.upsert(
      "daily_logs",
      [["user_id": .string(userId), "date": .string(today.description), "steps": .number(Double(steps))]],
      onConflict: "user_id,date")
  }

  /// How many finished days `CMPedometer` still remembers (it keeps seven days, today included).
  public static let phoneStepsHistoryDays = 6

  /// Completes the finished days before today with the iPhone's own step history.
  /// `phoneSteps` only knows the steps taken up to the last time the app was open, so a day last
  /// seen at 9:00 stayed at its 9:00 count forever. A day is written only when the phone counted
  /// more than what is stored: a larger number (a watch, Apple Health) is never lowered, and a day
  /// without steps creates no row. Returns the days it wrote.
  ///
  /// Bù bước cho các ngày đã qua (22/12): trước đây ngày nào chỉ mở app buổi sáng thì số bước
  /// của ngày ấy dừng luôn ở buổi sáng.
  @discardableResult
  public static func phoneStepsCatchUp(
    _ days: [LocalDate: Int], userId: String, store: any RowStore, now: EpochMillis, in tz: TimeZone
  ) async throws(RowStoreError) -> [LocalDate] {
    let today = LocalDate(now, in: tz)
    let past = days.filter { $0.key < today && $0.value > 0 }
    guard let first = past.keys.min() else { return [] }
    let rows = try await store.select(
      RowQuery(
        table: "daily_logs", columns: "date, steps",
        filters: [.eq("user_id", .string(userId)), .gte("date", .string(first.description)), .lt("date", .string(today.description))]))
    var stored: [LocalDate: Double] = [:]
    for row in rows {
      guard let day = row["date"]?.stringValue.flatMap(LocalDate.init) else { continue }
      stored[day] = max(stored[day] ?? 0, row["steps"]?.doubleValue ?? 0)
    }
    let short = past.filter { Double($0.value) > stored[$0.key] ?? 0 }.keys.sorted()
    guard !short.isEmpty else { return [] }
    try await store.upsert(
      "daily_logs",
      short.map { ["user_id": .string(userId), "date": .string($0.description), "steps": .number(Double(past[$0] ?? 0))] },
      onConflict: "user_id,date")
    return short
  }

  /// Tự đồng bộ khi app về tiền cảnh: chỉ khi đã hỏi quyền xong, và cách lần
  /// trước ít nhất 15 phút (`AUTO_SYNC_INTERVAL_MS`). Mốc được ghi TRƯỚC khi
  /// chạy, như RN — lượt hỏng không bị thử lại dồn dập.
  public static let autoSyncIntervalMillis: Int64 = 15 * 60_000
  public static func shouldAutoSync(asked: Bool, lastSync: EpochMillis?, now: EpochMillis) -> Bool {
    asked && (lastSync.map { now.millis - $0.millis >= autoSyncIntervalMillis } ?? true)
  }
}
