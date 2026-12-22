import Testing

@testable import ASCNDCore

@Suite struct KoaPullTests {
  private func at(_ t: Double) -> KoaPull.Shot {
    KoaPull.shot(at: t, start: (x: 210, y: 380, scale: 0.6), width: 420, height: 912, panelHeight: 560)
  }

  @Test func headComesUpBeforeTheCardMoves() {
    #expect(KoaPull.panel(at: KoaPull.duckEnd + KoaPull.peek - 0.01) == 0)
    #expect(at(KoaPull.peekEnd).y < 912, "Koa đã thò đầu lên")
    #expect(at(KoaPull.peekEnd).hands)
    #expect(KoaPull.panel(at: KoaPull.peekEnd + 0.1) > 0)
  }

  @Test func cardRisesInTwoTugsOvershootsThenSettles() {
    #expect(abs(KoaPull.panel(at: KoaPull.tugOneEnd) - 0.5) < 0.01)
    #expect(KoaPull.panel(at: KoaPull.tugOneEnd + KoaPull.breath / 2) < 0.5, "thả lỏng giữa hai nhịp")
    #expect(KoaPull.panel(at: KoaPull.tugTwoEnd) > 1)
    #expect(abs(KoaPull.panel(at: KoaPull.end) - 1) < 0.001)
  }

  @Test func koaHopsDownWithoutLoomingAtTheViewer() {
    let crouch = at(KoaPull.anticipate / 2)
    #expect(crouch.stretchY < 1 && crouch.stretchX > 1, "lấy đà")
    let air = at(KoaPull.anticipate + KoaPull.hopOff * 0.5)
    #expect(air.stretchY > 1, "giãn dài khi phóng lên")
    #expect((air.walk?.left.lift ?? 0) > 0 && (air.walk?.right.lift ?? 0) > 0, "hai chân cùng rời đất: nhảy, không chạy")
    let near = at(KoaPull.diveEnd)
    #expect(near.scale < 0.6 * 1.3, "không lao vào máy: vật to dần về phía mắt làm giật mình")
    #expect(air.expression != .tease && at(KoaPull.peekEnd).expression == .tease, "mặt thách đểu để dành lúc thò đầu")
    #expect(near.y > 912, "khuất dưới mép màn trước khi thò đầu lên")
    #expect(KoaPull.diveEnd > 1.5, "không vụt qua trong nháy mắt")
  }

  @Test func landsSquashedThenHopsBackToTheMiddle() {
    let floor = KoaPull.landing(width: 420, height: 912)
    let down = at(KoaPull.touchdown + KoaPull.land / 2)
    #expect(down.stretchY < 1 && down.stretchX > 1 && down.x == floor.x, "lún xuống lúc chạm sàn")
    #expect(floor.x > 210, "lượn sang bên rồi mới vòng về giữa")
    #expect((0...10).map { at(KoaPull.secondHop + KoaPull.dive * Double($0) / 20).y }.min()! < floor.y - 15, "bật lên lần hai")
    #expect(at(KoaPull.diveEnd).x == 210)
    #expect(down.walk != nil && at(KoaPull.peekEnd).walk == nil)
  }

  /// Nối giữa các đoạn: vị trí, xoay người, tay và tai không nhảy khung.
  @Test func hopsJoinWithoutAPop() {
    for t in [KoaPull.anticipate, KoaPull.touchdown, KoaPull.secondHop] {
      let a = at(t - 0.0005), b = at(t + 0.0005)
      #expect(abs(a.x - b.x) < 1.5 && abs(a.y - b.y) < 1.5, "\(t)")
      #expect(abs((a.walk?.turn ?? 0) - (b.walk?.turn ?? 0)) < 0.02, "\(t)")
      #expect(abs(a.stretchY - b.stretchY) < 0.02 && abs(a.angle - b.angle) < 0.3, "\(t)")
      #expect(abs((a.walk?.armLeft ?? 0) - (b.walk?.armLeft ?? 0)) < 1, "\(t)")
      #expect(abs((a.walk?.earLag ?? 0) - (b.walk?.earLag ?? 0)) < 0.2, "\(t)")
    }
  }

  @Test func headFollowsTheCardEdge() {
    for t in stride(from: KoaPull.peekEnd, through: KoaPull.end, by: 0.02) {
      let edge = 912 - 560 * KoaPull.panel(at: t)
      #expect(abs(at(t).y - (edge - 44)) <= 10.5, "\(t)")
    }
  }

  @Test func teasingFaceKeepsItsEyesOpen() {
    let f = KoaFlags.flags(.tease, .idle)
    #expect(f["mouthTease"]?.truthy == true && f["eyesOpen"]?.truthy == true)
    #expect(f["lidsWink"]?.truthy == false, "nháy mắt làm mắt đóng mở liên tục")
  }
}

/// Đóng thẻ (Kiệt 04/11): Koa nhảy về bục rồi Koa của phòng thay đúng chỗ — không có hai Koa.
struct KoaPullLeaveTests {
  static let start = (x: 190.0, y: 520.0, scale: 0.55)

  @Test func landsExactlyWhereTheRoomKoaStands() {
    let s = KoaPull.leave(at: KoaPull.leaveEnd, start: Self.start, width: 420, height: 912, panelHeight: 600)
    #expect(s.x == Self.start.x && s.y == Self.start.y && s.scale == Self.start.scale)
    #expect(s.stretchX == 1 && s.stretchY == 1)
    #expect(s.panel == 0)
    #expect(!s.hands)
  }

  @Test func leavingJoinsWithoutAPop() {
    for t in [KoaPull.letGo, KoaPull.letGo + KoaPull.leapBack] {
      let a = KoaPull.leave(at: t - 0.0005, start: Self.start, width: 420, height: 912, panelHeight: 600)
      let b = KoaPull.leave(at: t + 0.0005, start: Self.start, width: 420, height: 912, panelHeight: 600)
      #expect(abs(a.x - b.x) < 1.5 && abs(a.y - b.y) < 2.5 && abs(a.stretchY - b.stretchY) < 0.02, "\(t)")
      #expect(abs((a.walk?.turn ?? 0) - (b.walk?.turn ?? 0)) < 0.02 && abs(a.angle - b.angle) < 0.3, "\(t)")
    }
  }

  @Test func letsGoAtTheEdgeThenArcsUpAndAway() {
    let first = KoaPull.leave(at: 0, start: Self.start, width: 420, height: 912, panelHeight: 600)
    #expect(first.x == 210 && first.scale == 0.8 && first.panel == 1)
    // bục nằm thấp hơn mép bảng: Koa bật lên trên chỗ buông trước khi rơi về bục
    let peak = (0...20).map { KoaPull.leave(at: KoaPull.letGo + KoaPull.leapBack * Double($0) / 20, start: Self.start, width: 420, height: 912, panelHeight: 600).y }.min()!
    #expect(peak < first.y)
    #expect(KoaPull.panelLeaving(at: KoaPull.quietLeave, quiet: true) == 0)
  }
}
