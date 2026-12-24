import Foundation
import Testing

@testable import ASCNDCore

/// Koa mặc / tháo đồ (`KoaDressing`): đầu và cuối đúng bộ đồ, giữa chừng không giật.
@Suite struct KoaDressingTests {
  static let pieces: [(KoaFlags.Slot, String)] = [
    (.head, "cap"), (.top, "tee"), (.top, "tank"), (.bottom, "short"), (.shoes, "sneaker"), (.back, "hydro"), (.hand, "wrap"),
  ]
  static let full: KoaFlags.Worn = [.head: "beanie", .top: "hoodie", .bottom: "jogger", .shoes: "runner", .hand: "wrap"]

  static func play(_ from: KoaFlags.Worn, _ to: KoaFlags.Worn) -> KoaDressing {
    var d = KoaDressing(worn: from, at: 0)
    d.change(to: to, at: 0)
    return d
  }

  @Test func startsInTheOldClothesAndEndsInTheNewOnes() {
    var cases: [(KoaFlags.Worn, KoaFlags.Worn)] = [([:], Self.full), (Self.full, [:]), (Self.full, [.head: "cap", .top: "tee"])]
    for (slot, id) in Self.pieces { cases += [([:], [slot: id]), ([slot: id], [:])] }
    for (from, to) in cases {
      let d = Self.play(from, to)
      let first = d.frame(at: 0)
      // món sắp mặc đã có tên nhưng chưa hiện
      let visible = first.worn.filter { (first.fits[$0.key].map { max($0.left.opacity, $0.right.opacity) } ?? 1) > 0 }
      #expect(visible == from)
      let last = d.frame(at: d.end)
      #expect(last.worn == to)
      #expect(last.fits.values.allSatisfy { $0 == KoaDressing.Fit() })
      #expect(last.presence == 0)
      #expect(abs(last.pose.bob) < 0.01 && abs(last.pose.armLeft) < 0.01 && last.pose.left.lift < 0.01)
      #expect(d.end < 2600)
    }
  }

  /// Không có khung nào món đồ hay người Koa nhảy cóc.
  @Test func nothingJumps() {
    var d = Self.play([.head: "cap"], Self.full)
    // đổi ý giữa chừng hai lần
    let changes: [(Double, KoaFlags.Worn)] = [(420, [.top: "tee", .bottom: "jogger"]), (700, Self.full)]
    var next = changes[...]
    var before = d.frame(at: 0)
    for ms in stride(from: 4.0, through: 4000, by: 4) {
      if let c = next.first, ms >= c.0 { d.change(to: c.1, at: ms); next = next.dropFirst() }
      let f = d.frame(at: ms)
      #expect(abs(f.pose.bob - before.pose.bob) < 1.6, "bob \(ms)")
      // áo có tay vừa lên người thì tay hạ ngay xuống dưới ngưỡng lật: một bước lớn hơn, vẫn dưới một khung hình thường
      #expect(abs(f.pose.armLeft - before.pose.armLeft) < 12, "arm \(ms)")
      #expect(abs(f.look.y - before.look.y) < 0.12, "look \(ms)")
      for (slot, fit) in f.fits {
        guard let was = before.fits[slot], f.worn[slot] == before.worn[slot] else { continue }
        for (a, b) in [(fit.main, was.main), (fit.left, was.left), (fit.right, was.right)] where min(a.opacity, b.opacity) > 0.1 {
          #expect(abs(a.y - b.y) < 4 && abs(a.x - b.x) < 4, "\(slot) \(ms)")
        }
      }
      before = f
    }
    #expect(d.frame(at: d.end).worn == Self.full)
  }

  /// Ống tay còn trên tay thì tay không giơ quá ngưỡng lật (ống tay gãy góc).
  @Test func sleevesNeverGoAboveTheFlip() {
    for id in KoaGesture.sleevedTops {
      for (from, to) in [([:], [KoaFlags.Slot.top: id]), ([.top: id], [:]), ([.top: id], [.top: id, .back: "hydro"])] as [(KoaFlags.Worn, KoaFlags.Worn)] {
        let d = Self.play(from, to)
        for ms in stride(from: 0.0, through: d.end, by: 8) {
          let f = d.frame(at: ms)
          guard f.worn[.top] == id, (f.fits[.top]?.left.opacity ?? 1) > 0.02 else { continue }
          #expect(f.pose.armLeft < KoaRender.armFlipDeg && -f.pose.armRight < KoaRender.armFlipDeg, "\(id) \(ms)")
        }
      }
    }
  }

  @Test func puttingBackAPieceHalfWayOffKeepsIt() {
    var d = Self.play([.head: "cap"], [:])
    d.change(to: [.head: "cap"], at: 150)
    let f = d.frame(at: 150)
    #expect(f.worn[.head] == "cap")
    #expect(d.frame(at: d.end).worn == [.head: "cap"])
  }

  @Test func landingsAreAnnouncedOncePerPiece() {
    let d = Self.play([:], Self.full)
    #expect(d.cues.filter { $0.kind == .land }.count == Self.full.count)
    #expect(Self.play(Self.full, [:]).cues.allSatisfy { $0.kind == .cloth })
  }
}
