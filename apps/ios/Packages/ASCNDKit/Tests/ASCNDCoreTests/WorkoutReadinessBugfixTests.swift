@testable import ASCNDCore
import Foundation
import Testing

/// Regression tests for the workout/readiness bug hunt (21/12/2026): Int traps on corrupt values,
/// sleep averaged per row, books without a generation guard, rebuilds missing today, NaN rings and
/// future-dated sessions. Each test names the failure it pins.
struct WorkoutReadinessBugfixTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let today = LocalDate("2026-12-21")!
  static func ms(_ iso: String) -> EpochMillis { EpochMillis(iso8601: iso)! }

  // MARK: - HealthData: corrupt values drop, never trap

  @Test func nonFiniteOrAbsurdHealthValuesAreDroppedNotTrapping() {
    let at = Self.ms("2026-12-21T07:00:00.000Z")
    let rows = HealthData.biometricRows(
      hr: .init(value: .nan, at: at, uuid: "hr"),
      hrv: .init(value: 1e20, at: at, uuid: "hrv"),
      spo2: .init(value: 0.97, at: at, uuid: "spo2"),
      resp: .init(value: .infinity, at: at, uuid: "resp"))
    #expect(rows.count == 1 && rows.first?.spo2Pct == 97, "only the valid reading survives")

    let latest = HealthData.latestBiometrics(
      hr: .init(value: 1e20, at: at, uuid: "hr"), hrv: nil, spo2: nil, resp: nil)
    #expect(latest?.hrBpm == nil)

    let workouts = HealthData.workouts([
      .init(uuid: "a", start: at, durationSec: .nan, kcal: 100, activityType: 50, externalUUID: nil),
      .init(uuid: "b", start: at, durationSec: 3600, kcal: .infinity, activityType: 50, externalUUID: nil),
      .init(uuid: "c", start: at, durationSec: 1e21, kcal: nil, activityType: 50, externalUUID: nil),
    ])
    #expect(workouts.count == 1 && workouts.first?.minutes == 60 && workouts.first?.kcal == nil)

    #expect(HealthData.total(.nan) == nil && HealthData.total(1e20) == nil && HealthData.total(12.6) == 13)
    let steps = HealthData.dailySteps(
      [
        .init(start: Self.ms("2026-12-20T00:00:00.000Z"), sum: 1e20),
        .init(start: Self.ms("2026-12-19T00:00:00.000Z"), sum: 8000),
      ], today: Self.today, in: Self.utc)
    #expect(steps.count == 1 && steps.first?.steps == 8000)
  }

  @Test func absurdWaterSampleIsDroppedNotTrapping() {
    let uuid = "123E4567-E89B-12D3-A456-426614174000"
    let at = Self.ms("2026-12-21T07:00:00.000Z")
    let rows = HealthData.waterRows(
      [
        .init(uuid: uuid, at: at, ml: .nan),
        .init(uuid: uuid, at: at, ml: 1e20),
        .init(uuid: uuid, at: at, ml: 250),
      ], in: Self.utc)
    #expect(rows.count == 1 && rows.first?.ml == 250)
  }

  // MARK: - Rebuild includes today

  @Test func touchedDaysIncludeTodayWhenAnOlderDayWasTouched() {
    let old = HealthData.Biometrics(
      hrBpm: nil, hrvSdnnMs: 60, spo2Pct: nil, respRateRpm: nil,
      dateTime: "2026-12-16T06:00:00.000Z", externalId: "hk:x")
    #expect(
      HealthData.touchedDays(bio: [old], sleep: nil, workouts: [], today: Self.today, in: Self.utc)
        == [LocalDate("2026-12-16")!, Self.today],
      "the old reading enters today's baseline, so today rebuilds too")
    #expect(
      HealthData.touchedDays(bio: [], sleep: nil, workouts: [], today: Self.today, in: Self.utc).isEmpty,
      "nothing touched, nothing rebuilt")
  }

  @Test func sleepAndBiometricReplayRebuildTodayToo() {
    let sleep = OutboxEntry(
      id: "s", userId: "u", kind: SleepLog.kind,
      payload: .object(["waketime": .string("2026-12-19T06:00:00.000Z")]),
      createdAt: Self.ms("2026-12-21T07:00:00.000Z"))
    #expect(
      DailyLog.rebuildDays(after: sleep, today: Self.today, in: Self.utc)
        == [LocalDate("2026-12-19")!, Self.today])
    let bio = OutboxEntry(
      id: "b", userId: "u", kind: BiometricLog.kind,
      payload: .object(["date_time": .string("2026-12-21T06:00:00.000Z")]),
      createdAt: Self.ms("2026-12-21T07:00:00.000Z"))
    #expect(DailyLog.rebuildDays(after: bio, today: Self.today, in: Self.utc) == [Self.today])
  }

  // MARK: - WeeklyReview: sleep per day, not per row

  @Test func weeklySleepAveragesMainSleepPerDayNotRows() throws {
    func sleep(_ wake: String, _ minutes: Double) -> JSONValue {
      .object(["waketime": .string(wake), "asleep_min": .number(minutes)])
    }
    // Two rows wake the same day (main sleep + nap) and one the next day, nap first so a
    // first-row chart would also be wrong.
    let input = WeeklyReview.Input(
      dailyLogs: [], workouts: [],
      sleepLogs: [
        sleep("2026-12-15T14:00:00.000Z", 30),
        sleep("2026-12-15T06:00:00.000Z", 480),
        sleep("2026-12-16T06:00:00.000Z", 420),
      ],
      prevLogs: [], volumeHistory: [], profile: nil)
    let s = WeeklyReview.summarize(
      input, weekStart: LocalDate("2026-12-14")!, in: Self.utc,
      copy: ReadinessCard.Copy(reco: [:], factors: [:]))
    #expect(abs(s.avgSleepHours - 7.5) < 1e-9, "(480 + 420) / 2 days, the nap is not a night")
    #expect(s.days[1].sleepHours == 8, "chart shows the main sleep, not the first row")
    #expect(s.cards.sleep.value == "7.5h")
  }

  // MARK: - ActivityRings: NaN logged minutes is an empty ring

  @Test func nanLoggedMinutesGiveAnEmptyExerciseRing() {
    let m = ActivityRings.model(
      .init(
        moveKcal: .infinity, estimatedMoveKcal: nil, healthMinutes: nil,
        loggedMinutes: .nan, steps: .nan, stepsTarget: .nan))
    #expect(m.rings.allSatisfy { $0.current.isFinite && $0.pct.isFinite && $0.target.isFinite })
    #expect(m.rings[1].current == 0 && m.rings[1].source == .none)
    #expect(ActivityRings.valueText(m.rings[1], locale: Locale(identifier: "en_US")) == "0")
    // A corrupt set (restSeconds "abc") is exactly how loggedMinutes becomes NaN.
    let corrupt: JSONValue = .object([
      "sets": .array([.object(["reps": .number(10), "restSeconds": .string("abc")])])
    ])
    #expect(ActivityRings.loggedMinutes([corrupt]).isNaN)
    let input = ActivityRings.input(daily: nil, sessions: [corrupt], body: nil, stepsTarget: 10000)
    let rings = ActivityRings.model(input)
    #expect(rings.rings[1].current == 0 && rings.rings[1].pct == 0)
  }

  // MARK: - TrainingCard: future sessions do not count yet

  static func session(_ iso: String, volume: Double = 1000) -> JSONValue {
    .object([
      "id": .string(iso), "date_time": .string(iso), "template_name": .string("Push"),
      "session_rpe": .number(8), "session_rpe_source": .string("actual"),
      "volume_load": .number(volume), "pr_detected": .bool(true),
      "sets": .array([.object(["reps": .number(10), "weight": .number(60)])]),
    ])
  }

  @Test func futureSessionDoesNotEnterWindowsOrPoseAsLatest() {
    let now = Self.ms("2026-12-21T08:00:00.000Z")
    let past = Self.session("2026-12-20T08:00:00.000Z", volume: 1000)
    let future = Self.session("2026-12-25T08:00:00.000Z", volume: 9000)
    let card = TrainingCard.card(
      acwr: 1, latest: future, rows: [future, past], goal: .loaded(nil), now: now, in: Self.utc)
    #expect(card?.weekSessions == 1 && card?.weekVolume == 1000)
    #expect(card?.latest.age == 1, "latest falls back to the real session, not age 0")
    #expect(card?.trend.last?.sessions == 1 && card?.trend.last?.volume == 1000)
    // Later today (manual log stamped at noon) still counts.
    let noon = Self.session("2026-12-21T12:00:00.000Z", volume: 500)
    let todayCard = TrainingCard.card(
      acwr: 1, latest: noon, rows: [noon], goal: .loaded(nil), now: now, in: Self.utc)
    #expect(todayCard?.weekSessions == 1 && todayCard?.latest.age == 0)
    // Only a future session: no card yet.
    #expect(
      TrainingCard.card(acwr: 1, latest: future, rows: [future], goal: .loaded(nil), now: now, in: Self.utc)
        == nil)
    // The reads exclude future days so "latest" is the real one.
    let q = TrainingCard.reads(userId: "u", now: now, in: Self.utc)
    #expect(q.latest.filters.contains(.lt("date_time", .string("2026-12-22T00:00:00.000Z"))))
    #expect(q.history.filters.contains(.lt("date_time", .string("2026-12-22T00:00:00.000Z"))))
  }
}

/// Generation guards: a slow first load must not overwrite a newer load in the three readiness
/// books that lacked one (Biometrics / Readiness / ReadinessTrend).
@MainActor
struct ReadinessBookGenerationTests {
  /// First select suspends until released; later selects answer immediately.
  final class GatedStore: RowStore, @unchecked Sendable {
    let lock = NSLock()
    var calls = 0
    var entered = false
    var gate: CheckedContinuation<Void, Never>?
    let first: [JSONValue]
    let second: [JSONValue]
    init(first: [JSONValue], second: [JSONValue]) {
      self.first = first
      self.second = second
    }
    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      let call = lock.withLock { () -> Int in
        calls += 1
        return calls
      }
      if call == 1 {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
          lock.withLock {
            gate = c
            entered = true
          }
        }
        return first
      }
      return second
    }
    func waitEntered() async {
      while !lock.withLock({ entered }) { await Task.yield() }
    }
    func release() {
      lock.withLock { gate }?.resume()
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(
      RowStoreError
    ) -> Int { 0 }
    func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {}
  }

  final class Remover: BiometricsRemover, @unchecked Sendable {
    func deleteSample(id: String, userId: String) async throws(RowStoreError) -> Int { 1 }
  }

  struct FixedClock: WallClock {
    func now() -> Date { EpochMillis(iso8601: "2026-12-21T08:00:00.000Z")!.date }
  }

  @Test func readinessBookStaleLoadDoesNotOverwriteNewDay() async {
    let store = GatedStore(
      first: [.object(["readiness_score": .number(50)])],
      second: [.object(["readiness_score": .number(90)])])
    let book = ReadinessBook(userId: "u", date: LocalDate("2026-12-20")!, store: store)
    let stale = Task { await book.load() }
    await store.waitEntered()
    await book.move(to: LocalDate("2026-12-21")!)
    store.release()
    await stale.value
    guard case .ready(let day) = book.phase else { Issue.record("not ready"); return }
    #expect(day.score == 90 && book.date == LocalDate("2026-12-21")!)
  }

  @Test func readinessTrendBookStaleLoadDoesNotOverwriteNewWindow() async {
    func row(_ date: String, _ score: Double) -> JSONValue {
      .object(["date": .string(date), "readiness_score": .number(score)])
    }
    let store = GatedStore(
      first: [row("2026-12-19", 40)],
      second: [row("2026-12-20", 80), row("2026-12-21", 100)])
    let book = ReadinessTrendBook(userId: "u", today: LocalDate("2026-12-20")!, store: store)
    let stale = Task { await book.load() }
    await store.waitEntered()
    await book.move(to: LocalDate("2026-12-21")!)
    store.release()
    await stale.value
    #expect(book.points?.map(\.value) == [80, 100])
  }

  @Test func biometricsBookStaleLoadDoesNotResurrectDeletedReading() async {
    func row(_ id: String) -> JSONValue {
      .object(["id": .string(id), "date_time": .string("2026-12-20T06:00:00.000Z"), "hr_bpm": .number(60)])
    }
    let store = GatedStore(first: [row("deleted")], second: [row("kept")])
    let book = BiometricsBook(
      userId: "u", store: store, remover: Remover(), clock: FixedClock(),
      timeZone: TimeZone(identifier: "UTC")!)
    let stale = Task { await book.load() }
    await store.waitEntered()
    await book.load()
    store.release()
    await stale.value
    #expect(book.newestFirst.map(\.id) == ["kept"])
  }
}
