import Foundation
import Testing

@testable import ASCNDCore

/// Six stages, one room: a stage changes the platform under Koa and nothing else.
///
/// Sân khấu (Kiệt 23/12): "sân khấu không làm thay đổi màu của toàn bộ phòng".
@Suite struct KoaPlatformTests {
  static func options(_ stage: KoaPlatform, light: Bool) -> StudioScene.Options {
    var o = StudioScene.Options()
    o.look = true
    o.light = light
    o.lamp = !light
    o.label = "Koa"
    o.stage = stage
    return o
  }

  @Test(arguments: [true, false])
  func aStageNeverRepaintsTheRoom(_ light: Bool) {
    let base = Self.options(.oak, light: light)
    for s in KoaPlatform.allCases {
      let o = Self.options(s, light: light)
      for layer in StudioTall.layers { #expect(StudioTall.tree(o, layer: layer.id) == StudioTall.tree(base, layer: layer.id), "\(s) \(layer.id)") }
      for layer in StudioScene.layers where layer.id != "stage" {
        #expect(StudioScene.tree(o, layer: layer) == StudioScene.tree(base, layer: layer), "\(s) \(layer.id)")
      }
      let live = RoomLook.live(o), want = RoomLook.live(base)
      #expect(live == want)
    }
  }

  @Test func everyStageIsItsOwnDrawing() throws {
    let layer = try #require(StudioScene.layers.first { $0.id == "stage" })
    for light in [true, false] {
      let trees = KoaPlatform.allCases.map { StudioScene.tree(Self.options($0, light: light), layer: layer) }
      #expect(Set(trees).count == KoaPlatform.allCases.count)
      for (s, tree) in zip(KoaPlatform.allCases, trees) {
        let text = String(describing: tree)
        let refs = Set(text.matches(of: /url\(#([A-Za-z0-9]+)\)/).map { String($0.1) })
        var ids = Set<String>()
        func walk(_ e: KoaRender.Element) {
          if case .string(let id)? = e.props["id"] { ids.insert(id) }
          e.kids.forEach(walk)
        }
        tree.forEach(walk)
        #expect(refs.isSubset(of: ids), "\(s): \(refs.subtracting(ids))")
        // bục cũ của tranh không còn nằm bên dưới
        #expect(!text.contains("studioPool"))
        // sân khấu sạch: không chữ (Kiệt 23/12)
        #expect(!text.contains("KOA"))
      }
    }
  }

  @Test func koasShadowIsPaintedOnceOrNotAtAll() {
    for s in KoaPlatform.allCases {
      var o = Self.options(s, light: false)
      func casts() -> Int { String(describing: StudioScene.tree(o)).components(separatedBy: "url(#stageCast)").count - 1 }
      #expect(casts() == 1)
      o.cast = false
      #expect(casts() == 0)
    }
  }

  @Test func stagesAndPodiumsAreOneChoice() {
    let keys = KoaPlatform.allCases.compactMap(\.itemKey)
    #expect(Set(keys) == Set(MascotShop.stages.map(\.key)))
    for k in keys {
      #expect(MascotShop.wearGroup(k) == "stage")
      #expect(Set(MascotShop.conflictingKeys(k)) == Set(keys).subtracting([k]))
      #expect(KoaPlatform.active(equipped: [k]).itemKey == k)
    }
    #expect(KoaPlatform.active(equipped: []) == .oak)
    // bản cũ cho dùng cùng lúc một chủ đề và một bục: món đắt hơn thắng
    #expect(KoaPlatform.active(equipped: ["stage_night", "decor_podium_marble"]) == .marble)
    #expect(KoaPlatform.active(equipped: ["stage_champion", "decor_podium_marble"]) == .champion)
  }
}
