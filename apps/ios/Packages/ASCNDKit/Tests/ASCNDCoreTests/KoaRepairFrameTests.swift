import Foundation
import Testing

@testable import ASCNDCore

/// Khung máy của các đoạn diễn (21/12): không góc màn nào được nhìn ra ngoài phòng.
@Suite("KoaRepairScene.Camera.frame")
struct KoaRepairFrameTests {
  static let screens = [(440.0, 956.0), (402, 874), (420, 912), (375, 667), (320, 568), (430, 932), (744, 1133)]

  static func drop(_ w: Double, _ h: Double) -> Double { max(0, h * 0.75 - 436 * w / 390) }

  @Test("mọi khung của năm cảnh phủ kín màn, cả lúc nghiêng và rung")
  func coversTheScreen() {
    let scenes: [(String, [KoaRepairScene.Shot])] = [
      ("board", KoaRepairScene.Board.shots()), ("stage", KoaRepairScene.Stage.shots()), ("floor", KoaRepairScene.Floor.shots()),
      ("neon", KoaRepairScene.Neon.shots()), ("dust", KoaRepairScene.Dust.shots()),
    ]
    for (w, h) in Self.screens {
      for (name, shots) in scenes {
        let bad = shots.indices.filter { i in
          let f = shots[i].camera.frame(width: w, height: h, drop: Self.drop(w, h))
          return [(0, 0), (w, 0), (0, h), (w, h)].contains { c in
            let p = f.unproject(c.0, c.1)
            return p.x < -0.01 || p.x > w + 0.01 || p.y < -0.01 || p.y > h + 0.01
          }
        }
        #expect(bad.isEmpty, "\(name) \(w)×\(h): \(bad.count) khung hở mép, đầu tiên \(bad.first ?? -1)")
      }
    }
  }

  @Test("nghiêng 7° trên màn dài phải phóng bù; không nghiêng thì giữ đúng độ phóng của storyboard")
  func zoomOnlyWhenNeeded() {
    var c = KoaRepairScene.Camera()
    #expect(c.frame(width: 440, height: 956, drop: 225).z == 1)
    c.zoom = 1.55
    #expect(c.frame(width: 440, height: 956, drop: 225).z == 1.55)
    c.zoom = 1; c.roll = 7
    #expect(c.frame(width: 440, height: 956, drop: 225).z > 1.25)
  }

  @Test("máy không giật: độ phóng giữa hai khung liền nhau đổi ít (trừ các cú cắt nhanh của storyboard)")
  func smooth() {
    for shots in [KoaRepairScene.Board.shots(), KoaRepairScene.Neon.shots(), KoaRepairScene.Dust.shots()] {
      let z = shots.map { $0.camera.frame(width: 440, height: 956, drop: 225).z }, raw = shots.map(\.camera.zoom)
      for i in 1..<z.count { #expect(abs(z[i] - z[i - 1]) < max(0.07, abs(raw[i] - raw[i - 1]) + 0.05), "khung \(i)") }
    }
  }

  @Test("project và unproject ngược nhau")
  func inverse() {
    var c = KoaRepairScene.Camera()
    c.zoom = 1.4; c.roll = -5; c.shake = 2; c.x = 120; c.y = 380
    let f = c.frame(width: 440, height: 956, drop: 225), p = f.project(200, 600), q = f.unproject(p.x, p.y)
    #expect(abs(q.x - 200) < 1e-6 && abs(q.y - 600) < 1e-6)
  }
}

/// Bóng mềm của Koa trên bục (21/12): theo Koa, không nằm lại giữa bục.
@Suite("StudioScene.castShadow")
struct KoaCastShadowTests {
  @Test("phòng sống bỏ bóng vẽ chết, kể cả bục đã mua; tranh gốc giữ nguyên")
  func bakedShadowIsRemovable() {
    func casts(_ o: StudioScene.Options) -> Int {
      String(describing: StudioScene.tree(o)).components(separatedBy: "url(#studioCast)").count - 1
    }
    for podium in [nil, "rubber", "marble"] as [String?] {
      var o = StudioScene.Options()
      if let podium { o.decor["podium"] = podium }
      #expect(casts(o) == 1, "\(podium ?? "gốc")")
      o.cast = false
      #expect(casts(o) == 0, "\(podium ?? "gốc")")
    }
  }

  @Test("ở chỗ đứng gốc trùng bóng của tranh; xuống sàn thì tắt")
  func matchesThePainting() {
    let c = StudioScene.castShadow(x: 195, ground: 412, scale: 1)
    #expect(c.x == 195 && c.y == 415 && c.rx == 64 && c.ry == 13 && c.opacity == 0.5)
    let deepest = KoaRoomMap.floorArea.map(\.d).max()!
    #expect(StudioScene.castShadow(x: 100, ground: deepest, scale: KoaRoomMap.scale(deepest)).opacity == 0)
  }
}
