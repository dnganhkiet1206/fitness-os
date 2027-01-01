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
    #expect(WorkoutArt.image(exercises: [("Plank", [.abs])], day: day) == "workout-pose-abs")
    #expect(WorkoutArt.image(exercises: [], day: day) == "workout-pose-plain")
  }

  /// Kiệt 01/01: buổi lưng vai có thêm một bài cuốn búa mà thẻ hiện người cuốn tay.
  @Test func oneArmExerciseDoesNotTakeOverTheCard() {
    let ex: [(name: String, muscles: [MuscleGroup])] = [
      ("Seated cable row", [.back]), ("Lat Pulldown", [.back]), ("Machine lat pulldown", [.back]),
      ("Dumbbell Shoulder Press", [.shoulders]), ("Reverse Flyes", [.shoulders]), ("Hammer Curl", [.biceps]),
    ]
    #expect(WorkoutArt.leading(ex) == [.back, .shoulders])
    for d in 0..<14 {
      let art = WorkoutArt.image(exercises: ex, day: day.adding(days: d))
      #expect(art.contains("row") || art.contains("press"))
    }
  }

  @Test func armDayStillShowsArms() {
    #expect(WorkoutArt.leading([("Hammer Curl", [.biceps]), ("Curl", [.biceps]), ("Lat Pulldown", [.back])]) == [.biceps])
    #expect(WorkoutArt.image(exercises: [("Triceps Pushdown", [.triceps])], day: day) == "workout-pose-triceps")
  }

  /// Hình luôn tô đúng một nhóm cơ chính của buổi, dù tên bài chưa có trong thư viện.
  @Test func namesAloneAreEnough() {
    #expect(WorkoutArt.leading([("Barbell Row", []), ("Cable Row", []), ("Hammer Curl", [])]) == [.back])
  }

  @Test func squatStaysOffTheTrainingCard() {
    for d in 0..<30 {
      #expect(!WorkoutArt.image(exercises: [("Squat", [.legs])], day: day.adding(days: d)).contains("squat"))
      #expect(!WorkoutArt.image(exercises: [], day: day.adding(days: d)).contains("squat"))
    }
  }

  @Test func everyExerciseGetsThePoseOfItsMuscle() {
    #expect(WorkoutArt.poseImage(muscles: [.chest, .triceps]) == "workout-pose-chest")
    #expect(WorkoutArt.poseImage(muscles: [.cardio, .legs]) == "workout-pose-legs")
    #expect(WorkoutArt.poseImage(muscles: [.cardio]) == "workout-pose-plain")
    #expect(WorkoutArt.poseImage(muscles: []) == "workout-pose-plain")
    #expect(WorkoutArt.poseIsFullBody("workout-pose-calves"))
    #expect(!WorkoutArt.poseIsFullBody("workout-pose-chest"))
  }
}
