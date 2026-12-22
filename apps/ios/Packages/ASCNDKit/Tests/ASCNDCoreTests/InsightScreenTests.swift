@testable import ASCNDCore
import Foundation
import Testing

/// Màn "Tiến bộ từng bài" (#527 Phase 2) so với RN @ fac9ac2
/// (`Fixtures/insight-screen-golden.json`, sinh bằng
/// `tools/insights-golden/gen-insight-screen.mjs`): `planKeys` biên dịch từ
/// `plan-exercises.ts`, `groupOf` / `headline` / `seriesText` chép nguyên văn
/// từ `exercise-insight.tsx`.
struct InsightScreenGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(
      Bundle.module.url(forResource: "insight-screen-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  @Test func planKeysMatchRN() throws {
    let cases = Self.array(try Self.golden()["scope"])
    #expect(cases.count == 60)
    for c in cases {
      let today = try #require(LocalDate(c["date"]?.stringValue ?? ""))
      let days = Self.array(c["days"]).map {
        RoutineDay(
          dayOfWeek: $0["day_of_week"]?.intValue ?? -1, isRest: $0["is_rest"]?.boolValue ?? false,
          templateId: $0["template_id"]?.stringValue)
      }
      let templates = Self.array(c["templates"]).map { t in
        WorkoutTemplate(
          id: t["id"]?.stringValue ?? "", name: "",
          exercises: Self.array(t["exercises"]).map {
            TemplateExercise(exerciseName: $0["exerciseName"]?.stringValue ?? "", sets: 1, reps: 1, weightKg: 0)
          })
      }
      for scope in InsightScreen.Scope.allCases {
        let got = InsightScreen.planKeys(scope, days: days, templates: templates, today: today).map { $0.sorted() }
        let want: [String]? = {
          guard case .array(let a)? = c["keys"]?[scope.rawValue] else { return nil }
          return a.compactMap(\.stringValue)
        }()
        #expect(got == want, "\(c["date"]?.stringValue ?? "") \(scope)")
      }
    }
  }

  static func bestSet(_ v: JSONValue) -> ExerciseTrend.Evidence.BestSet {
    .init(
      weightKg: v["weightKg"]?.doubleValue, reps: v["reps"]?.intValue, durationSec: v["durationSec"]?.intValue,
      bodyweightKg: v["bodyweightKg"]?.doubleValue)
  }

  static func insight(_ v: JSONValue) -> ExerciseInsight {
    var evidence: [ExerciseTrend.Evidence] = []
    for e in array(v["evidence"]) {
      switch e["kind"]?.stringValue {
      case "best-sets": evidence.append(.bestSets(array(e["values"]).map(bestSet)))
      case "volatile": evidence.append(.volatile(spread: e["spread"]?.doubleValue ?? 0))
      default: break
      }
    }
    return ExerciseInsight(
      exerciseKey: "x", exerciseName: "X", kind: .compound, lastTrainedDays: nil, stale: v["stale"]?.boolValue ?? false,
      trend: ExerciseTrend.Trend(rawValue: v["trend"]?.stringValue ?? "") ?? .stable, readiness: .maintain,
      confidence: .none, sessions: 0, current: nil, previous: nil, changePct: nil, unit: .kg,
      bestWeightKg: v["bestWeightKg"]?.doubleValue, bestReps: v["bestReps"]?.intValue, bestE1rmKg: nil,
      bestDurationSec: v["bestDurationSec"]?.intValue, evidence: evidence, generatedAt: EpochMillis(0))
  }

  @Test func groupHeadlineAndSeriesMatchRN() throws {
    let cases = Self.array(try Self.golden()["cards"])
    #expect(cases.count == 120)
    var compared = 0
    for (n, c) in cases.enumerated() {
      let i = Self.insight(try #require(c["insight"]))
      #expect(InsightScreen.group(i).rawValue == c["group"]?.stringValue, "#\(n)")
      let values = Self.array(Self.array(c["insight"]?["evidence"]).first?["values"]).map(Self.bestSet)
      // Bài bodyweight: lệch RN có chủ ý từ 22/12 (không cộng cân nặng người) — `bodyweightIsNeverShownAsLoad`.
      if i.kind == .bodyweight || values.contains(where: { $0.bodyweightKg != nil }) { continue }
      compared += 1
      for unit in [WeightUnit.kg, .lbs] {
        let key = unit == .kg ? "kg" : "lbs"
        #expect(InsightScreen.headline(i, load: unit.load) == c["headline"]?[key]?.stringValue, "#\(n) \(key)")
        let s = InsightScreen.seriesText(values, load: unit.load)
        #expect(s.prefix == c["series"]?[key]?["prefix"]?.stringValue, "#\(n) \(key)")
        #expect(s.parts == Self.array(c["series"]?[key]?["parts"]).compactMap(\.stringValue), "#\(n) \(key)")
      }
    }
    #expect(compared > 40, "còn đủ ca để so")
  }
}

struct InsightScreenTests {
  /// Một bài (từ chip) thắng phạm vi; `nil` = không lọc.
  @Test func shownPrefersSingleThenScope() {
    let a = InsightScreenGoldenTests.insight(.object(["trend": .string("STABLE")]))
    let list = [a]
    #expect(InsightScreen.shown(list, keys: nil, single: nil).count == 1)
    #expect(InsightScreen.shown(list, keys: [], single: nil).isEmpty)
    #expect(InsightScreen.shown(list, keys: [], single: "x").count == 1)
    #expect(InsightScreen.shown(list, keys: ["x"], single: "y").isEmpty)
  }
}

/// Dải "Lần trước" (#527 Phase 2) so với `exercise-progress.tsx` @ fac9ac2
/// (`Fixtures/progress-golden.json`, `tools/insights-golden/gen-progress.mjs`):
/// `lastSetText` chép nguyên văn, trên `fillCopy` / `displayWeight` biên dịch.
struct ExerciseProgressGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "progress-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func performance(_ v: JSONValue) -> ExercisePerformance {
    ExercisePerformance(
      exerciseKey: "x", exerciseName: "X", sessionId: "s", at: EpochMillis(0), date: LocalDate("2026-10-08")!,
      kind: ExerciseKind(rawValue: v["kind"]?.stringValue ?? "") ?? .compound, setCount: 1, totalReps: 0,
      totalVolumeKg: 0, bestWeightKg: v["bestWeightKg"]?.doubleValue, bestReps: v["bestReps"]?.intValue,
      bestE1rmKg: nil, bestDurationSec: v["bestDurationSec"]?.intValue, records: [],
      bodyweightKg: v["bodyweightKg"]?.doubleValue)
  }

  /// Chữ tiếng Anh của `nRepsN` (`{n} {n:rep|reps}`).
  static func reps(_ n: Int) -> String { abs(n) == 1 ? "\(n) rep" : "\(n) reps" }

  @Test func lastSetTextMatchesRN() throws {
    #expect(InsightScreen.lastSetText(
      Self.performance(.object(["kind": .string("compound"), "bestReps": .number(10)])),
      load: WeightUnit.kg.load, reps: Self.reps, bodyweight: "bodyweight") == "10 reps")
    let cases = InsightScreenGoldenTests.array(try Self.golden()["performances"])
    #expect(cases.count == 150)
    var compared = 0
    for (n, c) in cases.enumerated() {
      let p = Self.performance(try #require(c["performance"]))
      if p.kind == .bodyweight { continue }  // 22/12: xem `bodyweightIsNeverShownAsLoad`
      compared += 1
      for unit in [WeightUnit.kg, .lbs] {
        let key = unit == .kg ? "kg" : "lbs"
        let got = InsightScreen.lastSetText(p, load: unit.load, reps: Self.reps, bodyweight: "bodyweight")
        // Lệch RN có chủ ý (audit vòng 5): không tải thì chỉ "8 reps", bỏ "× bodyweight".
        let want = c["text"]?[key]?.stringValue.map { $0.replacingOccurrences(of: " × bodyweight", with: "") }
        #expect(got == want, "#\(n) \(key)")
      }
    }
    #expect(compared > 40, "còn đủ ca để so")
  }

  /// Hít đất của người 75,9 kg là "10 reps", không phải "75,9 kg × 10"; xà đeo 10 kg là "+10 kg × 8".
  @Test func bodyweightIsNeverShownAsLoad() {
    func text(_ weight: Double?, _ reps: Int) -> String? {
      var o: [String: JSONValue] = ["kind": .string("bodyweight"), "bestReps": .number(Double(reps)), "bodyweightKg": .number(75.9)]
      if let weight { o["bestWeightKg"] = .number(weight) }
      return InsightScreen.lastSetText(Self.performance(.object(o)), load: WeightUnit.kg.load, reps: Self.reps, bodyweight: "")
    }
    #expect(text(nil, 10) == "10 reps")
    #expect(text(0, 1) == "1 rep")
    #expect(text(10, 8) == "+\(WeightUnit.kg.load(10)) × 8 reps")

    func set(_ weight: Double?, _ reps: Int) -> ExerciseTrend.Evidence.BestSet {
      InsightScreenGoldenTests.bestSet(.object([
        "date": .string("2026-10-08"), "weightKg": weight.map { .number($0) } ?? .null, "reps": .number(Double(reps)),
        "bodyweightKg": .number(75.9),
      ]))
    }
    let bare = InsightScreen.seriesText([set(nil, 8), set(nil, 10)], load: WeightUnit.kg.load)
    #expect(bare.prefix == nil && bare.parts == ["8", "10"])
    let loaded = InsightScreen.seriesText([set(10, 8), set(10, 9)], load: WeightUnit.kg.load)
    #expect(loaded.prefix == "+\(WeightUnit.kg.load(10))" && loaded.parts == ["8", "9"])
  }

  /// `Math.round(changePct * 100)`, ẩn khi bằng 0 (kể cả -0 của JS).
  @Test func stripPercentMatchesRN() throws {
    let cases = InsightScreenGoldenTests.array(try Self.golden()["percents"])
    #expect(cases.count == 10)
    for c in cases {
      let i = InsightScreenGoldenTests.insight(.object([:]))
      let withChange = ExerciseInsight(
        exerciseKey: i.exerciseKey, exerciseName: i.exerciseName, kind: i.kind, lastTrainedDays: nil, stale: false,
        trend: i.trend, readiness: i.readiness, confidence: i.confidence, sessions: 0, current: nil, previous: nil,
        changePct: c["changePct"]?.doubleValue, unit: .kg, bestWeightKg: nil, bestReps: nil, bestE1rmKg: nil,
        bestDurationSec: nil, evidence: [], generatedAt: EpochMillis(0))
      let want = c["pct"]?.intValue.flatMap { $0 == 0 ? nil : $0 }
      #expect(InsightScreen.stripPercent(withChange) == want, "\(String(describing: c["changePct"]?.doubleValue))")
    }
    #expect(InsightScreen.stripPercent(nil) == nil)
  }
}
