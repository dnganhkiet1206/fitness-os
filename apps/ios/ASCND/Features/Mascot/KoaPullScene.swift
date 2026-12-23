import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Cảnh Koa nhảy tới kéo thẻ nhiệm vụ lên (`KoaPull`) và bảng nội dung đi theo. Koa của cảnh nằm
/// SAU bảng nên chỉ thò đầu lên khỏi mép, hai tay vẽ TRƯỚC bảng để bám được vào mép.
/// Giảm chuyển động, hay Koa đang ngủ: không có Koa nhảy tới, bảng trượt lên. Kéo bảng xuống hoặc chạm
/// phòng để đóng: Koa buông tay, nhảy về bục rồi mới trả chỗ cho Koa của phòng (`KoaPull.leave`).
struct KoaPullScene<Content: View>: View {
  let start: Date
  let lens: KoaLens
  /// Đồ Koa đang mặc, đúng như Koa của sân khấu (`MascotRoomView.sceneWorn`).
  var worn: KoaFlags.Worn = [:]
  var build = 0
  /// Koa đang ở phòng ngủ.
  var asleep = false
  /// Koa đang diễn sửa / dọn trong phòng: thẻ trượt lên như lúc Koa ngủ, không có Koa thứ hai nhảy tới.
  var busy = false
  /// Phòng tăng số này để đóng thẻ như người dùng kéo xuống (vd. bấm sửa lúc Koa còn bám thẻ).
  var leaveRequest = 0
  /// Phòng đang ban ngày, theo giờ máy.
  var daytime = false
  let taunt: String
  /// Koa mệt / đang nghỉ / buồn ngủ: ló lên mỉm nhẹ, không lè lưỡi thách.
  var gentle = false
  let close: () -> Void
  @ViewBuilder var content: Content

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Ra nền thì đồng hồ cảnh dừng (KOA-T11).
  @Environment(\.scenePhase) private var scenePhase
  @State private var drag = 0.0
  /// Koa đang ngủ (hay đang diễn) thì không có cảnh nhảy tới: thẻ tự trượt lên.
  private var quiet: Bool { reduceMotion || asleep || busy }
  /// Lúc cảnh thật sự chạy. Dựng bảng làm khựng vài khung, tính từ lúc bấm thì mất nhịp lấy đà.
  @State private var began: Date?
  /// Rung theo từng nhịp kéo.
  @State private var tugs = 0
  /// Lúc bắt đầu đóng; `nil` = bảng đang mở.
  @State private var leaving: Date?

  private static var heroScale: Double { KoaRoomMap.heroWidth / 240 }

  var body: some View {
    GeometryReader { g in
      let h = Double(g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
      // cảnh diễn trong khung tranh ở giữa; màn rộng (iPad, Duo mở) thì tranh lùi vào `side` điểm (22/12)
      let frame = KoaRoomFrame(screen: CGSize(width: Double(g.size.width), height: h))
      let screen = Double(g.size.width), w = Double(frame.scene), side = frame.side
      let panelHeight = h * 0.66
      // KOA-T11: theo tốc độ màn (120 Hz trên ProMotion, Kiệt 03/12), dừng khi app không ở tiền cảnh.
      TimelineView(.animation(paused: (quiet && leaving == nil) || scenePhase != .active)) { tl in
        let t = quiet ? KoaPull.end : began.map { tl.date.timeIntervalSince($0) } ?? 0
        let gone = leaving.map { tl.date.timeIntervalSince($0) }
        let shot = gone.map { g in
          var s = KoaPull.leave(at: g, start: head(w), width: w, height: h, panelHeight: panelHeight)
          if quiet { s.panel = KoaPull.panelLeaving(at: g, quiet: true) }
          return s
        } ?? KoaPull.shot(at: t, start: head(w), width: w, height: h, panelHeight: panelHeight)
        let top = h - panelHeight * shot.panel + drag
        ZStack(alignment: .topLeading) {
          Color.black.opacity(0.35 * min(1, max(0, shot.panel)))
            .contentShape(Rectangle())
            .onTapGesture { if t >= KoaPull.end { leave() } }
          if !quiet {
            StudioDust(t: t, start: head(w), width: w, height: h).offset(x: side)
            figure(shot, width: screen, height: h, side: side, t: tl.date.timeIntervalSinceReferenceDate)
              .offset(y: drag)
          }
          panel(height: panelHeight, top: top, bottomInset: max(Double(g.safeAreaInsets.bottom), 34))
          if !quiet, shot.hands {
            hands(screen, top: top, grip: shot.stretchY)
          }
          if t >= KoaPull.tugTwoEnd, !quiet, leaving == nil {
            // màn thấp (màn ngoài iPhone Duo): giữ bóng thoại dưới hàng nút trên cùng, không để nút che chữ
            bubble.position(x: screen / 2 + 92, y: max(top - 118, Double(g.safeAreaInsets.top) + 32))
              .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
          }
        }
      }
      .frame(width: screen, height: h)
    }
    .ignoresSafeArea()
    .sensoryFeedback(.impact(weight: .medium), trigger: tugs)
    .onChange(of: leaveRequest) { leave() }
    // KOA-T48: mọi bước chờ đều có cấu trúc — đóng cảnh (`.task` bị huỷ) là dừng cả tiếng nhảy lẫn cú kéo,
    // không còn tiếng nhảy / rung vang lên sau khi cảnh đã gỡ.
    // Một lần cho mỗi lần mở bảng (22/12): `.task` chạy lại khi quay về từ trang con (Nhiệm vụ, Hạng, Huy chương), nên
    // lần quay lại nào Koa cũng nhảy xuống kéo bảng lên lần nữa, ba giây mới bấm tiếp được.
    .task {
      guard !quiet, began == nil else { return }
      do {
        try await Task.sleep(for: .milliseconds(60))
        began = .now
        // tiếng nhảy theo đúng nhịp của hình: bật khỏi bục, chạm sàn, bật lần hai
        async let hops: Void = Self.hopSounds()
        try await Task.sleep(for: .seconds(KoaPull.peekEnd))
        tugs += 1
        KoaSound.boop()
        try await Task.sleep(for: .seconds(KoaPull.tugTwoStart - KoaPull.peekEnd))
        tugs += 1
        try await hops
      } catch {
        return
      }
    }
  }

  /// Tiếng nhảy theo nhịp hình; dừng khi bị huỷ.
  @MainActor private static func hopSounds() async throws {
    try await Task.sleep(for: .seconds(KoaPull.anticipate))
    KoaSound.play(.hop)
    try await Task.sleep(for: .seconds(KoaPull.hopOff))
    KoaSound.play(.land)
    try await Task.sleep(for: .seconds(KoaPull.land))
    KoaSound.play(.hop)
  }

  /// Đóng: chạy cảnh Koa nhảy về bục (hay chỉ trượt bảng xuống), xong mới gỡ cảnh khỏi phòng.
  private func leave() {
    guard leaving == nil else { return }
    leaving = .now
    if !quiet { KoaSound.play(.hop) }
    Task {
      try? await Task.sleep(for: .seconds(quiet ? KoaPull.quietLeave : KoaPull.leaveEnd))
      if !quiet { KoaSound.play(.land) }
      close()
    }
  }

  /// Tâm đầu Koa trên sân khấu, điểm trong khung tranh.
  private func head(_ w: Double) -> (x: Double, y: Double, scale: Double) {
    let k = w / StudioScene.width
    let zoom = lens.shot.zoom
    let cx = StudioScene.width / 2, cy = KoaParallax.anchorY
    let feet = cy + (lens.koa.y - cy) * zoom + lens.drop / k
    let x = cx + (lens.koa.x - cx) * zoom
    let scale = Self.heroScale * k * zoom * lens.koa.scale
    return (x * k, feet * k - 184 * scale, scale)
  }

  private func figure(_ s: KoaPull.Shot, width: Double, height: Double, side: CGFloat, t: Double) -> some View {
    let light = daytime
    return Canvas { ctx, _ in
      var c = ctx
      c.translateBy(x: side + s.x, y: s.y)
      c.rotate(by: .degrees(s.angle))
      c.scaleBy(x: s.scale * s.stretchX, y: s.scale * s.stretchY)
      c.translateBy(x: -120, y: -110)
      var o = KoaRender.Options()
      o.expression = gentle && s.expression == .tease ? .content : s.expression
      o.walk = s.walk
      o.t = t * 1000
      o.size = 240
      o.paper = light
      o.flat = light
      o.build = build
      o.worn = worn
      KoaCanvas.draw(KoaFigurePlans.plan(o), in: &c)
    }
    .frame(width: width, height: height)
    .allowsHitTesting(false)
  }

  /// Khung bảng cao đúng phần thấy trên màn (04/11: trước dư 60 điểm dưới mép màn nên cuối nội dung
  /// không cuộn tới được); nền kéo dài xuống để che lúc bảng nảy quá.
  private func panel(height: Double, top: Double, bottomInset: Double) -> some View {
    VStack(spacing: 0) {
      Capsule()
        .fill(DS.Color.mutedForeground.swiftUI.opacity(0.4))
        .frame(width: 40, height: 5)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .gesture(
          DragGesture()
            .onChanged { drag = max(0, $0.translation.height) }
            .onEnded { v in
              if v.translation.height > 90 { leave() } else { withAnimation(DSMotion.animation(DSMotion.drag, reduceMotion: reduceMotion)) { drag = 0 } }
            }
        )
      content
        .contentMargins(.bottom, bottomInset + 16, for: .scrollContent)
    }
    .frame(height: height, alignment: .top)
    .background(alignment: .top) {
      UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30)
        .fill(DS.Color.background.swiftUI)
        .frame(height: height + 80)
    }
    // màn rộng: thẻ gọn ở giữa, không trải hết bề ngang
    .frame(maxWidth: 620)
    .frame(maxWidth: .infinity)
    .offset(y: top)
    .accessibilityAddTraits(.isModal)
  }

  /// Hai tay lông bám mép bảng; kéo thì bóp lại.
  private func hands(_ w: Double, top: Double, grip: Double) -> some View {
    ForEach([-1.0, 1.0], id: \.self) { side in
      KoaPaw()
        .frame(width: 48 * (2 - grip), height: 34 * grip)
        .position(x: w / 2 + side * 78, y: top + 8)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private var bubble: some View {
    Text(verbatim: taunt)
      .font(.system(size: 14, weight: .semibold))
      .foregroundStyle(Color.black.opacity(0.85))
      .multilineTextAlignment(.center)
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(Color(red: 0.98, green: 0.96, blue: 0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .frame(maxWidth: 170)
      .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
      .allowsHitTesting(false)
      .accessibilityLabel(Text(verbatim: taunt))
  }
}

/// Cụm bụi ở chỗ chân chạm sàn.
private struct StudioDust: View {
  let t: Double
  let start: (x: Double, y: Double, scale: Double)
  let width: Double
  let height: Double

  var body: some View {
    Canvas { ctx, _ in
      let at = KoaPull.touchdown, age = (t - at) / 0.5
      guard age > 0, age < 1 else { return }
      let floor = KoaPull.landing(width: width, height: height)
      let spot = (x: floor.x, y: floor.y + 184 * start.scale)
      for i in 0..<5 {
        let a = Double(i) * 1.26 + at * 7
        let r = (10 + 12 * age) * (1 + Double(i % 2) * 0.4)
        let p = CGPoint(x: spot.x + cos(a) * 58 * age, y: spot.y + sin(a) * 14 * age - 12 * age)
        ctx.opacity = (1 - age) * 0.5
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 0.7, width: r * 2, height: r * 1.4)), with: .color(.white))
      }
    }
    .allowsHitTesting(false)
  }
}

/// Bàn tay Koa: cùng màu lông, ba vạch móng.
struct KoaPaw: View {
  var body: some View {
    ZStack(alignment: .bottom) {
      RoundedRectangle(cornerRadius: 17, style: .continuous)
        .fill(Color(red: 0.75, green: 0.78, blue: 0.81))
      RoundedRectangle(cornerRadius: 17, style: .continuous)
        .strokeBorder(Color(red: 0.54, green: 0.58, blue: 0.63), lineWidth: 1.5)
      HStack(spacing: 8) {
        ForEach(0..<3, id: \.self) { _ in
          Capsule().fill(Color(red: 0.54, green: 0.58, blue: 0.63)).frame(width: 2.5, height: 10)
        }
      }
      .padding(.bottom, 5)
    }
  }
}
