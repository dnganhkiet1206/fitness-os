@testable import ASCNDCore
import Testing

/// Mỗi nơi một Koa (Kiệt 22/12).
struct KoaSpotTests {
  @Test func noTwoPlacesShareALook() {
    var seen: [KoaSpot.Look: KoaSpot] = [:]
    for s in KoaSpot.allCases {
      #expect(seen[s.look] == nil, "\(s) trùng \(String(describing: seen[s.look]))")
      seen[s.look] = s
    }
  }

  /// Cử chỉ chỉ vẽ ở tư thế đứng: ghép với tư thế khác thì tư thế ấy bị bỏ qua, hai nơi thành giống nhau.
  @Test func gesturesOnlyGoWithTheStandingPose() {
    for s in KoaSpot.allCases where s.look.gesture != nil { #expect(s.look.pose == .idle, "\(s)") }
  }

  @Test func noPlaceScoldsTheUser() {
    for s in KoaSpot.allCases {
      #expect(![KoaFlags.Expression.angry, .plead, .sad, .nope].contains(s.look.expression), "\(s)")
    }
  }

  @Test func layoutStaysForADayAndMovesAcrossDays() {
    let day = LocalDate("2026-12-22")!
    for s in KoaSpot.allCases {
      #expect(s.layout(on: day) == s.layout(on: day))
      #expect(s.layouts.contains(s.layout(on: day)))
      let month = Set((0..<30).map { s.layout(on: day.adding(days: $0)) })
      #expect(month == Set(s.layouts), "\(s) phải dùng hết các bố cục của mình")
    }
    // trong một ngày, không phải nơi nào cũng đứng cùng một bên
    #expect(Set(KoaSpot.allCases.map { $0.layout(on: day) }).count == 2)
  }

  /// Nét mặt của nơi ấy thắng nét mặt sẵn của cử chỉ.
  @Test func gestureCanKeepThePlacesOwnFace() {
    var o = KoaRender.Options()
    o.expression = .tease
    o.gesture = .taDa
    #expect(KoaRender.flags(o)["mouthTease"]?.truthy != true)
    o.gestureFace = false
    #expect(KoaRender.flags(o)["mouthTease"]?.truthy == true)
  }

  /// Ô cửa hàng: chỉ món đồ, không có mảng nào của Koa.
  @Test func itemsOnlyDrawsTheItemAndNothingElse() {
    func shapes(_ e: KoaRender.Element) -> Int {
      e.tag == "Defs" ? 0 : (["Path", "Ellipse", "Circle", "Rect"].contains(e.tag) ? 1 : 0) + e.kids.reduce(0) { $0 + shapes($1) }
    }
    var o = KoaRender.Options()
    o.itemsOnly = true
    #expect(shapes(KoaRender.figure(o)) == 0)
    o.worn = [.head: "cap"]
    let cap = shapes(KoaRender.figure(o))
    o.itemsOnly = false
    #expect(cap > 0 && cap < shapes(KoaRender.figure(o)))
  }
}
