import ASCNDCore
import ASCNDDesignSystem
import CoreMotion
import SwiftUI

/// Khung phòng Koa trên một màn (22/12, iPad và iPhone Duo mở): tranh rộng `scene` điểm nằm giữa, tường và sàn vẽ tiếp
/// `side` điểm ra mỗi bên. Trên điện thoại `side` = 0 và phòng y như trước (`StudioTall.Wide`).
struct KoaRoomFrame: Equatable {
  var scene: CGFloat
  var side: CGFloat = 0
  /// Phần vẽ thêm mỗi bên, đơn vị phòng (`StudioTall.Wide.reach`).
  var reach = 0.0

  /// Điểm trên một đơn vị phòng.
  var k: CGFloat { scene / StudioScene.width }

  init(scene: CGFloat, side: CGFloat = 0, reach: Double = 0) {
    self.scene = scene
    self.side = side
    self.reach = reach
  }

  /// Khung cho màn `size`.
  init(screen size: CGSize) {
    let width = Double(size.width), height = Double(size.height)
    scene = StudioTall.Wide.scene(width: width, height: height)
    side = max(0, (size.width - scene) / 2)
    reach = StudioTall.Wide.reach(width: width, height: height)
  }
}

extension GraphicsContext {
  /// Vào toạ độ phòng trong một ảnh rộng hơn tranh `side` điểm mỗi bên. Trả về điểm trên một đơn vị phòng.
  @discardableResult
  mutating func enterRoom(_ canvas: CGSize, side: CGFloat, drop: Double = 0) -> Double {
    let k = Double(canvas.width - 2 * side) / StudioScene.width
    translateBy(x: side, y: drop)
    scaleBy(x: k, y: k)
    return k
  }
}

extension View {
  /// Ảnh vẽ tràn `side` điểm ra hai bên tranh mà khung bố cục vẫn là khung tranh: tâm phóng, chỗ đặt không đổi.
  func roomBleed(_ side: CGFloat, width: CGFloat, height: CGFloat) -> some View {
    frame(width: width + 2 * side, height: height).padding(.horizontal, -side)
  }
}

/// Phòng Koa nhiều lớp (01/11): mỗi lớp của `StudioScene.layers` là một ảnh tĩnh, chỉ dịch
/// theo máy quay. `Equatable` ở từng lớp: đồng hồ sân khấu chạy mà lớp không đổi thì không vẽ lại.
struct StudioLayers: View {
  let options: StudioScene.Options
  /// Độ rung của chậu cây (chỉ lớp đồ trên sàn đổi theo).
  let plantSway: Double
  let shot: KoaParallax.Shot
  let size: CGSize
  let light: Bool
  /// Sương xa của tranh gốc; khung dọc tự vẽ tường nên không cần.
  var showsHaze = true
  /// Màn rộng: vẽ tràn ra hai bên tranh (`KoaRoomFrame.side`), để đồ sát mép (quả bóng) không bị cắt.
  var side: CGFloat = 0

  private var k: Double { Double(size.width) / StudioScene.width }

  var body: some View {
    ZStack(alignment: .topLeading) {
      ForEach(StudioScene.layers) { layer in
        if showsHaze, layer.id == StudioScene.hazeBefore { haze }
        canvas(layer)
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  @ViewBuilder private func canvas(_ layer: StudioScene.Layer) -> some View {
    switch layer.kind {
    case .plain:
      image(layer).parallax(layer.plane, shot, k: k, anchor: anchor)
    case .props:
      image(layer, plantSway: plantSway).parallax(layer.plane, shot, k: k, anchor: anchor)
    case .floor:
      image(layer)
        .transformEffect(floorSkew)
        .parallaxLag(layer.plane)
    case .outside:
      // lớp ngoài trời trôi trong khung kính, khung kính đi cùng tường
      image(layer)
        .offset(x: (shot.shift(layer.plane.amp) - shot.shift(KoaParallax.Plane.wall.amp)) * k)
        .clipShape(WindowGlass())
        .parallax(.wall, shot, k: k, anchor: anchor)
    }
  }

  private func image(_ layer: StudioScene.Layer, plantSway: Double = 0) -> some View {
    var o = options
    o.plantSway = plantSway
    return StudioLayerImage(options: o, layer: layer.id, side: side).equatable()
      .roomBleed(side, width: size.width, height: size.height)
  }

  /// Hàng sàn sát tường dịch như tường, hàng gần người xem dịch nhiều nhất.
  private var floorSkew: CGAffineTransform {
    let c = -shot.pan * KoaParallax.floorSlope
    let tx = shot.shift(KoaParallax.floorBack.amp) * k - c * KoaParallax.floorBack.y * k
    return CGAffineTransform(a: 1, b: 0, c: c, d: 1, tx: tx, ty: 0)
  }

  /// Sương xa: lớp không khí trước tường, làm tường lùi ra sau đồ trên sàn.
  private var haze: some View {
    let tint = Color(hex: RoomLook.live(options).haze)
    let dense = light ? 0.16 : 0.07
    return LinearGradient(
      stops: [
        .init(color: tint.opacity(dense), location: 0), .init(color: tint.opacity(dense), location: 0.9),
        .init(color: tint.opacity(0), location: 1),
      ],
      startPoint: .top, endPoint: .bottom
    )
    .frame(width: size.width + 40, height: StudioScene.hazeBottom * k)
    .offset(x: -20)
    .parallax(.wall, shot, k: k, anchor: anchor)
  }

  private var anchor: UnitPoint {
    UnitPoint(x: 0.5, y: KoaParallax.anchorY * k / Double(size.height))
  }
}

/// Ảnh tĩnh của một lớp phòng.
private struct StudioLayerImage: View, Equatable {
  let options: StudioScene.Options
  let layer: String
  var side: CGFloat = 0

  var body: some View {
    let plan = StudioPlans.layer(options, layer)
    Canvas { ctx, canvas in
      var c = ctx
      c.enterRoom(canvas, side: side)
      KoaCanvas.draw(plan, in: &c)
    }
  }
}

/// Khung kính cửa sổ trong toạ độ phòng.
private struct WindowGlass: Shape {
  func path(in rect: CGRect) -> Path {
    let k = rect.width / StudioScene.width
    let w = StudioScene.window
    return Path(CGRect(x: w.x * k, y: w.y * k, width: w.width * k, height: w.height * k))
  }
}

extension View {
  /// Đặt view lên một tầng của máy quay.
  func parallax(_ plane: KoaParallax.Plane, _ shot: KoaParallax.Shot, k: Double, anchor: UnitPoint) -> some View {
    scaleEffect(shot.scale(plane.amp), anchor: anchor)
      .offset(x: shot.shift(plane.amp) * k)
      .parallaxLag(plane)
  }

  /// Cuộn trang: tầng xa trễ lại. `visualEffect` tính lúc cuộn, không dựng lại view.
  @ViewBuilder func parallaxLag(_ plane: KoaParallax.Plane) -> some View {
    if plane.lag == 0 {
      self
    } else {
      modifier(ParallaxLag(lag: plane.lag))
    }
  }
}

/// Máy quay của đoạn diễn sửa đồ dời cả phòng — khung trong vùng cuộn đổi theo, nên tắt độ trễ lúc diễn
/// (nếu không, tầng tường tưởng đang cuộn mà trôi lệch khỏi lớp diễn).
private struct ParallaxLag: ViewModifier {
  let lag: Double
  @Environment(\.koaCameraRolling) private var rolling

  func body(content: Content) -> some View {
    content.visualEffect { content, proxy in
      content.offset(y: rolling ? 0 : max(0, -proxy.frame(in: .scrollView(axis: .vertical)).minY) * lag)
    }
  }
}

extension EnvironmentValues {
  @Entry var koaCameraRolling = false
}

/// Độ nghiêng điện thoại, đọc từng khung theo đồng hồ của sân khấu.
@MainActor
final class KoaTiltSensor {
  private let motion = CMMotionManager()
  private var tilt = KoaParallax.Tilt()
  private var on = false
  #if DEBUG
    /// Soát trên simulator (không có con quay): `-koaSwing` lắc máy quay hai đầu đều đặn.
    private static let swing = ProcessInfo.processInfo.arguments.contains("-koaSwing")
  #endif

  /// Giá trị −1…1 của khung này.
  func read(_ dt: Double, at now: Double) -> Double {
    #if DEBUG
      if Self.swing { return sin(now * 1.2) }
    #endif
    if !on {
      guard motion.isDeviceMotionAvailable, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return 0 }
      motion.deviceMotionUpdateInterval = 1.0 / 30
      motion.startDeviceMotionUpdates()
      on = true
    }
    if let m = motion.deviceMotion { tilt.step(dt, roll: m.attitude.roll) }
    return tilt.value
  }

  /// Cú nghiêng / lắc mạnh của máy trong khung này: tốc độ xoay quanh trục dọc màn (rad/s) vượt
  /// `joltRate` → độ mạnh 0…1 và chiều (dấu). `nil` khi máy cầm yên hay chưa có cảm biến. Có quãng nghỉ
  /// `joltGap` để một lần lắc không đẩy đèn nhiều lần.
  static let joltRate = 2.2
  static let joltGap = 0.8
  private var lastJolt = -Double.infinity
  func jolt(at now: Double) -> (strength: Double, direction: Double)? {
    guard on, let r = motion.deviceMotion?.rotationRate, now - lastJolt > Self.joltGap else { return nil }
    let rate = abs(r.y) > abs(r.z) ? r.y : r.z
    guard abs(rate) > Self.joltRate else { return nil }
    lastJolt = now
    return (min(1, 0.45 + (abs(rate) - Self.joltRate) / 4), rate < 0 ? -1 : 1)
  }

  /// Rời màn / ra nền: tắt cảm biến. Lần sau lấy lại tư thế cầm làm giữa.
  func stop() {
    guard on else { return }
    motion.stopDeviceMotionUpdates()
    on = false
    tilt.reset()
  }
}

/// Phòng khung dọc theo mock đã duyệt (`StudioTall`): vẽ mới tường, cửa sổ, trời, thành phố, sàn và
/// đèn, mỗi thứ một tầng máy quay. Kệ, cây, bục, bảng số do `MascotStage` vẽ đè lên, nên đồ phòng đã
/// mua và đường đi của Koa giữ nguyên. Gác mái nằm bên phải; đi ngủ thì cả hai lia ngang cùng sân khấu.
struct StudioTallRoom: View {
  /// Tranh gốc hạ xuống bao nhiêu điểm.
  let drop: CGFloat
  let room: KoaRoomFrame
  let lens: KoaLens
  /// Món đang hỏng (`KoaBreakage`, cảnh A — Kiệt duyệt 06/11).
  var broken: KoaBreakage.Item?
  /// Đoạn diễn sửa bảng neon đang chạy: bảng tối / sáng lại, tia lửa, lấp lánh vẽ ở tầng tường.
  var neonRepair: (start: Date, shots: [KoaRepairScene.Shot])?
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(KoaBedroomView.lampKey) private var lampOff = false
  @State private var motes = StudioMotes()

  /// Thời tiết ngoài cửa sổ hôm nay (Kiệt chọn A 23/11: theo mùa, cố định theo ngày). DEBUG: `-koaWeather rain`.
  private var weather: KoaWeather {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaWeather"), i + 1 < args.count, let w = KoaWeather(rawValue: args[i + 1]) { return w }
    #endif
    return KoaWeather.of(Date.now, window: lens.options.decor["window"])
  }

  /// Cùng đường lia với sân khấu; không lia khi Giảm chuyển động hay phòng ngủ hiện ngay (`KoaLens.instant`).
  private var pan: Animation? {
    if reduceMotion || lens.instant { return nil }
    return .timingCurve(0.42, 0, 0.58, 1, duration: KoaBedtime.pan)
  }

  var body: some View {
    GeometryReader { g in
      let width = g.size.width
      let asleep = lens.bedroom
      ZStack(alignment: .topLeading) {
        studio(g.size, paused: reduceMotion || asleep)
          .offset(x: asleep ? -width : 0)
        StudioAttic(light: scheme == .light, drop: Double(drop), side: room.side, reach: room.reach).equatable()
          // tắt đèn tối cả phần gác mái: chỉ tranh tối thì lộ vệt ngang ở hai mép tranh
          .overlay {
            Color.black.opacity(lampOff ? KoaBedroom.lampOffDim(light: scheme == .light) : 0)
              .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: lampOff)
          }
          .offset(x: asleep ? 0 : width)
        // mảng tường tiền cảnh của cảnh đi ngủ: sân khấu tự vẽ phần của nó, đây là phần trên và dưới
        let wall = KoaBedroom.wallColor(light: scheme == .light)
        let edge = KoaBedroom.wallEdge * room.k, body = KoaBedtime.wall * room.k
        Color(hex: wall.body)
          .overlay(alignment: .leading) { Color(hex: wall.edge).frame(width: edge) }
          .overlay(alignment: .trailing) { Color(hex: wall.edge).frame(width: edge) }
          .frame(width: body, height: g.size.height)
          .offset(x: asleep ? -body - 1 : width + 1)
      }
      .frame(width: width, height: g.size.height, alignment: .topLeading)
      .clipped()
      // cùng đường cong với sân khấu, để cả màn lia như một khung hình
      .animation(pan, value: asleep)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func studio(_ size: CGSize, paused: Bool) -> some View {
    let k = Double(room.k)
    let options = lens.options
    let bays = StudioTall.Wide.bays(options, reach: room.reach)
    let live = RoomLook.live(options)
    return TimelineView(.animation(paused: paused)) { timeline in
      let shot = lens.shot
      // truyền giờ vào: view con đọc đồng hồ tự nó thì SwiftUI thấy tham số không đổi, không vẽ lại
      let t = timeline.date.timeIntervalSinceReferenceDate
      ZStack(alignment: .topLeading) {
        // đèn chỉ lắc khi bị chạm / máy nghiêng mạnh (`KoaLens.lamp`); chùm sáng lắc cùng, bụi trong chùm thì
        // KHÔNG (Kiệt 23/11: "bụi bị lắc lư theo đèn" — bụi lơ lửng trong phòng, không treo vào đèn)
        let swing = Angle.degrees(lens.lamp.angle(at: t))
        let pivot = UnitPoint(
          x: (Double(room.side) + StudioTall.lampPivot.x * k) / Double(size.width),
          y: (Double(drop) + StudioTall.lampPivot.y * k) / Double(size.height))
        ForEach(StudioTall.layers) { layer in
          let swings = layer.id == "cone" || layer.id == "lamp"
          StudioTallImage(options: options, layer: layer.id, drop: Double(drop), side: room.side, reach: room.reach).equatable()
            .frame(width: size.width, height: size.height)
            .rotationEffect(swings ? swing : .zero, anchor: pivot)
            .offset(x: shot.shift(layer.plane.amp) * k)
          // đồ động chen đúng tầng: mây sau thành phố, đèn nhà trên thành phố, bụi trong chùm đèn
          // cửa sổ đã mua (#799-B): ô cửa vòm là cảnh của món — không mây, không đèn nhà của thành phố trôi lên đó;
          // thời tiết (mưa / tuyết / sương / vệt trăng biển) thì vẫn có. Giảm chuyển động: trời đứng yên một khung.
          let outside = layer.id == "sky" || layer.id == "city"
          if outside || (!reduceMotion && layer.id == "lamp") {
            StudioLive(
              t: reduceMotion && outside ? 12 : t, layer: layer.id, night: !options.light, drop: Double(drop), k: k, side: room.side,
              bays: bays, lamp: options.lamp, dust: options.dust, weather: weather, window: options.decor["window"],
              lit: Color(hex: live.lit), box: motes)
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
          }
          if layer.id == "wall", broken == .neon, let broken {
            StudioBroken(item: broken, t: reduceMotion ? 0 : t, drop: Double(drop), k: k, side: room.side)
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
          }
          if layer.id == "wall", let run = neonRepair, let shot = KoaRepairLayer.shot(run.shots, at: timeline.date, start: run.start) {
            Canvas { ctx, _ in
              var c = ctx
              c.translateBy(x: room.side, y: Double(drop))
              c.scaleBy(x: k, y: k)
              KoaRepairLayer.drawNeon(&c, shot.neon)
            }
            .frame(width: size.width, height: size.height)
          }
          if !reduceMotion, layer.id == "wall", !options.light, broken != .neon, neonRepair == nil {
            StudioNeon(t: t, drop: Double(drop), k: k, side: room.side, neon: Color(hex: live.neon))
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
          }
        }
      }
      .scaleEffect(shot.zoom, anchor: UnitPoint(x: 0.5, y: (KoaParallax.anchorY * k + Double(drop)) / Double(size.height)))
    }
  }
}

/// Những thứ nhỏ làm phòng sống: mây trôi ngoài cửa sổ, đèn nhà bật tắt, bụi bay trong chùm đèn.
/// Vẽ thẳng bằng Canvas, không qua bộ dựng cảnh, nên nhẹ dù chạy mỗi khung.
private struct StudioLive: View {
  let t: Double
  let layer: String
  let night: Bool
  let drop: Double
  let k: Double
  /// Màn rộng: tranh bắt đầu sau `side` điểm, và các ô cửa thêm (`StudioTall.Wide.bays`).
  var side: CGFloat = 0
  var bays: [Double] = []
  let lamp: Bool
  /// Mức bụi của phòng 0…3: bụi xám lơ lửng khắp phòng, bẩn càng nhiều.
  var dust = 0
  /// Thời tiết hôm nay (`KoaWeather`) và cửa sổ đã mua (`nil` = thành phố).
  var weather = KoaWeather.clear
  var window: String?
  /// Màu đèn nhà của chủ đề.
  var lit = Color(red: 1, green: 0.8, blue: 0.45)
  let box: StudioMotes

  var body: some View {
    let motes = layer == "lamp" ? box.advance(t: t, dust: dust, lamp: lamp) : []
    Canvas { ctx, _ in
      var c = ctx
      c.translateBy(x: side, y: drop)
      c.scaleBy(x: k, y: k)
      // trời của các ô thêm: cùng thời tiết, lệch giờ để mây và mưa không chép y ô bên cạnh
      func eachBay(_ draw: (inout GraphicsContext, Double) -> Void) {
        for (i, dx) in bays.enumerated() {
          var w = c
          w.translateBy(x: dx, y: 0)
          draw(&w, t + 37 * Double(i + 1))
        }
      }
      switch layer {
      case "sky":
        var w = c
        StudioWeather.sky(&w, t: t, weather: weather, night: night, bought: window != nil)
        eachBay { StudioWeather.sky(&$0, t: $1, weather: weather, night: night, bought: false) }
      case "city":
        // từng ô đèn tắt bật theo nhịp riêng, không đồng loạt (chỉ thành phố, ban đêm)
        if night, window == nil {
          var l = c
          for (i, w) in [(236.0, 70.0), (292, 30), (298, 74), (330, 100), (358, 60), (204, 110)].enumerated() {
            let on = sin(t * (0.21 + Double(i) * 0.07) + Double(i) * 1.9) > -0.2
            l.opacity = on ? 0.95 : 0
            l.fill(Path(CGRect(x: w.0, y: w.1, width: 5, height: 7)), with: .color(lit))
          }
        }
        var w = c
        StudioWeather.outside(&w, t: t, weather: weather, night: night, window: window)
        eachBay { StudioWeather.outside(&$0, t: $1, weather: weather, night: night, window: nil) }
      default:
        // trong chùm đèn hạt bắt sáng nên rõ, ngoài chùm chỉ thoáng thấy
        for m in motes {
          let spread = 30 + (m.y + 54) * 0.2
          let lit = lamp ? min(1, max(0, (spread - abs(m.x - 195)) / 22)) : 0
          let r = 0.5 + m.size * 0.9
          c.opacity = (lit * 0.55 + (1 - lit) * (night ? 0.1 : 0.18)) * m.fade
          c.fill(
            Path(ellipseIn: CGRect(x: m.x - r, y: m.y - r, width: r * 2, height: r * 2)),
            with: .color(
              lit > 0.4 ? Color(red: 1, green: 0.9, blue: 0.72)
                : night ? Color(red: 0.8, green: 0.76, blue: 0.7) : Color(red: 0.55, green: 0.47, blue: 0.38)))
        }
      }
    }
  }
}

/// Bụi của phòng và bụi trong chùm đèn, sống qua các khung. Vẽ lại mỗi khung nên chỉ giữ ít hạt.
@MainActor
final class StudioMotes {
  private var room = KoaMotes(count: 0, x: -10...400, y: -160...470, seed: 3)
  private var beam = KoaMotes(count: 14, x: 150...240, y: -40...300, seed: 7)
  private var last: Double?

  func advance(t: Double, dust: Int, lamp: Bool) -> [KoaMotes.Mote] {
    let dt = min(0.1, max(0, t - (last ?? t)))
    last = t
    room.resize(dust * 16)
    room.step(dt, t: t)
    guard lamp else { return room.motes }
    // bẩn hơn thì nhiều hạt trong vệt đèn hơn — mọi hạt đều trôi (04/11: bỏ hạt vẽ chết của mock)
    beam.resize(14 + dust * 8)
    beam.step(dt, t: t)
    return room.motes + beam.motes
  }
}

/// Đồ hỏng trong phòng (`KoaBreakage`, cảnh A duyệt 06/11): neon tắt nửa bảng + vết nứt, thỉnh thoảng loé
/// tia lửa; bảng streak tắt màn + nứt; sân khấu nứt một vệt; sàn bật một tấm ván. Vẽ thẳng bằng Canvas theo toạ độ
/// phòng (390 điểm ngang), cùng `drop` với tranh khung dọc.
struct StudioBroken: View {
  let item: KoaBreakage.Item
  let t: Double
  let drop: Double
  let k: Double
  var side: CGFloat = 0
  /// Căn phòng đang vẽ: tấm sàn bật lên cùng vật liệu với sàn đang dùng.
  var room = StudioScene.Options()

  /// Khung các món trong toạ độ phòng.
  static let board = CGRect(x: RoomPanel.rect.x + 2, y: RoomPanel.rect.y + 2, width: RoomPanel.rect.w - 4, height: RoomPanel.rect.h - 4)
  static let stage = (x: 195.0, y: 411.5, rx: 137.0, ry: 30.5)

  var body: some View {
    Canvas { ctx, _ in
      var c = ctx
      c.translateBy(x: side, y: drop)
      c.scaleBy(x: k, y: k)
      let ink = GraphicsContext.Shading.color(Color(red: 0.07, green: 0.07, blue: 0.09))
      func crack(_ pts: [CGPoint], width: Double = 2.2) {
        var p = Path()
        p.addLines(pts)
        c.stroke(p, with: ink, lineWidth: width)
        c.stroke(p.offsetBy(dx: 0.6, dy: 0.6), with: .color(.white.opacity(0.35)), lineWidth: 0.7)
      }
      // tia lửa nhỏ thỉnh thoảng loé (vài phần mười giây mỗi ~4 giây)
      let spark = sin(t * 1.6) * sin(t * 7.3) > 0.82
      switch item {
      case .neon:
        Self.neonBroken(&c, opacity: 1)
        if spark { sparkle(&c, at: CGPoint(x: StudioTall.sign.x + StudioTall.sign.w - 14, y: StudioTall.sign.y + 10)) }
      case .board:
        let r = Self.board
        c.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(.black.opacity(0.62)))
        crack([CGPoint(x: r.minX + 10, y: r.minY + 6), CGPoint(x: r.midX - 4, y: r.midY), CGPoint(x: r.midX + 6, y: r.midY + 6),
               CGPoint(x: r.maxX - 12, y: r.maxY - 6)])
        // màn hình chập chờn sọc nhiễu
        if spark {
          for i in 0..<4 {
            let y = r.minY + 8 + Double(i) * 12
            c.fill(Path(CGRect(x: r.minX + 4, y: y, width: r.width - 8, height: 2)), with: .color(.white.opacity(0.35)))
          }
        }
      case .stage:
        Self.stageCrack(&c, opacity: 1)
        Self.darkRim(&c, opacity: 1)
      case .floor:
        Self.plank(&c, angle: KoaRepairScene.Floor.plankPx.raise, room: room)
      }
    }
  }

  /// Vết nứt trên mặt bục — đúng vết của storyboard D (`KoaRepairScene.Stage.crack`), để lúc hỏng và lúc
  /// Koa sửa là một vết.
  static func stageCrack(_ c: inout GraphicsContext, opacity: Double) {
    let u = KoaRepairScene.pxPerUnit
    var g = c
    g.opacity = opacity
    var p = Path()
    p.addLines(KoaRepairScene.Stage.crack.map { CGPoint(x: $0.x, y: $0.y) })
    let ink = GraphicsContext.Shading.color(Color(red: 0.16, green: 0.11, blue: 0.07))
    g.stroke(p, with: ink, style: StrokeStyle(lineWidth: 7 / u, lineCap: .round, lineJoin: .round))
    g.stroke(p.offsetBy(dx: 2 / u, dy: 3 / u), with: .color(Color(red: 0.85, green: 0.71, blue: 0.54).opacity(0.7)), lineWidth: 2 / u)
    for b in KoaRepairScene.Stage.branches {
      var q = Path()
      q.addLines(b.map { CGPoint(x: $0.x, y: $0.y) })
      g.stroke(q, with: ink, style: StrokeStyle(lineWidth: 4 / u, lineCap: .round))
    }
  }

  /// Tấm ván sau bục (storyboard E): cùng màu sàn (lấy mẫu ảnh phòng). Bật: lộ cạnh ván + khe tối; nằm phẳng:
  /// chỉ còn đường ráp mảnh liền với sàn. Đầu phải dính sàn, đầu trái nhấc lên `angle` độ.
  static func plank(_ c: inout GraphicsContext, angle: Double, room: StudioScene.Options) {
    let tone = RoomGround.panel(room)
    let F = KoaRepairScene.Floor.self, u = KoaRepairScene.pxPerUnit
    let pv = KoaRepairScene.room(F.pivotPx.x, F.pivotPx.y)
    let len = F.plankPx.length / u, h = 14 / u, top = pv.y - 10 / u, x0 = pv.x - len
    let face = CGRect(x: x0, y: top, width: len, height: h)
    let dark = Color(hex: tone.edge)
    guard angle >= 0.3 else {
      c.stroke(Path(face), with: .color(Color(hex: tone.edge).opacity(0.55)), lineWidth: 1.6 / u)
      return
    }
    c.fill(Path(face), with: .color(Color(red: 0.23, green: 0.16, blue: 0.11).opacity(0.85 * min(1, angle / 6))))   // khe tối
    var g = c
    g.translateBy(x: pv.x, y: top + h)
    g.rotate(by: .degrees(angle))
    g.translateBy(x: -pv.x, y: -(top + h))
    g.fill(Path(CGRect(x: x0, y: top + h, width: len, height: 9 / u)), with: .color(dark))                          // cạnh ván
    g.fill(Path(face), with: .color(Color(hex: tone.face)))
    g.stroke(Path(face), with: .color(dark), lineWidth: 2 / u)
    var grain = Path()
    grain.move(to: CGPoint(x: x0 + 20 / u, y: top + 7 / u))
    grain.addLine(to: CGPoint(x: pv.x - 30 / u, y: top + 7 / u))
    g.stroke(grain, with: .color(Color(hex: tone.line).opacity(0.7)), lineWidth: 1.5 / u)
    g.fill(Path(ellipseIn: CGRect(x: x0 + 4 / u, y: top + h + 6 / u, width: 20 / u, height: 6 / u)), with: .color(Color(red: 0.16, green: 0.11, blue: 0.07).opacity(0.4)))
  }

  /// Bảng neon tắt + vết nứt — đúng hình storyboard A (`KoaRepairScene.Neon`), để lúc hỏng và lúc Koa sửa là một.
  static func neonBroken(_ c: inout GraphicsContext, opacity: Double) {
    let N = KoaRepairScene.Neon.self, u = KoaRepairScene.pxPerUnit
    let o = KoaRepairScene.room(N.signPx.x, N.signPx.y)
    c.fill(Path(roundedRect: CGRect(x: o.x, y: o.y, width: N.signPx.w / u, height: N.signPx.h / u), cornerRadius: 40 / u),
           with: .color(.black.opacity(0.58 * opacity)))
    var p = Path()
    p.addLines(N.crackPx.map { let q = KoaRepairScene.room($0.0, $0.1); return CGPoint(x: q.x, y: q.y) })
    c.stroke(p, with: .color(Color(red: 0.07, green: 0.07, blue: 0.07).opacity(opacity)), lineWidth: 10 / u)
    c.stroke(p, with: .color(.white.opacity(0.5 * opacity)), lineWidth: 3 / u)
  }

  /// Vành đèn của bục tắt một đoạn.
  static func darkRim(_ c: inout GraphicsContext, opacity: Double) {
    let st = stage
    var arc = Path()
    arc.addArc(center: .zero, radius: 1, startAngle: .degrees(20), endAngle: .degrees(70), clockwise: false)
    let m = CGAffineTransform(translationX: st.x, y: st.y).scaledBy(x: st.rx, y: st.ry)
    c.stroke(arc.applying(m), with: .color(.black.opacity(0.55 * opacity)), lineWidth: 4)
  }

  private func sparkle(_ c: inout GraphicsContext, at p: CGPoint) {
    var s = Path()
    let r = 7.0
    s.addLines([CGPoint(x: p.x, y: p.y - r), CGPoint(x: p.x + r * 0.25, y: p.y - r * 0.25), CGPoint(x: p.x + r, y: p.y),
                CGPoint(x: p.x + r * 0.25, y: p.y + r * 0.25), CGPoint(x: p.x, y: p.y + r), CGPoint(x: p.x - r * 0.25, y: p.y + r * 0.25),
                CGPoint(x: p.x - r, y: p.y), CGPoint(x: p.x - r * 0.25, y: p.y - r * 0.25)])
    s.closeSubpath()
    c.fill(s, with: .color(Color(red: 1, green: 0.84, blue: 0.29)))
  }
}

/// Quầng sáng sau bảng neon, chập chờn như đèn thật: thở chậm, thỉnh thoảng sụt một nhịp.
struct StudioNeon: View {
  let t: Double
  let drop: Double
  let k: Double
  var side: CGFloat = 0
  /// Màu ống neon của chủ đề.
  var neon = Color(red: 1, green: 0.6, blue: 0.32)

  /// Đèn đang sụt một nhịp (cùng đồng hồ `timeIntervalSinceReferenceDate`) — tiếng rè theo đây.
  static func dips(at t: Double) -> Bool { sin(t * 0.73) * sin(t * 2.9) > 0.86 }

  var body: some View {
    let s = StudioTall.sign
    let dip = Self.dips(at: t)
    let glow = (0.3 + 0.08 * sin(t * 1.4)) * (dip ? 0.35 : 1)
    Canvas { ctx, _ in
      var c = ctx
      c.translateBy(x: side, y: drop)
      c.scaleBy(x: k, y: k)
      c.opacity = glow
      c.fill(
        Path(ellipseIn: CGRect(x: s.x - 30, y: s.y - 26, width: s.w + 60, height: s.h + 52)),
        with: .radialGradient(
          Gradient(colors: [neon, .clear]),
          center: CGPoint(x: s.x + s.w / 2, y: s.y + s.h / 2), startRadius: 20, endRadius: (s.w + 60) / 2))
    }
  }
}

/// Gác mái khung dọc, vẽ một lần.
private struct StudioAttic: View, Equatable {
  let light: Bool
  let drop: Double
  var side: CGFloat = 0
  var reach = 0.0

  var body: some View {
    let plan = StudioPlans.attic(light: light, reach: reach)
    Canvas { ctx, canvas in
      var c = ctx
      c.enterRoom(canvas, side: side, drop: drop)
      KoaCanvas.draw(plan, in: &c)
    }
  }
}

/// Ảnh tĩnh của một lớp phần vẽ mới.
private struct StudioTallImage: View, Equatable {
  let options: StudioScene.Options
  let layer: String
  let drop: Double
  var side: CGFloat = 0
  var reach = 0.0

  var body: some View {
    let plan = StudioPlans.tall(options, layer, reach: reach)
    Canvas { ctx, canvas in
      var c = ctx
      if layer == "cone" { c.addFilter(.blur(radius: StudioTall.coneBlur * Double(canvas.width - 2 * side) / StudioScene.width)) }
      c.enterRoom(canvas, side: side, drop: drop)
      KoaCanvas.draw(plan, in: &c)
    }
  }
}

/// Khung máy quay cho phần vẽ mới, nằm ngoài sân khấu nên đọc qua ô nhớ. `bedroom` và `options` được
/// theo dõi, phần còn lại đổi mỗi khung.
@MainActor @Observable
final class KoaLens {
  /// Koa đang ở phòng ngủ: tường cao và sàn đổi theo.
  var bedroom = false
  /// Phòng ngủ hiện ngay, không lia (mở phòng giữa giờ ngủ, 21/12). Tắt khi Koa dậy để cảnh lia về vẫn chạy.
  var instant = false
  /// Tuỳ chọn của phòng đang hiện, để phần vẽ mới cùng theme và đồ phòng.
  var options = StudioScene.Options()
  @ObservationIgnored var shot = KoaParallax.Shot()
  /// Chân Koa (toạ độ phòng) và cỡ theo độ sâu: cảnh kéo thẻ bắt đầu đúng từ đây.
  @ObservationIgnored var koa = (x: StudioScene.stageMark.x, y: StudioScene.stageMark.y, scale: 1.0)
  /// Tranh hạ xuống bao nhiêu điểm trong khung dọc.
  @ObservationIgnored var drop: CGFloat = 0
  /// Đèn trần: lắc khi bị chạm hay máy nghiêng mạnh, tắt dần (Kiệt 23/11).
  @ObservationIgnored var lamp = StudioTall.LampSwing()
}

extension View {
  /// Phòng bám bụi thì hơi xám (Kiệt 04/11): nhạt màu và kém tương phản một chút theo mức bụi
  /// 0…3. Chỉ phòng và đồ vật, Koa giữ màu.
  func koaDustFilm(_ level: Int) -> some View {
    let n = Double(min(max(level, 0), 3))
    return saturation(1 - 0.1 * n).contrast(1 - 0.03 * n)
  }
}
