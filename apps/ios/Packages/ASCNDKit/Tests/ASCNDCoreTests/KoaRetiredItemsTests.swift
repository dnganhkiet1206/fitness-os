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

  @Test func handItemsShowOnlyInTheirMoment() {
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .idle)[.hand] == nil)
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .breather)[.hand] == "bottle")
    #expect(KoaEmotion.worn(["hand_trophy"], emotion: .breather)[.hand] == nil)
    #expect(KoaEmotion.worn(["hand_trophy"], emotion: .victory)[.hand] == "trophy")
    // a raised-arm gesture would leave the item at the hip
    #expect(KoaEmotion.worn(["hand_trophy"], emotion: .victory, gesture: true)[.hand] == nil)
    // the wardrobe preview always shows it
    #expect(KoaEmotion.worn(["hand_bottle"], emotion: .idle, dress: true)[.hand] == "bottle")
  }
}
