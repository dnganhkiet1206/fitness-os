import Foundation
public import Observation

/// Koa's shop: catalogue (outfits and stages), rarity order and purchase rules.
///
/// Cửa hàng của Koa (#527) — catalog + luật của `lib/mascot-room.ts` và phần
/// lọc / chặn của `app/shop.tsx` @ fac9ac2.
///
/// Như RN: 36 trang phục (7 ô) + 3 sân khấu; độ hiếm sắp lưới rồi giá; tab
/// Trang phục / Tủ đồ lọc theo nhóm (Đặc biệt là kệ thứ hai của món theo mùa,
/// không phải nhà của nó); một ô chỉ mặc một món, một lúc chỉ một sân khấu
/// (`conflictingKeys`, `wearGroup`); sân khấu đang dùng là món đắt nhất trong
/// các sân khấu đang bật (`activeStageKey` — người mua nhiều sân khấu dưới bản
/// cũ); năm bộ sưu tập, đủ món thì nhận thưởng một lần (`set:<id>`). Mua: chặn
/// cấp rồi chặn xu ở máy, server định giá và kiểm lại.
///
/// Golden: `Fixtures/shop-golden.json` — chính mã RN biên dịch (`gen-shop.mjs`).
public enum MascotShop {
  public typealias Text3 = AssistantSuggestions.Text3

  public enum Kind: String, Sendable, Hashable { case outfit, stage, consumable, decor }

  public enum Rarity: String, Sendable, Hashable, CaseIterable {
    case common, rare, epic, legendary

    /// Thứ tự trên lưới (`RARITY[r].order`).
    public var order: Int {
      switch self {
      case .common: 0
      case .rare: 1
      case .epic: 2
      case .legendary: 3
      }
    }

    public var name: Text3 {
      switch self {
      case .common: Text3(vi: "Phổ thông", en: "Common", es: "Común")
      case .rare: Text3(vi: "Hiếm", en: "Rare", es: "Raro")
      case .epic: Text3(vi: "Sử thi", en: "Epic", es: "Épico")
      case .legendary: Text3(vi: "Huyền thoại", en: "Legendary", es: "Legendario")
      }
    }
  }

  /// Nhóm của hàng biểu tượng dưới "Trang phục".
  public enum Category: String, Sendable, Hashable, CaseIterable {
    case head, face, body, gear, special

    public var name: Text3 {
      switch self {
      case .head: Text3(vi: "Đầu", en: "Head", es: "Cabeza")
      case .face: Text3(vi: "Mặt", en: "Face", es: "Cara")
      case .body: Text3(vi: "Thân", en: "Body", es: "Cuerpo")
      case .gear: Text3(vi: "Phụ kiện", en: "Gear", es: "Accesorios")
      case .special: Text3(vi: "Đặc biệt", en: "Special", es: "Especial")
      }
    }
  }

  public struct Item: Sendable, Hashable, Identifiable {
    public let key: String
    public let kind: Kind
    /// Ô của trang phục (`head` / `face` / `top` / `bottom` / `shoes` / `back` / `hand`), hay
    /// chỗ của đồ phòng (`StudioScene.decorSpots`).
    public let slot: String?
    public let koaId: String?
    public let category: Category?
    /// Cũng nằm trên kệ Đặc biệt.
    public let special: Bool
    public let rarity: Rarity
    public let price: Int
    public let collection: String?
    /// Cấp XP mở khoá của RN (giữ để đối chiếu golden). App KHÔNG dùng để chặn nữa —
    /// xem `unlockRank` (GĐ2).
    public let unlockLevel: Int?
    public let name: Text3
    public var id: String { key }
    /// Hạng Gains mở khoá (GĐ2, Kiệt duyệt 21/10 `gd2-progress-koa-week.html`):
    /// Gains là thang DUY NHẤT người dùng thấy. Khác RN (RN khoá theo cấp XP).
    public var unlockRank: Int? { MascotShop.unlockRanks[key] }
  }

  /// Món khoá theo hạng (chỉ số trong `MascotRules.ranks`): Cúp vàng → Lifter,
  /// Giày có cánh → Swole, Cánh Rồng → Beast. Server không kiểm cấp khi mua
  /// (`buy_mascot_item` chỉ kiểm giá + số dư), nên đổi cổng không cần migration.
  public static let unlockRanks: [String: Int] = [
    "hand_trophy": 2, "shoes_wing": 3, "back_dragonwing": 4,
    // đồ phòng (29/10): mỗi chỗ một món theo hạng
    "decor_plants_bonsai": 1, "decor_window_mountain": 2, "decor_board_gold": 3, "decor_podium_marble": 3,
    "decor_shelf_olympic": 4, "decor_lamp_chandelier": 5,
  ]

  public struct Collection: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: Text3
    public let itemKeys: [String]
    public let rewardCoins: Int
    public let rewardXp: Int

    public var refKey: String { "set:\(id)" }
  }

  // MARK: - Catalog

  private static func o(
    _ slot: String, _ koaId: String, _ category: Category, _ rarity: Rarity, _ price: Int, _ vi: String,
    _ en: String, _ es: String, collection: String? = nil, unlockLevel: Int? = nil, special: Bool = false
  ) -> Item {
    Item(
      key: "\(slot)_\(koaId)", kind: .outfit, slot: slot, koaId: koaId, category: category, special: special,
      rarity: rarity, price: price, collection: collection, unlockLevel: unlockLevel,
      name: Text3(vi: vi, en: en, es: es))
  }

  private static func stage(_ key: String, _ rarity: Rarity, _ price: Int, _ vi: String, _ en: String, _ es: String)
    -> Item
  {
    Item(
      key: key, kind: .stage, slot: nil, koaId: nil, category: nil, special: false, rarity: rarity, price: price,
      collection: nil, unlockLevel: nil, name: Text3(vi: vi, en: en, es: es))
  }

  /// `SHOP_ITEMS`, cùng thứ tự.
  public static let items: [Item] = [
    // Đầu
    o("head", "band", .head, .common, 80, "Băng đô thể thao", "Sport Headband", "Cinta deportiva"),
    o("head", "cap", .head, .common, 100, "Nón lưỡi trai", "Baseball Cap", "Gorra de béisbol"),
    o("head", "beanie", .head, .rare, 150, "Nón len", "Knit Beanie", "Gorro de lana"),
    o("head", "phones", .head, .rare, 200, "Tai nghe", "Headphones", "Auriculares", collection: "runner"),
    // Mặt
    o("face", "shades", .face, .common, 60, "Kính đen", "Sunglasses", "Gafas de sol"),
    o("face", "goggles", .face, .common, 80, "Kính bơi", "Swim Goggles", "Gafas de natación"),
    o("face", "mask", .face, .common, 60, "Khẩu trang", "Face Mask", "Mascarilla"),
    o("face", "heart", .face, .rare, 150, "Kính trái tim", "Heart Glasses", "Gafas de corazón"),
    o("face", "vr", .face, .epic, 350, "Kính VR", "VR Headset", "Casco VR"),
    // Thân
    o("top", "tank", .body, .common, 100, "Áo tank top", "Tank Top", "Camiseta de tirantes", collection: "gym"),
    o("top", "tee", .body, .common, 80, "Áo thun", "T-Shirt", "Camiseta"),
    o("top", "hoodie", .body, .rare, 180, "Áo hoodie", "Hoodie", "Sudadera"),
    o("top", "jersey", .body, .rare, 160, "Áo bóng đá", "Jersey", "Camiseta de fútbol", collection: "runner"),
    o("bottom", "short", .body, .common, 80, "Quần short", "Shorts", "Pantalones cortos", collection: "gym"),
    o("bottom", "jogger", .body, .common, 100, "Quần jogger", "Joggers", "Pantalones jogger"),
    o("bottom", "legging", .body, .rare, 150, "Quần legging", "Leggings", "Mallas", collection: "runner"),
    o("bottom", "camo", .body, .rare, 160, "Quần rằn ri", "Camo Pants", "Pantalones de camuflaje"),
    o("shoes", "sneaker", .body, .common, 100, "Giày sneaker", "Sneakers", "Zapatillas", collection: "gym"),
    o(
      "shoes", "runner", .body, .rare, 200, "Giày chạy bộ", "Running Shoes", "Zapatillas de running",
      collection: "runner"),
    o("shoes", "glow", .body, .epic, 350, "Giày phát sáng", "Glow Kicks", "Zapatillas luminosas"),
    o("shoes", "wing", .body, .legendary, 650, "Giày có cánh", "Winged Boots", "Botas aladas", unlockLevel: 15),
    // Phụ kiện
    o("back", "backpack", .gear, .common, 100, "Ba lô", "Backpack", "Mochila"),
    o(
      "back", "hydro", .gear, .rare, 180, "Túi nước", "Hydration Pack", "Mochila de hidratación",
      collection: "runner"),
    o("back", "cape", .gear, .epic, 400, "Áo choàng", "Hero Cape", "Capa de héroe"),
    o("hand", "bottle", .gear, .common, 60, "Bình nước", "Water Bottle", "Botella de agua"),
    o("hand", "dumbbell", .gear, .common, 80, "Tạ tay", "Dumbbell", "Mancuerna", collection: "gym"),
    o("hand", "towel", .gear, .common, 60, "Khăn tập", "Gym Towel", "Toalla de gimnasio"),
    o("hand", "rope", .gear, .rare, 140, "Dây nhảy", "Jump Rope", "Cuerda para saltar"),
    o("hand", "trophy", .gear, .epic, 400, "Cúp vàng", "Gold Trophy", "Trofeo de oro", unlockLevel: 10),
    // Đặc biệt — giữ nhà theo ô VÀ kệ Đặc biệt
    o("head", "santa", .head, .rare, 150, "Nón Noel", "Santa Hat", "Gorro de Santa", collection: "xmas", special: true),
    o(
      "top", "xmas", .body, .rare, 180, "Áo len Noel", "Xmas Sweater", "Jersey de Navidad", collection: "xmas",
      special: true),
    o("head", "khanxep", .head, .rare, 150, "Khăn xếp", "Tet Turban", "Turbante Tet", collection: "tet", special: true),
    o("top", "aodai", .body, .epic, 350, "Áo dài", "Ao Dai", "Ao Dai", collection: "tet", special: true),
    o(
      "head", "witch", .head, .rare, 160, "Nón phù thuỷ", "Witch Hat", "Sombrero de bruja", collection: "halloween",
      special: true),
    o(
      "top", "ghost", .body, .rare, 180, "Áo choàng ma", "Ghost Cloak", "Capa de fantasma", collection: "halloween",
      special: true),
    o(
      "back", "dragonwing", .gear, .legendary, 800, "Cánh Rồng", "Dragon Wings", "Alas de dragón", unlockLevel: 20,
      special: true),
    // Sân khấu
    stage("stage_night", .rare, 300, "Sân khấu Đêm", "Night Stage", "Escenario nocturno"),
    stage("stage_sunset", .epic, 500, "Sân khấu Hoàng hôn", "Sunset Stage", "Escenario al atardecer"),
    stage("stage_champion", .legendary, 800, "Sân khấu Vô địch", "Champion Stage", "Escenario del campeón"),
  ]

  private static func d(_ spot: String, _ id: String, _ rarity: Rarity, _ price: Int, _ vi: String, _ en: String, _ es: String)
    -> Item
  {
    Item(
      key: "decor_\(spot)_\(id)", kind: .decor, slot: spot, koaId: id, category: nil, special: false, rarity: rarity,
      price: price, collection: nil, unlockLevel: nil, name: Text3(vi: vi, en: en, es: es))
  }

  /// Đồ phòng (#527 phần 3, Kiệt duyệt 29/10): 6 chỗ trong phòng, mỗi chỗ món gốc (miễn
  /// phí, không phải món) + một món mua bằng xu + một món theo hạng Gains. Không có ở RN
  /// nên nằm ngoài `items` (golden). Giá khớp `shop_prices` (migration `koa_room_decor`).
  public static let decor: [Item] = [
    d("shelf", "chrome", .rare, 200, "Kệ Chrome", "Chrome Rack", "Estante cromado"),
    d("shelf", "olympic", .legendary, 600, "Rack Olympic", "Olympic Rack", "Rack olímpico"),
    d("board", "neon", .common, 150, "Bảng Neon", "Neon Board", "Tablero neón"),
    d("board", "gold", .epic, 400, "Bảng Vàng", "Gold Board", "Tablero dorado"),
    d("window", "ocean", .rare, 250, "Cửa sổ Biển đêm", "Night Sea Window", "Ventana al mar"),
    d("window", "mountain", .epic, 300, "Cửa sổ Núi tuyết", "Snowy Peaks Window", "Ventana a la montaña"),
    d("plants", "snake", .common, 120, "Lưỡi hổ và bóng ngọc", "Snake Plant & Teal Ball", "Sansevieria y balón"),
    d("plants", "bonsai", .rare, 200, "Bonsai và ấm tạ vàng", "Bonsai & Gold Kettlebell", "Bonsái y pesa rusa"),
    d("lamp", "ring", .rare, 250, "Đèn vòng LED", "LED Ring Light", "Aro de luz LED"),
    d("lamp", "chandelier", .legendary, 800, "Đèn chùm Vô địch", "Champion Chandelier", "Candelabro campeón"),
    d("podium", "rubber", .rare, 200, "Đĩa tạ", "Bumper Plate", "Disco de pesas"),
    d("podium", "marble", .epic, 500, "Cẩm thạch", "Marble Steps", "Gradas de mármol"),
    // sàn và thảm (Kiệt 23/12): hai món riêng, màu trung tính nên hợp mọi sân khấu (`RoomGround`)
    d("floor", "rubber", .rare, 220, "Sàn cao su", "Rubber Floor", "Suelo de caucho"),
    d("floor", "herringbone", .rare, 280, "Gỗ xương cá", "Herringbone Oak", "Roble en espiga"),
    d("floor", "concrete", .epic, 420, "Bê tông mài", "Polished Concrete", "Hormigón pulido"),
    d("rug", "jute", .common, 130, "Thảm cói bện", "Braided Jute Rug", "Alfombra de yute"),
    d("rug", "charcoal", .rare, 220, "Thảm len than", "Charcoal Wool Rug", "Alfombra gris carbón"),
    // bối cảnh (Kiệt 24/12): cả căn phòng đổi chỗ, tám món đi kèm không tính thêm xu (`RoomScene`)
    d("scene", "cabin", .legendary, 1500, "Nhà gỗ bên hồ", "Lakeside Cabin", "Cabaña junto al lago"),
    d("scene", "rooftop", .legendary, 1500, "Sân thượng thành phố", "City Rooftop", "Azotea en la ciudad"),
  ]

  /// Món đồ phòng đang dùng → chỗ → biến thể (`StudioScene.Options.decor`).
  public static func decorChoice(equipped: Set<String>) -> [String: String] {
    var out: [String: String] = [:]
    let scene = RoomScene.active(equipped)
    for it in decor where equipped.contains(it.key) && scene?.fits(it.key) != false {
      if let spot = it.slot, let id = it.koaId { out[spot] = id }
    }
    return out
  }

  /// `CONSUMABLES` của RN: chỉ có "Bảo hiểm chuỗi" — server đã ngừng bán (AUD-14), app không mua / dùng.
  /// Gỡ khỏi danh mục ở KOA-T56 (Kiệt 21/11): chuỗi không còn thưởng / bảo hiểm.
  public static let consumables: [Item] = []

  public static let collections: [Collection] = [
    Collection(
      id: "gym", name: Text3(vi: "Bộ Gym", en: "Gym Set", es: "Conjunto gym"),
      itemKeys: ["head_band", "top_tank", "bottom_short", "shoes_sneaker", "hand_dumbbell"], rewardCoins: 120,
      rewardXp: 60),
    Collection(
      id: "runner", name: Text3(vi: "Bộ Chạy Bộ", en: "Runner Set", es: "Conjunto runner"),
      itemKeys: ["head_phones", "top_jersey", "bottom_legging", "shoes_runner", "back_hydro"], rewardCoins: 180,
      rewardXp: 90),
    Collection(
      id: "tet", name: Text3(vi: "Bộ Tết", en: "Tet Set", es: "Conjunto Tet"),
      itemKeys: ["head_khanxep", "top_aodai"], rewardCoins: 120, rewardXp: 60),
    Collection(
      id: "xmas", name: Text3(vi: "Bộ Giáng Sinh", en: "Christmas Set", es: "Conjunto de Navidad"),
      itemKeys: ["head_santa", "top_xmas"], rewardCoins: 120, rewardXp: 60),
    Collection(
      id: "halloween", name: Text3(vi: "Bộ Halloween", en: "Halloween Set", es: "Conjunto de Halloween"),
      itemKeys: ["head_witch", "top_ghost"], rewardCoins: 120, rewardXp: 60),
  ]

  private static let byKey = Dictionary(uniqueKeysWithValues: (items.map { named($0) } + gear + decor).map { ($0.key, $0) })

  public static func item(_ key: String) -> Item? { byKey[key] }

  // MARK: - Luật

  /// Món phải tắt khi bật `key`: cùng ô (trang phục) hay mọi sân khấu khác.
  public static func conflictingKeys(_ key: String) -> [String] {
    guard let it = item(key) else { return [] }
    switch it.kind {
    case .stage: return stages.filter { $0.key != key }.map(\.key)
    case .outfit:
      guard let slot = it.slot else { return [] }
      return (items + gear).filter { $0.kind == .outfit && $0.slot == slot && $0.key != key }.map(\.key)
    case .decor: return (isStage(it) ? stages : decor.filter { $0.slot == it.slot }).filter { $0.key != key }.map(\.key)
    case .consumable: return []
    }
  }

  /// Every platform on sale. The two "podiums" of the room decor and the three older "stages" are the same thing to the
  /// person: what Koa stands on, one at a time. Keys, prices and purchases are unchanged.
  ///
  /// Sân khấu (23/12): gộp "Chủ đề" và "Bục" làm một nhóm, mỗi lúc một món.
  public static let stages: [Item] = items.filter { $0.kind == .stage } + decor.filter { $0.slot == "podium" }
  public static func isStage(_ it: Item) -> Bool { it.kind == .stage || (it.kind == .decor && it.slot == "podium") }

  /// Nhóm "mặc một món một lúc": `stage`, `outfit:<slot>`, hay `item:<key>`.
  public static func wearGroup(_ key: String) -> String {
    let it = item(key)
    if let it, isStage(it) { return "stage" }
    if it?.kind == .outfit, let slot = it?.slot { return "outfit:\(slot)" }
    if it?.kind == .decor, let spot = it?.slot { return "decor:\(spot)" }
    return "item:\(key)"
  }

  /// Sân khấu đang dùng: đắt nhất trong các sân khấu đang bật; `nil` = mặc định.
  /// Cùng giá thì món đứng trước giữ chỗ (`reduce` với `>`).
  public static func activeStageKey(_ equipped: Set<String>) -> String? {
    let on = stages.filter { equipped.contains($0.key) }
    guard var best = on.first else { return nil }
    for s in on.dropFirst() where s.price > best.price { best = s }
    return best.key
  }

  public struct Progress: Sendable, Hashable {
    public let have: Int
    public let total: Int
    public var complete: Bool { have == total }
  }

  public static func progress(_ c: Collection, owned: Set<String>) -> Progress {
    Progress(have: c.itemKeys.filter(owned.contains).count, total: c.itemKeys.count)
  }

  /// Ba tab có lưới (Toàn cảnh của RN chỉ là cảnh, chưa có bản native).
  public enum Tab: String, Sendable, Hashable, CaseIterable { case stage, outfit, closet }

  /// Lưới của một tab: `category == nil` là "Tất cả". Tủ đồ = trang phục đã
  /// mua. Sắp theo độ hiếm rồi giá; bằng nhau giữ thứ tự catalog (`sort` của JS
  /// ổn định).
  public static func grid(_ tab: Tab, category: Category?, owned: Set<String>) -> [Item] {
    let inCategory = { (it: Item) -> Bool in
      guard let category else { return true }
      return category == .special ? it.special : it.category == category
    }
    let picked = items.filter { it in
      switch tab {
      case .closet: it.kind == .outfit && owned.contains(it.key) && inCategory(it)
      case .stage: it.kind == .stage
      case .outfit: it.kind == .outfit && inCategory(it)
      }
    }
    return picked.enumerated()
      .sorted { a, b in
        (a.element.rarity.order, a.element.price, a.offset) < (b.element.rarity.order, b.element.price, b.offset)
      }
      .map(\.element)
  }

  public enum Gate: Sendable, Hashable {
    case ok
    /// Chưa đủ hạng Gains (GĐ2; RN: chưa đủ cấp).
    case locked(rank: Int)
    /// Không đủ xu (`nRoomNotEnough`).
    case poor
  }

  /// Hai lần chặn ở máy trước khi gọi server (`shop.tsx:213-226`).
  public static func gate(_ item: Item, rank: Int, balance: Int) -> Gate {
    if let need = item.unlockRank, rank < need { return .locked(rank: need) }
    if balance < item.price { return .poor }
    return .ok
  }
}

/// One `mascot_inventory` row.
///
/// Một hàng `mascot_inventory`.
public struct InventoryRow: Sendable, Hashable {
  public let itemKey: String
  public let equipped: Bool

  public init(itemKey: String, equipped: Bool) {
    self.itemKey = itemKey
    self.equipped = equipped
  }
}

/// The wardrobe on the server. Throws `MascotFailure`.
///
/// Tủ đồ trên server. Ném `MascotFailure` (adapter dịch thông điệp Postgres).
public protocol MascotWardrobe: Sendable {
  /// `mascot_inventory` (`item_key`, `equipped`) của tài khoản.
  func inventory(userId: String) async throws -> [InventoryRow]
  /// Mua + mặc + cởi các món cùng chỗ (`unequip`) trong MỘT giao dịch ở server
  /// (`buy_and_wear_mascot_item`, KOA-T18) → số dư sau khi mua. Server định giá.
  func buy(itemKey: String, unequip: [String]) async throws -> Int
  /// Đặt TUYỆT ĐỐI một nhóm: `on` (nếu có) `equipped = true`, mọi khoá ở `off`
  /// `false`. Trả `false` khi `on` không còn trong kho (0 hàng).
  func setWorn(userId: String, on: String?, off: [String]) async throws -> Bool
}

/// The shop of ONE account. Closed when the session changes.
///
/// Cửa hàng của MỘT tài khoản. Dựng theo phiên; đóng khi phiên đổi.
@MainActor @Observable
public final class MascotShopBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed
    case ready
  }

  public enum BuyOutcome: Sendable, Hashable {
    case bought
    case locked(rank: Int)
    case poor
    /// Đang có một lượt mua khác.
    case busy
    case failed(MascotFailure)
  }

  public enum WearOutcome: Sendable, Hashable {
    case done
    /// Món không còn trong kho.
    case gone
    case busy
    case failed(MascotFailure)
  }

  public enum ClaimOutcome: Sendable, Hashable {
    case claimed(coins: Int)
    /// Chưa đủ món, hoặc đã nhận.
    case notReady
    case busy
    case failed(MascotFailure)
  }

  public let userId: String
  public private(set) var phase: Phase = .loading
  public private(set) var wallet: MascotWallet? {
    // KOA-T55: tập khoá server đọc được đi vào cổng chung của tài khoản.
    didSet { if let wallet { gate?.absorbServer(wallet.claimed) } }
  }
  public private(set) var inventory: [InventoryRow] = []
  /// Món đang mua — vòng quay chỉ trên thẻ ấy.
  public private(set) var buying: String?
  /// Nhóm mặc đang gửi.
  public private(set) var wearing: Set<String> = []
  public private(set) var claiming = false

  @ObservationIgnored private let source: any MascotSource
  @ObservationIgnored private let wardrobe: any MascotWardrobe
  @ObservationIgnored private let economy: any MascotEconomy
  @ObservationIgnored private var closed = false

  /// Cổng nhận thưởng chung của tài khoản (KOA-T55); `nil` = chỉ dựa vào sổ xu của cửa hàng.
  @ObservationIgnored private let gate: ClaimGate?

  public init(
    userId: String, source: any MascotSource, wardrobe: any MascotWardrobe, economy: any MascotEconomy,
    gate: ClaimGate? = nil
  ) {
    self.userId = userId
    self.source = source
    self.wardrobe = wardrobe
    self.economy = economy
    self.gate = gate
  }

  public func close() { closed = true }

  public var balance: Int { wallet?.balance ?? 0 }
  public var level: Int { MascotRules.level(xp: wallet?.xp ?? 0) }
  /// Gains của Koa (GĐ2) — hạng mở khoá đồ. Màn đặt từ `AppServices.koaGainsNow`.
  public var gains: KoaGains.State = .zero
  public var owned: Set<String> { Set(inventory.map(\.itemKey)) }
  public var equipped: Set<String> { Set(inventory.filter(\.equipped).map(\.itemKey)) }
  public func isClaimed(_ c: MascotShop.Collection) -> Bool {
    (wallet?.claimed.contains(c.refKey) ?? false) || gate?.isClaimed(c.refKey) == true
  }

  /// Bộ sưu tập đủ món mà chưa nhận — số trên huy hiệu.
  public var setsReady: Int {
    MascotShop.liveCollections.filter { MascotShop.progress($0, owned: owned).complete && !isClaimed($0) }.count
  }

  /// Sổ xu + tủ đồ song song. Lần đầu hỏng → lỗi; đọc lại hỏng giữ số cũ.
  @ObservationIgnored private var loadGeneration = 0

  /// Đọc lại; `true` khi tủ đồ đọc được.
  private func reload() async -> Bool {
    await load()
    return lastInventoryLoadOK
  }

  @ObservationIgnored private var lastInventoryLoadOK = false
  @ObservationIgnored private var lastLedgerLoadOK = false

  public func load() async {
    // Lượt tải chồng nhau: chỉ lượt bắt đầu sau cùng được áp (KOA-T19).
    loadGeneration += 1
    let mine = loadGeneration
    let source = self.source, wardrobe = self.wardrobe, uid = userId
    async let ledger = capture { try await source.ledger(userId: uid) }
    async let inv = capture { try await wardrobe.inventory(userId: uid) }
    let (l, i) = await (ledger, inv)
    guard !closed, mine == loadGeneration else { return }
    if case .success = i { lastInventoryLoadOK = true } else { lastInventoryLoadOK = false }
    if case .success = l { lastLedgerLoadOK = true } else { lastLedgerLoadOK = false }
    switch (l, i) {
    case (.success(let rows), .success(let items)):
      wallet = MascotWallet(rows: rows)
      inventory = items
      phase = .ready
    default:
      if case .success(let rows) = l, wallet != nil { wallet = MascotWallet(rows: rows) }
      if case .success(let items) = i, phase == .ready { inventory = items }
      if phase != .ready { phase = .failed }
    }
  }

  /// Mua: chặn cấp, chặn xu, một lượt một lúc; server định giá và kiểm lại. Món
  /// mới được mặc ngay nên các món xung đột tắt đi (lỗi bước này không làm hỏng
  /// lượt mua — như RN).
  public func buy(_ item: MascotShop.Item) async -> BuyOutcome {
    guard buying == nil, !closed else { return .busy }
    switch MascotShop.gate(item, rank: gains.rank, balance: balance) {
    case .locked(let need): return .locked(rank: need)
    case .poor: return .poor
    case .ok: break
    }
    buying = item.key
    defer { buying = nil }
    let left: Int
    do {
      // Cởi món cùng chỗ trong CÙNG giao dịch mua (KOA-T18) — trước đây là một lệnh sau,
      // lỗi thì nuốt, để lại hai món cùng chỗ đều đang mặc.
      left = try await wardrobe.buy(itemKey: item.key, unequip: MascotShop.conflictingKeys(item.key))
    } catch {
      guard !closed else { return .busy }
      let f = MascotRoomController.failure(error)
      // Lỗi nào cũng đọc lại tủ đồ: máy có thể đang cũ (đã có, hết xu, mua chồng ở máy khác).
      let hadIt = owned.contains(item.key)
      await load()
      // Server đã trừ xu mà câu trả lời rớt giữa đường (22/12): món vừa hiện trong tủ là đã mua được.
      // "Đã có từ trước" (mua ở máy khác) thì vẫn báo đúng như vậy.
      if f != .alreadyOwned, !hadIt, owned.contains(item.key) { return .bought }
      return .failed(f)
    }
    await load()
    if !closed { keepPurchase(item.key, balance: left) }
    return .bought
  }

  /// Records what the server has just confirmed when the read-back after a purchase is lost: the item is in the
  /// closet, it is on, its rivals are off, and this is the balance. Otherwise the shop would keep offering an item the
  /// person has already paid for.
  ///
  /// Mua xong mà lần đọc lại tủ đồ rớt mạng (22/12): ghi đúng điều server vừa xác nhận. Trước đây nút vẫn là "Mua" dù
  /// đã mua, kèm câu "Đang lưu dở".
  private func keepPurchase(_ key: String, balance: Int) {
    if !lastInventoryLoadOK, !owned.contains(key) {
      let off = Set(MascotShop.conflictingKeys(key))
      inventory = inventory.map { off.contains($0.itemKey) ? InventoryRow(itemKey: $0.itemKey, equipped: false) : $0 }
      inventory.append(InventoryRow(itemKey: key, equipped: true))
    }
    if !lastLedgerLoadOK, let wallet { self.wallet = wallet.with(balance: balance) }
  }

  /// Mặc / cởi một món đã có. Áp ngay trên máy (Koa thay đồ tức thì), gửi đặt
  /// tuyệt đối cả nhóm; hỏng thì trả lại như trước. Chỉ khi có mạng — native
  /// chưa có lớp Trạng thái (#165) để giữ ý chờ.
  public func setWorn(_ key: String, on: Bool) async -> WearOutcome {
    let group = MascotShop.wearGroup(key)
    guard !wearing.contains(group), !closed, owned.contains(key) else { return .busy }
    let members = [key] + MascotShop.conflictingKeys(key)
    let value: String? = on ? key : nil
    let before = inventory
    inventory = inventory.map { r in
      members.contains(r.itemKey) ? InventoryRow(itemKey: r.itemKey, equipped: r.itemKey == value) : r
    }
    wearing.insert(group)
    defer { wearing.remove(group) }
    do {
      let found = try await wardrobe.setWorn(userId: userId, on: value, off: members.filter { $0 != value })
      guard !closed else { return .busy }
      if !found {
        await load()
        return .gone
      }
      return .done
    } catch {
      guard !closed else { return .busy }
      // Hỏng: đọc lại sự thật từ server (KOA-T19) — trả về `before` có thể đè dữ liệu mới
      // hơn. Đọc lại cũng hỏng (mất mạng): không giữ thay đổi chưa lưu như thể đã lưu —
      // trả về như trước để lựa chọn còn thử lại được (Devin #967).
      if await !reload() { inventory = before }
      return .failed(MascotRoomController.failure(error))
    }
  }

  /// Nhận thưởng một bộ đã đủ (`claim_quest_reward('set:<id>')`; trùng là
  /// không làm gì ở server).
  public func claim(_ c: MascotShop.Collection) async -> ClaimOutcome {
    guard !claiming, !closed else { return .busy }
    guard MascotShop.progress(c, owned: owned).complete, !isClaimed(c) else { return .notReady }
    claiming = true
    defer { claiming = false }
    do {
      let coins = try await economy.claimReward(refKey: c.refKey, reason: c.refKey)
      gate?.markClaimed(c.refKey)
      guard !closed else { return .busy }
      await load()
      // Bộ đã nhận ở máy khác: sau `load()` bộ hiện "đã nhận", không mừng (KOA-T01).
      return MascotRules.isDuplicateClaim(coins) ? .notReady : .claimed(coins: coins)
    } catch {
      guard !closed else { return .busy }
      return .failed(MascotRoomController.failure(error))
    }
  }
}

// MARK: - What the app sells (21/12/2026)

extension MascotShop {
  /// Outfits taken out of the shop on 21/12/2026. The shop sells training gear only (Kiệt): no costumes, no game loot,
  /// no street wear, nothing that hides Koa's face or body, and nothing held in the hand, because Koa's hands move and
  /// a held item cannot follow them believably. They stay in `items` (the RN golden) and in the server price table,
  /// but are not sold, not shown and have no drawing in the app scene, even if an old inventory still wears them.
  ///
  /// Món rút khỏi cửa hàng (Kiệt 21/12: "bỏ mấy món nào không thuộc fitness", "bỏ đồ cầm tay nhé, không hợp lý nếu tay
  /// Koa di chuyển").
  public static let retired: Set<String> = [
    "hand_bottle", "hand_dumbbell", "hand_towel", "hand_rope", "hand_trophy", "face_mask", "face_vr", "face_heart",
    "face_goggles", "face_shades", "head_witch", "head_santa", "head_khanxep", "top_ghost", "top_xmas", "top_aodai",
    "bottom_camo", "back_cape", "back_dragonwing", "back_backpack", "shoes_glow", "shoes_wing",
  ]

  private static func g(
    _ slot: String, _ id: String, _ rarity: Rarity, _ price: Int, _ vi: String, _ en: String, _ es: String,
    season: Bool = false
  ) -> Item {
    let category: Category = slot == "head" ? .head : slot == "back" || slot == "hand" ? .gear : .body
    return o(slot, id, category, rarity, price, vi, en, es, special: season)
  }

  /// Training gear drawn for this app only (premium wardrobe, mock approved 21/12/2026). Outside `items` because RN
  /// never had it. Prices match `shop_prices` (migration `koa_premium_wardrobe`); `native/tools/economy-authority.mjs`
  /// reads this block, so keep one `g("slot", "id", .rarity, price, …)` per line.
  ///
  /// Đồ tập vẽ riêng cho app. Đồ Tết vẫn là đồ tập (băng trán, áo thun, quần tập, giày tập), chỉ đổi màu và hoạ tiết.
  public static let gear: [Item] = [
    g("head", "runcap", .rare, 150, "Nón chạy bộ", "Running Cap", "Gorra de running"),
    g("head", "tet", .rare, 150, "Băng trán hoa mai", "Apricot Blossom Headband", "Cinta flor de albaricoque", season: true),
    g("top", "halfzip", .rare, 180, "Áo giữ nhiệt cổ khoá", "Half-Zip Thermal", "Térmica con cremallera"),
    g("top", "tet", .rare, 200, "Áo tập Tết", "Tet Training Tee", "Camiseta Tet", season: true),
    g("bottom", "squat", .rare, 160, "Quần squat", "Squat Shorts", "Short de sentadilla"),
    g("bottom", "split", .common, 120, "Quần chạy xẻ hông", "Split Running Shorts", "Short de running"),
    g("bottom", "tet", .rare, 160, "Quần tập Tết", "Tet Training Shorts", "Short Tet", season: true),
    g("shoes", "lifter", .epic, 350, "Giày cử tạ", "Lifting Shoes", "Zapatillas de halterofilia"),
    g("shoes", "slide", .common, 120, "Dép phục hồi", "Recovery Slides", "Chanclas de recuperación"),
    g("shoes", "trail", .rare, 250, "Giày chạy địa hình", "Trail Shoes", "Zapatillas de trail"),
    g("shoes", "tet", .rare, 220, "Giày tập Tết", "Tet Trainers", "Zapatillas Tet", season: true),
    g("hand", "wrap", .common, 90, "Băng cổ tay", "Wrist Wraps", "Muñequeras"),
  ]

  /// Names of older items that were redrawn as a specific piece of training gear. Keys and prices are unchanged.
  ///
  /// Tên theo hình mới của món cũ (khoá và giá giữ nguyên).
  static let renamed: [String: Text3] = [
    "head_band": Text3(vi: "Băng thấm mồ hôi", en: "Sweatband", es: "Cinta para el sudor"),
    "head_cap": Text3(vi: "Nón đội ngược", en: "Backwards Snapback", es: "Gorra hacia atrás"),
    "head_beanie": Text3(vi: "Nón len tập", en: "Training Beanie", es: "Gorro de entrenamiento"),
    "top_tank": Text3(vi: "Áo ba lỗ stringer", en: "Stringer Tank", es: "Camiseta stringer"),
    "top_tee": Text3(vi: "Áo thun tập", en: "Training Tee", es: "Camiseta de entrenamiento"),
    "top_hoodie": Text3(vi: "Hoodie dày", en: "Heavyweight Hoodie", es: "Sudadera gruesa"),
    "top_jersey": Text3(vi: "Áo singlet chạy bộ", en: "Running Singlet", es: "Singlet de running"),
    "bottom_short": Text3(vi: "Quần short tập", en: "Training Shorts", es: "Short de entrenamiento"),
    "bottom_jogger": Text3(vi: "Quần jogger bo gấu", en: "Cuffed Joggers", es: "Jogger con puño"),
    "bottom_legging": Text3(vi: "Quần bó giữ nhiệt", en: "Thermal Tights", es: "Mallas térmicas"),
    "shoes_sneaker": Text3(vi: "Giày tập đế phẳng", en: "Flat Trainers", es: "Zapatillas planas"),
    "shoes_runner": Text3(vi: "Giày đua đường dài", en: "Racing Shoes", es: "Zapatillas de competición"),
    "back_hydro": Text3(vi: "Áo khoác nước", en: "Hydration Vest", es: "Chaleco de hidratación"),
  ]

  /// Outfits and stages on sale: the RN items still sold (with their new names) and the app's own gear.
  public static let onSale: [Item] = items.filter { !retired.contains($0.key) }.map { named($0) } + gear

  static func named(_ it: Item) -> Item {
    guard let name = renamed[it.key] else { return it }
    return Item(
      key: it.key, kind: it.kind, slot: it.slot, koaId: it.koaId, category: it.category, special: it.special,
      rarity: it.rarity, price: it.price, collection: it.collection, unlockLevel: it.unlockLevel, name: name)
  }

  /// Slots that still have something on sale, in the order of the figure; the wardrobe hides the others.
  ///
  /// Ô còn đồ bán (ô "Mặt" trống sau khi rút kính thì không hiện nữa).
  public static let liveSlots: [KoaFlags.Slot] = KoaFlags.Slot.allCases.filter { s in
    onSale.contains { $0.slot == s.rawValue }
  }

  /// The six sets of the premium wardrobe. `gym`, `runner` and `tet` keep their old claim keys and rewards
  /// (`reward_prices`); `base`, `recover` and `winter` come with migration `koa_premium_wardrobe`.
  ///
  /// Sáu bộ (mock Kiệt duyệt 21/12). Mỗi món thuộc đúng một bộ, vẫn phối chéo được.
  public static let liveCollections: [Collection] = [
    Collection(
      id: "base", name: Text3(vi: "Bộ Nền tảng", en: "Foundation Set", es: "Conjunto Base"),
      itemKeys: ["head_cap", "top_tee", "bottom_short", "shoes_sneaker"], rewardCoins: 80, rewardXp: 40),
    Collection(
      id: "gym", name: Text3(vi: "Bộ Sức mạnh", en: "Strength Set", es: "Conjunto Fuerza"),
      itemKeys: ["head_band", "top_tank", "hand_wrap", "bottom_squat", "shoes_lifter"], rewardCoins: 120, rewardXp: 60),
    Collection(
      id: "runner", name: Text3(vi: "Bộ Đường chạy", en: "Road Set", es: "Conjunto Asfalto"),
      itemKeys: ["head_runcap", "top_jersey", "bottom_split", "shoes_runner", "back_hydro"], rewardCoins: 180,
      rewardXp: 90),
    Collection(
      id: "recover", name: Text3(vi: "Bộ Hồi phục", en: "Recovery Set", es: "Conjunto Recuperación"),
      itemKeys: ["head_phones", "top_hoodie", "bottom_jogger", "shoes_slide"], rewardCoins: 120, rewardXp: 60),
    Collection(
      id: "winter", name: Text3(vi: "Bộ Mùa đông", en: "Winter Set", es: "Conjunto Invierno"),
      itemKeys: ["head_beanie", "top_halfzip", "bottom_legging", "shoes_trail"], rewardCoins: 120, rewardXp: 60),
    Collection(
      id: "tet", name: Text3(vi: "Bộ Tết", en: "Tet Set", es: "Conjunto Tet"),
      itemKeys: ["head_tet", "top_tet", "bottom_tet", "shoes_tet"], rewardCoins: 120, rewardXp: 60),
  ]
}
