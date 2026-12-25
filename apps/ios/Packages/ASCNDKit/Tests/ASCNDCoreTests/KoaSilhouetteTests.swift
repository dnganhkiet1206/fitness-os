import Foundation
import Testing

@testable import ASCNDCore

/// Chạm phải trúng Koa (Kiệt 24/12): vùng chạm đúng bằng hình đang vẽ, ở mọi dáng.
struct KoaSilhouetteTests {
  static func options(_ change: (inout KoaRender.Options) -> Void = { _ in }) -> KoaRender.Options {
    var o = KoaRender.Options()
    change(&o)
    return o
  }

  @Test func theRoomAroundKoaIsNotKoa() {
    for pose in [KoaFlags.Pose.idle] {
      let s = KoaSilhouette(Self.options { $0.pose = pose })
      for p in [(5.0, 5.0), (235, 5), (120, 6), (4, 200), (236, 200), (20, 285), (220, 285)] {
        #expect(!s.contains(x: p.0, y: p.1), "\(pose) \(p)")
      }
    }
  }

  @Test func everyPartIsHitInEveryPose() {
    for pose in KoaFlags.Pose.allCases {
      let o = Self.options { $0.pose = pose }, a = KoaRender.anchors(o), s = KoaSilhouette(o)
      for id in ["nose", "head_front", "ear_right", "belly"] { #expect(s.contains(x: a[id]!.x, y: a[id]!.y, reach: 0), "\(pose) \(id)") }
    }
  }

  @Test func handsAreHands() {
    for g in [KoaGesture?.none, .hips, .cheer, .rack] {
      let o = Self.options { $0.gesture = g }, p = KoaRender.paws(o)
      let left = KoaTap.hit(x: p.left!.x, y: p.left!.y, on: o), right = KoaTap.hit(x: p.right!.x, y: p.right!.y, on: o)
      #expect(left?.zone == .arm && left?.left == true, "\(String(describing: g))")
      #expect(right?.zone == .arm && right?.left == false, "\(String(describing: g))")
    }
  }

  /// Nghiêng người thì vùng chạm nghiêng theo.
  @Test func theShapeFollowsTheBody() {
    var w = KoaWalk.Pose()
    w.shift = 30
    let still = KoaSilhouette(Self.options()), moved = KoaSilhouette(Self.options { $0.walk = w })
    let edge = still.strips.filter { $0.y == 210 }.map(\.to).max()!
    #expect(!still.contains(x: edge + 15, y: 210) && moved.contains(x: edge + 15, y: 210))
  }

  @Test func answersStartAndEndAtRest() {
    for z in KoaTap.Zone.allCases {
      for left in [true, false] {
        let end = KoaTapAct.length(z)
        var last = KoaTapAct.frame(z, left: left, streak: 0, at: 0, free: true), peak = 0.0
        for i in 1...Int(end * 60) + 1 {
          let f = KoaTapAct.frame(z, left: left, streak: 0, at: Double(i) / 60, free: true)
          let p = f.pose, q = last.pose
          let jump = max(abs(p.headLag - q.headLag), abs(p.sway - q.sway), abs(p.bob - q.bob), abs(p.left.lift - q.left.lift), abs(p.right.lift - q.right.lift))
          #expect(jump < 2.6, "\(z) giật ở \(Double(i) / 60)")
          peak = max(peak, abs(p.headLag), abs(p.sway), abs(p.bob), abs(p.earLeft), abs(p.earRight))
          for a in [f.limbs?.left, f.limbs?.right].compactMap({ $0 }) { #expect(a.length <= KoaArm.longest, "\(z) tay dài") }
          last = f
        }
        #expect(last.pose == KoaWalk.Pose() && last.limbs == nil && peak > 1, "\(z)")
        let busy = KoaTapAct.frame(z, left: left, streak: 0, at: 0.5, free: false)
        #expect(busy.limbs == nil && busy.pose.left.lift == 0 && busy.pose.right.lift == 0, "đang cầm tạ thì tay chân giữ nguyên")
      }
    }
  }
}
