@testable import ASCNDCore
import Foundation
import Testing

/// Hiệu chỉnh mục tiêu = `smart-goals.tsx` + `adaptive-tdee.ts` @ fac9ac2
/// (`Fixtures/smart-goals-golden.json`, `gen-smart-goals.mjs` — chạy chính mã RN).
struct SmartGoalsGoldenTests {
  static func root() throws -> JSONValue {
    let url = try #require(
      Bundle.module.url(forResource: "smart-goals-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func adultProfile(_ profile: JSONValue?) -> JSONValue? {
    guard let profile, case .object(var fields) = profile else { return profile }
    fields["dob"] = .string("2000-01-01")
    fields["dob_confirmed"] = .bool(true)
    return .object(fields)
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  static func num(_ v: JSONValue?) -> Double? {
    if case .number(let n)? = v { return n }
    return nil
  }

  static func check(_ r: Result<AdaptiveTDEE.Estimate, AdaptiveTDEE.Refusal>, _ want: JSONValue?, _ ctx: String) {
    switch r {
    case .success(let e):
      #expect(want?["ok"] == .bool(true), "\(ctx)")
      #expect(Double(e.measured) == num(want?["measured"]), "\(ctx)")
      #expect(Double(e.meanIntake) == num(want?["meanIntake"]), "\(ctx)")
      #expect(e.kgPerWeek == num(want?["kgPerWeek"]), "\(ctx)")
      #expect(Double(e.loggedDays) == num(want?["loggedDays"]), "\(ctx)")
      #expect(Double(e.weighIns) == num(want?["weighIns"]), "\(ctx)")
    case .failure(let why):
      #expect(want?["ok"] == .bool(false), "\(ctx)")
      #expect(want?["reason"]?.stringValue == why.rawValue, "\(ctx)")
    }
  }

  @Test func everyScreenCaseMatchesRN() throws {
    let root = try Self.root()
    let cases = Self.array(root["cases"])
    #expect(cases.count == 260)
    var suggested = 0
    for c in cases {
      let today = try #require(LocalDate(c["today"]?.stringValue ?? ""))
      #expect(SmartGoals.weightQuery(userId: "u", today: today).filters.contains(.gte("date", c["weightFrom"]!)))
      #expect(SmartGoals.dailyQuery(userId: "u", today: today).filters.contains(.gte("date", c["dailyFrom"]!)))
      let profile = Self.adultProfile(c["profile"] == .null ? nil : c["profile"])
      let daily = Self.array(c["daily"])
      let a = SmartGoals.analyse(weights: Self.array(c["weights"]), daily: daily, profile: profile, today: today)
      let want = c["analysis"]
      if let a {
        let w = try #require(want, "\(c)")
        #expect(a.weeks.map(\.label) == Self.array(w["weeks"]).compactMap(\.stringValue), "\(c)")
        for (g, v) in zip(a.weeks, Self.array(w["values"])) {
          #expect(abs(g.kg - (Self.num(v) ?? .nan)) < 1e-9, "\(c)")
        }
        let labels = Self.array(w["weeks"]).compactMap(\.stringValue)
        let weekNumbers = labels.compactMap { Int($0.dropFirst()) }
        let elapsedWeeks = weekNumbers.count >= 2 ? weekNumbers[weekNumbers.count - 1] - weekNumbers[weekNumbers.count - 2] : 1
        let expectedRate = (Self.num(w["weeklyChange"]) ?? .nan) / Double(max(elapsedWeeks, 1))
        #expect(abs(a.weeklyChange - expectedRate) < 1e-9, "\(c)")
        #expect(a.onTrack == (a.weeklyChange >= a.targetMin && a.weeklyChange <= a.targetMax), "\(c)")
        #expect(a.targetMin == Self.num(w["targetMin"]))
        #expect(a.targetMax == Self.num(w["targetMax"]))
        #expect(a.goal == w["goal"]?.stringValue)
        #expect(Double(a.currentCal) == Self.num(w["currentCal"]), "\(c)")
        let hasThreeContiguousWeeks = weekNumbers.count >= 3
          && weekNumbers.suffix(3).last! - weekNumbers.suffix(3).first! == 2
        if hasThreeContiguousWeeks || a.fromMeasurement {
          #expect(a.twoWeekDeviation == (w["twoWeekDeviation"] == .bool(true)), "\(c)")
          #expect(Double(a.calorieAdjustment) == Self.num(w["calorieAdjustment"]), "\(c)")
        } else {
          #expect(!a.twoWeekDeviation && a.calorieAdjustment == 0, "sparse weeks must not trigger a two-week adjustment")
        }
        #expect(a.fromMeasurement == (w["fromMeasurement"] == .bool(true)))
        #expect(Double(a.measuredDays) == Self.num(w["measuredDays"]))
        Self.check(a.estimate, w["measured"], "\(c)")
        let kg = [a.weeklyChange, a.targetMin, a.targetMax].map { SmartGoals.signed($0, unit: .kg) }
        let lbs = [a.weeklyChange, a.targetMin, a.targetMax].map { SmartGoals.signed($0, unit: .lbs) }
        if elapsedWeeks == 1 {
          #expect(kg == Self.array(w["text"]?["kg"]).compactMap(\.stringValue), "\(c)")
          #expect(lbs == Self.array(w["text"]?["lbs"]).compactMap(\.stringValue), "\(c)")
        }
        if a.suggests { suggested += 1 }
      } else {
        #expect(want == .null, "\(c)")
      }
      // Protein intentionally diverges from the legacy golden: rows with no
      // positive kcal/macros are missing data, not low-protein days.
      let p = SmartGoals.protein(daily: daily, profile: profile, today: LocalDate("2026-10-09")!)
      let logged = daily.filter {
        let kcal = JS.number($0["kcal"]), protein = JS.number($0["protein_g"])
        let carbs = JS.number($0["carbs_g"]), fat = JS.number($0["fat_g"])
        return (kcal.isFinite && kcal > 0) || (protein.isFinite && protein > 0)
          || (carbs.isFinite && carbs > 0) || (fat.isFinite && fat > 0)
      }
      if !logged.isEmpty, let profile, profile != .null {
        let proteinMeasured = logged.filter { row in
          guard let raw = row["protein_g"], raw != .null else { return false }
          return JS.number(raw).isFinite
        }
        #expect(p?.totalDays == proteinMeasured.count, "only days with a present, finite protein value count")
        #expect(p?.lowDays == proteinMeasured.filter {
          JS.number($0["protein_g"]) < (JS.number(profile["macro_protein_g"]) > 0 ? JS.number(profile["macro_protein_g"]) : 150) * 0.7
        }.count)
      } else {
        #expect(p == nil)
      }
    }
    #expect(suggested > 20)
  }

  @Test func adaptiveRefusesAndMeasuresLikeRN() throws {
    let root = try Self.root()
    let cases = Self.array(root["adaptive"])
    #expect(cases.count == 13)
    for c in cases {
      let intake = Self.array(c["intake"]).map {
        AdaptiveTDEE.DayIntake(date: $0["date"]?.stringValue ?? "", kcal: Self.num($0["kcal"]) ?? .nan)
      }
      let weights = Self.array(c["weights"]).map {
        AdaptiveTDEE.WeighIn(date: $0["date"]?.stringValue ?? "", kg: Self.num($0["kg"]) ?? .nan)
      }
      Self.check(AdaptiveTDEE.estimate(intake: intake, weights: weights), c["result"], "\(c)")
    }
    for w in Self.array(root["worth"]) {
      let got = AdaptiveTDEE.worthMentioning(Self.num(w["measured"]) ?? .nan, Self.num(w["target"]) ?? .nan)
      #expect(got == (w["worth"] == .bool(true)))
    }
  }

  /// Đi đúng hướng mà ngoài dải là chuyện nhịp, không phải lệch (22/12).
  @Test func movingTheRightWayIsAMatterOfPace() throws {
    let today = LocalDate("2026-12-22")!
    func pace(_ goal: String, _ change: Double) throws -> SmartGoals.Pace {
      let weights: [JSONValue] = [("2026-12-14", 80.0), ("2026-12-16", 80.0), ("2026-12-21", 80.0 + change)].map {
        .object(["date": .string($0.0), "weight_kg": .number($0.1)])
      }
      let profile = Self.adultProfile(.object(["goal": .string(goal), "sex": .string("male"), "tdee_target_kcal": .number(2600)]))
      return try #require(SmartGoals.analyse(weights: weights, daily: [], profile: profile, today: today)).pace
    }
    #expect(try pace("bulk", 0.2) == .slow && pace("bulk", 0.3) == .onTrack && pace("bulk", 0.9) == .fast)
    #expect(try pace("bulk", -0.3) == .offTrack && pace("bulk", 0) == .offTrack)
    #expect(try pace("cut", -0.1) == .slow && pace("cut", -0.5) == .onTrack && pace("cut", -1.2) == .fast)
    #expect(try pace("cut", 0.4) == .offTrack)
    #expect(try pace("maintain", 0.05) == .onTrack && pace("maintain", 0.4) == .offTrack && pace("maintain", -0.4) == .offTrack)
  }

  @Test func adultEligibilityRequiresAValidDOB() {
    let today = LocalDate("2026-12-09")!
    #expect(SmartGoals.isAdult(dob: "2008-12-09", dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: "2008-12-10", dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: "2009-12-09", dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: nil, dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: "not-a-date", dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: "2027-01-01", dobConfirmed: true, today: today))
    #expect(!SmartGoals.isAdult(dob: "2000-01-01", dobConfirmed: false, today: today))
  }

  @Test func proteinSkipsDaysWithoutAnyNutritionData() {
    let daily: [JSONValue] = [
      .object(["date": .string("2026-10-01"), "kcal": .number(2400), "protein_g": .number(120)]),
      .object(["date": .string("2026-10-02"), "kcal": .number(0), "protein_g": .number(0)]),
      .object(["date": .string("2026-10-03"), "kcal": .number(0), "protein_g": .number(0)]),
    ]
    let profile: JSONValue = .object([
      "dob": .string("2000-01-01"), "dob_confirmed": .bool(true), "macro_protein_g": .number(150),
    ])
    let p = SmartGoals.protein(daily: daily, profile: profile, today: LocalDate("2026-10-09")!)
    #expect(p?.totalDays == 1)
    #expect(p?.lowDays == 0)
  }

  @Test func proteinIgnoresNullButCountsExplicitZero() {
    let today = LocalDate("2026-12-09")!
    let daily: [JSONValue] = [
      .object(["date": .string("2026-12-01"), "kcal": .number(2200), "protein_g": .null]),
      .object(["date": .string("2026-12-02"), "kcal": .number(2100), "protein_g": .number(0)]),
      .object(["date": .string("2026-12-03"), "kcal": .number(2300), "protein_g": .number(120)]),
      .object(["date": .string("2026-12-04"), "kcal": .number(2000)]),
    ]
    let profile: JSONValue = .object([
      "dob": .string("2000-01-01"), "dob_confirmed": .bool(true), "macro_protein_g": .number(150),
    ])
    let p = SmartGoals.protein(daily: daily, profile: profile, today: today)
    #expect(p?.totalDays == 2, "NULL/missing protein is not a measured protein day")
    #expect(p?.lowDays == 1, "an explicitly recorded 0 g protein remains a valid low-protein day")
  }

  @Test func adultOnlyProteinGuidanceIsHiddenForMinorsAndUnknownDOB() {
    let today = LocalDate("2026-12-09")!
    let daily: [JSONValue] = [.object(["kcal": .number(2200), "protein_g": .number(120)])]
    let minor: JSONValue = .object(["dob": .string("2010-01-01"), "dob_confirmed": .bool(true), "macro_protein_g": .number(130)])
    let unknown: JSONValue = .object(["macro_protein_g": .number(130)])
    #expect(SmartGoals.protein(daily: daily, profile: minor, today: today) == nil)
    #expect(SmartGoals.protein(daily: daily, profile: unknown, today: today) == nil)
  }

  @Test func weekStartsOnMondayAndSundayClosesIt() {
    let sunday = LocalDate("2026-10-11")!
    #expect(SmartGoals.weekStart(sunday) == LocalDate("2026-10-05"))
    #expect(SmartGoals.weekStart(LocalDate("2026-10-05")!) == LocalDate("2026-10-05"))
    #expect(SmartGoals.weekStart(LocalDate("2026-10-10")!) == LocalDate("2026-10-05"))
    #expect(SmartGoals.weekStart(LocalDate("1970-01-01")!) == LocalDate("1969-12-29"))
  }

  @Test func infiniteNumbersAreRefusedNotCrashed() {
    let intake = (1...12).map { AdaptiveTDEE.DayIntake(date: "2026-09-\(10 + $0)", kcal: $0 == 1 ? .infinity : 2000) }
    let weights = ["01", "03", "05", "07", "09", "12"].map { AdaptiveTDEE.WeighIn(date: "2026-09-\($0)", kg: 80) }
    guard case .success(let e) = AdaptiveTDEE.estimate(intake: intake, weights: weights) else {
      Issue.record("11 ngày hữu hạn vẫn đủ")
      return
    }
    #expect(e.loggedDays == 11)
    #expect(e.measured == 2000)
  }
}

@MainActor
struct SmartGoalsBookTests {
  final class Rows: RowStore, @unchecked Sendable {
    var tables: [String: [JSONValue]] = [:]
    var fail = false
    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      if fail { throw RowStoreError(code: nil, message: "down") }
      return tables[q.table] ?? []
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
      -> Int
    { 0 }
  }

  @Test func readsThreeTablesAndKeepsNumbersOnAFailedReload() async {
    let rows = Rows()
    let w = { (d: String, kg: Double) in JSONValue.object(["date": .string(d), "weight_kg": .number(kg)]) }
    rows.tables["weight_logs"] = [w("2026-09-22", 80), w("2026-09-29", 79.6), w("2026-10-06", 79.2)]
    rows.tables["daily_logs"] = [.object(["date": .string("2026-10-08"), "kcal": .number(2000), "protein_g": .number(90)])]
    rows.tables["profiles"] = [
      .object(["dob": .string("2000-01-01"), "dob_confirmed": .bool(true), "goal": .string("cut"), "sex": .string("female"), "macro_protein_g": .number(140), "units_weight": .string("lbs")])
    ]
    let book = SmartGoalsBook(userId: "u", today: LocalDate("2026-10-09")!, store: rows)
    await book.load()
    guard case .ready(let s) = book.phase else {
      Issue.record("\(book.phase)")
      return
    }
    #expect(s.goal == "cut")
    #expect(s.unit == .lbs)
    #expect(s.analysis?.weeks.map(\.label) == ["W2", "W3", "W4"])
    #expect(s.protein == SmartGoals.Protein(target: 140, perMeal: 35, lowDays: 1, totalDays: 1))
    rows.fail = true
    await book.load()
    #expect(book.phase == .ready(s))
  }

  @Test func firstReadFailingIsAnErrorNotNoData() async {
    let rows = Rows()
    rows.fail = true
    let book = SmartGoalsBook(userId: "u", today: LocalDate("2026-10-09")!, store: rows)
    await book.load()
    #expect(book.phase == .failed)
  }
}
