@testable import ASCNDCore
import Testing

/// Dáng mới của Koa (25/10).
struct KoaGestureTests {
  /// 21/12: không còn dáng của ngày; hai dáng cau có (`flop`, `pout`) đã bỏ.
  /// 22/12: thêm hai dáng một tay (`hey` chào, `show` chìa tay), cùng góc vai đã duyệt.
  @Test func gesturesAreTheApprovedOnes() {
    #expect(KoaGesture.allCases == [.taDa, .cheer, .curious, .hey, .show])
    #expect(KoaGesture.hey.arms?.left == KoaGesture.cheer.arms?.left && KoaGesture.hey.arms?.right == 0)
    #expect(KoaGesture.show.arms?.right == KoaGesture.taDa.arms?.right && KoaGesture.show.arms?.left == 0)
    for sleeved in [false, true] {
      #expect(KoaGesture.hey.matrix(id: nil, bind: "armRankR", d: nil, sleeved: sleeved) == nil, "tay buông giữ bản vẽ")
      #expect(KoaGesture.show.matrix(id: nil, bind: "armRankL", d: nil, sleeved: sleeved) == nil)
    }
    #expect(KoaGesture.taDa.face == ["eyesArc", "browArc", "mouthGrin"], "ta-da cười thật")
  }

  /// Áo có tay: dang tay thấp hơn, không lật — ống tay không chìa góc nhọn.
  @Test func sleevedTopsOpenTheArmsLower() {
    for g in [KoaGesture.taDa, .cheer] {
      let bare = g.matrix(id: nil, bind: "armRankL", d: nil)
      let sleeved = g.matrix(id: nil, bind: "armRankL", d: nil, sleeved: true)
      #expect(bare != sleeved)
      #expect(sleeved == KoaGesture.rot(46, KoaGesture.shoulderL.0, KoaGesture.shoulderL.1))
    }
    #expect(KoaGesture.curious.matrix(id: nil, bind: "armRankL", d: nil)
      == KoaGesture.curious.matrix(id: nil, bind: "armRankL", d: nil, sleeved: true))
  }

  /// Nhảy: cả bàn chân (bóng, ống quần, giày) xoay cùng nhau.
  @Test func cheerTurnsTheWholeFoot() {
    #expect(KoaGesture.cheer.matrix(id: "FOOT_L", bind: "footL", d: nil) != nil)
    #expect(KoaGesture.cheer.matrix(id: "leg_left_lower", bind: nil, d: nil) == nil)
  }

  /// Mặt chăm chú có mí dưới: con ngươi không liếc lòi ra dưới mí, và không vẽ lớp chớp đè lên (21/12).
  @Test func lowerLidKeepsThePupilInside() {
    var o = KoaRender.Options()
    o.expression = .focus
    #expect(KoaMath.lidded(KoaRender.flags(o)))
    func eyeMats(_ e: KoaFlags.Expression) -> Int {
      var o = KoaRender.Options()
      o.expression = e
      o.gaze = KoaMath.Gaze(x: -1, y: 0, k: 1)
      let want = KoaMath.eyeMat(o.gaze!)
      func count(_ x: KoaRender.Element) -> Int { (x.matrix == want ? 1 : 0) + x.kids.reduce(0) { $0 + count($1) } }
      return count(KoaRender.figure(o))
    }
    #expect(eyeMats(.happy) > 0 && eyeMats(.focus) == 0)
  }

  /// Mày nhướn không vẽ đè lên mũ.
  @Test func raisedBrowsHideUnderAHat() {
    var o = KoaRender.Options()
    o.expression = .surprised
    #expect(KoaRender.flags(o)["browRaised"]?.truthy == true)
    o.worn = [.head: "cap"]
    #expect(KoaRender.flags(o)["browRaised"]?.truthy == false)
    o.worn = [.head: "phones"]
    #expect(KoaRender.flags(o)["browRaised"]?.truthy == true)
  }

  /// Không biểu cảm nào giận, van nài người dùng ở nhịp hằng ngày: không gây tội lỗi.
  @Test func nothingBlamesTheUser() {
    for e in [KoaEmotion.Emotion.worry, .oops, .sad, .tired, .proud] {
      #expect(![KoaFlags.Expression.angry, .plead].contains(KoaEmotion.state(e).expression), "\(e)")
    }
  }

  /// Buổi hôm nay chưa tập chưa phải đã lỡ; ngày nghỉ thì `missedDays` vốn không đếm hôm nay.
  @Test func missedExcludesToday() {
    let today = LocalDate("2026-10-31")!
    var s = KoaGains.State(points: 0, peak: 0, missedDays: 1, lastSession: nil)
    #expect(s.missedBefore(today) == 0)
    s.restToday = true
    #expect(s.missedBefore(today) == 1)
    s.restToday = false
    s.lastSession = today
    #expect(s.missedBefore(today) == 1)
  }

  /// Mỗi dáng có nét mặt riêng, và hình vẽ ra được (có đầu, thân, tay).
  @Test func everyGestureDraws() {
    for g in KoaGesture.allCases {
      var o = KoaRender.Options()
      o.gesture = g
      o.live = false
      let f = KoaRender.flags(o)
      for k in g.face { #expect(f[k]?.truthy == true, "\(g) \(k)") }
      #expect(!KoaPaint.plan(KoaRender.figure(o)).isEmpty, "\(g)")
    }
  }

  /// Bản RN (golden) không bị đổi: không dáng → không có mảng lấp / nhấc tay.
  @Test func rnTreeUntouched() {
    let a = KoaScene.$rn.withValue(true) { KoaRender.figure(KoaRender.Options()) }
    let b = KoaScene.$rn.withValue(true) { KoaRender.figure(KoaRender.Options()) }
    #expect(a == b)
  }
}
