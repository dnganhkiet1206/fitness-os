import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Thay bài trong buổi (WRK-03): xếp hạng gợi ý, luật mang prescription,
/// set đã xong ở lại dưới tên bài cũ.
private func lib(
  _ id: String, _ name: String, muscle: String?, equipment: String?, kind: String?
) -> LibraryExercise {
  LibraryExercise(id: id, userId: nil, name: name, muscleGroup: muscle, equipment: equipment, kind: kind)
}

private let bench = lib("ex-bench", "Bench Press", muscle: "chest/triceps", equipment: "barbell", kind: "compound")
private let machinePress = lib("ex-mp", "Machine Chest Press", muscle: "chest/triceps", equipment: "machine", kind: "compound")
private let dbPress = lib("ex-db", "Dumbbell Bench Press", muscle: "chest/shoulders", equipment: "dumbbell", kind: "compound")
private let fly = lib("ex-fly", "Cable Fly", muscle: "chest", equipment: "cable", kind: "isolation")
private let pushUp = lib("ex-pu", "Push-Up", muscle: "chest/triceps", equipment: "bodyweight", kind: "bodyweight")
private let plank = lib("ex-plank", "Plank", muscle: "abs", equipment: "bodyweight", kind: "timed")
private let squat = lib("ex-squat", "Squat", muscle: "legs/glutes", equipment: "barbell", kind: "compound")

private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
private let clock = FixedWallClock(iso8601: "2026-12-21T18:00:00+07:00")
private let today = LocalDate("2026-12-21")!

private func last(weight: Double, reps: Int, duration: Int? = nil, kind: ExerciseKind = .compound) -> LastPerformance {
  LastPerformance(
    exerciseKey: "x", exerciseName: "X", sessionId: "s1", at: EpochMillis(1_700_000_000_000),
    date: LocalDate("2026-12-14")!, setCount: 3, totalReps: reps * 3, totalVolumeKg: weight * Double(reps * 3),
    topSet: LastPerformance.TopSet(weightKg: weight, reps: reps), bestDurationSec: duration, kind: kind)
}

struct ExerciseSwapRankingTests {
  @Test func samePrimaryMuscleAndDifferentEquipmentRankFirst() {
    let out = ExerciseSwap.suggestions(
      for: ExerciseSwap.Original(bench),
      in: [bench, squat, fly, machinePress, dbPress, plank],
      usage: ["cable fly": 9], limit: 10)
    #expect(out.first?.exercise.id == "ex-mp")
    #expect(out.map(\.exercise.id).contains("ex-bench") == false, "không gợi ý chính nó")
    #expect(out.first?.samePrimaryMuscle == true)
    #expect(out.first?.differentEquipment == true)
    #expect(out.last?.exercise.id == "ex-plank", "lệch cơ + lệch loại timed đứng cuối")
  }

  @Test func exercisesAlreadyInTheSessionAreExcluded() {
    let out = ExerciseSwap.suggestions(
      for: ExerciseSwap.Original(bench),
      in: [machinePress, dbPress, fly],
      excludingNames: ["Dumbbell Bench Press"], excludingIds: ["ex-fly"])
    #expect(out.map(\.exercise.id) == ["ex-mp"])
  }

  @Test func familiarityBreaksTiesWithinTheSameMuscle() {
    let out = ExerciseSwap.suggestions(
      for: ExerciseSwap.Original(bench),
      in: [dbPress, machinePress],
      usage: ["dumbbell bench press": 6], favorites: ["ex-db"])
    #expect(out.first?.exercise.id == "ex-db")
  }
}

struct ExerciseSwapPlanTests {
  private var remaining: [ExerciseSwap.RemainingSet] {
    [
      .init(warmup: true, reps: 8, repsText: nil, restSeconds: 60, targetRpe: 5),
      .init(warmup: false, reps: 8, repsText: "7", restSeconds: 120, targetRpe: 8),
      .init(warmup: false, reps: 6, repsText: nil, restSeconds: 120, targetRpe: 9),
    ]
  }

  @Test func compatibleSwapKeepsSetsRepsRpeRestAndSeedsLoadFromCandidateHistory() {
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress, remaining: remaining, last: last(weight: 45, reps: 10))
    #expect(plan.compatibility == .compatible)
    #expect(plan.repsKept)
    #expect(plan.seedWeightKg == 45, "tạ từ lịch sử bài mới, không phải 60 kg bench")
    #expect(plan.sets.map(\.repsText) == ["8", "7", "6"], "chữ đã gõ thắng kế hoạch")
    #expect(plan.sets.map(\.restSeconds) == [60, 120, 120])
    #expect(plan.sets.map(\.targetRpe) == [5, 8, 9])
    #expect(plan.sets.map(\.warmup) == [true, false, false])
  }

  @Test func noCandidateHistoryLeavesLoadBlankInsteadOfCopyingTheOriginal() {
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress, remaining: remaining, last: nil)
    #expect(plan.seedWeightKg == nil)
  }

  @Test func timedMismatchDoesNotTransferReps() {
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: plank, remaining: remaining,
      last: last(weight: 0, reps: 0, duration: 50, kind: .timed))
    #expect(plan.compatibility == .timedMismatch)
    #expect(!plan.repsKept)
    #expect(plan.sets.allSatisfy { $0.repsText == "50s" }, "thời gian giữ từ lịch sử bài mới")
    #expect(plan.seedWeightKg == nil)
    #expect(plan.sets.map(\.targetRpe) == [5, 8, 9], "RPE/nghỉ/set vẫn giữ")
  }

  @Test func timedMismatchWithoutHistoryLeavesRepsBlank() {
    let plan = ExerciseSwap.plan(
      originalKind: .timed, candidate: machinePress,
      remaining: [.init(warmup: false, reps: 0, repsText: "45s", restSeconds: 60, targetRpe: 7)],
      last: nil)
    #expect(plan.compatibility == .timedMismatch)
    #expect(plan.sets.first?.repsText == nil, "45s không thành 45 reps")
  }

  @Test func bodyweightAndIsolationAreExplainedAsNotEquivalent() {
    #expect(ExerciseSwap.compatibility(original: .compound, candidate: .bodyweight) == .loadNotComparable)
    #expect(ExerciseSwap.compatibility(original: .compound, candidate: .isolation) == .stimulusDiffers)
    #expect(ExerciseSwap.compatibility(original: nil, candidate: .compound) == .unknownKind)
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: pushUp, remaining: remaining,
      last: last(weight: 10, reps: 12, kind: .bodyweight))
    #expect(plan.seedWeightKg == 10, "tạ đeo của chính bài bodyweight")
    #expect(plan.sets.map(\.repsText) == ["8", "7", "6"])
  }
}

@MainActor
struct ExerciseSwapControllerTests {
  private var rows: [PlannedSet] {
    [
      PlannedSet(key: "b-w", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 1, of: 1, weightKg: 30, reps: 8, plannedRest: 60, plannedRpe: 5, warmup: true),
      PlannedSet(key: "b1", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 1, of: 3, weightKg: 60, reps: 8, plannedRest: 120, plannedRpe: 8),
      PlannedSet(key: "b2", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 2, of: 3, weightKg: 60, reps: 8, plannedRest: 120, plannedRpe: 8),
      PlannedSet(key: "b3", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 3, of: 3, weightKg: 60, reps: 6, plannedRest: 120, plannedRpe: 9),
      PlannedSet(key: "r1", exerciseId: "ex-row", exerciseName: "Seated Row", ordinal: 1, of: 1, weightKg: 50, reps: 10, plannedRest: 90),
    ]
  }

  private func controller(_ store: InMemoryWorkoutStore) async -> WorkoutSessionController {
    let c = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl", templateName: "Push", rows: rows),
      userId: "u1", store: store, clock: clock, timeZone: saigon,
      makeId: { "swap1" })
    await c.load()
    return c
  }

  @Test func swapBeforeAnySetKeepsPrescriptionAndPosition() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress,
      remaining: c.remainingSets(group: "ex-bench"), last: last(weight: 45, reps: 10))
    let key = try #require(await c.swapExercise(group: "ex-bench", to: machinePress, plan: plan))
    #expect(c.rows.map(\.exerciseName) == [
      "Machine Chest Press", "Machine Chest Press", "Machine Chest Press", "Machine Chest Press", "Seated Row",
    ])
    let swapped = c.rows.filter { WorkoutFocus.exerciseKey($0) == key }
    #expect(swapped.count == 4)
    #expect(c.progress.warmup[swapped[0].key] == true)
    #expect(c.progress.repsText[swapped[1].key] == "8")
    #expect(c.progress.repsText[swapped[3].key] == "6")
    #expect(c.progress.rest[swapped[1].key] == 120)
    #expect(c.progress.targetRpe[swapped[3].key] == 9)
    #expect(c.performed(swapped[1]).weightKg == 45, "tạ hạt giống bài mới")
    #expect(c.performed(swapped[0]).weightKg == 22.5, "khởi động 50% của tạ hạt giống")
    // Mở lại app: buổi giữ nguyên hình dạng sau thay.
    let reopened = await controller(store)
    #expect(reopened.rows.map(\.exerciseName) == c.rows.map(\.exerciseName))
  }

  @Test func doneSetsStayUnderTheOriginalExercise() async throws {
    let c = await controller(InMemoryWorkoutStore())
    #expect(await c.toggle("b-w"))
    #expect(await c.toggle("b1"))
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: dbPress,
      remaining: c.remainingSets(group: "ex-bench"), last: last(weight: 22.5, reps: 9))
    _ = try #require(await c.swapExercise(group: "ex-bench", to: dbPress, plan: plan))
    #expect(c.rows.map(\.exerciseName) == [
      "Bench Press", "Bench Press", "Dumbbell Bench Press", "Dumbbell Bench Press", "Seated Row",
    ])
    #expect(c.progress.done["b1"] == true)
    // Chốt buổi: lịch sử ghi bench cho set đã xong, bài mới cho phần còn lại.
    for row in c.rows where c.progress.done[row.key] != true {
      #expect(await c.toggle(row.key))
    }
    let summary = try await c.finish()
    #expect(summary.exerciseCount == 3, "Bench Press + Dumbbell Bench Press + Seated Row")
  }

  @Test func swappedPlannedExerciseIsRecordedAsReplacedNotRemoved() async throws {
    let c = await controller(InMemoryWorkoutStore())
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress,
      remaining: c.remainingSets(group: "ex-bench"), last: nil)
    _ = try #require(await c.swapExercise(group: "ex-bench", to: machinePress, plan: plan))
    let skipped = SkippedExercise.of(planned: rows, c.progress)
    #expect(skipped == [
      SkippedExercise(exerciseId: "ex-bench", exerciseName: "Bench Press", reason: .replaced),
      SkippedExercise(exerciseId: "ex-row", exerciseName: "Seated Row", reason: .notDone),
    ])
  }

  @Test func partiallyDoneSwapIsNotSkipped() async throws {
    let c = await controller(InMemoryWorkoutStore())
    #expect(await c.toggle("b1"))
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress,
      remaining: c.remainingSets(group: "ex-bench"), last: nil)
    _ = try #require(await c.swapExercise(group: "ex-bench", to: machinePress, plan: plan))
    #expect(SkippedExercise.of(planned: rows, c.progress).map(\.reason) == [.notDone])
  }

  @Test func completedExerciseCannotBeSwappedAndInSessionNameIsRefused() async {
    let c = await controller(InMemoryWorkoutStore())
    for key in ["b-w", "b1", "b2", "b3"] { #expect(await c.toggle(key)) }
    #expect(!c.canSwapExercise(group: "ex-bench"))
    let plan = ExerciseSwap.plan(
      originalKind: .compound, candidate: machinePress, remaining: [], last: nil)
    #expect(await c.swapExercise(group: "ex-bench", to: machinePress, plan: plan) == nil)

    let c2 = await controller(InMemoryWorkoutStore())
    let rowPlan = ExerciseSwap.plan(
      originalKind: .compound, candidate: lib("ex-row", "Seated Row", muscle: "back", equipment: "cable", kind: "compound"),
      remaining: c2.remainingSets(group: "ex-bench"), last: nil)
    let refused = await c2.swapExercise(
      group: "ex-bench",
      to: lib("ex-row", "Seated Row", muscle: "back", equipment: "cable", kind: "compound"),
      plan: rowPlan)
    #expect(refused == nil, "bài đã có trong buổi thì không thay trùng")
  }

  @Test func oldDraftsWithoutReplacedFieldsDecode() throws {
    let blob = Data(#"{"done":{"b1":true},"removed":["ex-row"]}"#.utf8)
    let p = try JSONDecoder().decode(DayProgress.self, from: blob)
    #expect(p.replacedRows.isEmpty)
    #expect(p.replacedGroups.isEmpty)
  }
}
