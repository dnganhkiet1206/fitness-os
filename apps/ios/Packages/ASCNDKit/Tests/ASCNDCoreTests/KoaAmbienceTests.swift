import Foundation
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

  @Test func weatherChangesTheLight() {
    let clear = KoaAmbience.room(room(light: true), weather: .clear)
    #expect(KoaAmbience.room(room(light: true), weather: .rain) != clear)
  }

  /// Koa's feet keep the colour of the fur; only a lamp set into the stage reaches them from below (Kiệt 28/12).
  @Test func onlyALampInTheStageLightsTheFeet() {
    func fromBelow(_ a: KoaAmbience) -> Bool { a.beams.contains { $0.fromY > 240 } }
    for light in [true, false] {
      for s in KoaPlatform.allCases {
        #expect(fromBelow(.room(room(light: light, stage: s), weather: .clear)) == (s == .night))
      }
      #expect(!fromBelow(.page(light: light)) && !fromBelow(.bedroom(light: light)))
    }
    #expect(!fromBelow(.sunrise))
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

  /// Vẽ Koa phải còn xa giới hạn 512 KB của một luồng nền. 26/12/2026 bản Debug cần 460 KB và bộ kiểm trên CI văng (tín hiệu 10);
  /// sau khi tách `KoaRender.assemble` còn 172 KB. Bài này hỏng thì cả tiến trình kiểm dừng với tín hiệu 10, không có dòng báo lỗi.
  @Test func figureFitsASmallStack() async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      let thread = Thread {
        for gesture: KoaGesture? in [nil, .curious] {
          var o = KoaRender.Options()
          o.live = true
          o.gesture = gesture
          o.build = 5
          _ = KoaPaint.plan(KoaRender.figure(o))
        }
        done.resume()
      }
      thread.stackSize = 320 * 1024
      thread.start()
    }
  }
}
