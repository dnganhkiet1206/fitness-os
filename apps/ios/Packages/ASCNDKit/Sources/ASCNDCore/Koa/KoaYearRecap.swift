public import Foundation
public import Observation

/// A calendar-year recap with Koa, recomputed from stored training and logging data.
///
/// Recap năm với Koa (Kiệt duyệt 04/12/2026): mọi số tính lại từ dữ liệu đã có, không bảng,
/// không migration, không snapshot. Chỉ ghi nhận việc đã làm; không chấm điểm năm, không so
/// năm tốt/xấu, không calo/cân nặng và không thưởng.
public enum KoaYearRecap {
  public static let minReadinessDays = 14
  public static let minSleepNights = 14
  public static let usualMinimumSessions = 12
  public static let usualMinimumPerWeekday = 4

  /// The first year the app has a recap for.
  public static let firstYear = 2026

  /// The year the recap is about: the running year in December (a preview), the finished year from January to
  /// November.
  ///
  /// Năm của trang tổng kết (22/12). Trước số 2026 viết cứng ở ba chỗ, nên tháng 12/2027 vẫn hiện năm 2026.
  public static func year(on today: LocalDate) -> Int {
    Swift.max(firstYear, today.month == 12 ? today.year : today.year - 1)
  }

  public struct Month: Sendable, Hashable, Identifiable {
    public let key: KoaMonthRecap.Key
    /// Distinct non-walk training days in this month.
    public let sessions: Int
    public let logged: Int
    public let records: Int
    public let fullWeeks: Int
    public let rankUps: [Int]
    public let tierUps: [Int]

    public var id: String { key.id }
    public var quiet: Bool { sessions == 0 && logged == 0 }
  }

  /// Daily-log and sleep-log metrics for the same calendar year.
  public struct Metrics: Sendable, Hashable {
    public let volumeLoad: Double
    public let readinessAverage: Double?
    public let readinessDays: Int
    public let sleepAverageMinutes: Double?
    public let sleepNights: Int
    /// True when a paged read hit its safety cap, so the page must not present totals as complete.
    public let truncated: Bool

    public init(
      volumeLoad: Double, readinessAverage: Double?, readinessDays: Int,
      sleepAverageMinutes: Double?, sleepNights: Int, truncated: Bool = false
    ) {
      self.volumeLoad = volumeLoad
      self.readinessAverage = readinessAverage
      self.readinessDays = readinessDays
      self.sleepAverageMinutes = sleepAverageMinutes
      self.sleepNights = sleepNights
      self.truncated = truncated
    }
  }

  public struct Recap: Sendable, Hashable {
    public let year: Int
    public let months: [Month]
    /// Distinct non-walk training days in the year.
    public let sessions: Int
    public let records: Int
    public let fullWeeks: Int
    public let rankUps: [Int]
    public let tierUps: [Int]
    public let logged: Int
    public let meals: Int
    public let water: Int
    public let sleep: Int
    /// Training days by weekday, Monday first.
    public let weekdays: [Int]
    public let highlights: [KoaJourney.Moment]
    public let firstActiveMonth: KoaMonthRecap.Key?
    public let steadiestMonth: KoaMonthRecap.Key?
    public let metrics: Metrics?
    public let dataAsOf: LocalDate
    public let isPreview: Bool

    public var quiet: Bool { sessions == 0 && logged == 0 }
    public var loggedOnly: Bool { sessions == 0 && logged > 0 }

    /// Two most consistent weekdays, only with enough year data to say so honestly.
    public var usualDays: [Int] {
      guard sessions >= usualMinimumSessions else { return [] }
      let ranked = weekdays.enumerated()
        .filter { $0.element >= usualMinimumPerWeekday }
        .sorted { $0.element != $1.element ? $0.element > $1.element : $0.offset < $1.offset }
      guard ranked.count >= 2 else { return [] }
      return ranked.prefix(2).map(\.offset).sorted()
    }
  }

  public enum Line: Sendable, Hashable {
    case quiet
    case loggedOnly(logged: Int)
    case usual(days: [Int])
    case sessions(Int)
  }

  public static func line(_ recap: Recap) -> Line {
    if recap.quiet { return .quiet }
    if recap.loggedOnly { return .loggedOnly(logged: recap.logged) }
    let usual = recap.usualDays
    if !usual.isEmpty { return .usual(days: usual) }
    return .sessions(recap.sessions)
  }

  /// Builds the year from the already-loaded Gains history. Moments and tier steps are
  /// computed once for the whole history, then attributed to the year/month containing
  /// each moment date; this avoids losing highlights or double-counting boundary weeks.
  public static func recap(
    year: Int, days: [KoaGains.Day], week: KoaGains.Week,
    logKinds: [LocalDate: Set<KoaLogDaysSync.Kind>], today: LocalDate, metrics: Metrics? = nil
  ) -> Recap {
    let first = LocalDate("\(year)-01-01")!
    let nextYear = LocalDate("\(year + 1)-01-01")!
    func inYear(_ date: LocalDate) -> Bool { date >= first && date < nextYear && date <= today }

    let trained = Set(days.lazy.filter { $0.kind != .walk && inYear($0.date) }.map(\.date))
    let logs = logKinds.filter { inYear($0.key) && !$0.value.isEmpty }
    let moments = KoaJourney.moments(days, week: week, logged: Set(logKinds.keys), today: today)
      .filter { inYear($0.date) && $0.kind != .monthDone }
    let steps = KoaJourney.steps(days, week: week, today: today).filter { inYear($0.date) && $0.tier > 1 }

    var weekdays = Array(repeating: 0, count: 7)
    for date in trained { weekdays[WorkoutPlanning.routineIndex(date)] += 1 }

    let months = (1...12).map { month -> Month in
      let key = KoaMonthRecap.Key(year: year, month: month)
      let monthMoments = moments.filter { key.contains($0.date) }
      return Month(
        key: key,
        sessions: trained.filter { key.contains($0) }.count,
        logged: logs.keys.filter { key.contains($0) }.count,
        records: monthMoments.filter { $0.kind == .record }.count,
        fullWeeks: monthMoments.filter { $0.kind == .fullWeek || $0.kind == .firstFullWeek }.count,
        rankUps: monthMoments.filter { $0.kind == .rankUp }.map(\.value).sorted(),
        tierUps: steps.filter { key.contains($0.date) }.map(\.step))
    }

    let highlights = moments
      .sorted { KoaMonthRecap.rank($0) != KoaMonthRecap.rank($1)
        ? KoaMonthRecap.rank($0) < KoaMonthRecap.rank($1)
        : $0.date < $1.date }
      .prefix(5)
    let activeMonths = months.filter { !$0.quiet }
    let steadiest = months.filter { $0.sessions > 0 }.max {
      if $0.sessions != $1.sessions { return $0.sessions < $1.sessions }
      if $0.logged != $1.logged { return $0.logged < $1.logged }
      return $0.key > $1.key
    }?.key

    return Recap(
      year: year,
      months: months,
      sessions: trained.count,
      records: moments.filter { $0.kind == .record }.count,
      fullWeeks: moments.filter { $0.kind == .fullWeek || $0.kind == .firstFullWeek }.count,
      rankUps: moments.filter { $0.kind == .rankUp }.map(\.value).sorted(),
      tierUps: steps.map(\.step),
      logged: logs.count,
      meals: logs.values.filter { $0.contains(.meal) }.count,
      water: logs.values.filter { $0.contains(.water) }.count,
      sleep: logs.values.filter { $0.contains(.sleep) }.count,
      weekdays: weekdays,
      highlights: Array(highlights),
      firstActiveMonth: activeMonths.first?.key,
      steadiestMonth: steadiest,
      metrics: metrics,
      dataAsOf: min(today, LocalDate("\(year)-12-31")!),
      isPreview: today < nextYear)
  }

  public struct Reads: Sendable {
    public let daily: @Sendable (Int) -> RowQuery
    public let sleep: @Sendable (Int) -> RowQuery
  }

  /// Paged reads for volume/readiness (`daily_logs`) and sleep (`sleep_logs`).
  /// Sleep is attributed by wake date, matching WeeklyReview.
  public static func reads(userId: String, year: Int, in tz: TimeZone) -> Reads {
    let me = RowQuery.Filter.eq("user_id", .string(userId))
    let first = LocalDate("\(year)-01-01")!
    let next = LocalDate("\(year + 1)-01-01")!
    let start = DailyLog.dayRange(first, in: tz).start
    let stop = DailyLog.dayRange(next, in: tz).start
    return Reads(
      daily: { page in
        RowQuery(
          table: "daily_logs", columns: "id, date, volume_load, readiness_score, readiness_explain",
          filters: [me, .gte("date", .string(first.description)), .lt("date", .string(next.description))],
          order: RowQuery.Order(column: "date", ascending: true),
          limit: KoaGainsSync.pageSize, offset: page * KoaGainsSync.pageSize)
      },
      sleep: { page in
        RowQuery(
          table: "sleep_logs", columns: "id, bedtime, waketime, asleep_min, deep_min, rem_min, light_min",
          filters: [me, .gte("waketime", .string(start)), .lt("waketime", .string(stop))],
          order: RowQuery.Order(column: "waketime", ascending: true),
          limit: KoaGainsSync.pageSize, offset: page * KoaGainsSync.pageSize)
      })
  }

  /// Summarizes metric rows. Totals include today; averages exclude the unfinished
  /// current day while the year is still running.
  public static func metrics(
    dailyLogs: [JSONValue], sleepLogs: [JSONValue], year: Int, today: LocalDate, in tz: TimeZone,
    recoverySignal: (String?) -> Bool, truncated: Bool = false
  ) -> Metrics {
    let first = LocalDate("\(year)-01-01")!
    let next = LocalDate("\(year + 1)-01-01")!
    func inYear(_ date: LocalDate) -> Bool { date >= first && date < next && date <= today }

    var seenDaily = Set<String>()
    let daily = dailyLogs.filter { row in
      guard let date = row["date"]?.stringValue.flatMap(LocalDate.init), inYear(date) else { return false }
      if let id = row["id"]?.stringValue { return seenDaily.insert(id).inserted }
      return true
    }
    let volume = daily.reduce(0.0) { sum, row in
      let value = row["volume_load"]?.doubleValue ?? 0
      return sum + (value.isFinite && value > 0 ? value : 0)
    }
    let finishedDaily = daily.filter {
      guard let date = $0["date"]?.stringValue.flatMap(LocalDate.init) else { return false }
      return today >= next || date < today
    }
    let readiness = finishedDaily.compactMap { row -> Double? in
      guard let score = row["readiness_score"]?.doubleValue, score.isFinite, score > 0,
        recoverySignal(row["readiness_explain"]?.stringValue)
      else { return nil }
      return score
    }

    var seenSleep = Set<String>()
    let sleep = sleepLogs.compactMap { row -> (date: LocalDate, minutes: Double)? in
      guard let day = LocalDate(DailyLog.localDay(row["waketime"], tz)), inYear(day),
        today >= next || day < today
      else { return nil }
      if let id = row["id"]?.stringValue, !seenSleep.insert(id).inserted { return nil }
      let minutes = DailyLog.asleepMinutes(row)
      guard minutes.isFinite, minutes > 0 else { return nil }
      return (day, minutes)
    }

    return Metrics(
      volumeLoad: volume,
      readinessAverage: readiness.count >= minReadinessDays
        ? readiness.reduce(0, +) / Double(readiness.count) : nil,
      readinessDays: readiness.count,
      sleepAverageMinutes: sleep.count >= minSleepNights
        ? sleep.reduce(0) { $0 + $1.minutes } / Double(sleep.count) : nil,
      sleepNights: sleep.count,
      truncated: truncated)
  }
}

/// Loads the metric half of one account's year recap. A failed source fails the
/// page rather than presenting a partial recap as complete.
@MainActor @Observable
public final class KoaYearRecapBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed
    case ready(KoaYearRecap.Metrics)
  }

  public let year: Int
  public private(set) var phase: Phase = .loading

  @ObservationIgnored private let userId: String
  @ObservationIgnored private let today: LocalDate
  @ObservationIgnored private let store: any RowStore
  @ObservationIgnored private let copy: ReadinessCard.Copy
  @ObservationIgnored private let tz: TimeZone
  @ObservationIgnored private var generation = 0

  public init(
    userId: String, year: Int, today: LocalDate, store: any RowStore,
    copy: ReadinessCard.Copy, in tz: TimeZone
  ) {
    self.userId = userId
    self.year = year
    self.today = today
    self.store = store
    self.copy = copy
    self.tz = tz
  }

  public func load() async {
    generation += 1
    let mine = generation
    phase = .loading
    let reads = KoaYearRecap.reads(userId: userId, year: year, in: tz)
    do {
      async let daily = KoaGainsSync.readAll(store, reads.daily)
      async let sleep = KoaGainsSync.readAll(store, reads.sleep)
      let (dailyRows, dailyTruncated) = try await daily
      let (sleepRows, sleepTruncated) = try await sleep
      guard mine == generation else { return }
      phase = .ready(KoaYearRecap.metrics(
        dailyLogs: dailyRows, sleepLogs: sleepRows, year: year, today: today, in: tz,
        recoverySignal: { ReadinessCard.hasRecoverySignal($0, copy: copy) },
        truncated: dailyTruncated || sleepTruncated))
    } catch {
      guard mine == generation else { return }
      phase = .failed
    }
  }
}
