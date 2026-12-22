@testable import ASCNDCore
import Foundation
import Testing

/// Widget màn hình chính (#66): chuỗi ngày so với CHÍNH `streakFrom` của RN
/// (`streak-golden.json`), payload như `usePushWidgetData`, và kho App Group
/// đọc được đúng JSON bản RN đã ghi.
struct HomeWidgetsTests {
  static let copy = HomeWidgets.Copy(done: "Done", restDay: "Rest day", noWorkout: "No workout yet", untitled: "Workout")

  @Test func streakMatchesRN() throws {
    let url = try #require(Bundle.module.url(forResource: "streak-golden", withExtension: "json", subdirectory: "Fixtures"))
    let root = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    guard case .array(let cases)? = root["cases"] else { throw CocoaError(.fileReadCorruptFile) }
    #expect(cases.count > 400)
    func strings(_ v: JSONValue?) -> [String] {
      if case .array(let a)? = v { return a.compactMap(\.stringValue) }
      return []
    }
    for c in cases {
      let today = try #require(c["today"]?.stringValue)
      let got = Streak.from(strings(c["datesDesc"]), today: today, frozen: strings(c["frozen"]))
      #expect(Double(got.count) == c["expected"]?["count"]?.doubleValue, "\(today) \(strings(c["datesDesc"]).prefix(4))")
      #expect(got.loggedToday == c["expected"]?["loggedToday"]?.boolValue, "\(today)")
    }
  }

  @Test func noSessionTodayIsARestDay() {
    let p = HomeWidgets.todayWorkout(sessions: [], copy: Self.copy)
    #expect(p == TodayWorkoutWidgetData(workoutName: "Rest day", statusText: "No workout yet", completedExercises: 0, totalExercises: 0))
  }

  /// Buổi mới nhất; đếm BÀI khác nhau (tên cắt khoảng trắng, không phân biệt
  /// hoa thường), không đếm hàng set; tên trống → "Workout".
  @Test func latestSessionCountsDistinctExercises() {
    let sets: JSONValue = .array([
      .object(["exerciseName": .string("Bench Press")]), .object(["exerciseName": .string(" bench press ")]),
      .object(["exerciseName": .string("Squat")]), .object(["exerciseName": .string("")]), .object([:]),
    ])
    let latest: JSONValue = .object(["template_name": .string(""), "sets": sets])
    let older: JSONValue = .object(["template_name": .string("Pull"), "sets": .array([])])
    let p = HomeWidgets.todayWorkout(sessions: [latest, older], copy: Self.copy)
    #expect(p.workoutName == "Workout" && p.statusText == "Done")
    #expect(p.completedExercises == 2 && p.totalExercises == 2)
  }

  @Test func readinessIsRoundedAndOptional() {
    let a = HomeWidgets.streakReadiness(streak: 5, readinessScore: .number(72.5), copy: Self.copy)
    #expect(a == StreakReadinessWidgetData(streakDays: 5, readinessScore: 73, statusText: "73/100"))
    let b = HomeWidgets.streakReadiness(streak: 0, readinessScore: .null, copy: Self.copy)
    #expect(b == StreakReadinessWidgetData(streakDays: 0, readinessScore: nil, statusText: "No workout yet"))
  }

  /// JSON đúng hình RN ghi (`JSON.stringify(payload)`): app native đọc được
  /// dữ liệu bản RN để lại, và ngược lại — trường vắng thì bỏ, không ghi null.
  @Test func storeSpeaksRNsJSON() throws {
    let suite = "test.ascnd.widgets.\(UUID().uuidString)"
    let store = WidgetDataStore(suite: suite)
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    defaults.set(
      Data(#"{"workoutName":"Push","statusText":"Hoàn thành","completedExercises":3,"totalExercises":3}"#.utf8),
      forKey: WidgetDataStore.todayWorkoutKey)
    defaults.set(Data(#"{"streakDays":4,"statusText":"Chưa có buổi tập"}"#.utf8), forKey: WidgetDataStore.streakReadinessKey)
    #expect(store.todayWorkout()?.workoutName == "Push")
    #expect(store.streakReadiness() == StreakReadinessWidgetData(streakDays: 4, readinessScore: nil, statusText: "Chưa có buổi tập"))

    store.write(
      TodayWorkoutWidgetData(workoutName: "Legs", statusText: "Done", completedExercises: 1, totalExercises: 1),
      StreakReadinessWidgetData(streakDays: 2, readinessScore: nil, statusText: "x"))
    let raw = try #require(defaults.data(forKey: WidgetDataStore.streakReadinessKey))
    let obj = try JSONDecoder().decode(JSONValue.self, from: raw)
    #expect(obj["readinessScore"] == nil, "trường vắng thì bỏ như JSON.stringify")
    let today = try #require(defaults.data(forKey: WidgetDataStore.todayWorkoutKey))
    #expect(try JSONDecoder().decode(JSONValue.self, from: today)["nextExerciseName"] == nil)

    store.clear()
    #expect(store.todayWorkout() == nil && store.streakReadiness() == nil)
  }

  /// Ngôn ngữ trong app cho widget (#527 A-NEXT 4): ghi / đọc / "Theo máy"
  /// xoá khoá; đăng xuất (`clear`) KHÔNG xoá — khoá theo máy.
  @Test func languageIsSharedAndSurvivesSignOut() throws {
    let suite = "test.ascnd.widgets.\(UUID().uuidString)"
    let store = WidgetDataStore(suite: suite)
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }

    #expect(store.language() == nil)
    #expect(store.locale.identifier == Locale.autoupdatingCurrent.identifier)
    store.writeLanguage("vi")
    #expect(store.language() == "vi" && store.locale.identifier == "vi")
    store.clear()
    #expect(store.language() == "vi", "đăng xuất không đổi ngôn ngữ của máy")
    store.writeLanguage(nil)
    #expect(store.language() == nil)
  }

  /// Truy vấn đúng RN: buổi hôm nay mới trước; `daily_logs` của hôm nay; chuỗi
  /// từ ngày "có ghi" (`LOGGED_DAY_FILTER`), 400 hàng; đóng băng.
  @Test func queriesMatchRN() {
    let tz = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    let r = WidgetSync.queries(userId: "u1", today: LocalDate("2026-10-05")!, in: tz)
    #expect(r.todaySessions.filters.contains(.gte("date_time", .string("2026-10-04T17:00:00.000Z"))))
    #expect(r.todaySessions.order == RowQuery.Order(column: "date_time", ascending: false))
    #expect(r.todayLog.filters.contains(.eq("date", .string("2026-10-05"))))
    #expect(r.streakDays.filters.contains(.or(Streak.loggedDayFilter)) && r.streakDays.limit == 400)
    #expect(r.freezes.table == "streak_freezes" && r.freezes.columns == "used_on")
  }

  /// Đọc hỏng một nguồn bắt buộc: KHÔNG có payload — widget giữ số cũ, không
  /// hiện "chuỗi 0 ngày" sai; bảng đóng băng hỏng thì vẫn được.
  @Test func failedReadKeepsTheLastWidget() async {
    final class Store: RowStore, @unchecked Sendable {
      let fail: String
      init(fail: String) { self.fail = fail }
      func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
        if q.table == fail { throw RowStoreError(code: nil, message: "x") }
        if q.table == "daily_logs" && q.columns == "date" { return [.object(["date": .string("2026-10-05")])] }
        return []
      }
      func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
      func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError) -> Int { 0 }
    }
    let now = EpochMillis(iso8601: "2026-10-05T05:00:00.000Z")!
    let utc = TimeZone(identifier: "UTC")!
    #expect(await WidgetSync.payloads(userId: "u1", store: Store(fail: "workout_sessions"), copy: Self.copy, now: now, in: utc) == nil)
    let ok = await WidgetSync.payloads(userId: "u1", store: Store(fail: "streak_freezes"), copy: Self.copy, now: now, in: utc)
    #expect(ok?.streak.streakDays == 1)
  }

  /// 22/12: qua nửa đêm widget không gọi buổi và điểm hôm qua là "hôm nay"; buổi ngày mai đã ghi sẵn thì hiện buổi ấy.
  @Test func yesterdaysNumbersAreNotTodays() throws {
    let suite = "test.ascnd.widgets.\(UUID().uuidString)"
    let store = WidgetDataStore(suite: suite)
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let sun = LocalDate("2026-10-18")!, mon = sun.adding(days: 1)
    var form = StreakReadinessWidgetData(
      streakDays: 1, readinessScore: 86, statusText: "86/100", weekDone: 3, weekTarget: 4, day: sun.description,
      weekStart: sun.weekStart.description)
    form.noScoreText = "Chưa có điểm"
    store.write(
      TodayWorkoutWidgetData(workoutName: "Push", statusText: "Done", completedExercises: 3, totalExercises: 3, day: sun.description),
      form,
      next: TodayWorkoutWidgetData(workoutName: "Legs", statusText: "x", completedExercises: 0, totalExercises: 4, day: mon.description))
    #expect(store.todayWorkout(on: sun)?.workoutName == "Push")
    #expect(store.todayWorkout(on: mon)?.workoutName == "Legs")
    #expect(store.todayWorkout(on: mon.adding(days: 1)) == nil)
    #expect(store.streakReadiness(on: sun)?.readinessScore == 86)
    let monday = try #require(store.streakReadiness(on: mon))
    #expect(monday.readinessScore == nil && monday.statusText == "Chưa có điểm")
    #expect(monday.weekText == "0/4", "thứ Hai: tuần mới bắt đầu từ 0")
  }

  /// Làm mới lúc app chạy nền (chưa ai dựng Tuần của Koa): giữ số buổi của cùng tuần.
  @Test func backgroundRefreshKeepsTheWeek() {
    let wed = LocalDate("2026-10-21")!
    let old = StreakReadinessWidgetData(
      streakDays: 0, readinessScore: nil, statusText: "", weekDone: 3, weekTarget: 4, weekStart: wed.weekStart.description)
    var fresh = StreakReadinessWidgetData(streakDays: 0, readinessScore: 70, statusText: "70/100")
    fresh.keepWeek(from: old, today: wed)
    #expect(fresh.weekText == "3/4")
    var known = StreakReadinessWidgetData(streakDays: 0, readinessScore: 70, statusText: "", weekDone: 4, weekTarget: 4)
    known.keepWeek(from: old, today: wed)
    #expect(known.weekText == "4/4")
  }

  /// 20/10 (Kiệt): lịch có buổi mà chưa tập → widget nói buổi ấy, không "Ngày nghỉ";
  /// ngày không buổi → kèm buổi ngày mai. Payload cũ (không có hai trường mới) vẫn đọc được.
  @Test func plannedWorkoutAndTomorrow() throws {
    let copy = HomeWidgets.Copy(
      done: "Done", restDay: "Rest day", noWorkout: "No workout yet", untitled: "Workout", notStarted: "Not started")
    let arms = WorkoutTemplate(id: "a", name: "Arms", exercises: [
      TemplateExercise(exerciseName: "Curl", sets: 3, reps: 10, weightKg: 10),
      TemplateExercise(exerciseName: "Dip", sets: 3, reps: 10, weightKg: 0),
    ])
    let push = WorkoutTemplate(id: "p", name: "Push", exercises: [TemplateExercise(exerciseName: "Bench", sets: 1, reps: 5, weightKg: 60)])
    let monday = LocalDate("2026-10-19")!  // routineIndex 0
    let snap = TemplateSnapshot(
      routine: [
        RoutineDay(dayOfWeek: 0, isRest: false, templateId: "a"), RoutineDay(dayOfWeek: 1, isRest: true, templateId: nil),
        RoutineDay(dayOfWeek: 2, isRest: false, templateId: "p"),
      ], templates: [arms, push], fetchedAt: EpochMillis(1))

    let planned = HomeWidgets.todayWorkout(
      sessions: [], copy: copy, plan: snap.plan(for: monday, today: monday),
      tomorrow: snap.plan(for: monday.adding(days: 1), today: monday))
    #expect(planned.workoutName == "Arms")
    #expect(planned.statusText == "Not started")
    #expect(planned.nextExerciseName == "Curl")
    #expect(planned.completedExercises == 0 && planned.totalExercises == 2)
    #expect(planned.plannedMinutes == TemplateDraft.estimatedMinutes([(3, 10, 90), (3, 10, 90)]))

    let tuesday = monday.adding(days: 1)
    let rest = HomeWidgets.todayWorkout(
      sessions: [], copy: copy, plan: snap.plan(for: tuesday, today: tuesday),
      tomorrow: snap.plan(for: tuesday.adding(days: 1), today: tuesday))
    #expect(rest.workoutName == "Rest day" && rest.totalExercises == 0 && rest.plannedMinutes == nil)
    #expect(rest.tomorrow == "Push")

    // Mai cũng nghỉ / chưa lên lịch → không có dòng "Mai".
    let unplanned = HomeWidgets.todayWorkout(
      sessions: [], copy: copy, plan: snap.plan(for: monday.adding(days: 3), today: monday.adding(days: 3)),
      tomorrow: snap.plan(for: monday.adding(days: 4), today: monday.adding(days: 3)))
    #expect(unplanned.tomorrow == nil)

    // Đã có buổi hôm nay: buổi đã ghi thắng lịch.
    let done = HomeWidgets.todayWorkout(
      sessions: [.object(["template_name": .string("Arms"), "sets": .array([.object(["exerciseName": .string("Curl")])])])],
      copy: copy,
      plan: snap.plan(for: monday, today: monday))
    #expect(done.statusText == "Done" && done.plannedMinutes == nil)

    // Payload cũ không có `plannedMinutes` / `tomorrow`.
    let old = try JSONDecoder().decode(
      TodayWorkoutWidgetData.self,
      from: Data(#"{"workoutName":"Rest day","statusText":"x","completedExercises":0,"totalExercises":0}"#.utf8))
    #expect(old.plannedMinutes == nil && old.tomorrow == nil)
  }
}
