import Foundation
import Testing

@testable import ASCND

@Suite struct PermissionAskTests {
  @Test func firstOpenAsksEverythingInOrder() {
    #expect(
      PermissionAsk.pending(healthAvailable: true, healthAsked: false, notificationsAsked: false, cameraAsked: false)
        == [.health, .notifications, .camera])
  }

  @Test func whatIOSAlreadyAskedIsNotAskedAgain() {
    #expect(
      PermissionAsk.pending(healthAvailable: true, healthAsked: true, notificationsAsked: true, cameraAsked: false)
        == [.camera])
    #expect(
      PermissionAsk.pending(healthAvailable: false, healthAsked: false, notificationsAsked: true, cameraAsked: true).isEmpty)
  }
}
