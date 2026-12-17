import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Xoá bài khỏi buổi (Kiệt 16/12): bài theo kế hoạch hay bài thêm, mẫu tập không đổi.
private let bench1 = PlannedSet(key: "b1", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 1, of: 2, weightKg: 60, reps: 8, plannedRest: 90)
private let bench2 = PlannedSet(key: "b2", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 2, of: 2, weightKg: 60, reps: 8, plannedRest: 90)
private let row1 = PlannedSet(key: "r1", exerciseId: "ex-row", exerciseName: "Seated Row", ordinal: 1, of: 1, weightKg: 50, reps: 10, plannedRest: 90)

private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
private let clock = FixedWallClock(iso8601: "2026-10-05T14:00:00+07:00")
private let today = LocalDate("2026-10-05")!

@MainActor
private func controller(_ store: InMemoryWorkoutStore) async -> WorkoutSessionController {
  let c = WorkoutSessionController(
    plan: .init(date: today, templateId: "tpl", templateName: "Back", rows: [bench1, bench2, row1]),
    userId: "u1", store: store, clock: clock, timeZone: saigon)
  await c.load()
  return c
}

@MainActor
struct RemoveExerciseTests {
  @Test func removingAPlannedExerciseDropsItsRowsAndTicksAndSurvivesReopen() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.setRepsText("8", for: "b1")
    #expect(await c.toggle("b1"))
    #expect(c.canRemoveExercise(group: "ex-bench"))
    #expect(await c.removeExercise(group: "ex-bench"))
    #expect(c.rows.map(\.key) == ["r1"])
    #expect(c.progress.done["b1"] == nil)
    #expect(c.phase == .idle, "no orphan tick keeps the session active")

    let reopened = await controller(store)
    #expect(reopened.rows.map(\.key) == ["r1"])
  }

  @Test func removingAPlannedExerciseAlsoDropsExtraSetsThatJoinedIt() async {
    let c = await controller(InMemoryWorkoutStore())
    #expect(await c.addExercise(name: "Bench Press", sets: 2, joining: "ex-bench") == "ex-bench")
    #expect(c.rows.count == 5)
    #expect(await c.removeExercise(group: "ex-bench"))
    #expect(c.rows.map(\.key) == ["r1"])
    #expect(c.progress.extra.isEmpty)
  }

  @Test func removingAnAddedExerciseUsesItsGroupKey() async throws {
    let c = await controller(InMemoryWorkoutStore())
    let key = try #require(await c.addExercise(name: "Face Pull", sets: 3))
    #expect(await c.removeExercise(group: key))
    #expect(c.progress.extra.isEmpty)
    #expect(c.progress.removed.isEmpty, "added exercises leave no tombstone")
  }

  @Test func anExerciseWithASavedSetCannotBeRemoved() async throws {
    let c = await controller(InMemoryWorkoutStore())
    await c.setRepsText("10", for: "r1")
    #expect(await c.toggle("r1"))
    _ = try await c.finish()
    #expect(!c.canRemoveExercise(group: "ex-row"))
    #expect(!(await c.removeExercise(group: "ex-row")))
    #expect(c.rows.contains { $0.key == "r1" })
  }

  @Test func oldDraftsWithoutRemovedDecode() throws {
    let blob = Data(#"{"done":{"b1":true}}"#.utf8)
    let p = try JSONDecoder().decode(DayProgress.self, from: blob)
    #expect(p.removed.isEmpty)
    #expect(p.done["b1"] == true)
  }
}
