@testable import ASCNDCore
import Foundation
import Testing

/// Thẻ tập luyện của Hôm nay (#527 N3). Golden: `training-card.ts` /
/// `training-week.ts` / `goal-training.ts` / `session-load.ts` @ fac9ac2 biên
/// dịch + biểu thức của `TrainingCard` chép nguyên văn (`gen-training.mjs`,
/// TZ Los Angeles — có 8/3 và 1/11/2026, hai ngày đổi giờ).
struct TrainingCardGoldenTests {
  static func golden() throws -> JSONValue {
    let url = try #require(
      Bundle.module.url(forResource: "training-card-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  static let la = TimeZone(identifier: "America/Los_Angeles")!

  static func at(_ v: JSONValue?) throws -> EpochMillis {
    try #require(v?.stringValue.flatMap { EpochMillis(iso8601: $0) }, "\(String(describing: v))")
  }

  /// Số của golden: `null` là NaN (JSON không có NaN).
  static func num(_ v: JSONValue?) -> Double { v?.doubleValue ?? .nan }

  static func same(_ a: Double, _ b: JSONValue?) -> Bool {
    let e = num(b)
    return a == e || a.isNaN && e.isNaN
  }

  @Test func constantsMatchRN() throws {
    let g = try Self.golden()
    #expect(g["tz"]?.stringValue == "America/Los_Angeles")
    #expect(Double(TrainingCard.trendWeeks) == g["trendWeeks"]?.doubleValue)
    #expect(Double(TrainingCard.staleAfterDays) == g["staleAfterDays"]?.doubleValue)
    #expect(TrainingCard.acwrMax == g["acwrMax"]?.doubleValue)
  }

  @Test func averageWeekMatchesRN() throws {
    let cases = Self.array(try Self.golden()["averageWeek"])
    #expect(cases.count == 7)
    for c in cases {
      let out = TrainingCard.averageWeek(Self.num(c["v"]), days: Self.num(c["d"]))
      #expect(Self.same(out, c["out"]), "\(c)")
    }
  }

  @Test func acwrPercentMatchesRN() throws {
    let cases = Self.array(try Self.golden()["acwrPercent"])
    #expect(cases.count == 8)
    for c in cases {
      #expect(Self.same(TrainingCard.acwrPercent(Self.num(c["a"])), c["out"]), "\(c)")
    }
  }

  @Test func strengthTargetMatchesGoalTraining() throws {
    let cases = Self.array(try Self.golden()["goals"])
    #expect(cases.count == 10)
    for c in cases {
      let goal = c["goal"]?.stringValue.flatMap { $0 == "undefined" ? nil : $0 }
      #expect(Double(TrainingCard.strengthTarget(goal: goal)) == c["strengthDays"]?.doubleValue, "\(c)")
    }
  }

  @Test func daysSinceMatchesRN() throws {
    let cases = Self.array(try Self.golden()["daysSince"])
    #expect(cases.count == 8 * (7 * 4 + 1))
    for c in cases {
      let now = try Self.at(c["now"])
      #expect(Double(TrainingCard.daysSince(c["at"], now: now, in: Self.la)) == c["out"]?.doubleValue, "\(c)")
    }
  }

  /// Buổi của NGÀY mai trở đi chưa xảy ra (21/12): RN đếm cả buổi tương lai vào mọi cửa sổ và lấy
  /// nó làm buổi gần nhất (tuổi 0); app loại nó. Ca golden có buổi tương lai kiểm luật mới thay vì
  /// số RN; 151 ca còn lại vẫn so RN từng số.
  static func isFutureDay(_ row: JSONValue?, now: EpochMillis) -> Bool {
    guard let row else { return false }
    let ms = DailyLog.millis(row["date_time"])
    guard ms.isFinite else { return false }
    return LocalDate(EpochMillis(Int64(ms)), in: la) > LocalDate(now, in: la)
  }

  @Test func cardMatchesRN() throws {
    let cases = Self.array(try Self.golden()["cards"])
    #expect(cases.count == 240)
    var empty = 0, stale = 0, judged = 0, flat = 0, future = 0
    for c in cases {
      let i = c["input"]
      let now = try Self.at(i?["now"])
      let goal: TrainingCard.Goal =
        i?["profile"]?.stringValue == "unloaded" ? .unloaded : .loaded(i?["profile"]?["goal"]?.stringValue)
      // The legacy RN golden assumes session_rpe is measured effort. Mark
      // these synthetic fixture rows as reported; production rows without
      // provenance are separately excluded by SessionLoad.
      let measuredRows = Self.array(i?["rows"]).map { row -> JSONValue in
        guard case .object(var values) = row else { return row }
        values["session_rpe_source"] = .string("actual")
        return .object(values)
      }
      let card = TrainingCard.card(
        acwr: i?["acwr"]?.doubleValue, latest: i?["latest"], rows: measuredRows, goal: goal, now: now,
        in: Self.la)
      let o = try #require(c["out"])
      if Self.isFutureDay(i?["latest"], now: now)
        || Self.array(i?["rows"]).contains(where: { Self.isFutureDay($0, now: now) })
      {
        future += 1
        // Buổi thật mới nhất: latest nếu không tương lai, không thì hàng thật mới nhất.
        let realRows = measuredRows.filter { !Self.isFutureDay($0, now: now) }
        let expectedLatest =
          Self.isFutureDay(i?["latest"], now: now)
          ? realRows.max { DailyLog.millis($0["date_time"]) < DailyLog.millis($1["date_time"]) }
          : i?["latest"]
        if expectedLatest == nil || expectedLatest == .null {
          #expect(card == nil, "chỉ có buổi tương lai thì chưa có thẻ")
        } else {
          #expect(card != nil, "buổi tương lai không được ẩn thẻ của buổi thật")
          #expect(
            card?.latest.age == TrainingCard.daysSince(expectedLatest?["date_time"], now: now, in: Self.la),
            "tuổi buổi gần nhất là của buổi thật")
          if let rnWeek = o["weekSessions"]?.doubleValue {
            #expect(Double(card?.weekSessions ?? .max) <= rnWeek, "buổi tương lai không vào tuần")
          }
        }
        continue
      }
      if o["empty"] == .bool(true) {
        #expect(card == nil, "\(i?["now"] as Any)")
        empty += 1
        continue
      }
      guard let card else {
        Issue.record("thẻ nil, RN có thẻ: \(c)")
        continue
      }
      let tag = "now \(i?["now"]?.stringValue ?? "")"
      #expect(card.judged == (o["judged"] == .bool(true)), "\(tag)")
      #expect(card.judged == (o["verdict"] == .bool(true)), "\(tag)")
      #expect(card.zone.rawValue == o["zone"]?.stringValue, "\(tag)")
      #expect(card.heavier == (o["comparison"]?["heavier"] == .bool(true)), "\(tag)")
      #expect(Double(card.percent) == o["comparison"]?["percent"]?.doubleValue, "\(tag)")
      #expect(Double(card.weekSessions) == o["weekSessions"]?.doubleValue, "\(tag)")
      #expect(Self.same(card.weekVolume, o["weekVolume"]), "\(tag) weekVolume \(card.weekVolume)")
      #expect(Self.same(card.habitVolume, o["habitVolume"]), "\(tag) habitVolume \(card.habitVolume)")
      #expect(Self.same(card.weekLoad, o["weekLoad"]), "\(tag) weekLoad \(card.weekLoad)")
      // 20/12 (bỏ RN): tải thói quen chia theo số ngày phủ bởi buổi TỰ CHẤM (như engine), RN chia theo
      // buổi bất kỳ — quy đổi số RN sang mẫu số mới.
      let rnHabitLoad = o["habitLoad"]?.doubleValue.map {
        $0 * JS.max(card.historyDays, TrainingCard.chronicMinDays) / JS.max(card.loadDays, TrainingCard.chronicMinDays)
      }
      #expect(abs(card.habitLoad - (rnHabitLoad ?? .nan)) < 1e-9, "\(tag) habitLoad \(card.habitLoad)")
      #expect(card.hasPR == (o["hasPR"] == .bool(true)), "\(tag)")
      #expect(card.strengthTarget.map(Double.init) == o["strengthTarget"]?.doubleValue, "\(tag)")
      #expect(Double(card.strengthDone) == o["strengthDone"]?.doubleValue, "\(tag)")
      #expect(card.showStrength == (o["showStrength"] == .bool(true)), "\(tag)")
      #expect(card.latest.stale == (o["stale"] == .bool(true)), "\(tag)")
      #expect(Double(card.latest.age) == o["age"]?.doubleValue, "\(tag)")
      #expect(card.showTrend == (o["showTrend"] == .bool(true)), "\(tag)")
      let trend = Self.array(o["trend"])
      #expect(card.trend.count == trend.count, "\(tag)")
      for (k, w) in trend.enumerated() where k < card.trend.count {
        #expect(Self.same(card.trend[k].volume, w["volume"]), "\(tag) tuần \(k) volume")
        #expect(Double(card.trend[k].sessions) == w["sessions"]?.doubleValue, "\(tag) tuần \(k) sessions")
      }
      #expect(Self.same(card.trendMax, o["trendMax"]), "\(tag) trendMax")
      for (k, b) in Self.array(o["bars"]).enumerated() where k < card.trend.count {
        #expect(Self.same(card.barHeight(k), b["height"]), "\(tag) cột \(k)")
      }
      if o["habitLine"] == .null {
        #expect(card.habitLine == nil, "\(tag)")
      } else {
        #expect(card.habitLine.map { Self.same($0, o["habitLine"]) } == true, "\(tag)")
      }
      let l = o["latest"]
      #expect(card.latest.name == l?["name"]?.stringValue, "\(tag)")
      #expect(Double(card.latest.sets) == l?["sets"]?.doubleValue, "\(tag)")
      #expect(Self.same(card.latest.volume, l?["volume"]), "\(tag)")
      let rawRpe = l?["rpe"]?.doubleValue
      let expectedRpe = rawRpe.flatMap { (1...10).contains($0) ? $0 : nil }
      #expect(card.latest.rpe == expectedRpe, "\(tag)")
      if card.latest.stale { stale += 1 }
      if card.judged { judged += 1 }
      if !card.showTrend { flat += 1 }
    }
    // Golden phủ đủ các nhánh của thẻ.
    #expect(empty > 10 && stale > 10 && judged > 10 && flat > 5)
    #expect(future > 50, "golden phải còn phủ ca buổi tương lai: \(future)")
  }
}

/// Luật native-only của sổ (đọc hỏng, đổi phiên).
@MainActor
struct TrainingCardBookTests {
  final class Store: RowStore, @unchecked Sendable {
    var fail = false
    var rows: [JSONValue] = []
    func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
      if fail { throw RowStoreError(code: nil, message: "offline") }
      return q.limit == 1 ? Array(rows.prefix(1)) : rows
    }
    func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
    func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
      -> Int
    { 0 }
  }

  static let la = TimeZone(identifier: "America/Los_Angeles")!
  static let now = EpochMillis(iso8601: "2026-10-13T16:15:00.000Z")!

  static func session(_ iso: String, reps: Double = 10, volume: Double = 1000) -> JSONValue {
    .object([
      "id": .string(iso), "date_time": .string(iso), "template_name": .string("Push"), "session_rpe": .number(8),
      "volume_load": .number(volume), "pr_detected": .bool(false),
      "sets": .array([.object(["reps": .number(reps), "weight": .number(60)])]),
    ])
  }

  @Test func readsMatchTheRNQueries() {
    let q = TrainingCard.reads(userId: "u1", now: Self.now, in: Self.la)
    #expect(q.history.table == "workout_sessions")
    #expect(q.history.columns == "id, date_time, template_name, session_rpe, session_rpe_source, volume_load, pr_detected, sets")
    // 56 ngày lịch trước, cùng giờ đồng hồ: 2026-08-18 09:15 PDT.
    #expect(q.history.filters.contains(.gte("date_time", .string("2026-08-18T16:15:00.000Z"))))
    #expect(q.history.order == RowQuery.Order(column: "date_time", ascending: false))
    #expect(q.history.limit == nil)
    #expect(q.latest.limit == 1)
    // Trước nửa đêm mai giờ LA (2026-10-14 00:00 PDT = 07:00Z): buổi tương lai không thắng "gần nhất".
    #expect(
      q.latest.filters == [
        .eq("user_id", .string("u1")), .lt("date_time", .string("2026-10-14T07:00:00.000Z")),
      ])
    #expect(q.history.filters.contains(.lt("date_time", .string("2026-10-14T07:00:00.000Z"))))
  }

  @Test func noSessionYetIsAStateNotAnAbsence() async {
    let store = Store()
    let book = TrainingCardBook(userId: "u1", store: store, in: Self.la)
    await book.load(now: Self.now)
    #expect(book.phase == .ready(rows: [], latest: nil))
    #expect(book.card(acwr: 1.2, goal: .loaded(nil)) == nil)
  }

  @Test func failedFirstReadIsFailedButAFailedRefreshKeepsTheCard() async {
    let store = Store()
    store.fail = true
    let book = TrainingCardBook(userId: "u1", store: store, in: Self.la)
    await book.load(now: Self.now)
    #expect(book.phase == .failed)
    store.fail = false
    store.rows = [Self.session("2026-10-12T19:00:00.000Z")]
    await book.load(now: Self.now)
    #expect(book.card(acwr: nil, goal: .unloaded)?.weekSessions == 1)
    store.fail = true
    await book.load(now: Self.now)
    #expect(book.card(acwr: nil, goal: .unloaded)?.weekSessions == 1)
  }

  @Test func closedBookIgnoresALateAnswer() async {
    let store = Store()
    store.rows = [Self.session("2026-10-12T19:00:00.000Z")]
    let book = TrainingCardBook(userId: "u1", store: store, in: Self.la)
    book.close()
    await book.load(now: Self.now)
    #expect(book.phase == .loading)
  }

  /// "chưa đủ lịch sử" (ACWR nil / 0) không phải vùng "mất nền".
  @Test func latestRpeSourceIsExposedWithoutGuessing() {
    let row = JSONValue.object([
      "id": .string("source-test"),
      "date_time": .string("2026-10-12T19:00:00.000Z"),
      "template_name": .string("Push"),
      "session_rpe": .number(8),
      "session_rpe_source": .string("self_reported"),
      "volume_load": .number(1000),
      "pr_detected": .bool(false),
      "sets": .array([])
    ])
    let card = TrainingCard.card(
      acwr: nil, latest: row, rows: [row], goal: .loaded(nil), now: Self.now, in: Self.la)
    #expect(card?.latest.rpeSource == "self_reported")

    var invalid = row
    if case .object(var values) = invalid {
      values["session_rpe"] = .number(11)
      invalid = .object(values)
    }
    let invalidCard = TrainingCard.card(
      acwr: nil, latest: invalid, rows: [invalid], goal: .loaded(nil), now: Self.now, in: Self.la)
    #expect(invalidCard?.latest.rpe == nil)
  }

  /// Kiệt 20/12: buổi có RPE "chưa xác minh" không tính tải — thẻ phải biết bao nhiêu buổi được
  /// tính để nói rõ thay vì hiện "Tải 0" cạnh số kg của mọi buổi.
  @Test func ratedSessionsAreCountedApartFromAllSessions() {
    func row(_ id: String, source: String?) -> JSONValue {
      var v: [String: JSONValue] = [
        "id": .string(id), "date_time": .string("2026-10-12T19:00:00.000Z"), "template_name": .string("Push"),
        "session_rpe": .number(8), "volume_load": .number(1000), "pr_detected": .bool(false),
        "sets": .array([.object(["reps": .string("8")])]),
      ]
      if let source { v["session_rpe_source"] = .string(source) }
      return .object(v)
    }
    let unrated = [row("a", source: nil), row("b", source: "unknown")]
    let c = TrainingCard.card(acwr: nil, latest: unrated[0], rows: unrated, goal: .loaded(nil), now: Self.now, in: Self.la)
    #expect(c?.weekSessions == 2)
    #expect(c?.weekRated == 0)
    #expect(c?.monthRated == 0)
    #expect(c?.monthSessions == 2)
    #expect(c?.weekLoad == 0)
    #expect(c?.weekVolume == 2000)

    let mixed = unrated + [row("c", source: "actual")]
    let m = TrainingCard.card(acwr: nil, latest: mixed[0], rows: mixed, goal: .loaded(nil), now: Self.now, in: Self.la)
    #expect(m?.weekRated == 1)
    #expect(m?.weekLoad == 64)
  }

  @Test func noRatioIsNotAVerdict() {
    let rows = [Self.session("2026-10-12T19:00:00.000Z")]
    for acwr in [nil, 0.0] as [Double?] {
      let c = TrainingCard.card(acwr: acwr, latest: rows[0], rows: rows, goal: .loaded(nil), now: Self.now, in: Self.la)
      #expect(c?.judged == false)
    }
    let c = TrainingCard.card(acwr: 0.3, latest: rows[0], rows: rows, goal: .loaded(nil), now: Self.now, in: Self.la)
    #expect(c?.judged == true)
    #expect(c?.zone == .detraining)
  }
}
