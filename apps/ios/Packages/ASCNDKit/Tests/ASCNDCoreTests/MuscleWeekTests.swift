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

  @Test func intensityAndRestOrder() {
    #expect(MuscleWeek.intensity(nil) == 0)
    #expect(MuscleWeek.intensity(.init(sets: 20)) == 1)
    #expect(MuscleWeek.intensity(.init(sets: 1)) > 0.25)
    let loads: [MuscleGroup: MuscleWeek.Load] = [.chest: .init(sets: 3, lastTrainedDays: 1), .legs: .init(lastTrainedDays: 9)]
    #expect(MuscleWeek.restFirst([.chest, .back, .legs, .shoulders], loads: loads) == [.back, .shoulders, .legs, .chest])
  }
}
