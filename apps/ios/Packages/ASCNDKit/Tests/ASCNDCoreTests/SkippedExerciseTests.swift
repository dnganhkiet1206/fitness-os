import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// D12 (Kiệt duyệt migration 18/12): giờ bắt đầu buổi và bài bỏ đi kèm buổi đã chốt.
private let squat1 = PlannedSet(key: "s1", exerciseId: "ex-squat", exerciseName: "Squat", ordinal: 1, of: 2, weightKg: 100, reps: 5, plannedRest: 150)
private let squat2 = PlannedSet(key: "s2", exerciseId: "ex-squat", exerciseName: "Squat", ordinal: 2, of: 2, weightKg: 100, reps: 5, plannedRest: 150)
private let curl1 = PlannedSet(key: "c1", exerciseId: "ex-curl", exerciseName: "Cable Curl", ordinal: 1, of: 1, weightKg: 20, reps: 10, plannedRest: 90)
private let push1 = PlannedSet(key: "p1", exerciseId: "ex-push", exerciseName: "Pushdown", ordinal: 1, of: 1, weightKg: 25, reps: 12, plannedRest: 90)

private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
private let today = LocalDate("2026-12-18")!

@MainActor
struct SkippedExerciseTests {
  @Test func removedAndUntickedPlannedExercisesAreSkipped() {
    var p = DayProgress()
    p.done["s1"] = true
    p.removed = ["ex-push"]
    let skipped = SkippedExercise.of(planned: [squat1, squat2, curl1, push1], p)
    #expect(skipped == [
      SkippedExercise(exerciseId: "ex-curl", exerciseName: "Cable Curl", reason: .notDone),
      SkippedExercise(exerciseId: "ex-push", exerciseName: "Pushdown", reason: .removed),
    ])
  }

  @Test func warmupOnlyDoesNotCountAsDone() {
    var p = DayProgress()
    p.done["c1"] = true
    p.warmup["c1"] = true
    p.done["s1"] = true
    #expect(SkippedExercise.of(planned: [squat1, curl1], p).map(\.reason) == [.notDone])
  }

  @Test func finishSendsStartedAtAndSkippedExercises() async throws {
    let clock = ManualClock(FixedWallClock(iso8601: "2026-12-18T18:00:00+07:00").nowMillis())
    var enqueued: [OutboxEntry] = []
    let c = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl", templateName: "Legs", rows: [squat1, squat2, curl1, push1]),
      userId: "u1", store: InMemoryWorkoutStore(), clock: clock, timeZone: saigon,
      onEnqueued: { enqueued.append($0) })
    await c.load()
    #expect(await c.toggle("s1"))
    #expect(await c.removeExercise(group: "ex-push"))
    clock.advance(20 * 60_000)
    _ = try await c.finish()
    let payload = try #require(enqueued.last?.payload)
    #expect(payload["started_at"] == .string("2026-12-18T11:00:00.000Z"))
    #expect(payload["duration_sec"] == .number(1200))
    #expect(payload["skipped_exercises"] == .array([
      .object(["exerciseId": .string("ex-curl"), "exerciseName": .string("Cable Curl"), "reason": .string("not_done")]),
      .object(["exerciseId": .string("ex-push"), "exerciseName": .string("Pushdown"), "reason": .string("removed")]),
    ]))
  }

  @Test func startedAtOutsideTheServerBoundsIsLeftOut() throws {
    var r = try #require(WorkoutSessionRecord(
      id: "s", userId: "u1", dateTime: EpochMillis(1_000_000_000), templateId: nil, templateName: "X",
      sets: [SessionSet(exerciseId: "x", exerciseName: "X", weightKg: 10, reps: 5, rpe: 7)]))
    #expect(r.row["started_at"] == nil && r.row["skipped_exercises"] == nil)
    r.startedAt = EpochMillis(1_000_000_001)
    #expect(r.row["started_at"] == nil, "sau giờ ghi: bỏ, không để server từ chối cả hàng")
    r.startedAt = EpochMillis(1_000_000_000 - 86_400_001)
    #expect(r.row["started_at"] == nil, "trước hơn một ngày: bỏ")
    r.startedAt = EpochMillis(1_000_000_000 - 3_600_000)
    #expect(r.row["started_at"] != nil)
  }
}
