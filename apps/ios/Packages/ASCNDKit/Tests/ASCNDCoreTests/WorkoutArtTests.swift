@testable import ASCNDCore
import Testing

struct WorkoutArtTests {
  let day = LocalDate("2026-12-27")!

  @Test func ownPictureWinsOverMuscleGroup() {
    #expect(WorkoutArt.motion(name: "Barbell Bench Press") == .bench)
    #expect(WorkoutArt.motion(name: "Hammer Curl") == .hammer)
    #expect(WorkoutArt.motion(name: "Romanian Deadlift") == .deadlift)
    #expect(WorkoutArt.motion(name: "Seated Leg Curl") == nil)
    #expect(WorkoutArt.motion(name: "Upright Row") == nil)
    #expect(WorkoutArt.motion(name: "Narrow Push-up") == nil)
    let art = WorkoutArt.image(exercises: [("Squat", [.legs]), ("Bench Press", [.chest])], day: day)
    #expect(art.hasPrefix("workout-art-bench"))
  }

  @Test func sameWorkoutNextWeekShowsAnotherAngle() {
    let ex: [(name: String, muscles: [MuscleGroup])] = [("Bench Press", [.chest])]
    #expect(WorkoutArt.image(exercises: ex, day: day) != WorkoutArt.image(exercises: ex, day: day.adding(days: 7)))
  }

  @Test func fallsBackToMuscleThenAnything() {
    #expect(WorkoutArt.image(exercises: [("Lunge", [.legs])], day: day).hasPrefix("workout-art-sldl"))
    #expect(WorkoutArt.image(exercises: [("Plank", [.abs])], day: day).hasPrefix("workout-art-"))
    #expect(WorkoutArt.image(exercises: [], day: day).hasPrefix("workout-art-"))
  }
}
