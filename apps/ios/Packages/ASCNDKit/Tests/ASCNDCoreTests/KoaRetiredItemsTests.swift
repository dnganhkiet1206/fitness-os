import Testing

@testable import ASCNDCore

/// What the wardrobe sells after the 21/12/2026 clean-up: training gear only, six sets, nothing held in the hand.
struct KoaRetiredItemsTests {
  @Test func retiredItemsAreNotSoldButStayInTheGolden() {
    for key in MascotShop.retired {
      #expect(MascotShop.item(key) != nil, "\(key) still known (golden + old inventories)")
      #expect(!MascotShop.onSale.contains { $0.key == key }, "\(key) not on sale")
    }
    #expect(MascotShop.onSale.count == MascotShop.items.count - MascotShop.retired.count + MascotShop.gear.count)
    #expect(Set(MascotShop.onSale.map(\.key)).count == MascotShop.onSale.count, "no duplicate key")
  }

  /// Sáu bộ phủ đúng toàn bộ trang phục đang bán, mỗi món thuộc một bộ, một bộ không có hai món cùng ô.
  @Test func sixSetsCoverTheWholeWardrobe() {
    let live = MascotShop.liveCollections
    #expect(live.map(\.id) == ["base", "gym", "runner", "recover", "winter", "tet"])
    let keys = live.flatMap(\.itemKeys)
    #expect(Set(keys).count == keys.count)
    #expect(Set(keys) == Set(MascotShop.onSale.filter { $0.kind == .outfit }.map(\.key)))
    for c in live {
      let slots = c.itemKeys.compactMap { MascotShop.item($0)?.slot }
      #expect(Set(slots).count == c.itemKeys.count, "\(c.id): one item per slot")
      #expect(Set(slots).isSuperset(of: ["head", "top", "bottom", "shoes"]), "\(c.id): a full outfit")
      #expect(MascotRules.xpForRefKey(c.refKey) == c.rewardXp, "\(c.id)")
    }
  }

  /// Bộ đã nhận thưởng ở bản cũ (`set:gym`…) vẫn là đã nhận: khoá và thưởng không đổi.
  @Test func oldSetsKeepTheirClaimKeyAndReward() {
    for old in MascotShop.collections where ["gym", "runner", "tet"].contains(old.id) {
      let now = MascotShop.liveCollections.first { $0.id == old.id }
      #expect(now?.refKey == old.refKey && now?.rewardCoins == old.rewardCoins && now?.rewardXp == old.rewardXp)
    }
  }

  @Test func redrawnItemsKeepKeyAndPriceButGetTheirNewName() {
    for (key, name) in MascotShop.renamed {
      let old = MascotShop.items.first { $0.key == key }, now = MascotShop.item(key)
      #expect(now?.name == name)
      #expect(now != nil && old?.price == now?.price && old?.slot == now?.slot && old?.rarity == now?.rarity)
      #expect(!MascotShop.retired.contains(key), "\(key)")
    }
  }

  @Test func newGearSharesItsSlotWithTheOldItems() {
    #expect(MascotShop.conflictingKeys("head_runcap").contains("head_cap"))
    #expect(MascotShop.conflictingKeys("head_cap").contains("head_runcap"))
    #expect(MascotShop.wearGroup("top_halfzip") == MascotShop.wearGroup("top_tee"))
    // không trang phục nào khoá theo hạng: một món khoá sẽ chặn luôn việc mua cả bộ đang thử
    #expect(MascotShop.onSale.filter { $0.kind == .outfit }.allSatisfy { $0.unlockRank == nil })
  }

  @Test func retiredItemsAreNeverDrawnEvenIfEquipped() {
    let w = KoaEmotion.worn(["face_vr", "top_ghost", "hand_bottle", "head_cap"], emotion: .idle)
    #expect(w == [.head: "cap"])
  }

  /// Ô trống ("Mặt") không hiện; ô `hand` chỉ còn băng cổ tay, là đồ đeo.
  @Test func nothingIsHeldInTheHand() {
    #expect(MascotShop.liveSlots == KoaFlags.Slot.allCases.filter { $0 != .face })
    #expect(MascotShop.onSale.filter { $0.slot == "hand" }.map(\.key) == ["hand_wrap"])
    for e in KoaEmotion.Emotion.allCases where e != .sleep {
      #expect(KoaEmotion.worn(["hand_wrap"], emotion: e)[.hand] == "wrap", "worn like a sleeve in every mood: \(e)")
    }
  }

  /// Đi ngủ chỉ giữ áo và quần; lúc còn đi ra giường thì đủ đồ.
  @Test func koaSleepsWithoutHatShoesOrBag() {
    let gear = ["head_cap", "top_tee", "bottom_short", "shoes_runner", "back_hydro", "hand_wrap"]
    #expect(KoaEmotion.worn(gear, emotion: .sleep) == [.top: "tee", .bottom: "short"])
    #expect(KoaEmotion.worn(gear, emotion: .sleep, awake: true).count == 6)
    #expect(KoaEmotion.worn(gear, emotion: .drowsy).count == 6)
  }
}
