import ImageIO
import Testing

@testable import ASCND

struct FoodSpotterTests {
  /// Góc xoay của hình xem trước → chiều dựng ảnh cho phần nhận diện món. Cầm dọc là 90°.
  @Test(arguments: [
    (0, CGImagePropertyOrientation.up), (90, .right), (180, .down), (270, .left), (360, .up), (89.99, .right),
  ] as [(CGFloat, CGImagePropertyOrientation)])
  func aFrameStandsUprightWhicheverWayTheDeviceIsHeld(angle: CGFloat, expected: CGImagePropertyOrientation) {
    #expect(FoodSpotter.orientation(turnedBy: angle) == expected)
  }
}
