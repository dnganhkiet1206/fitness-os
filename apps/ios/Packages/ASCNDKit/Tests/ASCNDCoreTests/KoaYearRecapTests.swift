import Foundation
import Testing

@testable import ASCNDCore

@Suite struct KoaYearRecapTests {
  private func d(_ text: String) -> LocalDate { LocalDate(text)! }
  private let week = KoaGains.Week(planned: [0, 2, 4], rest: [1, 3, 5, 6])

  @Test func fullYearAggregatesDaysLogsAndMonthsOnce() {
    var days: [KoaGains.Day] = []
    // 12 Mondays and 12 Wednesdays: enough for the year usual-weekday threshold.
    for i in 0..<12 {
      days.append(KoaGains.Day(date: d("2026-01-05").adding(days: i * 7), personalRecord: i == 0))
      days.append(KoaGains.Day(date: d("2026-01-07").adding(days: i * 7), personalRecord: false))
    }
    days += [
      KoaGains.Day(date: d("2026-01-05"), personalRecord: false), // same day, still one training day
      KoaGains.Day(date: d("2026-12-31"), personalRecord: true),
      KoaGains.Day(date: d("2026-12-30"), personalRecord: false, kind: .walk),
      KoaGains.Day(date: d("2027-01-01"), personalRecord: true),
    ]
    let logs: [LocalDate: Set<KoaLogDaysSync.Kind>] = [
      d("2026-01-05"): [.meal, .water],
      d("2026-02-02"): [.sleep],
      d("2026-12-31"): [.meal],
      d("2027-01-01"): [.meal],
    ]
    let recap = KoaYearRecap.recap(
      year: 2026, days: days, week: week, logKinds: logs, today: d("2026-12-31"))

    #expect(recap.months.count == 12)
    #expect(recap.sessions == 25)
    #expect(recap.records == 2)
    #expect(recap.logged == 3 && recap.meals == 2 && recap.water == 1 && recap.sleep == 1)
    #expect(recap.months[0].sessions == 8)
    #expect(recap.months[11].sessions == 1 && recap.months[11].logged == 1)
    #expect(recap.usualDays == [0, 2])
    #expect(recap.firstActiveMonth == KoaMonthRecap.Key(year: 2026, month: 1))
    #expect(recap.steadiestMonth == KoaMonthRecap.Key(year: 2026, month: 1))
    #expect(recap.isPreview)
    #expect(recap.dataAsOf == d("2026-12-31"))
    #expect(recap.highlights.count <= 5)
    #expect(Set(recap.highlights.map(\.id)).count == recap.highlights.count)
  }

  @Test func quietAndLoggedOnlyYearsDoNotInventTraining() {
    let quiet = KoaYearRecap.recap(year: 2026, days: [], week: week, logKinds: [:], today: d("2026-12-04"))
    #expect(quiet.quiet && quiet.sessions == 0 && quiet.logged == 0)
    #expect(KoaYearRecap.line(quiet) == .quiet)

    let logged = KoaYearRecap.recap(
      year: 2026, days: [], week: week,
      logKinds: [d("2026-03-01"): [.meal], d("2026-03-02"): [.water, .sleep]],
      today: d("2026-12-04"))
    #expect(logged.loggedOnly && logged.sessions == 0 && logged.logged == 2)
    #expect(KoaYearRecap.line(logged) == .loggedOnly(logged: 2))
  }

  @Test func previewExcludesFutureAndFinalYearDoesNot() {
    let days = [
      KoaGains.Day(date: d("2026-12-04"), personalRecord: false),
      KoaGains.Day(date: d("2026-12-05"), personalRecord: true),
    ]
    let preview = KoaYearRecap.recap(year: 2026, days: days, week: week, logKinds: [:], today: d("2026-12-04"))
    #expect(preview.sessions == 1 && preview.records == 0 && preview.isPreview)

    let final = KoaYearRecap.recap(year: 2026, days: days, week: week, logKinds: [:], today: d("2027-01-01"))
    #expect(final.sessions == 2 && final.records == 1 && !final.isPreview)
    #expect(final.dataAsOf == d("2026-12-31"))
  }

  @Test func boundaryWeekIsAttributedOnceByMomentDate() {
    // Planned Mon/Wed/Fri. The week beginning Mon 2026-12-28 completes on Fri 2027-01-01,
    // so its full-week moment belongs to 2027, not to the 2026 recap.
    let days = ["2026-12-28", "2026-12-30", "2027-01-01"].map {
      KoaGains.Day(date: d($0), personalRecord: false)
    }
    let recap = KoaYearRecap.recap(year: 2026, days: days, week: week, logKinds: [:], today: d("2027-01-02"))
    #expect(recap.sessions == 2)
    #expect(recap.fullWeeks == 0)
    #expect(recap.months[11].fullWeeks == 0)
  }

  @Test func metricsUseWakeDateThresholdsAndExcludeUnfinishedTodayFromAverages() {
    let tz = TimeZone(identifier: "America/Chicago")!
    var daily: [JSONValue] = []
    var sleep: [JSONValue] = []
    for i in 0..<14 {
      let date = d("2026-01-01").adding(days: i)
      daily.append(.object([
        "id": .string("d\(i)"), "date": .string(date.description),
        "volume_load": .number(100), "readiness_score": .number(80),
        "readiness_explain": .string("recovery"),
      ]))
      // Wake on Jan 2...15; the first night starts in 2025 but belongs to 2026 by wake date.
      let wake = date.adding(days: 1)
      sleep.append(.object([
        "id": .string("s\(i)"),
        "bedtime": .string("\(date)T04:00:00.000Z"),
        "waketime": .string("\(wake)T12:00:00.000Z"),
        "asleep_min": .number(420),
      ]))
    }
    daily += [
      daily[0], // duplicate id must not double-count volume
      .object([
        "id": .string("today"), "date": .string("2026-12-04"), "volume_load": .number(50),
        "readiness_score": .number(10), "readiness_explain": .string("recovery"),
      ]),
      .object([
        "id": .string("future"), "date": .string("2026-12-05"), "volume_load": .number(999),
        "readiness_score": .number(100), "readiness_explain": .string("recovery"),
      ]),
      .object([
        "id": .string("no-signal"), "date": .string("2026-02-01"), "volume_load": .number(0),
        "readiness_score": .number(100), "readiness_explain": .string("load-only"),
      ]),
    ]
    sleep.append(.object([
      "id": .string("next-year"), "bedtime": .string("2027-01-01T04:00:00.000Z"),
      "waketime": .string("2027-01-01T12:00:00.000Z"), "asleep_min": .number(600),
    ]))

    let metrics = KoaYearRecap.metrics(
      dailyLogs: daily, sleepLogs: sleep, year: 2026, today: d("2026-12-04"), in: tz,
      recoverySignal: { $0 == "recovery" }, truncated: true)
    #expect(metrics.volumeLoad == 1450)
    #expect(metrics.readinessDays == 14 && metrics.readinessAverage == 80)
    #expect(metrics.sleepNights == 14 && metrics.sleepAverageMinutes == 420)
    #expect(metrics.truncated)
  }

  @Test func metricsBelowThresholdShowCountsWithoutAverages() {
    let daily: [JSONValue] = (0..<13).map { i in
      .object([
        "id": .string("d\(i)"), "date": .string(d("2026-01-01").adding(days: i).description),
        "volume_load": .number(10), "readiness_score": .number(90),
        "readiness_explain": .string("recovery"),
      ])
    }
    let metrics = KoaYearRecap.metrics(
      dailyLogs: daily, sleepLogs: [], year: 2026, today: d("2026-12-04"),
      in: TimeZone(identifier: "Asia/Ho_Chi_Minh")!, recoverySignal: { _ in true })
    #expect(metrics.volumeLoad == 130)
    #expect(metrics.readinessDays == 13 && metrics.readinessAverage == nil)
    #expect(metrics.sleepNights == 0 && metrics.sleepAverageMinutes == nil)
  }

  @Test func readsArePagedAndBoundedToTheYear() {
    let reads = KoaYearRecap.reads(
      userId: "u1", year: 2026, in: TimeZone(identifier: "America/Chicago")!)
    let daily = reads.daily(2)
    let sleep = reads.sleep(1)
    #expect(daily.table == "daily_logs" && daily.limit == KoaGainsSync.pageSize)
    #expect(daily.offset == 2 * KoaGainsSync.pageSize)
    #expect(sleep.table == "sleep_logs" && sleep.offset == KoaGainsSync.pageSize)
    #expect(daily.columns.contains("readiness_explain"))
    #expect(sleep.columns.contains("waketime"))
  }
}

/// Tháng 12 nói về năm đang chạy, từ tháng 1 tới tháng 11 nói về năm vừa xong (22/12).
@Test func theRecapFollowsTheCalendar() {
  func year(_ d: String) -> Int { KoaYearRecap.year(on: LocalDate(d)!) }
  #expect(year("2026-12-22") == 2026 && year("2027-01-01") == 2026 && year("2027-11-30") == 2026)
  #expect(year("2027-12-01") == 2027 && year("2028-01-05") == 2027)
  #expect(year("2026-03-01") == 2026, "chưa có năm nào trước đó")
}
