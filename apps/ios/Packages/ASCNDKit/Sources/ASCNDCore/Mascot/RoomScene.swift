import Foundation

/// A backdrop for Koa's training room: another place, with its own set of eight pieces that come with it for free.
/// The city room is the base and is not a case here. Pieces bought for the city room stay owned; the ones that do not
/// suit a place are locked while it is on, and come back as they were when the person returns to the city.
///
/// Bối cảnh (Kiệt 24/12/2026: mua được, giá cao hơn, hợp cả căn phòng, món nào lệch thì khoá, đồ mới tặng kèm). Quà là món
/// gốc của bối cảnh nên không cần hàng nào trong tủ đồ trên server; server chỉ biết một món `decor_scene_…`.
public enum RoomScene: String, Sendable, Hashable, CaseIterable {
  case cabin, rooftop

  public static let spot = "scene"
  public var itemKey: String { "decor_scene_\(rawValue)" }

  /// The backdrop switched on in a list of equipped keys.
  public static func active(_ equipped: some Sequence<String>) -> RoomScene? {
    let on = Set(equipped)
    return allCases.first { on.contains($0.itemKey) }
  }
  public static func of(_ o: StudioScene.Options) -> RoomScene? { o.decor[spot].flatMap(RoomScene.init) }

  /// Pieces from the shop that suit this place. Everything else for the room is locked here.
  public var fitting: Set<String> {
    switch self {
    case .cabin:
      ["decor_rug_jute", "decor_rug_charcoal", "decor_board_gold", "decor_plants_bonsai", "decor_plants_snake", "decor_podium_rubber", "stage_night", "stage_champion"]
    case .rooftop:
      ["decor_shelf_chrome", "decor_shelf_olympic", "decor_board_neon", "decor_plants_snake", "decor_lamp_ring", "decor_podium_rubber",
       "stage_night", "stage_sunset", "decor_floor_rubber", "decor_floor_concrete", "decor_rug_charcoal"]
    }
  }

  /// Can the piece be used in this place? Clothes always can.
  public func fits(_ key: String) -> Bool {
    !Self.groups.contains(MascotShop.wearGroup(key)) || fitting.contains(key)
  }

  /// Every group of room pieces that a backdrop furnishes, except the backdrop itself.
  public static let groups = ["stage"] + ["rug", "floor", "shelf", "board", "window", "plants", "lamp"].map { "decor:\($0)" }

  /// The eight pieces that come with the place, by spot, in the order of the shop.
  public var gifts: [(spot: String, name: MascotShop.Text3)] {
    switch self {
    case .cabin:
      [
        ("window", MascotShop.Text3(vi: "Hiên nhìn ra hồ", en: "Lakeside Porch", es: "Porche al lago")),
        ("podium", MascotShop.Text3(vi: "Khoanh gỗ nguyên khối", en: "Solid Trunk Slice", es: "Rodaja de tronco")),
        ("rug", MascotShop.Text3(vi: "Thảm dệt hoa văn", en: "Woven Kilim", es: "Kilim tejido")),
        ("floor", MascotShop.Text3(vi: "Ván gỗ bản lớn", en: "Wide Timber Boards", es: "Tablones anchos")),
        ("shelf", MascotShop.Text3(vi: "Lò sưởi đá", en: "Stone Hearth", es: "Chimenea de piedra")),
        ("board", MascotShop.Text3(vi: "Bảng đá khung gỗ", en: "Slate Board", es: "Pizarra con marco")),
        ("plants", MascotShop.Text3(vi: "Thông non và bóng da", en: "Young Spruce & Leather Ball", es: "Abeto y balón de cuero")),
        ("lamp", MascotShop.Text3(vi: "Đèn vòng gỗ", en: "Timber Ring Light", es: "Lámpara de aro")),
      ]
    case .rooftop:
      [
        ("window", MascotShop.Text3(vi: "Toàn cảnh thành phố", en: "Skyline View", es: "Vista de la ciudad")),
        ("podium", MascotShop.Text3(vi: "Bục thép viền sáng", en: "Lit Steel Deck", es: "Tarima de acero")),
        ("rug", MascotShop.Text3(vi: "Thảm cỏ tập", en: "Training Turf", es: "Césped de entreno")),
        ("floor", MascotShop.Text3(vi: "Đá lát sân thượng", en: "Rooftop Pavers", es: "Losas de azotea")),
        ("shelf", MascotShop.Text3(vi: "Giá thép ngoài trời", en: "Outdoor Steel Rack", es: "Rack de exterior")),
        ("board", MascotShop.Text3(vi: "Bảng LED kính", en: "Glass LED Board", es: "Tablero LED de vidrio")),
        ("plants", MascotShop.Text3(vi: "Bồn cỏ lau và bóng tập", en: "Grass Planter & Ball", es: "Jardinera y balón")),
        ("lamp", MascotShop.Text3(vi: "Thanh đèn LED", en: "LED Light Bar", es: "Barra de luz LED")),
      ]
    }
  }

  /// What the room shows for a list of equipped keys. In the city that is the list itself. In a backdrop the city's
  /// pieces step aside, and only what the person chose for that place (`picks`: group to item key) is added.
  ///
  /// Bày của phòng thành phố không bị đụng tới: về lại là y như cũ.
  public static func dressed(_ equipped: [String], owned: Set<String>, picks: [String: [String: String]]) -> [String] {
    guard let scene = active(equipped) else { return equipped }
    let kept = equipped.filter { !groups.contains(MascotShop.wearGroup($0)) }
    return kept + scene.chosen(picks, owned: owned).sorted { $0.key < $1.key }.map(\.value)
  }

  /// Choices for this place that are still valid: owned, suitable, and in the right group.
  public func chosen(_ picks: [String: [String: String]], owned: Set<String>) -> [String: String] {
    (picks[rawValue] ?? [:]).filter { group, key in owned.contains(key) && fitting.contains(key) && MascotShop.wearGroup(key) == group }
  }
}
