@testable import ASCNDCore
import Foundation
import Testing

/// Một lượt đồng bộ Apple Health → server (`useSyncMutation` + `writeHealthSync`
/// của RN): đúng bảng / cột / khoá xung đột, ghi tay thắng, ngày bị chạm được
/// dựng lại, lỗi `daily_logs` gom từng phần.
struct HealthSyncTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let now = EpochMillis(iso8601: "2026-10-27T09:00:00.000Z")!

  final class Store: RowStore, @unchecked Sendable {
    var tables: [String: [JSONValue]] = [:]
    var upserts: [(table: String, rows: [[String: JSONValue]], onConflict: String)] = []
    var failUpsert: String?
    let golden = DailyLogGoldenTests.TableStore(tables: [:])

    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      // Gán dưới khoá của `golden`: 12 chuyến song song của `readSources`
      // cùng gán `tables` sẽ đua với ảnh chụp trong `select` của nó.
      golden.syncTables(tables)
      return try await golden.select(q)
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {
      tables[table, default: []].append(.object(row))
    }
    var updates: [(table: String, row: [String: JSONValue])] = []
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError) -> Int {
      updates.append((table, row))
      return 1
    }
    var deletes: [(table: String, filters: [RowQuery.Filter])] = []
    func delete(_ table: String, where filters: [RowQuery.Filter]) async throws(RowStoreError) {
      deletes.append((table, filters))
    }
    func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {
      if table == failUpsert { throw RowStoreError(code: nil, message: "x") }
      upserts.append((table, rows, onConflict))
    }
  }

  static let bio = HealthData.Biometrics(hrBpm: 55, hrvSdnnMs: 60, spo2Pct: 97, respRateRpm: 14, dateTime: "2026-10-27T06:00:00.000Z", externalId: "hk:a")
  static let sleep = HealthData.Sleep(
    externalId: "sleep:2026-10-26T22:30:00.000Z", bedtime: "2026-10-26T22:30:00.000Z", waketime: "2026-10-27T06:10:00.000Z",
    asleepMin: 440, deepMin: 60, lightMin: 300, remMin: 80)
  static let run = HealthData.Workout(externalId: "hk:r", dateTime: "2026-10-25T07:00:00.000Z", minutes: 32, kcal: 280, activityType: 37)
  static let walk = HealthData.Workout(externalId: "hk:w", dateTime: "2026-10-26T18:00:00.000Z", minutes: 40, kcal: 0, activityType: 52)

  static func snapshot() -> HealthSync.Snapshot {
    HealthSync.Snapshot(
      bio: [bio], steps: 8200, activeKcal: nil, exerciseMinutes: 25, sleep: sleep, workouts: [run, walk],
      stepDays: [(LocalDate("2026-10-25")!, 9000), (LocalDate("2026-10-26")!, 4000)])
  }

  @Test func writesEverySourceLikeRN() async throws {
    let store = Store()
    try await HealthSync.run(Self.snapshot(), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    let byTable = Dictionary(grouping: store.upserts, by: \.table)
    #expect(byTable["biometric_samples"]?.first?.onConflict == "user_id,external_id")
    #expect(byTable["sleep_logs"]?.first?.rows.first?["asleep_min"] == .number(440))
    let sessions = try #require(byTable["workout_sessions"]?.first?.rows)
    #expect(sessions.map { $0["template_name"] } == [.string("Chạy bộ · 32′ · 280 kcal"), .string("Đi bộ · 40′")])
    #expect(sessions.allSatisfy { $0["sets"] == .array([]) && $0["volume_load"] == .number(0) && $0["source"] == .string("apple_health") })
    let logs = try #require(byTable["daily_logs"])
    #expect(logs[0].rows == [["user_id": .string("u1"), "date": .string("2026-10-27"), "steps": .number(8200), "active_minutes": .number(25)]])
    #expect(logs[1].rows.map { $0["date"] } == [.string("2026-10-25"), .string("2026-10-26")])
    // Dựng lại: hôm nay (sinh trắc, giấc dậy hôm nay), 25 và 26 (buổi tập).
    let rebuilt = (store.tables["daily_logs"] ?? []).compactMap { $0["date"]?.stringValue }
    #expect(rebuilt == ["2026-10-25", "2026-10-26", "2026-10-27"])
  }

  /// Ghi tay thắng: giấc ghi tay trong ±12 giờ, buổi ghi tay trong ±2 giờ.
  @Test func manualEntriesWin() async throws {
    let store = Store()
    store.tables["sleep_logs"] = [.object(["user_id": .string("u1"), "id": .string("m"), "source": .string("manual"), "bedtime": .string("2026-10-27T05:00:00.000Z")])]
    store.tables["workout_sessions"] = [.object(["user_id": .string("u1"), "source": .string("manual"), "date_time": .string("2026-10-25T08:30:00.000Z")])]
    try await HealthSync.run(Self.snapshot(), userId: "u1", lang: "en", store: store, now: Self.now, in: Self.utc)
    #expect(!store.upserts.contains { $0.table == "sleep_logs" })
    let sessions = store.upserts.first { $0.table == "workout_sessions" }?.rows ?? []
    #expect(sessions.map { $0["external_id"] } == [.string("hk:w")], "buổi chạy trùng giờ buổi ghi tay bị bỏ")
    #expect(sessions.first?["template_name"] == .string("Walking · 40′"))
  }

  static func night(_ id: String, _ bed: String, _ wake: String, min: Int) -> HealthData.Sleep {
    HealthData.Sleep(externalId: id, bedtime: bed, waketime: wake, asleepMin: min, deepMin: nil, lightMin: nil, remMin: nil)
  }

  static func row(_ source: String, _ id: String, _ bed: String, _ wake: String) -> JSONValue {
    .object([
      "user_id": .string("u1"), "id": .string(id), "source": .string(source), "external_id": .string(id),
      "bedtime": .string(bed), "waketime": .string(wake),
    ])
  }

  static func only(sleep: HealthData.Sleep? = nil, workouts: [HealthData.Workout] = []) -> HealthSync.Snapshot {
    HealthSync.Snapshot(
      bio: [], steps: 100, activeKcal: nil, exerciseMinutes: nil, sleep: sleep, workouts: workouts, stepDays: [])
  }

  /// 22/12: ngủ trưa không đè đêm qua, và giấc trưa ghi tay không chặn đêm sau.
  @Test func aNapIsItsOwnRow() async throws {
    let store = Store()
    store.tables["sleep_logs"] = [Self.row("apple_health", "sleep:night", "2026-10-27T01:30:00.000Z", "2026-10-27T08:30:00.000Z")]
    let nap = Self.night("sleep:nap", "2026-10-27T13:00:00.000Z", "2026-10-27T13:45:00.000Z", min: 45)
    try await HealthSync.run(Self.only(sleep: nap), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    #expect(store.upserts.first { $0.table == "sleep_logs" }?.rows.first?["external_id"] == .string("sleep:nap"))

    let after = Store()
    after.tables["sleep_logs"] = [Self.row("manual", "m", "2026-10-26T13:00:00.000Z", "2026-10-26T13:45:00.000Z")]
    try await HealthSync.run(Self.only(sleep: Self.sleep), userId: "u1", lang: "vi", store: after, now: Self.now, in: Self.utc)
    #expect(after.upserts.contains { $0.table == "sleep_logs" })

    let same = Store()
    same.tables["sleep_logs"] = [Self.row("manual", "m", "2026-10-26T23:30:00.000Z", "2026-10-27T07:00:00.000Z")]
    try await HealthSync.run(Self.only(sleep: Self.sleep), userId: "u1", lang: "vi", store: same, now: Self.now, in: Self.utc)
    #expect(!same.upserts.contains { $0.table == "sleep_logs" }, "cùng đêm: ghi tay vẫn thắng")
  }

  static func manual(_ finished: String, started: String?) -> JSONValue {
    .object([
      "user_id": .string("u1"), "source": .string("manual"), "date_time": .string(finished),
      "started_at": started.map(JSONValue.string) ?? .null,
    ])
  }

  /// Đồng hồ ghi 17:00 tới 19:05, app kết thúc 19:10 (quá 2 giờ so với giờ bắt đầu): cùng một buổi. Bản của đồng hồ
  /// nhập trước đó bị bỏ. Chạy bộ buổi sáng thì là buổi khác, vẫn giữ.
  @Test func theWatchCopyOfASessionIsRemoved() async throws {
    let store = Store()
    store.tables["workout_sessions"] = [Self.manual("2026-10-26T19:10:00.000Z", started: "2026-10-26T17:02:00.000Z")]
    let lift = HealthData.Workout(externalId: "hk:lift", dateTime: "2026-10-26T17:00:00.000Z", minutes: 125, kcal: nil, activityType: 50)
    let jog = HealthData.Workout(externalId: "hk:jog", dateTime: "2026-10-26T15:45:00.000Z", minutes: 30, kcal: nil, activityType: 37)
    try await HealthSync.run(Self.only(workouts: [lift, jog]), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    #expect(store.upserts.first { $0.table == "workout_sessions" }?.rows.map { $0["external_id"] } == [.string("hk:jog")])
    #expect(store.deletes.count == 1)
    #expect(store.deletes.first?.filters.contains(.eq("external_id", .string("hk:lift"))) == true)
    #expect(store.deletes.first?.filters.contains(.eq("source", .string("apple_health"))) == true, "không bao giờ xoá buổi ghi tay")
  }

  /// Buổi ghi tay không có giờ bắt đầu: thôi nhập buổi gần giờ, nhưng không bao giờ xoá buổi chạy đã có.
  @Test func aHandLoggedSessionNeverDeletesAnImportedRun() async throws {
    let store = Store()
    store.tables["workout_sessions"] = [Self.manual("2026-10-25T08:30:00.000Z", started: nil)]
    try await HealthSync.run(Self.only(workouts: [Self.run]), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    #expect(store.deletes.isEmpty)
    #expect(!store.upserts.contains { $0.table == "workout_sessions" })
  }

  /// Buổi đã xoá khỏi lịch sử không quay lại, dù xoá bản của đồng hồ (giờ bắt đầu) hay bản trong app (giờ kết thúc).
  @Test(arguments: ["2026-10-25T07:00:00.000Z", "2026-10-25T07:31:00.000Z"])
  func aDeletedSessionStaysDeleted(at: String) async throws {
    var dismissed = HealthDismissals()
    dismissed.add(EpochMillis(iso8601: at)!, now: Self.now)
    let store = Store()
    try await HealthSync.run(
      Self.only(workouts: [Self.run, Self.walk]), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc,
      dismissed: dismissed)
    #expect(store.upserts.first { $0.table == "workout_sessions" }?.rows.map { $0["external_id"] } == [.string("hk:w")])
    dismissed.add(EpochMillis(Self.now.millis + 30 * 86_400_000), now: EpochMillis(Self.now.millis + 30 * 86_400_000))
    #expect(dismissed.moments.count == 1, "mốc cũ hơn 14 ngày tự rời đi")
  }

  @Test func existingAppleSleepIdentityIsReusedWhenBoundariesMove() async throws {
    let store = Store()
    store.tables["sleep_logs"] = [.object([
      "user_id": .string("u1"), "id": .string("old"), "source": .string("apple_health"),
      "bedtime": .string("2026-10-26T22:00:00.000Z"), "external_id": .string("sleep:legacy"),
    ])]
    try await HealthSync.run(Self.snapshot(), userId: "u1", lang: "en", store: store, now: Self.now, in: Self.utc)
    let row = store.upserts.first { $0.table == "sleep_logs" }?.rows.first
    #expect(row?["external_id"] == .string("sleep:legacy"))
  }

  @Test func readFailureIsNotMisreportedAsNoDataOrSuccess() async {
    let store = Store()
    let snapshot = HealthSync.Snapshot(
      bio: [], steps: nil, activeKcal: nil, exerciseMinutes: nil, sleep: nil, workouts: [], stepDays: [],
      readFailures: ["nCxHealthSyncPartBio"])
    await #expect(throws: HealthSync.Failure.incomplete(["nCxHealthSyncPartBio"])) {
      try await HealthSync.run(snapshot, userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    }
    #expect(store.upserts.isEmpty)
  }

  @Test func emptySnapshotIsNoData() async {
    let s = HealthSync.Snapshot(bio: [], steps: nil, activeKcal: nil, exerciseMinutes: nil, sleep: nil, workouts: [], stepDays: [])
    await #expect(throws: HealthSync.Failure.noData) {
      try await HealthSync.run(s, userId: "u1", lang: "vi", store: Store(), now: Self.now, in: Self.utc)
    }
  }

  /// `daily_logs` hỏng: phần khác vẫn ghi, lỗi báo một lần, đủ từng phần.
  @Test func dailyLogFailuresAreCollected() async {
    let store = Store()
    store.failUpsert = "daily_logs"
    await #expect(throws: HealthSync.Failure.incomplete(["nCxHealthSyncPartToday", "nCxHealthSyncPartSteps"])) {
      try await HealthSync.run(Self.snapshot(), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    }
    #expect(store.upserts.contains { $0.table == "workout_sessions" })
  }

  /// Sinh trắc hỏng: giấc ngủ + buổi tập + `daily_logs` vẫn ghi, lỗi báo đúng
  /// tên phần (R2-SYNC-06: ba phần đầu gom lỗi như `daily_logs`, không dừng lượt).
  @Test func biometricFailureDoesNotStopSleepAndWorkouts() async {
    let store = Store()
    store.failUpsert = "biometric_samples"
    await #expect(throws: HealthSync.Failure.incomplete(["nCxHealthSyncPartBio"])) {
      try await HealthSync.run(Self.snapshot(), userId: "u1", lang: "vi", store: store, now: Self.now, in: Self.utc)
    }
    #expect(store.upserts.contains { $0.table == "sleep_logs" })
    #expect(store.upserts.contains { $0.table == "workout_sessions" })
    #expect(store.upserts.contains { $0.table == "daily_logs" })
  }

  @Test func autoSyncEveryFifteenMinutesOnlyOnceAsked() {
    let t = Self.now
    #expect(HealthSync.shouldAutoSync(asked: true, lastSync: nil, now: t))
    #expect(!HealthSync.shouldAutoSync(asked: false, lastSync: nil, now: t))
    #expect(!HealthSync.shouldAutoSync(asked: true, lastSync: t - 14 * 60_000, now: t))
    #expect(HealthSync.shouldAutoSync(asked: true, lastSync: t - 15 * 60_000, now: t))
  }
}
