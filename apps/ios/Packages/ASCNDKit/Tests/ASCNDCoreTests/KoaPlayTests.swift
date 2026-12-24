import Foundation
import Testing

@testable import ASCNDCore

/// Các cảnh diễn của Koa trên bục (`KoaPlay`).
@Suite struct KoaPlayTests {
  static let home = KoaPlay.Ball(x: 230, y: 92, r: 47)

  static func frames(_ s: KoaPlay.Scene, step: Double = 1.0 / 60) -> [(t: Double, f: KoaPlay.Frame)] {
    stride(from: 0, through: s.length, by: step).map { ($0, KoaPlay.frame(s, at: $0, ball: home)) }
  }

  /// Vào và ra cảnh ở đúng dáng đứng: không giật ở hai đầu.
  @Test(arguments: KoaPlay.Scene.allCases) func startsAndEndsStanding(_ s: KoaPlay.Scene) {
    for t in [0, s.length] {
      let f = KoaPlay.frame(s, at: t, ball: Self.home)
      #expect(abs(f.x) < 0.5 && f.air == 0 && f.spin == 0 && abs(f.stretch) < 0.01)
      #expect(abs(f.pose.bob) < 0.6 && abs(f.pose.sway) < 0.6 && abs(f.pose.left.lift) < 0.5)
      #expect(f.limbs == nil, "\(t): tay chưa buông")
      #expect(f.expression == .content || f.expression == .warm)
    }
    if case .ball(let x, let y, let r, _, _) = KoaPlay.frame(.ball, at: KoaPlay.Scene.ball.length, ball: Self.home).prop {
      #expect(abs(x - Self.home.x) < 0.5 && abs(y - Self.home.y) < 0.5 && abs(r - Self.home.r) < 0.5)
    } else { Issue.record("bóng chưa về chỗ") }
  }

  /// Không nhảy cóc giữa hai khung (60 hình / giây).
  @Test(arguments: KoaPlay.Scene.allCases) func movesContinuously(_ s: KoaPlay.Scene) {
    for (a, b) in zip(Self.frames(s), Self.frames(s).dropFirst()) {
      #expect(abs(b.f.x - a.f.x) < 9, "x \(b.t)")
      #expect(abs(b.f.air - a.f.air) < 14, "air \(b.t): \(a.f.air) → \(b.f.air)")
      #expect(abs(b.f.stretch - a.f.stretch) < 0.13, "stretch \(b.t)")
      #expect(min(abs(b.f.spin - a.f.spin), 360 - abs(b.f.spin - a.f.spin)) < 16, "spin \(b.t)")
      #expect(abs(b.f.pose.bob - a.f.pose.bob) < 17, "bob \(b.t)")
      if let l = a.f.hand(left: true), let r = b.f.hand(left: true) { #expect(hypot(l.x - r.x, l.y - r.y) < 34, "tay \(b.t)") }
    }
  }

  /// Tay không dài ra: từ vai tới bàn tay không quá tay của bản vẽ.
  @Test(arguments: KoaPlay.Scene.allCases) func armsKeepTheirLength(_ s: KoaPlay.Scene) {
    for (t, f) in Self.frames(s, step: 1.0 / 30) {
      guard let limbs = f.limbs else { continue }
      for a in [limbs.left, limbs.right] { #expect(a.length <= KoaArm.longest + 0.01, "\(t): \(a.length)") }
    }
  }

  /// Mặt đi cùng việc: lúc lộn người và lúc hắt hơi không cười; không giữ một nét quá 5 giây.
  @Test func facesFollowTheEffort() {
    #expect(KoaPlay.frame(.flip, at: 3.5).expression == .oof)
    #expect(KoaPlay.frame(.visitor, at: KoaPlay.perch.to + 0.1).expression == .oof)
    for s in KoaPlay.Scene.allCases {
      var held = 0.0
      var last: KoaFlags.Expression?
      for (t, f) in Self.frames(s, step: 1.0 / 30) {
        held = f.expression == last ? held + 1.0 / 30 : 0
        last = f.expression
        #expect(held < 6.2, "\(s) \(t): giữ \(f.expression)")
      }
    }
  }

  /// Dây qua chân đúng lúc chân đang ở trên không.
  @Test func ropePassesUnderLiftedFeet() {
    for (a, b) in zip(Self.frames(.rope), Self.frames(.rope).dropFirst()) {
      guard case .rope(let p, _, _) = a.f.prop, case .rope(let q, let speed, _) = b.f.prop, speed > 0.6 else { continue }
      if p.rounded(.down) != q.rounded(.down) { #expect(b.f.air > 7, "\(b.t): \(b.f.air)") }
    }
  }

  /// Mỗi tiếng kêu đúng một lần, dù nhịp khung lệch.
  @Test(arguments: KoaPlay.Scene.allCases) func soundsPlayOnce(_ s: KoaPlay.Scene) {
    var t = 0.0, n = 0
    for i in 0... {
      let next = t + (i % 3 == 0 ? 0.031 : 0.0147)
      n += KoaPlay.sounds(s, from: t, to: next).count
      t = next
      if t > s.length { break }
    }
    #expect(n == KoaPlay.marks(s).count && n > 0)
    #expect(KoaPlay.marks(s).allSatisfy { $0.0 >= 0 && $0.0 <= s.length })
  }

  @Test func visitorSuitsTheWeather() {
    #expect(KoaPlay.Visitor.suited(.clear, night: false, outdoors: false) == .butterfly)
    #expect(KoaPlay.Visitor.suited(.clear, night: true, outdoors: true) == .firefly)
    #expect(KoaPlay.Visitor.suited(.snow, night: true, outdoors: true) == .snowflake)
    #expect(KoaPlay.Visitor.suited(.snow, night: true, outdoors: false) == .feather)
    #expect(KoaPlay.Visitor.suited(.rain, night: false, outdoors: true) == .feather)
  }

  /// Người xem gọi ở bất kỳ lúc nào của cảnh: Koa nhường trong hai giây, chân hạ về bục êm, đồ của cảnh rời đi hết.
  @Test(arguments: KoaPlay.Scene.allCases) func stopsWhenAsked(_ s: KoaPlay.Scene) {
    for when in stride(from: 0.3, to: s.length - 0.2, by: 0.45) {
      var d = KoaDirector.Director(seed: 5)
      var ctx = KoaDirector.Context()
      ctx.ball = Self.home
      d.request(.play(s))
      while d.scene != s || (d.playing?.t ?? 0) < when { _ = d.step(1.0 / 60, ctx: ctx) }
      d.request(.greet)
      var last = d.step(1.0 / 60, ctx: ctx), waited = 0.0
      while d.current != .greet, waited < 2 {
        last = d.step(1.0 / 60, ctx: ctx)
        waited += 1.0 / 60
      }
      #expect(waited < 1.2, "\(s) \(when): đợi \(waited)")
      for _ in 0..<72 {
        let f = d.step(1.0 / 60, ctx: ctx)
        #expect(abs((f.play?.air ?? 0) - (last.play?.air ?? 0)) < 14 && abs((f.play?.x ?? 0) - (last.play?.x ?? 0)) < 9, "\(s) \(when)")
        #expect(f.sounds.isEmpty)
        last = f
      }
      #expect(last.play == nil)
    }
  }

  /// Chạm Koa giữa cảnh thì Koa dừng lại; tới giờ ngồi thì ngồi sau khi cảnh dọn xong.
  @Test func touchAndBedtimeEndTheScene() {
    var d = KoaDirector.Director(seed: 5)
    var ctx = KoaDirector.Context()
    d.request(.play(.groove))
    for _ in 0..<240 { _ = d.step(1.0 / 60, ctx: ctx) }
    #expect(d.scene == .groove)
    d.interacted()
    #expect(d.step(1.0 / 60, ctx: ctx).cut)
    #expect(d.scene == nil)
    for _ in 0..<120 { _ = d.step(1.0 / 60, ctx: ctx) }
    d.request(.play(.rope))
    for _ in 0..<240 { _ = d.step(1.0 / 60, ctx: ctx) }
    #expect(d.scene == .rope)
    ctx.canWalk = false
    ctx.settle = true
    #expect(!d.step(1.0 / 60, ctx: ctx).settled)
    var f = d.step(1.0 / 60, ctx: ctx)
    for _ in 0..<90 { f = d.step(1.0 / 60, ctx: ctx) }
    #expect(f.settled && f.play == nil)
  }
}
