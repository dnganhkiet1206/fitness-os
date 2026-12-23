import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Ghi chú theo set, drop set, FST-7, superset (Kiệt 16/12).
private let curl1 = PlannedSet(key: "c1", exerciseId: "ex-curl", exerciseName: "Cable Curl", ordinal: 1, of: 2, weightKg: 20, reps: 10, plannedRest: 90)
private let curl2 = PlannedSet(key: "c2", exerciseId: "ex-curl", exerciseName: "Cable Curl", ordinal: 2, of: 2, weightKg: 20, reps: 10, plannedRest: 90)
private let push1 = PlannedSet(key: "p1", exerciseId: "ex-push", exerciseName: "Pushdown", ordinal: 1, of: 2, weightKg: 25, reps: 12, plannedRest: 90)
private let push2 = PlannedSet(key: "p2", exerciseId: "ex-push", exerciseName: "Pushdown", ordinal: 2, of: 2, weightKg: 25, reps: 12, plannedRest: 90)

private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
private let clock = FixedWallClock(iso8601: "2026-12-16T18:00:00+07:00")
private let today = LocalDate("2026-12-16")!

@MainActor
private func controller(
  _ store: InMemoryWorkoutStore = InMemoryWorkoutStore(), rows: [PlannedSet] = [curl1, curl2, push1, push2],
  onRest: @escaping @MainActor (RestEvent, PlannedSet?) -> Void = { _, _ in }
) async -> WorkoutSessionController {
  let c = WorkoutSessionController(
    plan: .init(date: today, templateId: "tpl", templateName: "Arms", rows: rows),
    userId: "u1", store: store, clock: clock, timeZone: saigon, onRest: onRest)
  await c.load()
  return c
}

@MainActor
struct SetTechniqueTests {
  // MARK: ghi chú

  @Test func noteIsSavedOnTheSetAndCleaned() async throws {
    let c = await controller()
    #expect(await c.setNote("  Trái 8, phải 9  ", for: "c1"))
    #expect(await c.toggle("c1"))
    let sets = WorkoutDay.sessionSets(c.rows, c.progress)
    #expect(sets.first?.note == "Trái 8, phải 9")
    let row = try #require(WorkoutSessionRecord(
      id: "s", userId: "u1", dateTime: EpochMillis(0), templateId: nil, templateName: "Arms", sets: sets))
    guard case .array(let written)? = row.row["sets"] else { Issue.record("no sets"); return }
    #expect(written.first?["note"] == JSONValue.string("Trái 8, phải 9"))
    #expect(await c.setNote("   ", for: "c1"))
    #expect(c.progress.note["c1"] == nil, "blank note is removed")
  }

  @Test func lastPerformanceCarriesNotesByWorkingSetNumber() {
    let sets: JSONValue = .array([
      .object(["exerciseName": .string("Cable Curl"), "weight": .number(5), "reps": .number(15), "warmup": .bool(true), "note": .string("warm")]),
      .object(["exerciseName": .string("Cable Curl"), "weight": .number(20), "reps": .number(10)]),
      .object(["exerciseName": .string("Cable Curl"), "weight": .number(20), "reps": .number(8), "note": .string("Trái 8, phải 9")]),
      .object(["exerciseName": .string("Cable Curl"), "weight": .number(15), "reps": .number(6), "technique": .string("drop"), "dropStep": .number(1)]),
    ])
    let table = PerformanceHistory.lastByExercise(
      [SessionHistoryRow(id: "s1", at: EpochMillis(1_000), sets: sets)], timeZone: saigon)
    let last = table["cable curl"]
    #expect(last?.notes == [SetNote(setNumber: 2, text: "Trái 8, phải 9")])
    #expect(last?.dropCount == 1)
    #expect(last?.setCount == 2, "drops are not extra working sets")
    #expect(last?.topSet == .init(weightKg: 20, reps: 10))
  }

  // MARK: drop set

  @Test func dropsFollowTheirSetAndAreNotRecords() async throws {
    let c = await controller()
    await c.setWeightText("20", for: "c1")
    #expect(await c.addDrop(to: "c1"))
    #expect(c.progress.drops["c1"]?.first?.weightText == "15", "about 80 %, rounded down to 2.5 kg")
    #expect(await c.updateDrop(0, of: "c1", repsText: "6"))
    #expect(await c.addDrop(to: "c1"))
    #expect(c.progress.drops["c1"]?.last?.weightText == "10")
    #expect(await c.toggle("c1"))
    let sets = WorkoutDay.sessionSets(c.rows, c.progress)
    #expect(sets.map(\.technique) == [nil, .drop, .drop])
    #expect(sets.map(\.dropStep) == [nil, 1, 2])
    #expect(sets.map(\.weightKg) == [20, 15, 10])

    // Kỷ lục bỏ các lần hạ tạ: 10 kg × 12 không phải kỷ lục reps ở 10 kg.
    let drop = RecordSet(exerciseName: "Cable Curl", weightKg: 10, reps: 12, technique: .drop)
    #expect(PersonalRecords.bests(from: [drop]).isEmpty)
  }

  /// The Vietnamese and Spanish decimal pads type a comma; the drop must keep its weight.
  @Test func dropWeightTypedWithACommaIsKept() async throws {
    let c = await controller()
    await c.setWeightText("20", for: "c1")
    #expect(await c.addDrop(to: "c1"))
    #expect(await c.updateDrop(0, of: "c1", weightText: "12,5"))
    #expect(c.progress.drops["c1"]?.first?.weightText == "12.5")
    #expect(await c.toggle("c1"))
    #expect(WorkoutDay.sessionSets(c.rows, c.progress).map(\.weightKg) == [20, 12.5])
    // Bản cũ đã lưu chữ có dấu phẩy trên máy: vẫn đọc đúng số.
    var old = c.progress
    old.drops["c1"] = [DropEntry(weightText: "12,5", repsText: "8")]
    #expect(WorkoutDay.sessionSets(c.rows, old).map(\.weightKg) == [20, 12.5])
  }

  @Test func dropsAreCappedAndRemovable() async {
    let c = await controller()
    for _ in 0..<SetTechniques.maxDrops { #expect(await c.addDrop(to: "c1")) }
    #expect(!(await c.addDrop(to: "c1")))
    #expect(await c.removeDrop(0, of: "c1"))
    #expect(c.progress.drops["c1"]?.count == SetTechniques.maxDrops - 1)
  }

  @Test func nextDropWeightRoundsByStep() {
    #expect(SetTechniques.nextDropWeight(from: 100, unit: .kg) == "80")
    #expect(SetTechniques.nextDropWeight(from: 22.5, unit: .kg) == "17.5")
    #expect(SetTechniques.nextDropWeight(from: 135, unit: .lbs) == "105")
    #expect(SetTechniques.nextDropWeight(from: 0, unit: .kg) == "")
  }

  // MARK: FST-7

  @Test func fst7MakesSevenShortRestSetsAndTagsThem() async throws {
    let c = await controller()
    await c.setWeightText("20", for: "c2")
    #expect(await c.setFST7(true, for: "ex-curl"))
    let curls = c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-curl" }
    #expect(curls.count == SetTechniques.fst7Sets)
    #expect(curls.allSatisfy { WorkoutDay.restSeconds($0, c.progress) == SetTechniques.fst7RestSeconds })
    #expect(c.performed(curls.last!).weightKg == 20, "added sets copy the last set")
    #expect(await c.toggle(curls[0].key))
    #expect(WorkoutDay.sessionSets(c.rows, c.progress).first?.technique == .fst7)

    #expect(await c.setFST7(false, for: "ex-curl"))
    #expect(c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-curl" }.count == 2, "unworked FST-7 sets go away")
    #expect(WorkoutDay.restSeconds(curl2, c.progress) == 90)
  }

  /// "+ Set" trên thẻ đang tập: bài theo kế hoạch cũng thêm được set; FST-7 giữ nghỉ 35 s.
  @Test func addSetWorksForPlannedExercises() async throws {
    let c = await controller()
    #expect(await c.addSet(toGroup: "ex-curl"))
    #expect(c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-curl" }.count == 3)
    #expect(await c.setFST7(true, for: "ex-curl"))
    #expect(await c.addSet(toGroup: "ex-curl"))
    let curls = c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-curl" }
    #expect(curls.count == SetTechniques.fst7Sets + 1)
    #expect(WorkoutDay.restSeconds(curls.last!, c.progress) == SetTechniques.fst7RestSeconds)
    #expect(await c.addSet(toGroup: "nope") == false)
  }

  // MARK: superset

  @Test func supersetAlternatesAndRestsOnlyAfterTheRound() async {
    var events: [RestEvent] = []
    let c = await controller(onRest: { e, _ in events.append(e) })
    #expect(await c.makeSuperset("ex-curl", with: "ex-push"))
    #expect(WorkoutFocus.next(c.rows, c.progress)?.key == "c1")
    #expect(await c.toggle("c1"))
    #expect(events.last == .cancel, "A1 → B1 without rest")
    #expect(WorkoutFocus.next(c.rows, c.progress)?.key == "p1")
    #expect(await c.toggle("p1"))
    #expect(events.last == .start(seconds: 90), "rest after the round")
    #expect(WorkoutFocus.next(c.rows, c.progress)?.key == "c2")
    let sets = WorkoutDay.sessionSets(c.rows, c.progress)
    #expect(sets.allSatisfy { $0.superset == "ex-curl" })
  }

  @Test func supersetRoundRestsForTheLongestMember() async {
    var events: [RestEvent] = []
    let squat1 = PlannedSet(key: "s1", exerciseId: "ex-squat", exerciseName: "Squat", ordinal: 1, of: 2, weightKg: 100, reps: 5, plannedRest: 150)
    let squat2 = PlannedSet(key: "s2", exerciseId: "ex-squat", exerciseName: "Squat", ordinal: 2, of: 2, weightKg: 100, reps: 5, plannedRest: 150)
    let c = await controller(rows: [squat1, squat2, curl1, curl2], onRest: { e, _ in events.append(e) })
    #expect(await c.makeSuperset("ex-squat", with: "ex-curl"))
    #expect(await c.toggle("s1"))
    #expect(events.last == .cancel)
    #expect(await c.toggle("c1"))
    #expect(events.last == .start(seconds: 150), "round rest = the longest member's rest, not the curl's 90 s")
    #expect(SetTechniques.roundRest(after: "ex-squat", c.rows, c.progress) == 150)
    // Không thuộc superset: nil.
    #expect(SetTechniques.roundRest(after: "ex-push", [push1], DayProgress()) == nil)
  }

  @Test func supersetPullsMembersTogetherAndCanBeUndone() async {
    let third = PlannedSet(key: "r1", exerciseId: "ex-row", exerciseName: "Row", ordinal: 1, of: 1, weightKg: 40, reps: 10, plannedRest: 90)
    let c = await controller(rows: [curl1, curl2, third, push1, push2])
    #expect(await c.makeSuperset("ex-curl", with: "ex-push"))
    #expect(WorkoutFocus.exercises(c.rows, c.progress).map(\.key) == ["ex-curl", "ex-push", "ex-row"])
    #expect(await c.leaveSuperset("ex-push"))
    #expect(c.progress.supersets.isEmpty)
  }

  @Test func oldDraftsDecodeWithoutTechniques() throws {
    let p = try JSONDecoder().decode(DayProgress.self, from: Data(#"{"done":{}}"#.utf8))
    #expect(p.note.isEmpty && p.drops.isEmpty && p.fst7.isEmpty && p.supersets.isEmpty)
  }
}
