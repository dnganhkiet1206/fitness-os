import Foundation
@testable import ASCNDCore
import Testing

/// Tay có khuỷu (24/12, Kiệt: "dáng bị lỗi ở cánh tay").
struct KoaArmTests {
  static func paths(_ e: KoaRender.Element) -> [String] {
    var out: [String] = []
    if e.tag != "Defs", case .string(let d)? = e.props["d"] { out.append(d) }
    return out + e.kids.flatMap(paths)
  }
  static func options(_ g: KoaGesture?, _ worn: KoaFlags.Worn = [:]) -> KoaRender.Options {
    var o = KoaRender.Options()
    o.gesture = g
    o.worn = worn
    o.live = false
    return o
  }

  /// Dáng có khuỷu không còn vẽ tay buông của bản gốc (hình bị xoay ngang thành khúc cụt).
  @Test func bentPosesNeverUseTheHangingArm() {
    let hanging = ["M68 171 C 51 188", "M172 171 C 189 188"]
    for g in KoaGesture.allCases where g.limbs != nil {
      for worn in [[:], [.top: "tee", .hand: "wrap"], [.top: "hoodie"]] as [KoaFlags.Worn] {
        let d = Self.paths(KoaRender.figure(Self.options(g, worn)))
        #expect(!d.contains { p in hanging.contains { p.hasPrefix($0) } }, "\(g) \(worn)")
      }
    }
  }

  /// Món nào vẽ trên tay buông cũng phải có khúc phủ trên tay có khuỷu; thiếu thì món ấy biến mất khi Koa giơ tay.
  @Test func everyGarmentOnTheArmHasACover() {
    var found: Set<String> = []
    func walk(_ n: KoaScene.Node, inArm: Bool) {
      let here = inArm || n.bind == "armRankL" || n.bind == "armRankR"
      if here, let c = n.cond, c.hasPrefix("it_") { found.insert(c) }
      for k in n.kids ?? [] { walk(k, inArm: here) }
    }
    for n in KoaScene.wardrobePayload.nodes { walk(n, inArm: false) }
    #expect(found == Set(KoaRender.armCovers.keys))
  }

  @Test func sleevesAreDrawnOnRaisedArms() {
    for id in ["tee", "hoodie", "halfzip", "tet"] {
      let bare = Self.paths(KoaRender.figure(Self.options(.cheer))).filter { $0.hasPrefix("M ") }.count
      let dressed = Self.paths(KoaRender.figure(Self.options(.cheer, [.top: id]))).filter { $0.hasPrefix("M ") }.count
      #expect(dressed > bare, "\(id)")
    }
  }

  /// Dáng hiện dần từ đúng tay buông, và cảnh diễn không nhảy hình ở ngưỡng giơ tay.
  @Test func armsStartFromTheHangingShape() {
    #expect(KoaGesture.rack.limb(left: true, amount: 0, t: 0) == .rest)
    let a = KoaArm.raised(KoaRender.armFlipDeg)
    let r = KoaRender.armFlipDeg * .pi / 180, s = KoaArm.shoulder, h = KoaArm.rest.hand
    #expect(abs(a.hand.x - (s.x + (h.x - s.x) * cos(r) - (h.y - s.y) * sin(r))) < 0.001)
  }

  /// Ngôn ngữ vẽ của Koa (Kiệt 24/12): tay ngắn, mập. Dáng cần tay dài hơn thế thì vẽ lại hoặc bỏ.
  @Test func armsKeepKoasProportions() {
    for g in KoaGesture.allCases {
      guard let l = g.limbs else { continue }
      for a in [l.left, l.right] { if let a { #expect(a.length <= KoaArm.longest, "\(g) \(a.length)") } }
    }
  }

  /// Hai bàn tay nằm trong khung vẽ, đối xứng khi dáng đối xứng.
  @Test func pawsStayInsideTheFrame() throws {
    for g in KoaGesture.allCases {
      let p = KoaRender.paws(Self.options(g))
      let l = try #require(p.left, "\(g)"), r = try #require(p.right, "\(g)")
      for q in [l, r] { #expect(q.x > 0 && q.x < 240 && q.y > 0 && q.y < 300, "\(g) \(q)") }
      // người nghiêng chút theo dáng, nên so tay trong khung của thân
      if g == .rack || g == .hips { #expect(g.limb(left: true, amount: 1, t: 0) == g.limb(left: false, amount: 1, t: 0), "\(g)") }
    }
  }
}
