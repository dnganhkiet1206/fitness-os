import Foundation

/// Where the light of Koa's room comes from, in three depths, so the picture has a far, a middle and a near.
///
/// The room is darkened a little everywhere *except* where something shines: the window, the sign, the lamp, the hearth, and the
/// stage Koa stands on. A lamp that is dimmed together with its wall stops looking like a lamp, so the shade is cut open at every
/// light and a soft bloom is added there. The brightest open area is always around Koa.
///
/// Ánh sáng của phòng theo ba tầng (Kiệt 31/12/2026: "đưa koa làm tiêu điểm nhưng những thứ thể hiện ánh sáng vẫn cần hiện đúng
/// chỗ, ánh sáng phía xa, ánh sáng gần để tạo chiều sâu"). Trước đó một lớp tối phủ đều cả phòng nên neon, trăng và bóng đèn cũng xám đi.
/// Toạ độ theo đơn vị phòng (rộng 390, bục ở y 436).
public struct RoomLight: Sendable, Hashable {
  /// `far`: outside the window. `middle`: walls, floor, lamp. `near`: around the stage, in front of the furniture.
  public enum Depth: String, Sendable, CaseIterable { case far, middle, near }

  /// A soft oval. `bloom` adds light of `colour`; `opens` cuts the shade (1 = no shade at the centre).
  public struct Pool: Sendable, Hashable {
    public let x: Double, y: Double, rx: Double, ry: Double, colour: String, bloom: Double, opens: Double
    init(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ colour: String = "#FFFFFF", bloom: Double = 0, opens: Double = 0) {
      (self.x, self.y, self.rx, self.ry, self.colour, self.bloom, self.opens) = (x, y, rx, ry, colour, bloom, opens)
    }
  }

  /// A slanted sheet of sunlight: from the edge `top` (two points) down to the edge `foot`, fading on the way.
  public struct Shaft: Sendable, Hashable {
    public let topX: Double, topEnd: Double, topY: Double, footX: Double, footEnd: Double, footY: Double, colour: String, alpha: Double
  }

  /// An oval of shade over furniture beside the stage, so it steps back behind Koa.
  public struct Hollow: Sendable, Hashable { public let x: Double, y: Double, rx: Double, ry: Double, alpha: Double }

  /// Colour of the shade and how dark it is: at the ceiling, around the stage, and at the very front of the floor.
  public let shade: String, ceiling: Double, body: Double, front: Double
  public let pools: [Depth: [Pool]]
  public let shafts: [Shaft]
  public let hollows: [Hollow]

  /// Koa on the stage: the only place with no shade at all.
  static let koa = (x: 195.0, y: 330.0)

  /// - Parameters:
  ///   - clear: the sky outside is clear today; clouds and rain take the sun and moon away.
  ///   - neon: the logo sign works.
  public static func of(_ o: StudioScene.Options, clear: Bool, neon: Bool = true) -> RoomLight {
    let c = RoomLook.theme(o), scene = RoomScene.of(o), day = o.light
    let sky = clear ? 1.0 : 0.3
    let sign = StudioTall.sign, sx = sign.x + sign.w / 2, sy = sign.y + sign.h / 2
    var far: [Pool] = [], near: [Pool] = []
    // Koa: vùng mở lớn nhất, và quầng sáng nhẹ sau lưng để người tách khỏi nền
    var middle = [
      // ban ngày phòng vốn sáng: nền sau Koa giữ lại một ít bóng thì lông xám nhạt mới nổi lên
      Pool(koa.x, day ? 420 : koa.y, day ? 190 : 178, day ? 110 : 225, opens: day ? 0.85 : 1),
      Pool(koa.x, 312, day ? 150 : 135, 150, day ? "#FFFDF6" : c.cone, bloom: day ? 0.05 : 0.17),
    ]
    middle.append(Pool(sx, sy, 118, 96, c.neon, bloom: neon ? (day ? 0.05 : 0.13) : 0, opens: neon ? 0.95 : 0.4))
    var shafts: [Shaft] = []
    if o.lamp { middle.append(Pool(195, -48, 150, 92, c.glow, bloom: scene == nil ? 0.3 : 0.2, opens: 0.9)) }

    switch scene {
    case nil:
      let a = StudioTall.arch, cx = a.x + a.w / 2
      if day {
        far.append(Pool(354, -62, 95, 95, "#FFF0B8", bloom: 0.2 * sky))
        middle += [Pool(cx, 0, 150, 205, c.beam, bloom: 0.05 * sky, opens: 0.75)]
        shafts.append(Shaft(topX: a.x + 8, topEnd: a.x + a.w, topY: -110, footX: 60, footEnd: 262, footY: 452, colour: "#FFE9B8", alpha: 0.2 * sky))
      } else {
        far += [Pool(354, -62, 80, 80, c.moon, bloom: 0.34 * sky), Pool(cx, 128, 120, 60, "#F79A62", bloom: 0.26)]
        middle.append(Pool(cx, 6, 128, 190, c.beam, bloom: 0.07, opens: 0.85))
      }
    case .cabin:
      let sun = CabinRoom.sun
      far.append(Pool(sun.x, sun.y, day ? 170 : 100, day ? 170 : 100, day ? "#FFF0C0" : "#F2E3B3", bloom: (day ? 0.11 : 0.3) * sky))
      if !day { far.append(Pool(336, 100, 46, 40, "#FFC36B", bloom: 0.4)) }
      // khoảng trời núi bên phải vẫn sáng: đó là ánh sáng xa của phòng
      middle += [
        Pool(290, 20, 130, 170, opens: day ? 0.6 : 0.7),
        Pool(73, 316, 128, 118, "#FF8A32", bloom: day ? 0.16 : 0.36, opens: 1),
      ]
      if !day { middle.append(Pool(15, 226, 52, 56, "#FFC36B", bloom: 0.36, opens: 0.8)) }
      if day { shafts.append(Shaft(topX: 206, topEnd: 330, topY: -60, footX: 92, footEnd: 300, footY: 460, colour: "#FFE7AE", alpha: 0.18 * sky)) }
      near.append(Pool(96, 408, 110, 36, "#FF8A32", bloom: day ? 0.08 : 0.2))
    case .rooftop:
      if day {
        far.append(Pool(RooftopRoom.sun.x, RooftopRoom.sun.y, 110, 110, "#FFEFBE", bloom: 0.11 * sky))
        middle.append(Pool(270, -10, 170, 180, opens: 0.65))
        shafts.append(Shaft(topX: 196, topEnd: 330, topY: -70, footX: 84, footEnd: 290, footY: 460, colour: "#FFEFC8", alpha: 0.16 * sky))
      } else {
        far += [
          Pool(RooftopRoom.moon.x, RooftopRoom.moon.y, 84, 84, c.moon, bloom: 0.17 * sky),
          Pool(195, 128, 300, 84, "#F0916F", bloom: 0.26), Pool(315, -96, 54, 120, "#FFE3B8", bloom: 0.2),
        ]
        middle.append(Pool(270, 30, 170, 190, opens: 0.72))
      }
      if o.stage == .deck { near.append(Pool(195, 446, 205, 46, "#4FD8FF", bloom: day ? 0.08 : 0.2)) }
    }

    // ánh đèn / nắng rơi đúng mặt bục, dưới chân Koa
    near.append(Pool(195, 408, 150, 40, day ? "#FFF6DD" : c.cone, bloom: day ? 0.14 : 0.3))
    let side = day ? 0.1 : 0.34
    // lò sưởi tự phát sáng nên không tối
    let hollows = (scene == .cabin ? [] : [Hollow(x: 40, y: 318, rx: 104, ry: 140, alpha: side)]) + [Hollow(x: 356, y: 352, rx: 92, ry: 104, alpha: side)]
    return RoomLight(
      shade: day ? (scene == .rooftop ? "#33405C" : "#6B4A2E") : (scene == .rooftop ? "#0A0B1E" : "#120B0E"),
      ceiling: day ? 0.2 : 0.46, body: day ? (scene == .rooftop ? 0.27 : 0.24) : 0.4, front: day ? 0.34 : 0.62,
      pools: [.far: far, .middle: middle, .near: near], shafts: shafts, hollows: hollows)
  }

  /// How dark the shade over the walls and the floor is at one point, 0…1.
  public func shade(x: Double, y: Double) -> Double {
    let base = y < 120 ? body : y > 470 ? min(front, body + (front - body) * (y - 470) / 178) : body
    return (pools[.middle] ?? []).reduce(base) { left, p in
      let d = (((x - p.x) / p.rx) * ((x - p.x) / p.rx) + ((y - p.y) / p.ry) * ((y - p.y) / p.ry)).squareRoot()
      return left * (1 - p.opens * max(0, 1 - d))
    }
  }
}
