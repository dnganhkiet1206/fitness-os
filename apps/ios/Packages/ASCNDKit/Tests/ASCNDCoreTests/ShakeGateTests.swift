import ASCNDCore
import Foundation
import Testing

@Suite struct ShakeGateTests {
  private let t0 = Date(timeIntervalSince1970: 1_000_000)

  @Test func singleShakeDoesNotOpen() {
    var gate = ShakeGate()
    #expect(gate.shake(at: t0) == false)
  }

  @Test func secondShakeInsideWindowOpens() {
    var gate = ShakeGate()
    #expect(gate.shake(at: t0) == false)
    #expect(gate.shake(at: t0.addingTimeInterval(1.0)) == true)
    // Lần lắc kế tiếp bắt đầu lại từ đầu.
    #expect(gate.shake(at: t0.addingTimeInterval(1.5)) == false)
  }

  @Test func shakesTooFarApartDoNotOpen() {
    var gate = ShakeGate()
    #expect(gate.shake(at: t0) == false)
    #expect(gate.shake(at: t0.addingTimeInterval(ShakeGate.window + 0.1)) == false)
    // Lần thứ hai thành lần đầu mới.
    #expect(gate.shake(at: t0.addingTimeInterval(ShakeGate.window + 0.6)) == true)
  }

  @Test func workoutScreenIgnoresShakes() {
    var gate = ShakeGate()
    gate.workoutAppeared()
    #expect(gate.shake(at: t0) == false)
    #expect(gate.shake(at: t0.addingTimeInterval(0.5)) == false)
    #expect(gate.shake(at: t0.addingTimeInterval(1.0)) == false)
  }

  @Test func shakeBeforeWorkoutDoesNotCountAfterLeaving() {
    var gate = ShakeGate()
    #expect(gate.shake(at: t0) == false)
    gate.workoutAppeared()
    gate.workoutDisappeared()
    #expect(gate.shake(at: t0.addingTimeInterval(0.5)) == false)
  }

  @Test func nestedWorkoutScreensCount() {
    var gate = ShakeGate()
    gate.workoutAppeared()
    gate.workoutAppeared()
    gate.workoutDisappeared()
    #expect(gate.workoutVisible)
    gate.workoutDisappeared()
    gate.workoutDisappeared()
    #expect(!gate.workoutVisible)
    #expect(gate.workoutScreens == 0)
  }

  @Test func clockGoingBackwardsDoesNotOpen() {
    var gate = ShakeGate()
    #expect(gate.shake(at: t0) == false)
    #expect(gate.shake(at: t0.addingTimeInterval(-0.5)) == false)
  }
}
