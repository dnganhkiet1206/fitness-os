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

  @Test func sessionShowsOnlyTheExactMovement() {
    for (name, key) in [
      ("Squat", "squat"), ("Barbell Back Squat", "squat"), ("Bench Press", "bench"), ("Hammer Curl", "hammer"),
      ("Bent Over Two-Dumbbell Row", "row"), ("Dumbbell Shoulder Press", "press"), ("Side Lateral Raise", "raise"),
      ("Stiff-Legged Dumbbell Deadlift", "sldl"),
    ] {
      #expect(WorkoutArt.sessionImage(name: name, day: day)?.hasPrefix("workout-art-\(key)-") == true, "\(name)")
    }
    for name in [
      "Goblet Squat", "Bulgarian Split Squat", "Incline Bench Press", "Dumbbell Bench Press", "Barbell Row", "Cable Curl",
      "Overhead Press", "Deadlift", "Romanian Deadlift", "Push-up", "Band Pull-apart", "",
    ] {
      #expect(WorkoutArt.sessionImage(name: name, day: day) == nil, "\(name)")
    }
  }

  @Test func squatStaysOffTheTrainingCard() {
    for d in 0..<30 {
      #expect(!WorkoutArt.image(exercises: [("Squat", [.legs])], day: day.adding(days: d)).contains("squat"))
      #expect(!WorkoutArt.image(exercises: [], day: day.adding(days: d)).contains("squat"))
    }
  }

  @Test func otherExercisesGetThePoseOfTheirMuscle() {
    #expect(WorkoutArt.poseImage(muscles: [.chest, .triceps]) == "workout-pose-chest")
    #expect(WorkoutArt.poseImage(muscles: [.cardio, .legs]) == "workout-pose-legs")
    #expect(WorkoutArt.poseImage(muscles: [.cardio]) == "workout-pose-plain")
    #expect(WorkoutArt.poseImage(muscles: []) == "workout-pose-plain")
    #expect(WorkoutArt.poseIsFullBody("workout-pose-calves"))
    #expect(!WorkoutArt.poseIsFullBody("workout-pose-chest"))
  }
}
