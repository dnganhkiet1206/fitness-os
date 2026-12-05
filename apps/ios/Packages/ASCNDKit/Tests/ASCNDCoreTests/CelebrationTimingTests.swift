import ASCNDCore
import Testing

struct CelebrationTimingTests {
  @Test func tapDismissWaitsForArmDelay() {
    #expect(!CelebrationTiming.shouldDismiss(elapsedMilliseconds: 0, viaCloseButton: false))
    #expect(!CelebrationTiming.shouldDismiss(elapsedMilliseconds: 349, viaCloseButton: false))
    #expect(CelebrationTiming.shouldDismiss(elapsedMilliseconds: 350, viaCloseButton: false))
    #expect(CelebrationTiming.shouldDismiss(elapsedMilliseconds: 351, viaCloseButton: false))
  }

  @Test func explicitCloseBypassesArmDelay() {
    #expect(CelebrationTiming.shouldDismiss(elapsedMilliseconds: 0, viaCloseButton: true))
  }

  @Test func voiceOverExtendsAutoDismiss() {
    #expect(CelebrationTiming.autoDismissMilliseconds(standard: 2_600, voiceOver: false) == 2_600)
    #expect(CelebrationTiming.autoDismissMilliseconds(standard: 4_000, voiceOver: false) == 4_000)
    #expect(CelebrationTiming.autoDismissMilliseconds(standard: 2_600, voiceOver: true) == 30_000)
    #expect(CelebrationTiming.autoDismissMilliseconds(standard: 4_000, voiceOver: true) == 30_000)
  }
}
