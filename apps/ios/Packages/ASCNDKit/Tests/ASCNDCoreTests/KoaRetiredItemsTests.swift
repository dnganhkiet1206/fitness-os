import Testing

@testable import ASCNDCore

/// Retired outfits and hand items used only in their moment (Kiệt 21/12/2026).
struct KoaRetiredItemsTests {
  @Test func retiredItemsAreNotSoldButStayInTheGolden() {
    for key in MascotShop.retired {
      #expect(MascotShop.item(key) != nil, "\(key) still known (golden + old inventories)")
      #expect(!MascotShop.onSale.contains { $0.key == key }, "\(key) not on sale")
    }
    #expect(MascotShop.onSale.count == MascotShop.items.count - MascotShop.retired.count)
  }

  @Test func setsLoseRetiredItemsAndHalloweenIsGone() {
    let live = MascotShop.liveCollections
    #expect(!live.contains { $0.id == "halloween" })
    let gym = live.first { $0.id == "gym" }
    #expect(gym?.itemKeys == ["head_band", "top_tank", "bottom_short", "shoes_sneaker"])
    #expect(gym?.refKey == "set:gym")
    for c in live { #expect(c.itemKeys.allSatisfy { !MascotShop.retired.contains($0) }) }
  }

  @Test func retiredItemsAreNeverDrawnEvenIfEquipped() {
    let w = KoaEmotion.worn(["face_vr", "top_ghost", "head_cap"], emotion: .idle)
    #expect(w == [.head: "cap"])
  }

  /// 21/12, lượt hai và ba: đồ lễ hội, đồ kiểu game, đồ đi phố đã rút; chỉ còn đồ tập, ô trống không hiện.
  @Test func onlyTrainingGearIsLeftAndEmptySlotsAreHidden() {
    #expect(
      Set(MascotShop.onSale.filter { $0.kind == .outfit }.map(\.key)) == [
        "head_band", "head_cap", "head_phones", "top_tank", "top_tee", "top_hoodie", "bottom_short", "bottom_jogger",
        "shoes_sneaker", "shoes_runner", "back_hydro", "hand_bottle",
      ])
    #expect(MascotShop.liveSlots == KoaFlags.Slot.allCases.filter { $0 != .face })
    let live = Set(MascotShop.liveCollections.map(\.id))
    #expect(live == ["gym", "runner"])
  }

  /// Đi ngủ chỉ giữ áo và quần; lúc còn đi ra giường thì đủ đồ.
  @Test func koaSleepsWithoutHatShoesOrBag() {
    let gear = ["head_cap", "top_tee", "bottom_short", "shoes_runner", "back_hydro"]
    #expect(KoaEmotion.worn(gear, emotion: .sleep) == [.top: "tee", .bottom: "short"])
    #expect(KoaEmotion.worn(gear, emotion: .sleep, awake: true).count == 5)
    #expect(KoaEmotion.worn(gear, emotion: .drowsy).count == 5)
  }

  @Test func handItemsShowOnlyInTheirMoment() {
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .idle)[.hand] == nil)
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .breather)[.hand] == "bottle")
    // a raised-arm gesture would leave the item at the hip
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .breather, gesture: true)[.hand] == nil)
    // the wardrobe preview always shows it
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .idle, dress: true)[.hand] == "bottle")
  }
}
