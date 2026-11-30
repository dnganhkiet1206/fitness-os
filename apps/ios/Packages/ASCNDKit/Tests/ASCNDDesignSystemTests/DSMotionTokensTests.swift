import ASCNDDesignSystem
import Testing

/// Token chuyển động (MOTION_SYSTEM.md §2): giá trị nằm trong khoảng, khác
/// nhau theo từng loại, cổng Reduce Motion trả `nil`.
struct DSMotionTokensTests {
  @Test func tokenDurationsAreInsideTheirBands() {
    #expect((0.10...0.14).contains(DSMotionTokens.press))
    #expect((0.14...0.20).contains(DSMotionTokens.selection))
    #expect((0.16...0.22).contains(DSMotionTokens.fastState))
    #expect((0.22...0.32).contains(DSMotionTokens.standard))
    #expect((0.25...0.40).contains(DSMotionTokens.modal))
    #expect((0.35...0.50).contains(DSMotionTokens.emphasis))
    #expect(DSMotionTokens.entrance <= 0.55, "entrance: tổng ≤ 0.55s")
    #expect(DSMotionTokens.scrim == 0.18, "scrim giữ nguyên 0.18")
    #expect((0.30...0.50).contains(DSMotionTokens.count))
    #expect((0.60...0.90).contains(DSMotionTokens.ringFill))
  }

  @Test func tokenDurationsAreDistinctPerCategory() {
    let all = [
      DSMotionTokens.press, DSMotionTokens.pressSettle, DSMotionTokens.selection,
      DSMotionTokens.fastState, DSMotionTokens.standard, DSMotionTokens.modal,
      DSMotionTokens.emphasis, DSMotionTokens.entrance, DSMotionTokens.scrim,
      DSMotionTokens.count, DSMotionTokens.ringFill,
    ]
    #expect(Set(all).count == all.count, "mỗi token một thời lượng riêng")
  }

  @Test func standardTokenKeepsTheOldTransitionDuration() {
    #expect(DSMotionTokens.standard == 0.25)
  }

  @Test func pressConstantsMatchTheThreeOldStyles() {
    #expect(DSMotionTokens.pressScale == 0.97)
    #expect(DSMotionTokens.pressedOpacity == 0.85, "TodayPressStyle")
    #expect(DSMotionTokens.pillPressedOpacity == 0.75, "DSPillButtonStyle")
  }

  @Test func reduceMotionGateReturnsNilDuration() {
    #expect(DSMotionTokens.duration(DSMotionTokens.standard, reduceMotion: true) == nil)
    #expect(DSMotionTokens.duration(DSMotionTokens.standard, reduceMotion: false) == 0.25)
    #expect(DSMotionTokens.duration(DSMotionTokens.press, reduceMotion: true) == nil)
  }

  #if canImport(SwiftUI)
    // Chỉ chạy trên macOS (Linux không có SwiftUI): cổng `DSMotion.animation`
    // thật sự trả `nil` khi Reduce Motion bật.
    @Test func reduceMotionGateReturnsNilAnimation() {
      #expect(DSMotion.animation(.smooth, reduceMotion: true) == nil)
      #expect(DSMotion.animation(.smooth, reduceMotion: false) != nil)
      #expect(DSMotion.animation(DSMotion.standard, reduceMotion: true) == nil)
    }
  #endif
}
