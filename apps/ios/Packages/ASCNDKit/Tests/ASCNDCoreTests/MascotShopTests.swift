@testable import ASCNDCore
import Foundation
import Testing

/// Cửa hàng Koa = `lib/mascot-room.ts` + phần lọc / chặn của `shop.tsx` @ fac9ac2
/// (`Fixtures/shop-golden.json`, `gen-shop.mjs` chạy chính mã RN biên dịch).
struct MascotShopGoldenTests {
  static func root() throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: "shop-golden", withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
  }

  static func array(_ v: JSONValue?) -> [JSONValue] {
    if case .array(let a)? = v { return a }
    return []
  }

  static func strings(_ v: JSONValue?) -> [String] { array(v).compactMap(\.stringValue) }

  static func int(_ v: JSONValue?) -> Int? {
    if case .number(let n)? = v { return Int(n) }
    return nil
  }

  static func check(_ it: MascotShop.Item, _ w: JSONValue) {
    #expect(it.key == w["key"]?.stringValue)
    #expect(it.kind.rawValue == w["type"]?.stringValue)
    #expect(it.slot == w["slot"]?.stringValue, "\(it.key)")
    #expect(it.koaId == w["koaId"]?.stringValue)
    #expect(it.category?.rawValue == w["category"]?.stringValue)
    #expect(it.special == (w["special"] == .bool(true)), "\(it.key)")
    #expect(it.rarity.rawValue == w["rarity"]?.stringValue)
    #expect(it.price == int(w["price"]), "\(it.key)")
    #expect(it.collection == w["collection"]?.stringValue, "\(it.key)")
    #expect(it.unlockLevel == int(w["unlockLevel"]), "\(it.key)")
    #expect(it.name.vi == w["name"]?["vi"]?.stringValue)
    #expect(it.name.en == w["name"]?["en"]?.stringValue)
    #expect(it.name.es == w["name"]?["es"]?.stringValue, "\(it.key)")
  }

  @Test func catalogIsRNs() throws {
    let g = try Self.root()
    let items = Self.array(g["items"])
    #expect(MascotShop.items.count == items.count)
    #expect(items.count == 39)
    for (it, w) in zip(MascotShop.items, items) { Self.check(it, w) }
    // RN có một món tiêu hao ("Bảo hiểm chuỗi"); server ngừng bán (AUD-14), app gỡ khỏi danh mục (KOA-T56, Kiệt 21/11).
    #expect(Self.array(g["consumables"]).count == 1)
    #expect(MascotShop.consumables.isEmpty)
    for r in MascotShop.Rarity.allCases {
      let w = g["rarity"]?[r.rawValue]
      #expect(Self.int(w?["order"]) == r.order)
      #expect(r.name.vi == w?["name"]?["vi"]?.stringValue)
      #expect(r.name.en == w?["name"]?["en"]?.stringValue)
      #expect(r.name.es == w?["name"]?["es"]?.stringValue)
    }
    let cats = Self.array(g["categories"])
    #expect(MascotShop.Category.allCases.map(\.rawValue) == cats.compactMap { $0["id"]?.stringValue })
    for (c, w) in zip(MascotShop.Category.allCases, cats) {
      #expect(c.name.vi == w["name"]?["vi"]?.stringValue)
      #expect(c.name.es == w["name"]?["es"]?.stringValue)
    }
    let sets = Self.array(g["collections"])
    #expect(MascotShop.collections.count == sets.count)
    for (c, w) in zip(MascotShop.collections, sets) {
      #expect(c.id == w["id"]?.stringValue)
      #expect(c.itemKeys == Self.strings(w["itemKeys"]))
      #expect(c.rewardCoins == Self.int(w["rewardCoins"]))
      #expect(c.rewardXp == Self.int(w["rewardXp"]))
      #expect(MascotRules.xpForRefKey(c.refKey) == c.rewardXp)  // XP của sổ khớp catalog
      #expect(c.name.en == w["name"]?["en"]?.stringValue)
    }
  }

  @Test func conflictsAndWearGroupsAreRNs() throws {
    let g = try Self.root()
    guard case .object(let conflicts)? = g["conflicts"], case .object(let groups)? = g["groups"] else {
      Issue.record("thiếu conflicts / groups")
      return
    }
    #expect(conflicts.count == 41)
    for (key, want) in conflicts {
      // đồ tập vẽ riêng cho app (21/12) không có ở RN: cùng ô thì cũng phải cởi, kiểm ở `KoaRetiredItemsTests`
      // hai bục của đồ phòng nay cùng nhóm sân khấu (23/12), RN không có: kiểm ở `KoaPlatformTests`
      let gear = Set((MascotShop.gear + MascotShop.decor).map(\.key))
      #expect(MascotShop.conflictingKeys(key).filter { !gear.contains($0) } == Self.strings(want), "\(key)")
      #expect(MascotShop.wearGroup(key) == groups[key]?.stringValue, "\(key)")
    }
  }

  @Test func gridsGatesStagesAndSetsAreRNs() throws {
    let states = Self.array(try Self.root()["states"])
    #expect(states.count == 120)
    var locked = 0
    for s in states {
      let owned = Set(Self.strings(s["owned"]))
      let equipped = Set(Self.strings(s["equipped"]))
      #expect(MascotShop.activeStageKey(equipped) == s["activeStage"]?.stringValue)
      #expect(MascotRules.level(xp: Self.int(s["xp"]) ?? -1) == Self.int(s["level"]))
      guard case .object(let grids)? = s["grids"] else { continue }
      #expect(grids.count == 1 + 6 + 6)
      for (k, want) in grids {
        let parts = k.split(separator: "/").map(String.init)
        let tab = try #require(MascotShop.Tab(rawValue: parts[0]))
        let cat = parts[1] == "all" ? nil : MascotShop.Category(rawValue: parts[1])
        #expect(MascotShop.grid(tab, category: cat, owned: owned).map(\.key) == Self.strings(want), "\(k)")
      }
      for (c, w) in zip(MascotShop.collections, Self.array(s["collections"])) {
        let p = MascotShop.progress(c, owned: owned)
        #expect(p.have == Self.int(w["have"]))
        #expect(p.total == Self.int(w["total"]))
        #expect(p.complete == (w["complete"] == .bool(true)))
      }
      // GĐ2 (Kiệt 21/10): khoá theo HẠNG Gains, không theo cấp XP như RN — golden của
      // RN chỉ còn đối chiếu phần "đủ xu"; món RN khoá theo cấp thì ở đây theo hạng.
      let balance = Self.int(s["balance"]) ?? 0
      for it in MascotShop.items {
        let want = s["gates"]?[it.key]?.stringValue
        switch MascotShop.gate(it, rank: 0, balance: balance) {
        case .ok: #expect(it.unlockRank == nil && want == "ok", "\(it.key)")
        case .poor: #expect(it.unlockRank == nil && want == "poor", "\(it.key)")
        case .locked(let need):
          locked += 1
          #expect(need == it.unlockRank, "\(it.key)")
          #expect(it.unlockLevel != nil, "chỉ những món RN khoá mới khoá theo hạng")
        }
      }
    }
    #expect(locked > 0)
  }
}

// MARK: - Sổ cửa hàng

@MainActor
struct MascotShopBookTests {
  final class Source: MascotSource, @unchecked Sendable {
    var entries: [LedgerRow] = []
    var fail = false
    func ledger(userId: String) async throws -> [LedgerRow] {
      if fail { throw MascotFailure.offline }
      return entries
    }
    func loggedDates(userId: String, limit: Int) async throws -> [LocalDate] { [] }
    func freezes(userId: String) async throws -> [FreezeRow] { [] }
    func awardCount(userId: String) async throws -> Int { 0 }
    func dailySignals(userId: String, date: LocalDate) async throws -> DailySignals {
      throw MascotFailure.offline
    }
  }

  /// Server giả: định giá theo catalog, chặn mua trùng, trừ xu vào sổ của `Source`.
  final class Wardrobe: MascotWardrobe, @unchecked Sendable {
    let source: Source
    var rows: [InventoryRow] = []
    var buyError: MascotFailure?
    var wearError: MascotFailure?
    var buys = 0
    var gate: CheckedContinuation<Void, Never>?
    var holdBuy = false
    /// Giao dịch đã xong ở server, câu trả lời không về tới máy.
    var losesReply = false
    /// Mua xong thì rớt mạng: mọi lần đọc sau đó đều hỏng.
    var failsAfterBuy = false
    init(_ s: Source) { source = s }

    func inventory(userId: String) async throws -> [InventoryRow] {
      if source.fail { throw MascotFailure.offline }
      return rows
    }

    /// Món cùng chỗ đã cởi trong lượt mua gần nhất (KOA-T18).
    var unequipped: [String] = []
    func buy(itemKey: String, unequip: [String]) async throws -> Int {
      buys += 1
      if holdBuy { await withCheckedContinuation { gate = $0 } }
      if let buyError { throw buyError }
      guard let it = MascotShop.item(itemKey) else { throw MascotFailure.unknownItem }
      if rows.contains(where: { $0.itemKey == itemKey }) { throw MascotFailure.alreadyOwned }
      let balance = source.entries.reduce(0) { $0 + $1.amount }
      if balance < it.price { throw MascotFailure.insufficientCoins }
      source.entries.append(LedgerRow(amount: -it.price, refKey: "buy:\(itemKey)"))
      rows = rows.map { unequip.contains($0.itemKey) ? InventoryRow(itemKey: $0.itemKey, equipped: false) : $0 }
      rows.append(InventoryRow(itemKey: itemKey, equipped: true))
      unequipped = unequip
      if losesReply { throw MascotFailure.offline }
      if failsAfterBuy { source.fail = true }
      return balance - it.price
    }

    func setWorn(userId: String, on: String?, off: [String]) async throws -> Bool {
      if let wearError { throw wearError }
      let found = on.map { k in rows.contains { $0.itemKey == k } } ?? true
      rows = rows.map { r in
        if r.itemKey == on { return InventoryRow(itemKey: r.itemKey, equipped: true) }
        if off.contains(r.itemKey) { return InventoryRow(itemKey: r.itemKey, equipped: false) }
        return r
      }
      return found
    }
  }

  final class Economy: MascotEconomy, @unchecked Sendable {
    let source: Source
    var claims: [String] = []
    var error: MascotFailure?
    /// Server trả 0 = bộ đã nhận ở máy khác (KOA-T01).
    var duplicate = false
    init(_ s: Source) { source = s }
    func claimReward(refKey: String, reason: String) async throws -> Int {
      if let error { throw error }
      claims.append(refKey)
      if duplicate { return 0 }
      let amount = MascotShop.liveCollections.first { $0.refKey == refKey }?.rewardCoins ?? 0
      source.entries.append(LedgerRow(amount: amount, refKey: refKey))
      return amount
    }
  }

  static func make(coins: Int, xp: Int = 0) -> (MascotShopBook, Source, Wardrobe, Economy) {
    let s = Source()
    s.entries = [LedgerRow(amount: coins, refKey: "seed")]
    // XP theo khoá thật: mỗi `w:<n>` = thưởng tuần.
    for n in 0..<(xp / MascotRules.weeklyBonusXp) { s.entries.append(LedgerRow(amount: 0, refKey: "w:\(n)")) }
    let w = Wardrobe(s)
    let e = Economy(s)
    return (MascotShopBook(userId: "u", source: s, wardrobe: w, economy: e), s, w, e)
  }

  @Test func buyingDebitsWearsAndSwitchesOffTheSlotRival() async {
    let (book, _, w, _) = Self.make(coins: 300)
    w.rows = [InventoryRow(itemKey: "head_band", equipped: true)]
    await book.load()
    #expect(book.balance == 300)
    let cap = MascotShop.item("head_cap")!
    #expect(await book.buy(cap) == .bought)
    #expect(book.balance == 200)
    #expect(book.equipped == ["head_cap"])  // băng đô cùng ô bị tắt
    #expect(book.owned == ["head_band", "head_cap"])
  }

  @Test func refusesBeforeCallingWhenPoorOrLocked() async {
    let (book, _, w, _) = Self.make(coins: 50)
    await book.load()
    #expect(await book.buy(MascotShop.item("head_cap")!) == .poor)
    let (rich, _, w2, _) = Self.make(coins: 5000)
    await rich.load()
    #expect(rich.gains.rank == 0)
    #expect(await rich.buy(MascotShop.item("shoes_wing")!) == .locked(rank: 3), "GĐ2: khoá theo hạng Swole")
    #expect(w.buys == 0)
    #expect(w2.buys == 0)
  }

  @Test func serverRefusalsSurfaceAndAlreadyOwnedRefreshes() async {
    let (book, s, w, _) = Self.make(coins: 300)
    await book.load()
    // Máy khác vừa mua: tủ đồ máy này cũ.
    w.rows = [InventoryRow(itemKey: "head_cap", equipped: true)]
    #expect(await book.buy(MascotShop.item("head_cap")!) == .failed(.alreadyOwned))
    #expect(book.owned == ["head_cap"])
    // Mất mạng: không treo, không trừ.
    w.buyError = .offline
    #expect(await book.buy(MascotShop.item("face_shades")!) == .failed(.offline))
    #expect(book.buying == nil)
    #expect(s.entries.count == 1)
  }

  /// Xu đã trừ, món đã vào tủ, chỉ câu trả lời rớt mạng: là mua được, không báo hỏng.
  @Test func aPurchaseWhoseReplyIsLostStillCountsAsBought() async {
    let (book, _, w, _) = Self.make(coins: 300)
    await book.load()
    w.losesReply = true
    #expect(await book.buy(MascotShop.item("head_cap")!) == .bought)
    #expect(book.balance == 200 && book.equipped == ["head_cap"] && w.buys == 1)
  }

  /// Mua xong nhưng lần đọc lại ngay sau đó rớt mạng: tủ đồ và số xu theo lời server, không mời mua lại món đã trả tiền.
  @Test func aPurchaseWhoseReadBackIsLostIsKept() async {
    let (book, s, w, _) = Self.make(coins: 300)
    w.rows = [InventoryRow(itemKey: "head_band", equipped: true)]
    await book.load()
    w.failsAfterBuy = true
    #expect(await book.buy(MascotShop.item("head_cap")!) == .bought)
    #expect(book.owned == ["head_band", "head_cap"] && book.equipped == ["head_cap"])
    #expect(book.balance == 200)
    // Có mạng lại: số của server thay số tạm, không thành hai món.
    s.fail = false
    await book.load()
    #expect(book.inventory.count == 2 && book.equipped == ["head_cap"] && book.balance == 200)
    #expect(await book.setWorn("head_cap", on: false) == .done)
  }

  @Test func aSecondBuyWhileOneIsInFlightIsRefused() async {
    let (book, _, w, _) = Self.make(coins: 1000)
    await book.load()
    w.holdBuy = true
    let first = Task { await book.buy(MascotShop.item("head_cap")!) }
    while w.gate == nil { await Task.yield() }
    #expect(book.buying == "head_cap")
    #expect(await book.buy(MascotShop.item("face_shades")!) == .busy)
    w.holdBuy = false
    w.gate?.resume()
    #expect(await first.value == .bought)
    #expect(w.buys == 1)
  }

  @Test func wearingIsAbsoluteAndRevertsWhenOffline() async {
    let (book, _, w, _) = Self.make(coins: 0)
    w.rows = [
      InventoryRow(itemKey: "head_band", equipped: true), InventoryRow(itemKey: "head_cap", equipped: false),
      InventoryRow(itemKey: "stage_night", equipped: true), InventoryRow(itemKey: "stage_sunset", equipped: true),
    ]
    await book.load()
    #expect(MascotShop.activeStageKey(book.equipped) == "stage_sunset")  // hai sân khấu từ bản cũ
    #expect(await book.setWorn("stage_night", on: true) == .done)
    #expect(MascotShop.activeStageKey(book.equipped) == "stage_night")
    #expect(w.rows.filter(\.equipped).map(\.itemKey).sorted() == ["head_band", "stage_night"])
    w.wearError = .offline
    #expect(await book.setWorn("head_cap", on: true) == .failed(.offline))
    #expect(book.equipped.contains("head_band"))  // trả lại như trước
    #expect(!book.equipped.contains("head_cap"))
    w.wearError = nil
    #expect(await book.setWorn("head_band", on: false) == .done)
    #expect(!book.equipped.contains("head_band"))
    #expect(await book.setWorn("face_vr", on: true) == .busy)  // chưa có món
  }

  /// KOA-T18: mua cởi món cùng chỗ trong CÙNG lượt mua — mỗi chỗ đúng một món đang mặc.
  @Test func buyingWearsTheNewItemAndTakesOffTheSameSlotAtomically() async {
    let (book, _, w, _) = Self.make(coins: 1000)
    w.rows = [InventoryRow(itemKey: "head_band", equipped: true)]
    await book.load()
    let cap = MascotShop.item("head_cap")!
    #expect(await book.buy(cap) == .bought)
    #expect(w.unequipped.contains("head_band"))
    #expect(w.rows.filter { $0.itemKey.hasPrefix("head_") && $0.equipped }.map(\.itemKey) == ["head_cap"])
    #expect(book.equipped.contains("head_cap") && !book.equipped.contains("head_band"))
  }

  /// KOA-T19: mặc hỏng → đọc lại sự thật từ server, không trả về ảnh chụp cũ.
  @Test func aFailedWearReloadsServerTruth() async {
    let (book, _, w, _) = Self.make(coins: 0)
    w.rows = [InventoryRow(itemKey: "head_band", equipped: false), InventoryRow(itemKey: "head_cap", equipped: false)]
    await book.load()
    // Máy khác vừa mặc mũ lưỡi trai; lượt mặc băng đô ở máy này hỏng.
    w.rows = [InventoryRow(itemKey: "head_band", equipped: false), InventoryRow(itemKey: "head_cap", equipped: true)]
    w.wearError = .offline
    #expect(await book.setWorn("head_band", on: true) == .failed(.offline))
    #expect(book.equipped.contains("head_cap"), "đọc lại server: thấy món máy khác vừa mặc")
    #expect(!book.equipped.contains("head_band"))
  }

  /// Devin #967: mặc hỏng VÀ đọc lại cũng hỏng (mất mạng) → không giữ thay đổi chưa lưu.
  @Test func aFailedWearWhileOfflineRestoresTheChoice() async {
    let (book, s, w, _) = Self.make(coins: 0)
    w.rows = [InventoryRow(itemKey: "head_band", equipped: false)]
    await book.load()
    w.wearError = .offline
    s.fail = true
    #expect(await book.setWorn("head_band", on: true) == .failed(.offline))
    #expect(!book.equipped.contains("head_band"), "chưa lưu thì không hiện như đã mặc")
  }

  @Test func aCompletedSetPaysOnce() async {
    let (book, _, w, e) = Self.make(coins: 0)
    w.rows = ["head_tet", "top_tet", "bottom_tet"].map { InventoryRow(itemKey: $0, equipped: false) }
    await book.load()
    let set = MascotShop.liveCollections.first { $0.id == "tet" }!
    #expect(await book.claim(set) == .notReady)
    w.rows.append(InventoryRow(itemKey: "shoes_tet", equipped: false))
    await book.load()
    #expect(book.setsReady == 1)
    #expect(await book.claim(set) == .claimed(coins: 120))
    #expect(book.balance == 120)
    #expect(book.isClaimed(set))
    #expect(book.setsReady == 0)
    #expect(await book.claim(set) == .notReady)
    #expect(e.claims == ["set:tet"])
  }

  /// KOA-T01: bộ đã nhận ở máy khác mà sổ máy này chưa thấy → server trả 0 → không mừng.
  @Test func aSetPaidElsewhereIsNotCelebrated() async {
    let (book, _, w, e) = Self.make(coins: 0)
    w.rows = ["head_tet", "top_tet", "bottom_tet", "shoes_tet"].map { InventoryRow(itemKey: $0, equipped: false) }
    await book.load()
    let set = MascotShop.liveCollections.first { $0.id == "tet" }!
    e.duplicate = true
    #expect(await book.claim(set) == .notReady)
    #expect(e.claims == ["set:tet"])
  }

  @Test func firstReadFailingIsAnErrorReloadKeepsNumbers() async {
    let (book, s, _, _) = Self.make(coins: 100)
    s.fail = true
    await book.load()
    #expect(book.phase == .failed)
    s.fail = false
    await book.load()
    #expect(book.phase == .ready)
    s.fail = true
    await book.load()
    #expect(book.phase == .ready)
    #expect(book.balance == 100)
  }

  /// GĐ2 (Kiệt duyệt 21/10): Cúp vàng → Lifter, Giày có cánh → Swole, Cánh Rồng → Beast;
  /// đủ hạng thì mở, dù cấp XP bao nhiêu.
  @Test func unlockFollowsGainsRank() {
    let ranks = MascotShop.items.compactMap { it in it.unlockRank.map { (it.key, $0) } }
    #expect(Dictionary(uniqueKeysWithValues: ranks) == ["hand_trophy": 2, "shoes_wing": 3, "back_dragonwing": 4])
    let wing = MascotShop.item("shoes_wing")!
    #expect(MascotShop.gate(wing, rank: 2, balance: 5000) == .locked(rank: 3))
    #expect(MascotShop.gate(wing, rank: 3, balance: 5000) == .ok)
    #expect(MascotShop.gate(wing, rank: 5, balance: 0) == .poor)
  }
}
