@testable import ASCNDCore
import Foundation
import Testing

struct MuscleWeekTests {
  let today = LocalDate("2026-12-11")!

  func perf(_ name: String, daysAgo: Int, sets: Int) -> ExercisePerformance {
    ExercisePerformance(
      exerciseKey: PersonalRecords.exerciseKey(name), exerciseName: name, sessionId: "s\(daysAgo)", at: EpochMillis(0),
      date: today.adding(days: -daysAgo), kind: .compound, setCount: sets, totalReps: sets * 8, totalVolumeKg: 0,
      bestWeightKg: nil, bestReps: nil, bestE1rmKg: nil, bestDurationSec: nil, records: [], bodyweightKg: nil)
  }

  let library = [
    LibraryExercise(id: "1", userId: nil, name: "Bench Press", muscleGroup: "chest", equipment: nil, kind: nil),
    LibraryExercise(id: "2", userId: nil, name: "Squat", muscleGroup: "legs", equipment: nil, kind: nil),
    LibraryExercise(id: "3", userId: nil, name: "Treadmill", muscleGroup: "cardio", equipment: nil, kind: nil),
  ]

  @Test func countsSetsInsideSevenDaysAndLastTrained() {
    let l = MuscleWeek.loads(
      [perf("Bench Press", daysAgo: 1, sets: 3), perf("bench press", daysAgo: 6, sets: 2),
       perf("Bench Press", daysAgo: 7, sets: 5), perf("Squat", daysAgo: 12, sets: 4),
       perf("Treadmill", daysAgo: 0, sets: 1), perf("Unknown Lift", daysAgo: 0, sets: 9)],
      library: library, today: today)
    #expect(l[.chest] == MuscleWeek.Load(sets: 5, lastTrainedDays: 1))
    #expect(l[.legs] == MuscleWeek.Load(sets: 0, lastTrainedDays: 12))
    #expect(l[.cardio] == nil)
    #expect(l.count == 2)
  }

  /// Kiệt 15/12: hôm nay 18 set mà thẻ ghi 11. Tổng đếm mọi set làm việc một lần (cả bài gõ
  /// tay); bài sai chính tả / số nhiều vẫn ghép được nhóm cơ để tô bản đồ.
  @Test func totalCountsEverySetOnceAndTyposStillColourTheMap() {
    let lib = library + [
      LibraryExercise(id: "4", userId: nil, name: "Machine Chest Press", muscleGroup: "chest", equipment: nil, kind: nil),
      LibraryExercise(id: "5", userId: nil, name: "Arnold Press", muscleGroup: "shoulders, triceps", equipment: nil, kind: nil),
    ]
    let ps = [
      perf("Machine chess press", daysAgo: 0, sets: 2), perf("Bench Presses", daysAgo: 0, sets: 3),
      perf("Arnold Press", daysAgo: 0, sets: 4), perf("My Own Lift", daysAgo: 0, sets: 9),
      perf("Squat", daysAgo: 7, sets: 5),
    ]
    #expect(MuscleWeek.totalSets(ps, today: today) == 18, "mỗi set một lần, kể cả bài gõ tay; ngoài 7 ngày thì không")
    let l = MuscleWeek.loads(ps, library: lib, today: today)
    #expect(l[.chest]?.sets == 5, "sai một chữ và số nhiều vẫn vào Ngực")
    #expect(l[.shoulders]?.sets == 4)
    #expect(l.values.reduce(0) { $0 + $1.sets } != MuscleWeek.totalSets(ps, today: today), "cộng theo nhóm không phải tổng")
  }

  @Test func intensityAndRestOrder() {
    #expect(MuscleWeek.intensity(nil) == 0)
    #expect(MuscleWeek.intensity(.init(sets: 20)) == 1)
    #expect(MuscleWeek.intensity(.init(sets: 1)) > 0.25)
    let loads: [MuscleGroup: MuscleWeek.Load] = [.chest: .init(sets: 3, lastTrainedDays: 1), .legs: .init(lastTrainedDays: 9)]
    #expect(MuscleWeek.restFirst([.chest, .back, .legs, .shoulders], loads: loads) == [.back, .shoulders, .legs, .chest])
  }
}
