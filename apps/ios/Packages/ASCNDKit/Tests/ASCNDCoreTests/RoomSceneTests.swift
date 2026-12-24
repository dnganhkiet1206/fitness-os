import Foundation
import Testing
@testable import ASCNDCore

/// Bối cảnh của phòng Koa (24/12): luật khoá món, quà kèm, và hình vẽ không trỏ hụt.
@Suite struct RoomSceneTests {
  private let cityRoom = ["decor_shelf_chrome", "decor_rug_jute", "stage_sunset", "decor_window_ocean"]

  @Test func theCityRoomIsUntouched() {
    #expect(RoomScene.dressed(cityRoom, owned: Set(cityRoom), picks: ["cabin": ["decor:rug": "decor_rug_jute"]]) == cityRoom)
    #expect(RoomScene.active(cityRoom) == nil)
    #expect(MascotShop.decorChoice(equipped: Set(cityRoom))["shelf"] == "chrome")
  }

  /// Vào bối cảnh thì đồ thành phố lui ra hết; chỉ món tự chọn, còn sở hữu và hợp nơi ấy mới hiện.
  @Test(arguments: RoomScene.allCases) func aSceneShowsOnlyItsOwnPieces(_ scene: RoomScene) {
    let on = cityRoom + [scene.itemKey]
    #expect(RoomScene.dressed(on, owned: Set(on), picks: [:]) == [scene.itemKey])
    let foreign = ["stage_sunset", "stage_champion"].first { !scene.fits($0) }!
    #expect(KoaPlatform.active(equipped: [scene.itemKey, foreign]) == scene.stage)

    let misfit = MascotShop.decor.first { !scene.fits($0.key) }!
    let group = MascotShop.wearGroup(misfit.key)
    let owned = Set(on + [misfit.key, "decor_plants_snake"])
    let picks = [scene.rawValue: [group: misfit.key, "decor:plants": "decor_plants_snake", "decor:lamp": "decor_plants_snake"]]
    #expect(RoomScene.dressed(on, owned: owned, picks: picks) == [scene.itemKey, "decor_plants_snake"])
    // chưa mua thì không hiện
    #expect(RoomScene.dressed(on, owned: Set(on), picks: picks) == [scene.itemKey])
    // món lệch lọt vào danh sách cũng bị bỏ
    #expect(MascotShop.decorChoice(equipped: [scene.itemKey, misfit.key]) == ["scene": scene.rawValue])
  }

  /// Mỗi bối cảnh tặng đủ tám chỗ, và mọi mã trong danh sách hợp là món có thật.
  @Test(arguments: RoomScene.allCases) func giftsCoverEverySpot(_ scene: RoomScene) {
    #expect(Set(scene.gifts.map(\.spot)) == ["window", "podium", "rug", "floor", "shelf", "board", "plants", "lamp"])
    #expect(scene.gifts.count == 8)
    for key in scene.fitting { #expect(MascotShop.item(key) != nil, "\(key)") }
    for key in cityRoom where scene.fitting.contains(key) { #expect(scene.fits(key)) }
    #expect(scene.fits("headband_red"))
    let item = MascotShop.item(scene.itemKey)
    #expect(item?.price == 1500)
    #expect((item?.price ?? 0) > (MascotShop.decor.filter { $0.slot != RoomScene.spot }.map(\.price).max() ?? 0))
  }

  @Test func theTwoScenesReplaceEachOther() {
    #expect(MascotShop.wearGroup(RoomScene.cabin.itemKey) == MascotShop.wearGroup(RoomScene.rooftop.itemKey))
  }

  private static func walk(_ tree: [KoaRender.Element], _ ids: inout Set<String>, _ refs: inout Set<String>) {
    for e in tree {
      for (key, value) in e.props {
        guard case .string(let v) = value else { continue }
        if key == "id" { ids.insert(v) } else if v.hasPrefix("url(#") { refs.insert(String(v.dropFirst(5).dropLast())) }
      }
      walk(e.kids, &ids, &refs)
    }
  }

  /// Mọi `url(#…)` của từng lớp trỏ tới một định nghĩa trong chính lớp ấy; ngày khác đêm; hai nơi khác nhau.
  @Test func drawingsResolve() {
    var seen: [[KoaRender.Element]] = []
    for scene in RoomScene.allCases {
      for light in [false, true] {
        var o = StudioScene.Options()
        o.look = true
        o.light = light
        o.lamp = !light
        o.decor = [RoomScene.spot: scene.rawValue]
        o.stage = scene.stage
        o.board = RoomBoard.rankOnly(3, lang: "vi")
        for layer in StudioTall.layers.map(\.id) {
          let tree = StudioTall.tree(o, layer: layer, reach: 200)
          var ids: Set<String> = [], refs: Set<String> = []
          Self.walk(tree, &ids, &refs)
          #expect(refs.isSubset(of: ids), "\(scene) \(layer): \(refs.subtracting(ids))")
          if layer == "wall" { #expect(!seen.contains(tree), "\(scene) \(light)"); seen.append(tree) }
        }
      }
    }
  }

  /// Khung trời cho mưa tuyết nằm trong bối cảnh, có hình cắt thật.
  @Test(arguments: RoomScene.allCases) func weatherHasAPane(_ scene: RoomScene) {
    var o = StudioScene.Options()
    o.decor = [RoomScene.spot: scene.rawValue]
    for falling in [false, true] {
      let panes = scene.panes(o, reach: 100, falling: falling)
      #expect(!panes.isEmpty)
      for p in panes { #expect(p.k > 0 && p.clip.count >= 3) }
    }
  }

  /// Tủ đồ lưu trước khi có bối cảnh vẫn đọc được.
  @Test func oldClosetsStillDecode() throws {
    let data = try JSONEncoder().encode(KoaCloset())
    var dict = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    dict["rooms"] = nil
    let old = try JSONDecoder().decode(KoaCloset.self, from: JSONSerialization.data(withJSONObject: dict))
    #expect(old.rooms == nil)
  }

  @Test func cupsStandOnTheMantelNotInTheFire() {
    for i in 0..<KoaShelf.maxCups {
      let r = KoaShelf.cupRect(i, shelf: nil, scene: "cabin")!
      #expect(r.y + r.height == 250)
      #expect(r.x >= 40 && r.x + r.width <= 144)   // đèn bão chiếm đầu trái của mặt lò
    }
    // kệ mua thay lò sưởi thì cúp về chỗ của kệ ấy
    #expect(KoaShelf.cupSpots(shelf: "olympic", scene: "cabin") == KoaShelf.cupSpots(shelf: "olympic"))
  }

  @Test func framesHangOnABoardWhereThereIsNoWall() {
    var o = StudioScene.Options()
    o.look = true
    o.shelf = KoaShelf.Display(frames: [.first])
    let city = KoaShelf.frameTree(o).count
    for scene in ["cabin", "rooftop"] {
      o.decor = ["scene": scene]
      #expect(KoaShelf.frameTree(o).count > city)
    }
    o.shelf = KoaShelf.Display()
    #expect(KoaShelf.frameTree(o).isEmpty)
  }

  @Test func theCanoeDriftsWithoutTouchingTheDock() {
    var seen: Set<Int> = []
    for i in 0..<600 {
      let m = RoomScene.ride(t: Double(i) * 0.2).matrix
      let bow = m[0] * 294 + m[2] * 140 + m[4]
      #expect(bow < 312)
      seen.insert(Int(bow))
    }
    #expect(seen.count > 20)
  }

  @Test func theFireLoopsWithoutAJump() {
    #expect(KoaPaint.plan(KoaRender.Element("Svg", kids: RoomScene.fire(t: 0, light: false))).count
      == KoaPaint.plan(KoaRender.Element("Svg", kids: RoomScene.fire(t: RoomScene.fireLoop, light: false))).count)
    #expect(CabinRoom.fire(t: 0.4, light: false).count == CabinRoom.fire(t: 0.4 + CabinRoom.fireLoop, light: false).count)
  }
}
