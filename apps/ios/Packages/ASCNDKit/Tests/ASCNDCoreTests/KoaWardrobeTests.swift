@testable import ASCNDCore
import Foundation
import Testing

/// Tủ đồ vẽ lại (#527, Kiệt duyệt mock 19/10): cảnh app = cảnh RN + bản vẽ mới của
/// từng món đã vẽ lại (`tools/koa-wardrobe/build.py`).
struct KoaWardrobeTests {
  static func flagsUsed(_ nodes: [KoaScene.Node]) -> [String: Int] {
    var m: [String: Int] = [:]
    func walk(_ ns: [KoaScene.Node]) {
      for n in ns {
        if let c = n.cond { m[c, default: 0] += 1 }
        walk(n.kids ?? [])
      }
    }
    walk(nodes)
    return m
  }

  /// The app scene holds a drawing for every outfit on sale and for nothing else, so a retired item cannot appear.
  ///
  /// Cảnh app có hình đúng bằng số món đang bán (`LIVE` trong build.py = `MascotShop.onSale`).
  @Test func theSceneDrawsExactlyWhatIsOnSale() {
    let drawn = Set(Self.flagsUsed(KoaScene.wardrobePayload.nodes).keys.filter { $0.hasPrefix("it_") })
    let sold = Set(MascotShop.onSale.filter { $0.kind == .outfit }.map { "it_\($0.key)" })
    let costumes = Set(KoaCostume.allCases.flatMap { c in c.pieces.map { "it_\($0.key.rawValue)_\($0.value)" } })
    #expect(drawn == sold.union(costumes))
  }

  /// Đồ theo trang không bán, không mặc được trong phòng, và mỗi bộ có ít nhất một món riêng (Kiệt 24/12).
  @Test func costumesAreOnlyForPages() {
    let sold = Set(MascotShop.items.map(\.key)).union(MascotShop.gear.map(\.key)).union(MascotShop.onSale.map(\.key))
    for c in KoaCostume.allCases {
      let own = c.pieces.map { "\($0.key.rawValue)_\($0.value)" }.filter { !sold.contains($0) }
      #expect(!own.isEmpty, "\(c)")
      #expect(KoaEmotion.worn(own).isEmpty, "\(c)")
    }
  }

  /// Không trang nào để Koa trần: luôn đủ áo, quần, giày (Kiệt 24/12).
  @Test(arguments: KoaSpot.allCases) func everyPageDressesKoaFully(_ spot: KoaSpot) {
    for slot in [KoaFlags.Slot.top, .bottom, .shoes] { #expect(spot.costume.pieces[slot] != nil, "\(spot) \(slot)") }
  }

  /// Running and stretching (Kiệt 21/12/2026) and the three-quarter view (23/12/2026, broken ear) are gone from the
  /// whole app: no pose, no drawing, no animation.
  @Test func removedPosesAreGone() {
    #expect(KoaFlags.Pose.allCases == [.idle, .lifting, .relaxing])
    let used = Self.flagsUsed(KoaScene.wardrobePayload.nodes)
    #expect(used["poseRun"] == nil && used["poseStretch"] == nil && used["legsRun"] == nil)
    let left = KoaScene.wardrobePayload.keyframes.keys.filter { $0.hasPrefix("koaRun") || $0.hasPrefix("koaStretch") }
    #expect(left.isEmpty, "\(left)")
    #expect(!KoaReaction.Scene.allCases.contains { $0.rawValue.lowercased().contains("stretch") })
  }

  private static func drawing(_ worn: KoaFlags.Worn, _ pose: KoaFlags.Pose, build: Int = 0) -> String {
    var o = KoaRender.Options()
    o.worn = worn
    o.pose = pose
    o.build = build
    o.flat = true
    return String(describing: KoaRender.figure(o))
  }

  /// Mỗi món đổi được hình ở mọi dáng mà nó nhìn thấy được. Áo không tay và áo có tay đều đủ ở dáng tập tạ, ngồi:
  /// không dáng nào mặc áo mà tay trần đáng lẽ phải có tay áo.
  @Test(arguments: KoaFlags.Pose.allCases) func everyItemShowsInEveryPose(_ pose: KoaFlags.Pose) {
    let bare = Self.drawing([:], pose)
    for it in MascotShop.onSale where it.kind == .outfit {
      let slot = KoaFlags.Slot(rawValue: it.slot ?? "")!
      #expect(Self.drawing([slot: it.koaId ?? ""], pose) != bare, "\(it.key) \(pose)")
    }
  }

  /// Màu tay áo có mặt trên cánh tay ở mọi dáng (tay áo vẽ riêng cho từng dáng, dễ sót một dáng).
  @Test(arguments: KoaFlags.Pose.allCases) func sleevesFollowTheArmsInEveryPose(_ pose: KoaFlags.Pose) {
    func arms(_ ns: [KoaScene.Node], _ flag: String) -> Int { Self.flagsUsed(ns)[flag, default: 0] }
    let group = [KoaFlags.Pose.idle: "armsIdle", .lifting: "poseLift", .relaxing: "poseRelax"][pose]!
    func find(_ ns: [KoaScene.Node]) -> [KoaScene.Node] {
      ns.flatMap { n in n.cond == group ? [n] : find(n.kids ?? []) }
    }
    let parts = find(KoaScene.wardrobePayload.nodes)
    for item in ["it_top_tee", "it_top_hoodie", "it_top_halfzip", "it_top_tet", "it_hand_wrap"] {
      #expect(arms(parts, item) >= 1, "\(item) \(pose)")
    }
    for item in ["it_top_tank", "it_top_jersey"] { #expect(arms(parts, item) == 0, "\(item) has no sleeves") }
  }

  /// Bật `rn` thì đọc đúng cảnh RN; mặc định là cảnh app.
  @Test func rnSwitchSelectsTheRNScene() {
    #expect(KoaScene.nodes.count == KoaScene.wardrobePayload.nodes.count)
    let rn = KoaScene.$rn.withValue(true) { KoaScene.nodes.count }
    #expect(rn == KoaScene.rnPayload.nodes.count)
  }
}
