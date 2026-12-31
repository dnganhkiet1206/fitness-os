@testable import ASCNDCore
import Testing

/// Ánh sáng phòng Koa (Kiệt 31/12): Koa ở chỗ ít bóng nhất, mọi nguồn sáng đều thoát lớp tối, trời xấu thì mất nắng và trăng.
struct RoomLightTests {
  static func room(_ scene: RoomScene?, light: Bool) -> StudioScene.Options {
    var o = StudioScene.Options()
    o.look = true
    o.light = light
    o.lamp = !light
    if let scene { o.decor[RoomScene.spot] = scene.rawValue }
    o.stage = scene == .rooftop ? .deck : scene == .cabin ? .trunk : .oak
    return o
  }

  static let places: [(RoomScene?, Bool)] = [nil, .cabin, .rooftop].flatMap { s in [(s, true), (s, false)] }

  @Test(arguments: places) func koaStandsInTheOpenestLight(_ scene: RoomScene?, _ light: Bool) {
    let l = RoomLight.of(Self.room(scene, light: light), clear: true)
    let feet = l.shade(x: 195, y: 410)
    for (x, y) in [(20.0, 150.0), (370, 200), (195, 600), (30, 520), (360, 520)] { #expect(l.shade(x: x, y: y) > feet) }
    #expect(l.shade(x: 195, y: 620) > l.shade(x: 195, y: 480))
    #expect(l.pools[.near]?.contains { $0.x == 195 && $0.bloom > 0 } == true)
  }

  /// Bảng neon, đèn trần, lò sưởi không bị tối cùng với tường quanh nó.
  @Test(arguments: places) func lampsAreNotDimmedWithTheirWall(_ scene: RoomScene?, _ light: Bool) {
    let l = RoomLight.of(Self.room(scene, light: light), clear: true)
    #expect(l.shade(x: 90, y: -4) < l.body * 0.15)
    if !light { #expect(l.shade(x: 195, y: -48) < l.body * 0.2) }
    if scene == .cabin { #expect(l.shade(x: 73, y: 316) < l.body * 0.1) }
  }

  @Test(arguments: places) func badWeatherTakesTheSunAway(_ scene: RoomScene?, _ light: Bool) {
    let o = Self.room(scene, light: light)
    let fine = RoomLight.of(o, clear: true), rain = RoomLight.of(o, clear: false)
    #expect(rain.pools[.far]![0].bloom < fine.pools[.far]![0].bloom * 0.5)
    for (a, b) in zip(rain.shafts, fine.shafts) { #expect(a.alpha < b.alpha * 0.5) }
    #expect(fine.shafts.isEmpty == !light)
  }

  @Test func aBrokenSignGivesNoLight() {
    let l = RoomLight.of(Self.room(nil, light: false), clear: true, neon: false)
    #expect(l.pools[.middle]!.filter { $0.x == 90 }.allSatisfy { $0.bloom == 0 })
  }
}
