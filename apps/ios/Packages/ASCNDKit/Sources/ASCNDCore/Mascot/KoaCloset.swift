import Foundation

/// What a person keeps about Koa's wardrobe on this phone: the piece they are saving coins for, and the outfits they
/// put together. Nothing here changes the wallet or the inventory; those stay on the server.
///
/// Phần tủ đồ giữ trên máy (23/12): món đang để dành xu, và các bộ tự phối. Mua / mặc vẫn do server quyết.
public struct KoaCloset: Sendable, Hashable, Codable {
  /// `MascotShop.Item.key` of the piece being saved for.
  public var goal: String?
  /// Outfits the person saved, newest first. Each one is a list of item keys, at most one per slot.
  public var outfits: [[String]] = []
  /// What the person put in each bought backdrop: backdrop, then wear group, then item key. Optional so that closets saved
  /// before backdrops existed still decode.
  ///
  /// Đồ tự chọn cho từng bối cảnh (`RoomScene.dressed`); giữ trên máy, không đụng tới cách bày phòng thành phố trên server.
  public var rooms: [String: [String: String]]?

  /// Số bộ giữ được; bộ thứ mười đẩy bộ cũ nhất ra.
  public static let limit = 9

  public init(goal: String? = nil, outfits: [[String]] = []) {
    self.goal = goal
    self.outfits = outfits
  }

  /// Progress towards the goal. `nil` when there is no goal, it is no longer sold, or it is already owned.
  public struct Goal: Sendable, Hashable {
    public let item: MascotShop.Item
    public let have: Int
    public var left: Int { max(0, item.price - have) }
    public var reached: Bool { left == 0 }
    public var fraction: Double { item.price == 0 ? 1 : min(1, Double(max(0, have)) / Double(item.price)) }
  }

  public func progress(balance: Int, owned: Set<String>) -> Goal? {
    guard let goal, !owned.contains(goal), let item = MascotShop.item(goal), !MascotShop.retired.contains(goal) else { return nil }
    return Goal(item: item, have: balance)
  }

  /// Keeps an outfit (clothes only, in catalogue order). Saving the same outfit again moves it to the front.
  /// Returns `false` when there is nothing to keep.
  @discardableResult
  public mutating func keep(_ keys: [String]) -> Bool {
    let outfit = Self.clothes(keys)
    guard !outfit.isEmpty else { return false }
    outfits.removeAll { $0 == outfit }
    outfits.insert(outfit, at: 0)
    if outfits.count > Self.limit { outfits.removeLast(outfits.count - Self.limit) }
    return true
  }

  public func keeps(_ keys: [String]) -> Bool { outfits.contains(Self.clothes(keys)) }

  /// Clothes only, one per slot (the last one wins, as on Koa), in the order of the slots.
  public static func clothes(_ keys: [String]) -> [String] {
    var on: [String: String] = [:]
    for key in keys where MascotShop.item(key)?.kind == .outfit { on[MascotShop.wearGroup(key)] = key }
    return KoaFlags.Slot.allCases.compactMap { on["outfit:\($0.rawValue)"] }
  }

  /// Shuffling needs a real choice: at least two owned pieces for one part of the body. With one piece per part the only
  /// "new" outfit is the same one with something taken off, which reads as a bug.
  ///
  /// Có ít nhất một chỗ trên người được chọn giữa hai món thì mới có gì để phối.
  public static func canShuffle(owned: Set<String>) -> Bool {
    let slots = MascotShop.onSale.filter { $0.kind == .outfit && owned.contains($0.key) }.compactMap(\.slot)
    return Set(slots).count < slots.count
  }

  /// A random outfit from the pieces a person owns: always dressed top and bottom when possible, extras (head, face,
  /// back, hands) sometimes left off. Never returns the outfit Koa already wears if another one exists.
  ///
  /// Phối ngẫu nhiên từ đồ đã có. `nil` khi không có bộ nào khác bộ đang mặc.
  public static func shuffle(owned: Set<String>, wearing: [String], using rng: inout some RandomNumberGenerator) -> [String]? {
    let bySlot = KoaFlags.Slot.allCases.map { slot in
      (slot, MascotShop.onSale.filter { $0.kind == .outfit && $0.slot == slot.rawValue && owned.contains($0.key) }.map(\.key))
    }.filter { !$0.1.isEmpty }
    let now = clothes(wearing)
    for _ in 0..<24 {
      var pick: [String] = []
      for (slot, keys) in bySlot {
        let always = slot == .top || slot == .bottom || slot == .shoes
        if !always, Int.random(in: 0..<3, using: &rng) == 0 { continue }
        if let key = keys.randomElement(using: &rng) { pick.append(key) }
      }
      if !pick.isEmpty, clothes(pick) != now { return clothes(pick) }
    }
    return nil
  }
}
