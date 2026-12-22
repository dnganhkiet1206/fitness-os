import Foundation
import Testing

@testable import ASCNDCore

/// Evidence-Based Planning M1 (04/12/2026): missing stays missing, stale is not current, manual readiness fields
/// survive Health sync. (Dữ liệu đúng trước trí tuệ — `docs/EVIDENCE_BASED_PLANNING.md` §1.)
@Suite struct EvidenceDataIntegrityTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let day = LocalDate("2026-12-04")!
  static let now = EpochMillis(iso8601: "2026-12-04T18:00:00.000Z")!

  static func ms(_ iso: String) -> EpochMillis { EpochMillis(iso8601: iso)! }

  // MARK: - E1 Health readings keep their own time

  @Test func eachReadingKeepsItsOwnTimestamp() {
    let hr = HealthData.Reading(value: 52, at: Self.ms("2026-12-04T07:00:00.000Z"), uuid: "hr1")
    let hrv = HealthData.Reading(value: 61, at: Self.ms("2026-11-29T06:00:00.000Z"), uuid: "hrv1")  // 5 days old
    let rows = HealthData.biometricRows(hr: hr, hrv: hrv, spo2: nil, resp: nil)
    #expect(rows.count == 2)
    let hrvRow = rows.first { $0.hrvSdnnMs != nil }
    #expect(hrvRow?.dateTime == "2026-11-29T06:00:00.000Z", "old HRV must not carry today's heart-rate time")
    #expect(hrvRow?.hrBpm == nil && hrvRow?.externalId == "hk:hrv1")
    #expect(rows.first { $0.hrBpm != nil }?.dateTime == "2026-12-04T07:00:00.000Z")
  }

  @Test func readingsWithoutSampleIdAreDropped() {
    let hr = HealthData.Reading(value: 52, at: Self.ms("2026-12-04T07:00:00.000Z"), uuid: "")
    #expect(HealthData.biometricRows(hr: hr, hrv: nil, spo2: nil, resp: nil).isEmpty)
  }

  @Test func touchedDaysFollowTheReadings() {
    let old = HealthData.Biometrics(
      hrBpm: nil, hrvSdnnMs: 60, spo2Pct: nil, respRateRpm: nil, dateTime: "2026-11-29T06:00:00.000Z", externalId: "hk:x")
    let days = HealthData.touchedDays(bio: [old], sleep: nil, workouts: [], today: Self.day, in: Self.utc)
    #expect(
      days == [LocalDate("2026-11-29")!, Self.day],
      "an old reading rebuilds its own day AND today, whose baseline window contains it")
  }

  // MARK: - E1 manual soreness / illness survive later Health rows

  static func bioRow(_ at: String, source: String, soreness: Double? = nil, ill: Bool = false, sdnn: Double? = nil, hr: Double? = nil)
    -> JSONValue
  {
    .object([
      "date_time": .string(at), "source": .string(source),
      "soreness_1_10": soreness.map { .number($0) } ?? .null, "illness_flag": .bool(ill),
      "hrv_sdnn_ms": sdnn.map { .number($0) } ?? .null, "hrv_rmssd_ms": .null, "hr_bpm": hr.map { .number($0) } ?? .null,
    ])
  }

  @Test func healthRowSyncedLaterDoesNotHideManualEntry() {
    // newest first, like the query
    let rows = [
      Self.bioRow("2026-12-04T10:00:00.000Z", source: "apple_health", sdnn: 55, hr: 54),
      Self.bioRow("2026-12-04T08:00:00.000Z", source: "manual", soreness: 8, ill: true),
    ]
    let r = DailyLog.selfReport(rows)
    #expect(r.soreness == 8)
    #expect(r.illness)
  }

  @Test func latestManualStatementWins() {
    let rows = [
      Self.bioRow("2026-12-04T12:00:00.000Z", source: "manual", soreness: nil, ill: false),
      Self.bioRow("2026-12-04T08:00:00.000Z", source: "manual", soreness: 6, ill: true),
    ]
    let r = DailyLog.selfReport(rows)
    #expect(!r.illness, "the user's latest entry says not ill")
    #expect(r.soreness == 6, "soreness comes from the newest manual row that has one")
  }

  @Test func noManualRowMeansUnknownSoreness() {
    let r = DailyLog.selfReport([Self.bioRow("2026-12-04T10:00:00.000Z", source: "apple_health", sdnn: 55)])
    #expect(r.soreness == nil && !r.illness)
  }

  @Test func readinessInputReadsManualFieldsAndKeepsSdnnFamily() {
    var hist: [JSONValue] = []
    for i in 1...10 {
      hist.append(
        Self.bioRow(
          "2026-11-\(String(format: "%02d", 20 + i))T06:00:00.000Z".replacingOccurrences(of: "11-31", with: "12-01"),
          source: "apple_health", sdnn: 60, hr: 55))
    }
    hist = Array(hist.prefix(9))  // 21/11 … 29/11
    let today = [
      Self.bioRow("2026-12-04T09:00:00.000Z", source: "manual", soreness: 8, ill: true),  // newest: manual, no HRV
      Self.bioRow("2026-12-04T06:00:00.000Z", source: "apple_health", sdnn: 40, hr: 62),
    ]
    let s = DailyLog.Sources(
      meals: [], workouts: [], sleeps: [], supplements: [], intakes: [], bio: today, profile: nil, bioHistory: hist + [today[1]],
      load7d: [], load28d: [], sleeps7d: [], water: [])
    let input = DailyLog.readinessInput(sources: s, date: Self.day, now: Self.now, in: Self.utc)
    #expect(input?.sorenessToday == 8)
    #expect(input?.illness == true)
    #expect(input?.hrvToday == 40, "a manual row must not switch the HRV family away from SDNN")
    #expect(input?.hrvHistory28d.count == 9)
  }

  /// 22/12: "chỉ cần giấc ngủ đêm qua" phải đúng với người mới: một đêm, chưa có gì khác.
  @Test func lastNightAloneGivesANewUserAScore() throws {
    let night = JSONValue.object([
      "bedtime": .string("2026-12-03T23:00:00.000Z"), "waketime": .string("2026-12-04T07:00:00.000Z"), "quality": .number(7),
    ])
    func sources(_ sleeps: [JSONValue]) -> DailyLog.Sources {
      DailyLog.Sources(
        meals: [], workouts: [], sleeps: sleeps, supplements: [], intakes: [], bio: [], profile: nil, bioHistory: [],
        load7d: [], load28d: [], sleeps7d: [night], water: [])
    }
    let input = try #require(DailyLog.readinessInput(sources: sources([night]), date: Self.day, now: Self.now, in: Self.utc))
    let r = try #require(ReadinessEngine.compute(input))
    #expect(r.confidence == .low)
    // Đêm hôm kia thì không: điểm hôm nay cần giấc đêm qua.
    #expect(DailyLog.readinessInput(sources: sources([]), date: Self.day, now: Self.now, in: Self.utc) == nil)
  }

  // MARK: - E2 nutrition: no log is unknown, not zero

  @Test func proteinLeftIsUnknownWithoutAnyLoggedFood() {
    #expect(NutritionToday.proteinLeft(.zero, target: 140) == nil)
    #expect(NutritionToday.proteinLeft(NutritionToday.totals(nil), target: 140) == nil)
    let lunch = NutritionToday.Totals(kcal: 600, protein: 40, carbs: 60, fat: 20, fiber: 5)
    #expect(NutritionToday.proteinLeft(lunch, target: 140) == 100)
    #expect(NutritionToday.proteinLeft(lunch, target: 0) == nil)
  }

  @Test func noLoggedFoodNeverTriggersPostWorkoutMeal() {
    let i = DailyPlan.Input(
      date: Self.day, loaded: true, hasSchedule: true, today: .rest, doneToday: ["t1"],
      proteinLeftG: NutritionToday.proteinLeft(.zero, target: 140))
    #expect(DailyPlan.decide(i).action == .progress)
  }

  // MARK: - E2 Koa never comments on calories or "not eaten yet"

  @Test func koaHasNoCalorieOrEmptyStomachReason() {
    let names = KoaMood.Reason.allCases.map(\.rawValue)
    #expect(!names.contains("overate") && !names.contains("emptyLate"))
  }
}
