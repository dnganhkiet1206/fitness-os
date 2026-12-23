import Testing

@testable import ASCNDCore

@Suite("Koa's closet on the phone")
struct KoaClosetTests {
  struct Dice: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
      s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return s ^ (s >> 29)
    }
  }

  @Test func goalCountsDownThenGoesAwayWhenOwned() throws {
    let closet = KoaCloset(goal: "back_hydro")
    let g = try #require(closet.progress(balance: 45, owned: []))
    #expect(g.left == 135)
    #expect(g.fraction == 0.25)
    #expect(!g.reached)
    #expect(try #require(closet.progress(balance: 500, owned: [])).reached)
    #expect(closet.progress(balance: 500, owned: ["back_hydro"]) == nil)
    #expect(KoaCloset(goal: "khong_co").progress(balance: 5, owned: []) == nil)
  }

  @Test func outfitsKeepClothesOnlyAndMoveToTheFront() {
    var c = KoaCloset()
    var kept = c.keep(["stage_night", "decor_lamp_ring"])
    #expect(!kept)
    kept = c.keep(["top_tee", "head_cap", "stage_night"])
    #expect(kept)
    #expect(c.outfits == [["head_cap", "top_tee"]])
    c.keep(["top_tank"])
    c.keep(["head_cap", "top_tee"])
    #expect(c.outfits == [["head_cap", "top_tee"], ["top_tank"]])
    #expect(c.keeps(["top_tee", "head_cap"]))
    for it in MascotShop.onSale.filter({ $0.kind == .outfit }) { c.keep([it.key]) }
    #expect(c.outfits.count == KoaCloset.limit)
  }

  @Test func shuffleNeedsAChoiceForOnePart() throws {
    let tops = MascotShop.onSale.filter { $0.kind == .outfit && $0.slot == "top" }.map(\.key)
    let bottom = try #require(MascotShop.onSale.first { $0.kind == .outfit && $0.slot == "bottom" }?.key)
    try #require(tops.count > 1)
    #expect(!KoaCloset.canShuffle(owned: []))
    #expect(!KoaCloset.canShuffle(owned: [tops[0], bottom]))
    #expect(KoaCloset.canShuffle(owned: [tops[0], tops[1], bottom]))
  }

  @Test func shuffleUsesOwnedPiecesAndChangesSomething() throws {
    let owned: Set<String> = ["head_cap", "top_tee", "top_tank", "bottom_short", "decor_lamp_ring"]
    var rng = Dice(s: 7)
    var seen: Set<[String]> = []
    for _ in 0..<40 {
      let got = KoaCloset.shuffle(owned: owned, wearing: ["top_tee", "bottom_short"], using: &rng)
      let pick = try #require(got)
      #expect(Set(pick).isSubset(of: owned))
      #expect(pick != ["top_tee", "bottom_short"])
      #expect(pick.contains("bottom_short"))
      #expect(Set(pick.map(MascotShop.wearGroup)).count == pick.count)
      seen.insert(pick)
    }
    #expect(seen.count > 1)
    let same = KoaCloset.shuffle(owned: ["top_tee"], wearing: ["top_tee"], using: &rng)
    #expect(same == nil)
    let none = KoaCloset.shuffle(owned: [], wearing: [], using: &rng)
    #expect(none == nil)
  }

  /// Every piece on sale has a visible box to centre in its tile, and it is not the whole figure.
  @Test func everyPieceHasABoxToCentre() throws {
    for it in MascotShop.onSale where it.kind == .outfit {
      var o = KoaRender.Options()
      o.itemsOnly = true
      o.live = false
      o.worn = KoaEmotion.worn([it.key])
      let r = try #require(KoaPaint.extent(KoaPaint.plan(KoaRender.figure(o))), "\(it.key)")
      #expect(r.width > 10 && r.height > 8, "\(it.key) \(r)")
      // hai băng cổ tay ở hai bên người
      #expect(r.width * r.height < 240 * 300 * 0.6 || it.slot == "hand", "\(it.key) \(r)")
    }
    #expect(KoaPaint.extent([]) == nil)
  }
}
