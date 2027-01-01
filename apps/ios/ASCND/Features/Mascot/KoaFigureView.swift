import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa (#527, K3) — `KoaFigure` của RN @ fac9ac2, vẽ bằng `Canvas`.
///
/// Mỗi khung: `KoaRender.figure` (cây phần tử của RN ở thời điểm `t`) →
/// `KoaPaint.plan` (kế hoạch vẽ đã giải kiểu / dải màu / clip) → đổ vào
/// `GraphicsContext`. Đồng hồ chạy theo tốc độ màn hình (120 khung / giây trên
/// ProMotion — Kiệt 03/12; RN giới hạn 60 bằng `FIGURE_FPS`), dừng khi Reduce Motion bật hay app ra nền — nhân vật GIỮ
/// khung đang có, không nhảy về t=0, như `reduceMotionSV` của RN. `animated: false` là khung
/// t=0 đứng yên (lưới, ô chọn).
struct KoaFigureView: View {
  /// Ánh sáng của nơi Koa đứng (phòng, phòng ngủ, màn đăng nhập); không có thì là trang thường.
  @Environment(\.koaAmbience) private var ambience
  var expression: KoaFlags.Expression = .happy
  var pose: KoaFlags.Pose = .idle
  /// Dáng biểu cảm mới (24/10) — thắng `expression` (mỗi dáng có nét mặt riêng).
  var gesture: KoaGesture?
  /// `false`: giữ `expression`, cử chỉ chỉ cho tay và đầu (`KoaSpot`).
  var gestureFace = true
  /// Chỉ vẽ món đồ, không có Koa (ô cửa hàng).
  var itemsOnly = false
  /// Đang thay đồ (phòng thay đồ): đồ trên người, tư thế và ánh nhìn theo `KoaDressing` cho tới khi xong.
  var dressing: KoaDressing?
  var worn: KoaFlags.Worn = [:]
  /// Bề rộng; cao = rộng × 1,25.
  var size: CGFloat = 160
  var animated = true
  /// Vẽ đúng một khung của `dressing` rồi đứng yên (bảng soi khung hình); ms từ đầu lượt.
  var still: Double?
  /// `nil` → theo theme: giấy trên nền sáng, đèn trên nền tối.
  var paper: Bool?
  /// Hạng vóc dáng 0…5 (Gains).
  var build = 0
  /// Koa lớn (23/10, theo trang hỗ trợ): nhìn theo ngón tay, chạm thì nhảy / tai giật /
  /// lông mày nhướn + rung nhẹ, đổi nét mặt thì "nảy". Tắt khi Reduce Motion.
  var interactive = false
  /// Sân khấu đèn sau Koa (chỉ bản tối): chùm đèn, sàn sáng màu hạng, viền ấm, bóng đổ.
  var stage = false
  /// Nhảy chào một lần khi hiện ra (như Koa đầu trang hỗ trợ), không rung.
  var greet = false
  /// Canvas rộng hơn khung bao nhiêu lần khi `bleeds` và khi chào (tai không bị cắt khi đầu quay, người nghiêng).
  static let bleed = 1.3
  /// Đủ chỗ cho hai đầu đòn tạ.
  static let liftBleed = 1.7
  /// Chạm vào Koa (thay cho `Button` bọc ngoài — nút không nhận chạm khi Koa đang
  /// theo ngón tay). Vẫn gọi khi Reduce Motion.
  var onTap: (() -> Void)?
  /// Chạm theo chỗ (`KoaTap`, Kiệt 04/11): phòng đưa vào để Koa có cảm xúc theo chỗ chạm, và chọc
  /// thì giật mình tại chỗ thay vì nhảy (`KoaMath.Poke.jumps`).
  var onTapZone: ((KoaTap.Zone, _ left: Bool) -> Void)?
  /// Khẩu hình lúc nói (chỉ miệng, `KoaRender.Options.mouth`).
  var mouth: KoaFlags.Expression?
  /// Đang đi trong phòng (`KoaWalk`, 29/10): bàn chân, nhún, đánh tay, quay mặt.
  var walk: KoaWalk.Pose?
  /// Cho hình vẽ tràn ra hai bên khung (phòng: Koa đi, quay đầu). Chỗ khác giữ khung cắt như cũ.
  var bleeds = false
  /// Phòng (Koa có ý định, 29/10): đầu / mắt nhìn đích của đạo diễn, chớp mắt không đều,
  /// dáng biểu cảm hiện dần. Ngón tay đang kê thì đầu theo ngón tay như cũ.
  var headLook: KoaMath.Gaze?
  var eyes: KoaMath.Gaze?
  var blink: Double?
  /// Mắt phải của cú chớp do phòng đưa vào (`KoaGaze.Output.blinkRight`).
  var blinkRight: Double?
  /// Bóng dưới chân của bản vẽ (`KoaRender.Options.groundShadow`).
  var groundShadow = true
  var gestureAmount = 1.0
  /// Đồng hồ ngoài (phòng, 30/10): khung do `TimelineView` của sân khấu đưa vào — hình
  /// KHÔNG chạy đồng hồ riêng (trước có hai đồng hồ cùng vẽ Koa: vẽ lại gấp đôi).
  var date: Date?
  /// Ngón tay chạm / kê lên Koa (sân khấu tăng nhịp khung cho phản ứng mượt).
  var onTouch: (() -> Void)?
  /// Đồng hồ của các nhịp nghỉ do đạo diễn đưa vào (ms): thở theo gắng sức, không đều nhẹ.
  /// Giữ nguyên khi đồng hồ dừng, nên nhịp thở không nhảy lúc chạy lại.
  var idleClock: Double?
  /// Bài tập đang làm trong phòng (`KoaLift`): thân nhún và tạ trong tay, vẽ chung một khung với Koa.
  var lift: KoaLift.Frame?
  /// Hai tay do cảnh diễn đặt theo khớp (`KoaPlay`).
  var limbs: KoaLimbs?

  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.scenePhase) private var scenePhase
  @State private var clock = KoaClock()
  @State private var touch = KoaTouch()
  @State private var pokes = 0
  /// Vừa chạm / vừa chào: vẽ đủ tốc độ cho tới khi cú nảy lắng.
  @State private var touched = false
  @State private var settle = 0
  /// Khung vừa vẽ — chạm thì dò chỗ theo đúng dáng ấy (`KoaRender.anchors`).
  @State private var drawn = KoaDrawn()
  /// Koa còn trong khung cuộn không. Ngoài khung thì dừng vẽ (audit vòng 5, 27/10):
  /// Hôm nay đứng yên tốn ~30 % CPU simulator vì `Canvas` vẽ lại 60 lần/giây kể cả khi
  /// Koa đã cuộn khỏi màn; Reduce Motion bật thì 0 %. Không nằm trong khung cuộn thì
  /// không bao giờ đổi — luôn chạy như trước.
  @State private var onScreen = true
  /// Koa V2 (05/11): ánh nhìn sống ngoài phòng và nét mặt chuyển dần — ô nhớ giữa các khung.
  @State private var life = KoaLifeBox()

  var body: some View {
    let isPaper = paper ?? (scheme == .light)
    let running = animated && !reduceMotion && scenePhase == .active && onScreen
    let live = interactive && running
    let reacts = (interactive || greet) && running
    let lit = stage && !isPaper
    Group {
      if let date {
        frame(date, paper: isPaper, reacts: reacts, running: running)
      } else {
        // đứng thở, chớp mắt: 30 khung là đủ mượt (như trong phòng); vừa chạm thì đủ tốc độ màn.
        // Dáng tay ở các thẻ là dáng giữ, không phải đang diễn
        TimelineView(.animation(minimumInterval: touched || dressing != nil ? nil : 1.0 / 30, paused: !running)) { timeline in
          frame(timeline.date, paper: isPaper, reacts: reacts, running: running)
        }
      }
    }
    .frame(width: size, height: size * KoaMath.aspect)
    .onScrollVisibilityChange(threshold: 0.01) { onScreen = $0 }
    // trong phòng đạo diễn tự lo mặt: miệng đổi liên tục lúc nói, nảy theo là Koa nhảy không ngừng
    .modifier(KoaPop(on: live && !bleeds, expression: expression))
    .modifier(KoaStage(on: lit, glow: KoaStage.colour(build), solid: reduceTransparency, size: size))
    .contentShape(KoaTouchShape(drawn: onTapZone == nil ? nil : drawn))
    .simultaneousGesture(touchGesture(live: live), including: live || onTap != nil ? .all : .subviews)
    // Chọc Koa là một lần chạm (nhấn) → `.button` (light 0.5) theo bảng
    // §3, không phải impact light 1.0 viết tay. Không có nhịp
    // `KoaHapticPlayer` nào ở đây — rung timeline của Koa chỉ có ở
    // `KoaReactionView` / `KoaRestScreen`.
    .dsHaptic(.button, trigger: pokes)
    .task(id: settle) {  // load-task: chỉ hẹn giờ, không đọc dữ liệu
      guard touched, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
      touched = false
    }
    .task {
      guard greet, !reduceMotion, animated else { return }
      // KOA-T48: rời màn trước 500 ms thì không chọc nữa (`sleep` ném lỗi khi `.task` bị huỷ).
      guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
      wake()
      _ = touch.poke(at: Date.now.timeIntervalSinceReferenceDate * 1000)
    }
    // có `onTap` thì chỗ gọi tự đặt nhãn / nút trợ năng
    .accessibilityHidden(onTap == nil)
  }

  private var shownExpression: KoaFlags.Expression { gestureFace ? gesture?.expression ?? expression : expression }

  private func frame(_ date: Date, paper: Bool, reacts: Bool, running: Bool) -> some View {
    let ms = date.timeIntervalSinceReferenceDate * 1000
    let t = animated ? idleClock ?? clock.tick(ms, running: running) : 0
    // Koa V2: ngoài phòng (không ai đưa ánh nhìn vào) Koa tự nhìn người xem, liếc đi, chớp lúc
    // không đều; ở tư thế đứng thường, không dáng, không đang mặc đồ
    let ownGaze =
      running && headLook == nil && eyes == nil && blink == nil && walk == nil && idleClock == nil
      && gesture == nil && pose == .idle
    let idle = ownGaze ? life.idle.step(at: ms) : nil
    if !ownGaze { life.idle.pause() }
    let face = KoaRender.Options.Face(expression: shownExpression, gesture: gesture)
    if running { life.face.update(face, at: ms) } else { life.face = KoaFaceTween() }
    let tw = running ? life.face : KoaFaceTween()
    let act = dressing.flatMap { d in
      if let still { return d.frame(at: still) }
      return running && ms < d.end ? d.frame(at: ms) : nil
    }
    return canvas(
      t: t, paper: paper, react: reacts ? touch.frame(ms) : nil, running: running, idle: idle,
      faceFrom: tw.from(at: ms), faceMix: tw.mix(at: ms), faceEyesNew: tw.eyesNew(at: ms),
      faceBlink: tw.blink(at: ms).map { ($0, tw.blinkRight(at: ms) ?? $0) }, act: act)
      // vẽ rộng hơn khung hai bên (hình vẫn đúng chỗ, đúng cỡ — `viewport` theo chiều cao):
      // đầu quay / nghiêng khi đi không bị cắt tai ở mép khung
      .frame(width: size * (lift != nil ? Self.liftBleed : bleeds || greet || dressing != nil ? Self.bleed : 1), height: size * KoaMath.aspect * (1 + headroom), alignment: .bottom)
      .frame(height: size * KoaMath.aspect, alignment: .bottom)
  }

  /// Khoảng vẽ thêm trên đầu khi đang thay đồ: nón rơi từ trên xuống không bị cắt ở mép khung.
  private var headroom: Double { dressing == nil ? 0 : 0.3 }

  private func wake() {
    touched = true
    settle += 1
  }

  private func zone(at p: CGPoint) -> (zone: KoaTap.Zone, left: Bool) {
    let x = Double(p.x) / Double(size) * 240, y = Double(p.y) / (Double(size) * KoaMath.aspect) * 300
    return drawn.options.map { KoaTap.part(x: x, y: y, on: $0) } ?? (KoaTap.zone(x: x, y: y), x < 120)
  }

  /// SwiftUI nới vùng chạm thêm chừng 15 điểm quanh `contentShape`, nên phải kiểm lại đúng điểm đặt ngón tay: đặt ngoài hình
  /// thì cả lượt chạm ấy không phải của Koa. Tính một lần lúc đặt xuống, vì Koa còn cử động.
  private func onKoa(_ p: CGPoint) -> Bool {
    guard onTapZone != nil else { return true }
    if let started = drawn.started, started.at == p { return started.hit }
    let u = Double(size) / 240
    let hit = drawn.silhouette()?.contains(x: Double(p.x) / u, y: Double(p.y) / u) ?? true
    drawn.started = (p, hit)
    return hit
  }

  /// Ngón tay đặt / kê gần Koa: đầu và mắt nhìn theo, lông mày nhướn; nhấc lên nhanh
  /// mà không kéo xa là một lần chạm.
  private func touchGesture(live: Bool) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .local)
      .onChanged { v in
        guard live, onKoa(v.startLocation) else { return }
        if !touched { wake() }
        onTouch?()
        let w = size, h = size * KoaMath.aspect
        if let onTapZone {
          let (zone, left) = zone(at: v.location)
          if drawn.stroke.move(x: Double(v.location.x / w) * 240, zone: zone, at: v.time.timeIntervalSinceReferenceDate) {
            onTapZone(.head, left)
          }
        }
        touch.aim(x: (v.location.x - w / 2) / (w / 2), y: (v.location.y - h * 0.35) / (h / 2))
      }
      .onEnded { v in
        let hit = onKoa(v.startLocation)
        drawn.started = nil
        guard hit else { return }
        let now = Date.now.timeIntervalSinceReferenceDate * 1000
        let moved = hypot(v.translation.width, v.translation.height)
        let petted = drawn.stroke.petted
        drawn.stroke = KoaTap.Stroke()
        if moved < 12, !petted {
          onTap?()
          if let onTapZone {
            let hit = zone(at: v.location)
            onTapZone(hit.zone, hit.left)
          }
          if live, touch.poke(at: now) { pokes += 1 }
        }
        if live { wake() }
        touch.release()
      }
  }

  /// Đòn tạ ở đúng hai bàn tay. Kéo từ sàn: bánh tạ vừa chạm đất khi thân ở thấp nhất.
  private func barbell(_ f: KoaLift.Frame, in c: GraphicsContext, canvas: CGSize, unit u: Double) {
    let squat = f.move == .squat, hand = squat ? KoaBarbell.hand.y : KoaBarbell.low.y
    let plate = squat ? 120.0 : 2 * (Self.floor - hand - KoaLift.dip), span = 374.0
    var b = c
    b.opacity = f.load
    b.translateBy(x: canvas.width / 2 - span * u / 2, y: canvas.height - (300 - hand - f.barDrop) * u - plate * u / 2)
    KoaBarbell.draw(b, size: CGSize(width: span * u, height: plate * u), plate: plate * u, sag: 240 * u * (squat ? 0.02 : 0.004) * (1 + 1.5 * f.whip))
  }

  /// Mặt sàn dưới bàn chân, trong khung 240 × 300.
  private static let floor = 297.0

  private func canvas(
    t: Double, paper: Bool, react: KoaTouch.Frame?, running: Bool, idle: KoaGaze.Output? = nil,
    faceFrom: KoaRender.Options.Face? = nil, faceMix: Double = 1, faceEyesNew: Bool = true,
    faceBlink: (Double, Double)? = nil, act: KoaDressing.Frame? = nil
  ) -> some View {
    Canvas { ctx, canvas in
      var o = KoaRender.Options()
      o.expression = shownExpression
      o.gestureFace = gestureFace
      o.itemsOnly = itemsOnly
      o.pose = gesture == nil ? pose : .idle
      o.gesture = gesture
      o.worn = act?.worn ?? worn
      o.fits = act?.fits ?? [:]
      o.build = build
      o.live = animated
      o.paper = paper
      // Ban ngày: Koa đúng màu bản vẽ, không phủ đèn / hạ sáng; bản tối giữ Koa có
      // đèn như cũ (15/10, chủ dự án).
      o.flat = paper
      o.ambience = ambience
      o.t = t
      o.look = react?.look ?? (running ? headLook ?? idle?.head : nil)
      o.eyes = react?.look == nil && running ? eyes ?? idle?.eyes : nil
      o.blink = running ? blink ?? idle?.blink : nil
      o.blinkRight = running ? (blink != nil ? blinkRight : idle?.blinkRight) : nil
      // đổi nét mặt: một cú chớp che chỗ mắt đổi (thêm vào cú chớp đang có, không thay)
      if let fb = faceBlink {
        o.blink = max(o.blink ?? 0, fb.0)
        o.blinkRight = max(o.blinkRight ?? o.blink ?? 0, fb.1)
      }
      o.faceFrom = faceFrom
      o.faceMix = faceMix
      o.faceEyesNew = faceEyesNew
      o.gestureAmount = gestureAmount
      o.limbs = limbs
      o.poke = react?.poke
      if onTapZone != nil { o.poke?.jumps = false }
      o.mouth = mouth
      // phòng: đạo diễn giật tai vào lúc không đều, thay cho chu kỳ cố định
      if idleClock != nil { o.poke?.twitches = false }
      o.walk = running ? walk : nil
      o.groundShadow = groundShadow
      if let lift {
        var body = KoaWalk.Pose()
        body.bob = -lift.drop
        o.walk = body
        o.load = lift.load
      }
      if let act {
        o.walk = act.pose
        let rest = 1 - act.presence
        func toward(_ g: KoaMath.Gaze?) -> KoaMath.Gaze {
          KoaMath.Gaze(x: act.look.x + (g?.x ?? 0) * (g?.k ?? 0) * rest, y: act.look.y + (g?.y ?? 0) * (g?.k ?? 0) * rest, k: 1)
        }
        o.eyes = toward(o.eyes)
        o.look = toward(o.look)
        o.blink = max(o.blink ?? 0, act.blink)
        o.blinkRight = max(o.blinkRight ?? 0, act.blink)
      }
      if onTapZone != nil { drawn.options = o }
      let sp = KoaSignpost.poster.beginInterval("figure")
      defer { KoaSignpost.poster.endInterval("figure", sp) }
      // Dáng giơ tay đè má: hình đủ (vai sau đầu), rồi một lớp chỉ nửa bàn tay ở trên.
      // Kế hoạch đệm theo `Options` (KOA-T10): khung giống hệt khung trước không dựng lại.
      var plans: [[KoaPaint.Op]] = []
      if limbs?.inFront ?? (gesture?.armsFront == true) {
        o.arms = .all
        plans.append(KoaFigurePlans.plan(o, cache: !running))
        o.arms = .only
        plans.append(KoaFigurePlans.plan(o, cache: !running))
      } else {
        plans.append(KoaFigurePlans.plan(o, cache: !running))
      }
      ctx.drawLayer { layer in
        var c = layer
        let top = canvas.height * headroom / (1 + headroom), height = canvas.height - top
        c.translateBy(x: 0, y: top)
        c.concatenate(KoaCanvas.affine(KoaPaint.viewport(width: canvas.width, height: height)))
        let bar = lift.flatMap { $0.load > 0 && !$0.resting && $0.move.usesBarbell ? $0 : nil }
        if let bar, bar.move == .squat { barbell(bar, in: layer, canvas: canvas, unit: height / 300) }
        for (i, plan) in plans.enumerated() {
          KoaCanvas.draw(plan, in: &c)
          // kéo tạ từ sàn: đòn tạ nằm trước đùi, dưới hai bàn tay
          if i == 0, let bar, bar.move == .deadlift { barbell(bar, in: layer, canvas: canvas, unit: height / 300) }
        }
        if let lift { KoaLiftAir.draw(lift, in: layer, canvas: canvas, top: top, unit: height / 300, light: paper) }
        // MỘT lượt sáng trên cả hình, không phủ từng mảnh nên chỗ các mảnh chồng nhau không lộ (15/10, chủ dự án); từ
        // 26/12 là ánh sáng của nơi Koa đứng.
        KoaCanvas.light(ambience ?? .page(light: paper), in: c, at: running ? t / 1000 : nil)
      }
    }
  }
}

extension EnvironmentValues {
  /// The light of the place every Koa below this view stands in (`KoaAmbience`).
  @Entry var koaAmbience: KoaAmbience?
}

/// Linh vật theo cảm xúc (#527, K4 + V1) — `MascotFigure` của RN: Koa →
/// `KoaFigureView` (cảm xúc → biểu cảm / tư thế qua `koaStateFor`, đồ trong tủ
/// qua `wornFrom` với đồ của cảm xúc chồng lên; trong phòng thay đồ thì luôn `happy` +
/// `idle`); linh vật khác → `VectorMascotView` (khung đứng yên).
struct MascotFigureView: View {
  /// `mascot.id` (`koa`, `blaze`, `swift`, `titan`, `drago`, `nova`).
  var mascotId = CommunityMascots.defaultId
  var emotion: KoaEmotion.Emotion = .idle
  /// Khoá `mascot_inventory` đang mặc, theo thứ tự hàng.
  var equipped: [String] = []
  /// Koa của chính người dùng: mặc đồ họ đang mặc (`AppServices.koaEquipped`) thay cho `equipped`. Để `false` ở chỗ
  /// vẽ linh vật của người khác (Cộng đồng) hay thử một món (tiệm).
  var wearsOwn = false
  /// Dáng biểu cảm mới (25/10) — thắng tư thế / nét mặt của cảm xúc.
  var gesture: KoaGesture?
  var size: CGFloat = 160
  var animated = true
  var dressing: KoaDressing?
  var paper: Bool?
  /// Hạng vóc dáng của chủ linh vật; `nil` = người đang dùng (`AppServices.koaBuild`).
  var build: Int?
  /// Koa lớn: nhìn theo ngón tay, chạm thì nhảy (`KoaFigureView.interactive`).
  var interactive = false
  /// Sân khấu đèn (bản tối).
  var stage = false
  var greet = false
  /// Dáng đi trong phòng (chỉ Koa).
  var walk: KoaWalk.Pose?
  /// Sân khấu cho Koa đi (hình được vẽ tràn khung).
  var walks = false
  /// Khung của đạo diễn (phòng): ánh nhìn, chớp mắt, mặt / dáng của hành vi.
  var direct: KoaDirector.Frame?
  var onTap: (() -> Void)?
  var onTapZone: ((KoaTap.Zone, _ left: Bool) -> Void)?
  /// Đồng hồ ngoài của sân khấu (xem `KoaFigureView.date`).
  var date: Date?
  var onTouch: (() -> Void)?
  var idleClock: Double?
  /// Bài tập đang làm (`KoaLift`): thắng tư thế cầm tạ của cảm xúc.
  var lift: KoaLift.Frame?
  @Environment(AppServices.self) private var services: AppServices?

  private var outfits: [String] { wearsOwn ? services?.koaEquipped ?? [] : equipped }

  var body: some View {
    if mascotId == "koa" {
      let state = KoaEmotion.state(emotion)
      // hành vi có mặt riêng → thay nét mặt của ngày; dáng: của hành vi khi nó đang hiện, không
      // thì dáng của ngày, cả hai hiện / tắt dần theo đạo diễn (không bật tắt một khung)
      // đang tập thì mặt theo động tác; Koa nói hay phản ứng với cú chạm thì mặt của câu nói ấy thắng
      let face = (direct?.speaking != true ? lift?.expression : nil) ?? direct?.expression ?? state.expression
      let own = direct.flatMap { d in d.gesture.map { ($0, d.gestureAmount) } }
      let (pose, amount): (KoaGesture?, Double) =
        // tay đang giữ tạ thì không buông ra để làm dáng khác
        if let lift, !lift.resting { (lift.gesture, lift.amount) }
        else if let own, own.1 > 0.01 { own }
        else if let lift { (lift.gesture, lift.amount) }
        else { (gesture, direct?.dayAmount ?? 1) }
      KoaFigureView(
        expression: face, pose: lift == nil ? state.pose : .idle, gesture: amount < 0.02 && lift?.resting != false ? nil : pose,
        gestureFace: lift == nil, dressing: dressing,
        worn: KoaEmotion.worn(outfits, emotion: emotion, awake: walks)
          .merging(state.outfit) { _, new in new }, size: size, animated: animated,
        paper: paper, build: build ?? services?.koaBuild ?? 0, interactive: interactive, stage: stage,
        greet: greet, onTap: onTap, onTapZone: onTapZone, mouth: direct?.mouth,
        walk: walk ?? direct?.walk, bleeds: walks,
        headLook: direct?.gaze.head, eyes: direct?.gaze.eyes, blink: direct?.gaze.blink,
        blinkRight: direct?.gaze.blinkRight, gestureAmount: amount, date: date, onTouch: onTouch, idleClock: idleClock, lift: lift,
        limbs: direct?.limbs)
    } else {
      VectorMascotView(id: mascotId, size: size, mood: VectorMascot.Mood(emotion), equipped: Set(outfits))
    }
  }
}

/// Linh vật vector (#527, V1) — `VectorMascot` của RN ở khung đứng yên: cây
/// `VectorMascot.figure` → `KoaPaint` → `Canvas`. Thở / lắc / chớp mắt chưa
/// port (avatar và lưới chọn của RN đều đứng yên).
struct VectorMascotView: View {
  let id: String
  var size: CGFloat = 160
  var mood: VectorMascot.Mood = .neutral
  var level = 1
  var equipped: Set<String> = []

  var body: some View {
    let tree = VectorMascot.figure(id: id, size: size, mood: mood, level: level, equipped: equipped)
    let plan = KoaPaint.plan(tree)
    Canvas { ctx, canvas in
      var c = ctx
      let fit = KoaPaint.fit(
        width: canvas.width, height: canvas.height, viewWidth: VectorMascot.rigWidth, viewHeight: VectorMascot.rigHeight)
      c.concatenate(KoaCanvas.affine(fit))
      KoaCanvas.draw(plan, in: &c)
    }
    .frame(width: size, height: size * VectorMascot.rigHeight / VectorMascot.rigWidth)
    .accessibilityHidden(true)
  }
}

/// Đồng hồ của nhân vật (`figure-clock.ts`): CỘNG DỒN thời gian đã chạy, nên
/// dừng (Reduce Motion, ra nền, rời màn) rồi chạy lại thì tiếp từ khung đang
/// giữ chứ không nhảy cóc. Không quan sát được — chỉ là ô nhớ giữa các khung.
@MainActor
/// Ô nhớ của Koa V2 giữa các khung (như `KoaClock`): không phải trạng thái SwiftUI quan sát.
final class KoaLifeBox {
  var idle = KoaIdleLife(seed: UInt64.random(in: 1...UInt64.max))
  var face = KoaFaceTween()
}

final class KoaClock {
  private var clock = 0.0
  private var last = KoaMath.clockReset

  func tick(_ ms: Double, running: Bool) -> Double {
    // đang giữ: lượt chạy kế bắt đầu lại từ mốc của nó, như `last = CLOCK_RESET`
    guard running else {
      last = KoaMath.clockReset
      return clock
    }
    KoaMath.stepClock(clock: &clock, last: &last, t: ms, frameMs: 1000.0 / 60)
    return clock
  }
}

/// Đổ một kế hoạch `KoaPaint` vào `GraphicsContext`.
enum KoaCanvas {
  static func affine(_ m: KoaMath.Mat) -> CGAffineTransform {
    CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5])
  }

  /// Koa in the light of a place: draws the plan, then the light over it, only where Koa is.
  ///
  /// Koa cùng ánh sáng của nơi nó đứng. `at` là giây của đồng hồ, cho ngọn lửa; `nil` thì sáng đều.
  static func koa(_ o: KoaRender.Options, in c: inout GraphicsContext, at t: Double?) {
    c.drawLayer { layer in
      var body = layer
      draw(KoaFigurePlans.plan(o), in: &body)
      light(o.ambience ?? .page(light: o.flat), in: layer, at: t)
    }
  }

  /// `c` is in the 240 × 300 frame of the figure, inside a layer that holds Koa alone.
  static func light(_ a: KoaAmbience, in c: GraphicsContext, at t: Double?) {
    var c = c
    c.blendMode = .sourceAtop
    for b in a.beams {
      let k = b.opacity * (b.flickers ? t.map(KoaAmbience.flicker) ?? 0.85 : 1), colour = Color(hex: b.colour)
      c.fill(
        Path(CGRect(x: -300, y: -300, width: 840, height: 900)),
        with: .linearGradient(
          Gradient(stops: KoaAmbience.falloff.map { .init(color: colour.opacity(k * $0.k), location: $0.at) }),
          startPoint: CGPoint(x: b.fromX, y: b.fromY), endPoint: CGPoint(x: b.toX, y: b.toY)))
    }
  }

  static func point(_ p: KoaPaint.Point) -> CGPoint { CGPoint(x: p.x, y: p.y) }

  static func path(_ segs: [KoaPaint.Segment]) -> Path {
    var p = Path()
    for s in segs {
      switch s {
      case .move(let a): p.move(to: point(a))
      case .line(let a): p.addLine(to: point(a))
      case .quad(let c, let a): p.addQuadCurve(to: point(a), control: point(c))
      case .cubic(let c1, let c2, let a): p.addCurve(to: point(a), control1: point(c1), control2: point(c2))
      case .close: p.closeSubpath()
      }
    }
    return p
  }

  static func gradient(_ stops: [KoaPaint.Stop], alpha: Double) -> Gradient {
    // SVG: một mốc đứng trước mốc trước nó thì lấy vị trí của mốc trước
    var last = 0.0
    return Gradient(
      stops: stops.map { s in
        last = max(last, s.offset)
        let c = s.colour
        return Gradient.Stop(color: Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a * alpha), location: last)
      })
  }

  /// Sơn một hình (đã ở toạ độ của chính nó) bằng một lớp sơn: tô hoặc nét.
  static func paint(
    _ ctx: inout GraphicsContext, _ p: Path, _ paint: KoaPaint.Paint, alpha: Double, bounds b: KoaPaint.Rect,
    stroke: StrokeStyle?, evenOdd: Bool
  ) {
    func apply(_ shading: GraphicsContext.Shading, _ c: inout GraphicsContext) {
      if let stroke {
        c.stroke(p, with: shading, style: stroke)
      } else {
        c.fill(p, with: shading, style: FillStyle(eoFill: evenOdd))
      }
    }
    switch paint {
    case .none:
      return
    case .colour(let c):
      apply(.color(Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a * alpha)), &ctx)
    case .gradient(.linear(let x1, let y1, let x2, let y2, let bbox, let stops)):
      let s = bbox ? CGPoint(x: b.x + x1 * b.width, y: b.y + y1 * b.height) : CGPoint(x: x1, y: y1)
      let e = bbox ? CGPoint(x: b.x + x2 * b.width, y: b.y + y2 * b.height) : CGPoint(x: x2, y: y2)
      apply(.linearGradient(gradient(stops, alpha: alpha), startPoint: s, endPoint: e), &ctx)
    case .gradient(.radial(let cx, let cy, let r, let bbox, let stops)):
      let g = gradient(stops, alpha: alpha)
      guard bbox else {
        apply(.radialGradient(g, center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: r), &ctx)
        return
      }
      // theo khung bao: một vòng trong hình vuông đơn vị, kéo theo khung — elip
      // khi khung không vuông, đúng như SVG
      guard b.width > 0, b.height > 0 else { return }
      if stroke != nil {
        let m = max(b.width, b.height)
        let center = CGPoint(x: b.x + cx * b.width, y: b.y + cy * b.height)
        apply(.radialGradient(g, center: center, startRadius: 0, endRadius: r * m), &ctx)
        return
      }
      var c = ctx
      c.clip(to: p, style: FillStyle(eoFill: evenOdd))
      c.concatenate(CGAffineTransform(a: b.width, b: 0, c: 0, d: b.height, tx: b.x, ty: b.y))
      c.fill(
        Path(CGRect(x: 0, y: 0, width: 1, height: 1)),
        with: .radialGradient(g, center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: r))
    }
  }

  static func cap(_ s: String) -> CGLineCap { s == "round" ? .round : s == "square" ? .square : .butt }
  static func join(_ s: String) -> CGLineJoin { s == "round" ? .round : s == "bevel" ? .bevel : .miter }

  static func shape(_ s: KoaPaint.Shape, in ctx: inout GraphicsContext) {
    let p = path(s.segments)
    let st = s.style
    let stroke = StrokeStyle(lineWidth: st.strokeWidth, lineCap: cap(st.lineCap), lineJoin: join(st.lineJoin))
    var c = ctx
    c.concatenate(affine(s.matrix))
    func both(_ c: inout GraphicsContext) {
      paint(&c, p, st.fill, alpha: st.fillOpacity, bounds: s.bounds, stroke: nil, evenOdd: st.evenOdd)
      if st.strokeWidth > 0 {
        paint(&c, p, st.stroke, alpha: st.strokeOpacity, bounds: s.bounds, stroke: stroke, evenOdd: st.evenOdd)
      }
    }
    if s.opacity >= 1 {
      both(&c)
    } else if s.opacity > 0 {
      // tô và nét chồng nhau thì phải mờ CẢ HÌNH một lần, không mờ từng lớp
      c.opacity *= s.opacity
      c.drawLayer { layer in both(&layer) }
    }
  }

  static func weight(_ w: Double) -> Font.Weight {
    switch w {
    case ..<350: .light
    case ..<450: .regular
    case ..<550: .medium
    case ..<650: .semibold
    case ..<750: .bold
    case ..<850: .heavy
    default: .black
    }
  }

  /// Chữ SVG: đo bề rộng để canh `text-anchor`, `y` là đường chân chữ. Nét
  /// chữ (`stroke`, RN dùng làm quầng sáng) không vẽ được bằng `Text` — lấy
  /// màu nét tô chữ rồi làm nhoè theo bề rộng nét.
  static func label(_ l: KoaPaint.Label, in ctx: inout GraphicsContext) {
    guard l.opacity > 0 else { return }
    var c = ctx
    c.concatenate(affine(l.matrix))
    c.opacity *= l.opacity
    let font = Font.system(size: l.fontSize, weight: weight(l.fontWeight))
    func colour(_ p: KoaPaint.Paint, _ alpha: Double) -> Color? {
      guard case .colour(let k) = p else { return nil }
      return Color(.sRGB, red: k.r, green: k.g, blue: k.b, opacity: k.a * alpha)
    }
    func put(_ fill: Color, blur: Double) {
      let text = Text(verbatim: l.text).font(font).tracking(l.letterSpacing).foregroundStyle(fill)
      let resolved = c.resolve(text)
      let size = resolved.measure(in: CGSize(width: CGFloat.infinity, height: CGFloat.infinity))
      let unit: CGFloat
      switch l.anchor {
      case "middle": unit = 0.5
      case "end": unit = 1
      default: unit = 0
      }
      // `tracking` thêm khoảng sau CẢ chữ cuối; SVG thì không
      let width = size.width - l.letterSpacing
      let baseline = resolved.firstBaseline(in: size)
      let origin = CGPoint(x: l.x - width * unit, y: l.y - baseline)
      var d = c
      if blur > 0 { d.addFilter(.blur(radius: blur)) }
      d.draw(resolved, in: CGRect(origin: origin, size: size))
    }
    if l.style.strokeWidth > 0, let s = colour(l.style.stroke, l.style.strokeOpacity) {
      put(s, blur: l.style.strokeWidth / 2)
    }
    if let f = colour(l.style.fill, l.style.fillOpacity) { put(f, blur: 0) }
  }

  static func draw(_ ops: [KoaPaint.Op], in ctx: inout GraphicsContext) {
    for op in ops {
      switch op {
      case .shape(let s):
        shape(s, in: &ctx)
      case .text(let l):
        label(l, in: &ctx)
      case .group(let opacity, let clip, let inner):
        guard opacity > 0 else { continue }
        var c = ctx
        if let clip {
          var area = Path()
          for k in clip { area.addPath(path(k.segments), transform: affine(k.matrix)) }
          c.clip(to: area)
        }
        if opacity >= 1 {
          draw(inner, in: &c)
        } else {
          c.opacity *= opacity
          c.drawLayer { layer in draw(inner, in: &layer) }
        }
      }
    }
  }
}

#Preview {
  ScrollView {
    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))]) {
      ForEach(KoaFlags.Pose.allCases, id: \.self) { p in
        KoaFigureView(expression: .happy, pose: p, worn: [.head: "cap", .top: "tee"], size: 110)
      }
    }
  }
}

/// Tuỳ chọn của khung Koa vừa vẽ (ô nhớ, không phải trạng thái của view: đổi nó không vẽ lại).
/// Chỉ đọc và ghi trên luồng chính (lúc vẽ và lúc dò chạm).
final class KoaDrawn: @unchecked Sendable {
  var options: KoaRender.Options?
  /// Lượt đặt tay đang diễn ra, để nhận ra xoa đầu.
  var stroke = KoaTap.Stroke()

  /// Điểm đặt ngón tay của lượt chạm đang diễn ra và có trúng Koa không.
  var started: (at: CGPoint, hit: Bool)?

  private var outline: (options: KoaRender.Options, shape: KoaSilhouette)?
  /// Hình bóng của khung vừa vẽ; chỉ tính lúc có ngón tay đặt xuống.
  func silhouette() -> KoaSilhouette? {
    guard let options else { return nil }
    if let outline, outline.options == options { return outline.shape }
    let shape = KoaSilhouette(options)
    outline = (options, shape)
    return shape
  }
}

/// Vùng nhận chạm đúng bằng hình Koa đang vẽ, cộng bề rộng một đầu ngón tay. SwiftUI chỉ hỏi hình này lúc đặt ngón tay, nên không
/// tốn gì ở mỗi khung; ngoài hình thì cú chạm đi xuống sàn, cây, kệ, bảng phía sau.
struct KoaTouchShape: Shape {
  let drawn: KoaDrawn?

  func path(in rect: CGRect) -> Path {
    guard let drawn, Thread.isMainThread, let shape = drawn.silhouette() else { return Path(rect) }
    let u = rect.width / 240, reach = KoaSilhouette.reach
    return Path { p in
      for s in shape.strips {
        p.addRect(
          CGRect(
            x: rect.minX + (s.from - reach) * u, y: rect.minY + (s.y - KoaSilhouette.step / 2 - reach) * u,
            width: (s.to - s.from + 2 * reach) * u, height: (KoaSilhouette.step + 2 * reach) * u))
      }
    }
  }
}
