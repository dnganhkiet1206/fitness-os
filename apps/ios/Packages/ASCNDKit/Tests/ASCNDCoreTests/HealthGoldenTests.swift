@testable import ASCNDCore
import Foundation
import Testing

/// Đồng bộ Apple Health so với CHÍNH mã RN (`health.ts`, `step-days.ts`,
/// `health-days.ts`) chạy trên HealthKit giả ở sáu múi giờ
/// (`apps/ios/tools/health-golden`): cùng mẫu HealthKit vào, cùng giấc ngủ /
/// sinh trắc / buổi tập / bước / ngày bị chạm ra, và cùng cửa sổ truy vấn.
struct HealthGoldenTests {
  static func ms(_ v: JSONValue?) -> EpochMillis? { v?.stringValue.flatMap { EpochMillis(iso8601: $0) } }
  static func int(_ v: Int?) -> JSONValue { v.map { .number(Double($0)) } ?? .null }

  static func sleepJSON(_ s: HealthData.Sleep?) -> JSONValue {
    guard let s else { return .null }
    return .object([
      "external_id": .string(s.externalId), "bedtime": .string(s.bedtime), "waketime": .string(s.waketime),
      "asleep_min": int(s.asleepMin), "deep_min": int(s.deepMin), "light_min": int(s.lightMin), "rem_min": int(s.remMin),
    ])
  }

  static func bioJSON(_ b: HealthData.Biometrics?) -> JSONValue {
    guard let b else { return .null }
    return .object([
      "hr_bpm": int(b.hrBpm), "hrv_sdnn_ms": int(b.hrvSdnnMs), "spo2_pct": int(b.spo2Pct),
      "resp_rate_rpm": int(b.respRateRpm), "source": .string(HealthData.appleSource), "date_time": .string(b.dateTime),
      "external_id": b.externalId.map(JSONValue.string) ?? .null, "confidence": .number(1),
    ])
  }

  static func workoutJSON(_ w: HealthData.Workout) -> JSONValue {
    .object([
      "external_id": .string(w.externalId), "date_time": .string(w.dateTime), "minutes": int(w.minutes),
      "kcal": int(w.kcal), "activity_type": int(w.activityType),
    ])
  }

  static func external(_ v: JSONValue) -> String? { v["metadata"]?["HKExternalUUID"]?.stringValue }

  @Test func everyCaseMatchesRN() throws {
    let url = try #require(Bundle.module.url(forResource: "health-golden", withExtension: "json", subdirectory: "Fixtures"))
    let root = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    guard case .array(let cases)? = root["cases"] else { throw CocoaError(.fileReadCorruptFile) }
    var checked = 0
    for c in cases {
      if case .array(let names)? = c["names"] {
        for n in names {
          #expect(
            HealthData.activityName(n["type"]?.intValue ?? -1, lang: n["lang"]?.stringValue ?? "") == n["name"]?.stringValue)
        }
        continue
      }
      let tz = try #require(TimeZone(identifier: c["tz"]?.stringValue ?? ""))
      let now = try #require(Self.ms(c["now"]))
      let today = try #require(LocalDate(c["today"]?.stringValue ?? ""))
      let label = "\(c["tz"]?.stringValue ?? "") \(c["now"]?.stringValue ?? "")"
      #expect(LocalDate(now, in: tz) == today, "\(label): hôm nay")
      let f = try #require(c["fixture"]), e = try #require(c["expected"])

      func array(_ v: JSONValue?) -> [JSONValue] {
        if case .array(let a)? = v { return a }
        return []
      }
      let sleep = HealthData.lastNight(
        try array(f["sleep"]).map {
          HealthData.SleepSample(
            start: try #require(Self.ms($0["startDate"])), end: try #require(Self.ms($0["endDate"])),
            value: $0["value"]?.intValue ?? -1, externalUUID: Self.external($0))
        })
      // Intentional divergence from RN: bed/wake are the asleep span, not the
      // outer awake/in-bed boundaries. Everything else still matches golden,
      // and the asleep span must lie inside RN's outer span.
      if let sleep, let expected = e["sleep"], expected != .null {
        var got = Self.sleepJSON(sleep)
        if case .object(var fields) = got {
          fields["bedtime"] = expected["bedtime"]
          fields["waketime"] = expected["waketime"]
          got = .object(fields)
        }
        #expect(got == expected, "\(label): giấc ngủ")
        #expect(sleep.bedtime >= (expected["bedtime"]?.stringValue ?? ""), "\(label): bedtime trong span RN")
        #expect(sleep.waketime <= (expected["waketime"]?.stringValue ?? "~"), "\(label): waketime trong span RN")
      } else {
        #expect(Self.sleepJSON(sleep) == e["sleep"], "\(label): giấc ngủ")
      }

      func reading(_ id: String) -> HealthData.Reading? {
        guard let s = f["latest"]?[id], s != .null, let q = s["quantity"]?.doubleValue, let at = Self.ms(s["startDate"]) else {
          return nil
        }
        return HealthData.Reading(value: q, at: at, uuid: s["uuid"]?.stringValue ?? "")
      }
      let bio = HealthData.latestBiometrics(
        hr: reading("HKQuantityTypeIdentifierRestingHeartRate"),
        hrv: reading("HKQuantityTypeIdentifierHeartRateVariabilitySDNN"),
        spo2: reading("HKQuantityTypeIdentifierOxygenSaturation"),
        resp: reading("HKQuantityTypeIdentifierRespiratoryRate"))
      #expect(Self.bioJSON(bio) == e["bio"], "\(label): sinh trắc")

      let workouts = HealthData.workouts(
        try array(f["workouts"]).map {
          HealthData.WorkoutSample(
            uuid: $0["uuid"]?.stringValue ?? "", start: try #require(Self.ms($0["startDate"])),
            durationSec: $0["duration"]?["quantity"]?.doubleValue, kcal: $0["totalEnergyBurned"]?["quantity"]?.doubleValue,
            activityType: $0["workoutActivityType"]?.intValue ?? 0, externalUUID: Self.external($0))
        })
      #expect(JSONValue.array(workouts.map(Self.workoutJSON)) == e["workouts"], "\(label): buổi tập")

      let steps = HealthData.dailySteps(
        try array(f["stepBuckets"]).map {
          HealthData.StepBucket(start: try #require(Self.ms($0["startDate"])), sum: $0["sumQuantity"]?["quantity"]?.doubleValue)
        }, today: today, in: tz)
      #expect(
        JSONValue.array(steps.map { .object(["date": .string($0.date.description), "steps": Self.int($0.steps)]) })
          == e["stepDays"], "\(label): bước theo ngày")

      #expect(Self.int(HealthData.total(f["totals"]?["HKQuantityTypeIdentifierStepCount"]?.doubleValue)) == e["steps"])
      #expect(Self.int(HealthData.total(f["totals"]?["HKQuantityTypeIdentifierActiveEnergyBurned"]?.doubleValue)) == e["kcal"])
      #expect(Self.int(HealthData.total(f["totals"]?["HKQuantityTypeIdentifierAppleExerciseTime"]?.doubleValue)) == e["minutes"])

      // Khác RN có chủ ý (E1, 04/12): native dựng lại ngày THẬT của từng mẫu (`biometricRows`), cộng
      // hôm nay khi có ngày bị chạm (21/12: mẫu cũ vào cửa sổ nền của hôm nay — thiếu hôm nay thì
      // điểm hôm nay cũ). Ngoài hai phần ấy, các ngày bị chạm phải khớp RN.
      let rows = HealthData.biometricRows(
        hr: reading("HKQuantityTypeIdentifierRestingHeartRate"),
        hrv: reading("HKQuantityTypeIdentifierHeartRateVariabilitySDNN"),
        spo2: reading("HKQuantityTypeIdentifierOxygenSaturation"),
        resp: reading("HKQuantityTypeIdentifierRespiratoryRate"))
      let touched = HealthData.touchedDays(bio: rows, sleep: sleep, workouts: workouts, today: today, in: tz)
      let rnNoBio = HealthData.touchedDays(bio: [], sleep: sleep, workouts: workouts, today: today, in: tz)
      let bioDays = Set(rows.compactMap { EpochMillis(iso8601: $0.dateTime).map { LocalDate($0, in: tz) } })
      #expect(
        Set(touched) == Set(rnNoBio).union(bioDays).union(touched.isEmpty ? [] : [today]),
        "\(label): ngày bị chạm = ngày thật của từng mẫu + hôm nay")
      // Golden touched-days use RN's outer waketime; when the asleep span
      // ends on an earlier local day, that day legitimately moves too (the
      // set equality above still pins touched to its real sources).
      let nativeWakeDay = sleep.flatMap { EpochMillis(iso8601: $0.waketime) }.map { LocalDate($0, in: tz) }
      let goldenWakeDay = Self.ms(e["sleep"]?["waketime"]).map { LocalDate($0, in: tz) }
      if bio == nil, nativeWakeDay == goldenWakeDay {
        // Golden RN không có luật "+ hôm nay": so sau khi bỏ hôm nay nếu golden không có nó.
        let goldenTouched = array(e["touched"]).compactMap(\.stringValue)
        let mine = touched.map(\.description).filter { $0 != today.description || goldenTouched.contains($0) }
        #expect(mine == goldenTouched, "\(label): ngày bị chạm")
      }

      // Cửa sổ truy vấn HealthKit.
      let w = HealthData.windows(now: now, in: tz)
      for q in array(c["queries"]) {
        let a = q["args"]
        switch q["op"]?.stringValue {
        case "category":
          #expect(Self.ms(a?["start"]) == w.sleepSince && Self.ms(a?["end"]) == now, "\(label): cửa sổ ngủ")
        case "quantity", "workouts":
          #expect(Self.ms(a?["start"]) == w.weekAgo, "\(label): 7 ngày")
        case "statistics":
          #expect(Self.ms(a?["start"]) == w.todayStart && Self.ms(a?["end"]) == now, "\(label): từ nửa đêm")
        case "collection":
          #expect(Self.ms(a?["anchor"]) == w.todayStart && Self.ms(a?["start"]) == w.stepHistoryStart, "\(label): 14 ngày bước")
        default:
          Issue.record("\(label): truy vấn lạ \(q)")
        }
      }
      checked += 1
    }
    #expect(checked >= 200)
  }
}


struct HealthSleepOverlapTests {
  @Test func overlappingSourcesDoNotDoubleSleepDuration() throws {
    let start = try #require(EpochMillis(iso8601: "2026-12-08T22:00:00Z"))
    let sleep = HealthData.lastNight([
      .init(start: start, end: try #require(EpochMillis(iso8601: "2026-12-09T06:00:00Z")), value: 1, externalUUID: nil),
      .init(start: try #require(EpochMillis(iso8601: "2026-12-08T23:00:00Z")),
            end: try #require(EpochMillis(iso8601: "2026-12-09T05:00:00Z")), value: 1, externalUUID: nil),
    ])
    #expect(sleep?.asleepMin == 480)
    #expect(sleep?.bedtime.contains("T22:00:00") == true)
    #expect(sleep?.waketime.contains("T06:00:00") == true)
  }

  @Test func conflictingStageIntervalsNeverExceedTotalSleep() throws {
    let samples = [
      HealthData.SleepSample(
        start: try #require(EpochMillis(iso8601: "2026-12-08T22:00:00Z")),
        end: try #require(EpochMillis(iso8601: "2026-12-09T02:00:00Z")), value: 3, externalUUID: nil),
      HealthData.SleepSample(
        start: try #require(EpochMillis(iso8601: "2026-12-08T23:00:00Z")),
        end: try #require(EpochMillis(iso8601: "2026-12-09T03:00:00Z")), value: 4, externalUUID: nil),
      HealthData.SleepSample(
        start: try #require(EpochMillis(iso8601: "2026-12-09T03:00:00Z")),
        end: try #require(EpochMillis(iso8601: "2026-12-09T06:00:00Z")), value: 5, externalUUID: nil),
    ]
    let sleep = try #require(HealthData.lastNight(samples))
    let stages = (sleep.deepMin ?? 0) + (sleep.lightMin ?? 0) + (sleep.remMin ?? 0)
    #expect(stages <= sleep.asleepMin)
    #expect(sleep.asleepMin == 480)
  }

  @Test func awakeAndInBedEdgesDoNotStretchSleepSpan() throws {
    func sample(_ start: String, _ end: String, _ value: Int) throws -> HealthData.SleepSample {
      .init(
        start: try #require(EpochMillis(iso8601: start)), end: try #require(EpochMillis(iso8601: end)),
        value: value, externalUUID: nil)
    }
    let sleep = try #require(HealthData.lastNight([
      try sample("2026-12-08T21:30:00Z", "2026-12-08T22:00:00Z", 0),
      try sample("2026-12-08T22:00:00Z", "2026-12-09T06:00:00Z", 1),
      try sample("2026-12-09T06:00:00Z", "2026-12-09T06:30:00Z", 2),
    ]))
    #expect(sleep.bedtime.contains("T22:00:00"))
    #expect(sleep.waketime.contains("T06:00:00"))
    // Legacy identity basis is retained for already-stored rows.
    #expect(sleep.externalId.contains("T21:30:00"))
  }
}
