import Foundation
import Testing

@testable import ASCNDCore

/// Koa's room on screens wider than a phone (iPad, an open iPhone Duo): the phone picture is untouched, and on a wide
/// screen the wall, the windows, the floor and the attic reach both edges.
///
/// Phòng Koa trên màn rộng (22/12/2026).
@Suite("StudioTall.Wide")
struct StudioWideTests {
  static let phones = [(440.0, 956.0), (402, 874), (420, 912), (430, 932), (375, 812)]
  /// iPhone SE, SE phóng to, 8 Plus; Duo gập, mở dọc, mở ngang; iPad mini / 11 / 13 hai chiều; iPad chia đôi màn.
  static let wide = [
    (375.0, 667.0), (320, 568), (414, 736), (466, 678), (669, 951), (951, 669), (744, 1133), (1133, 744), (834, 1210), (1210, 834), (1032, 1376), (1376, 1032), (683, 1024),
  ]

  @Test("iPhone cao: tranh rộng bằng màn, không vẽ thêm gì")
  func phonesAreUnchanged() {
    for (w, h) in Self.phones {
      #expect(StudioTall.Wide.scene(width: w, height: h) == w, "\(w)×\(h)")
      #expect(StudioTall.Wide.reach(width: w, height: h) == 0, "\(w)×\(h)")
    }
  }

  @Test("màn rộng: tranh ở giữa thấy trọn bảng hiệu và chụp đèn, tường vẽ thêm tới sát mép")
  func wideScreens() {
    for (w, h) in Self.wide {
      let scene = StudioTall.Wide.scene(width: w, height: h), k = scene / StudioScene.width
      #expect(scene < w && scene >= h * StudioTall.Wide.roomy - 0.01, "\(w)×\(h)")
      // cùng phép đặt tranh với `MascotRoomView`: bục ở 3/4 màn, cả phòng phóng sẵn quanh y 300
      let drop = max(0, h * 0.75 - 436 * k)
      let top = drop + (KoaParallax.anchorY + (StudioTall.sign.y - KoaParallax.anchorY) * KoaParallax.overscan) * k
      #expect(top > 20, "\(w)×\(h): bảng hiệu ở \(top)")
      let reach = StudioTall.Wide.reach(width: w, height: h), side = (w - scene) / 2 / k
      #expect(reach <= side && side - reach < 10, "\(w)×\(h)")
    }
  }

  @Test("kéo cỡ cửa sổ trên iPad: tranh đổi cỡ liền mạch, không nhảy bậc")
  func noJumpWhileResizing() {
    var last = StudioTall.Wide.scene(width: 300, height: 1000)
    for w in stride(from: 301.0, through: 1500, by: 1) {
      let now = StudioTall.Wide.scene(width: w, height: 1000)
      #expect(abs(now - last) <= 1.01, "\(w)")
      last = now
    }
  }

  @Test("ô cửa thêm nằm trọn trong tường, cách đều, không đè bảng hiệu; cửa sổ đã mua thì không nhân lên")
  func extraWindows() {
    var o = StudioScene.Options()
    let reach = StudioTall.Wide.reach(width: 951, height: 669), bays = StudioTall.Wide.bays(o, reach: reach)
    #expect(bays == [-444, 222])
    for dx in bays {
      #expect(StudioTall.arch.x + dx > -reach && StudioTall.arch.x + StudioTall.arch.w + dx < StudioScene.width + reach)
      #expect(StudioTall.arch.x + StudioTall.arch.w + dx < StudioTall.sign.x || StudioTall.arch.x + dx > StudioTall.arch.x + StudioTall.arch.w)
    }
    #expect(StudioTall.Wide.bays(o, reach: 0).isEmpty && StudioTall.Wide.columns(reach: 0).isEmpty)
    o.decor["window"] = "ocean"
    #expect(StudioTall.Wide.bays(o, reach: reach).isEmpty)
  }

  /// Khoảng ngang lớn nhất mà một lớp phủ (`Rect` và đường vẽ bằng số tuyệt đối đầu tiên).
  private func span(_ kids: [KoaRender.Element]) -> (Double, Double) {
    var lo = Double.infinity, hi = -Double.infinity
    for e in kids where e.tag == "Rect" {
      guard case .number(let x)? = e.props["x"], case .number(let w)? = e.props["width"] else { continue }
      lo = min(lo, x)
      hi = max(hi, x + w)
    }
    return (lo, hi)
  }

  @Test("tường, sàn, gác mái phủ quá mép màn ở mọi cỡ, cả hai giao diện", arguments: [false, true])
  func coversTheScreen(light: Bool) {
    var o = StudioScene.Options()
    o.light = light
    for (w, h) in Self.wide {
      let k = StudioTall.Wide.scene(width: w, height: h) / StudioScene.width
      let left = 195 - w / 2 / k, right = 195 + w / 2 / k, reach = StudioTall.Wide.reach(width: w, height: h)
      for (name, kids) in [
        ("wall", StudioTall.tree(o, layer: "wall", reach: reach)), ("floor", StudioTall.tree(o, layer: "floor", reach: reach)),
        ("attic", KoaBedroom.tall(light: light, reach: reach)), ("bedroom", KoaBedroom.back(light: light, reach: reach)),
        ("shade", KoaBedroom.shade(light: light, reach: reach)),
      ] {
        let (a, b) = span(kids)
        #expect(a <= left && b >= right, "\(name) \(w)×\(h): \(a)…\(b), màn \(left)…\(right)")
      }
    }
  }

  @Test("không vẽ thêm thì tranh gác mái và phòng tập đúng như trên điện thoại")
  func zeroReachIsThePhonePicture() {
    let o = StudioScene.Options()
    for id in StudioTall.layers.map(\.id) { #expect(StudioTall.tree(o, layer: id, reach: 0) == StudioTall.tree(o, layer: id)) }
    #expect(span(KoaBedroom.back(light: false)) == (0, 390))
    #expect(span(StudioTall.tree(o, layer: "floor")).0 == -60 && span(StudioTall.tree(o, layer: "floor")).1 == 450)
  }

  @Test("máy quay của năm đoạn diễn không nhìn ra ngoài tranh trên màn rộng")
  func repairCameraCovers() {
    let scenes: [(String, [KoaRepairScene.Shot])] = [
      ("board", KoaRepairScene.Board.shots()), ("stage", KoaRepairScene.Stage.shots()), ("floor", KoaRepairScene.Floor.shots()),
      ("neon", KoaRepairScene.Neon.shots()), ("dust", KoaRepairScene.Dust.shots()),
    ]
    for (w, h) in Self.wide {
      let scene = StudioTall.Wide.scene(width: w, height: h), drop = max(0, h * 0.75 - 436 * scene / 390)
      for (name, shots) in scenes {
        let bad = shots.indices.filter { i in
          let f = shots[i].camera.frame(width: w, height: h, drop: drop, scene: scene)
          return [(0, 0), (w, 0), (0, h), (w, h)].contains { c in
            let p = f.unproject(c.0, c.1)
            return p.x < -0.01 || p.x > w + 0.01 || p.y < -0.01 || p.y > h + 0.01
          }
        }
        #expect(bad.isEmpty, "\(name) \(w)×\(h): \(bad.count) khung hở mép")
      }
    }
  }
}
