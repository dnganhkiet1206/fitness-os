import Testing

@testable import ASCNDCore

/// Koa nhận ánh sáng của nơi nó đứng (Kiệt 26/12/2026).
@Suite struct KoaAmbienceTests {
  private func room(light: Bool, scene: RoomScene? = nil, stage: KoaPlatform = .oak) -> StudioScene.Options {
    var o = StudioScene.Options()
    o.light = light
    o.stage = stage
    if let scene { o.decor["scene"] = scene.rawValue }
    return o
  }

  private func count(_ e: KoaRender.Element, _ id: String) -> Int {
    var n = 0
    if case .string(let v)? = e.props["id"], v.hasPrefix(id) { n = 1 }
    return e.kids.reduce(n) { $0 + count($1, id) }
  }

  @Test func hearthLightsTheLeftSideAndFlickers() {
    for light in [true, false] {
      let fire = KoaAmbience.room(room(light: light, scene: .cabin), weather: .clear).beams.filter(\.flickers)
      #expect(fire.count == 1)
      #expect(fire.allSatisfy { $0.fromX < 120 && $0.toX > $0.fromX })
    }
    #expect(!KoaAmbience.room(room(light: false), weather: .clear).beams.contains { $0.flickers })
  }

  @Test func flippedFigureKeepsLampsOnTheirSide() throws {
    let a = KoaAmbience.room(room(light: false, scene: .cabin), weather: .clear)
    let fire = try #require(a.mirrored.beams.first { $0.flickers })
    #expect(fire.fromX > 120)
    #expect(a.mirrored.mirrored == a)
  }

  @Test func weatherAndStageChangeTheLight() {
    let clear = KoaAmbience.room(room(light: true), weather: .clear)
    #expect(KoaAmbience.room(room(light: true), weather: .rain) != clear)
    let floors = KoaPlatform.allCases.map { KoaAmbience.room(room(light: false, stage: $0), weather: .clear).beams.last?.colour }
    #expect(Set(floors).count == KoaPlatform.allCases.count)
  }

  @Test func everyPlaceStaysReadable() {
    var all = [KoaAmbience.sunrise, .page(light: true), .page(light: false), .bedroom(light: true), .bedroom(light: false)]
    for light in [true, false] {
      for scene in [nil, RoomScene.cabin, .rooftop] {
        for w in KoaWeather.allCases {
          for s in KoaPlatform.allCases { all.append(.room(room(light: light, scene: scene, stage: s), weather: w)) }
        }
      }
    }
    for a in all {
      #expect(!a.beams.isEmpty)
      // ánh sáng nhuộm màu, không che nét mặt hay áo quần
      #expect(a.beams.allSatisfy { $0.opacity > 0 && $0.opacity <= 0.55 })
      #expect(a.tone.washed <= 0.2)
      #expect((a.beams.map(\.colour) + [a.tone.shade, a.tone.lamp]).allSatisfy { KoaLight.isHex($0) })
    }
    for t in stride(from: 0.0, to: 8, by: 0.05) { #expect((0.6...1.01).contains(KoaAmbience.flicker(t))) }
  }

  @Test func volumeIsOnEverywhereExceptTheReactNativeScene() {
    let o = KoaRender.Options()
    #expect(count(KoaRender.figure(o), "plush-") > 0)
    #expect(KoaScene.$rn.withValue(true) { count(KoaRender.figure(o), "plush-") } == 0)
  }
}
