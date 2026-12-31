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
  var ballOut = false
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

  /// Quả bóng đang ở trong cảnh diễn của Koa: lớp đồ đạc bỏ nó ra.
  private func props(_ o: StudioScene.Options) -> StudioScene.Options {
    guard ballOut, o.decor["plants"] == nil else { return o }
    var o = o
    o.omit.formUnion(StudioScene.ballElements)
    return o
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
    var o = layer.kind == .props ? props(options) : options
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
  /// Người dùng tắt chiều sâu của phòng (Kiệt 28/12). Mặc định bật nên lưu "đã tắt".
  nonisolated static let offKey = "koa.spatial.off"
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
  /// Các tấm trên biển quảng cáo ở nóc nhà (chỉ sân thượng dùng).
  var posters: [RoofSign] = [.logo]
  /// Ánh sáng ba tầng (`RoomLight`). Đoạn diễn sửa đồ tự vẽ lại đồ vật theo màu gốc nên lúc ấy tắt.
  var graded = true
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage(KoaBedroomView.lampKey) private var lampOff = false
  @State private var motes = StudioMotes()

  /// Thời tiết ngoài cửa sổ hôm nay (Kiệt chọn A 23/11: theo mùa, cố định theo ngày). DEBUG: `-koaWeather rain`.
  private var weather: KoaWeather { Self.weather(lens.options) }

  static func weather(_ room: StudioScene.Options) -> KoaWeather {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-koaWeather"), i + 1 < args.count, let w = KoaWeather(rawValue: args[i + 1]) { return w }
    #endif
    // núi thì mưa mùa đông thành tuyết
    return KoaWeather.of(Date.now, window: RoomScene.of(room) == .cabin ? "mountain" : room.decor["window"])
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
    let light = RoomLight.of(options, clear: weather == .clear, neon: broken != .neon)
    return TimelineView(.animation(paused: paused)) { timeline in
      let shot = lens.shot
      // truyền giờ vào: view con đọc đồng hồ tự nó thì SwiftUI thấy tham số không đổi, không vẽ lại
      let t = timeline.date.timeIntervalSinceReferenceDate
      // bối cảnh có nhiều thứ động hơn: 30 khung/giây là đủ mượt, tham số không đổi thì SwiftUI bỏ qua khung ấy
      let beat = RoomScene.of(options) == nil ? t : (t * 30).rounded(.down) / 30
      ZStack(alignment: .topLeading) {
        // đèn chỉ lắc khi bị chạm / máy nghiêng mạnh (`KoaLens.lamp`); chùm sáng lắc cùng, bụi trong chùm thì
        // KHÔNG (Kiệt 23/11: "bụi bị lắc lư theo đèn" — bụi lơ lửng trong phòng, không treo vào đèn)
        let swing = Angle.degrees(lens.lamp.angle(at: t))
        let pivot = UnitPoint(
          x: (Double(room.side) + StudioTall.lampPivot.x * k) / Double(size.width),
          y: (Double(drop) + StudioTall.lampPivot.y * k) / Double(size.height))
        ForEach(StudioTall.layers) { layer in
          let swings = layer.id == "cone" || layer.id == "lamp"
          StudioTallImage(options: options, layer: layer.id, drop: Double(drop), side: room.side, reach: room.reach, sun: weather == .clear ? 1 : 0.15).equatable()
            .frame(width: size.width, height: size.height)
            .rotationEffect(swings ? swing : .zero, anchor: pivot)
            .offset(x: shot.shift(layer.plane.amp) * k)
          // đồ động chen đúng tầng: mây sau thành phố, đèn nhà trên thành phố, bụi trong chùm đèn
          // cửa sổ đã mua (#799-B): ô cửa vòm là cảnh của món — không mây, không đèn nhà của thành phố trôi lên đó;
          // thời tiết (mưa / tuyết / sương / vệt trăng biển) thì vẫn có. Giảm chuyển động: trời đứng yên một khung.
          let outside = layer.id == "sky" || layer.id == "city"
          if outside || (!reduceMotion && layer.id == "lamp") {
            StudioLive(
              t: reduceMotion && outside ? 12 : beat, layer: layer.id, night: !options.light, drop: Double(drop), k: k, side: room.side,
              bays: bays, lamp: options.lamp, dust: options.dust, weather: weather, window: options.decor["window"],
              lit: Color(hex: live.lit), room: options, reach: room.reach, still: reduceMotion, posters: posters, box: motes)
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
          }
          // sáng xa nằm SAU khung cửa và tường; sáng của tường, sàn nằm dưới chùm đèn
          if layer.id == "city" || layer.id == "sides" {
            KoaRoomLight(light: light, depth: layer.id == "city" ? .far : .middle, k: k, drop: Double(drop), side: Double(room.side)).equatable()
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.id == "city" ? layer.plane.amp : KoaParallax.Plane.wall.amp) * k)
              .opacity(graded ? 1 : 0)
              .animation(DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion), value: graded)
          }
          if layer.id == "wall", broken == .neon, let broken {
            StudioBroken(item: broken, t: reduceMotion ? 0 : t, drop: Double(drop), k: k, side: room.side)
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
              .transition(.identity)
          }
          if layer.id == "wall", let run = neonRepair, let shot = KoaRepairLayer.shot(run.shots, at: timeline.date, start: run.start) {
            Canvas { ctx, _ in
              var c = ctx
              c.translateBy(x: room.side, y: Double(drop))
              c.scaleBy(x: k, y: k)
              KoaRepairLayer.drawNeon(&c, shot.neon)
            }
            .frame(width: size.width, height: size.height)
            .transition(.identity)
          }
          if !reduceMotion, layer.id == "wall", !options.light, broken != .neon, neonRepair == nil {
            StudioNeon(t: t, drop: Double(drop), k: k, side: room.side, neon: Color(hex: live.neon))
              .frame(width: size.width, height: size.height)
              .offset(x: shot.shift(layer.plane.amp) * k)
              .transition(.identity)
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
  /// Căn phòng đang vẽ: bối cảnh khác có khung trời khác (`RoomScene.panes`).
  var room = StudioScene.Options()
  var reach = 0.0
  /// Giảm chuyển động: trời đứng yên một khung, không có tàu chạy.
  var still = false
  var posters: [RoofSign] = []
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
      if let scene = RoomScene.of(room), layer != "lamp" {
        backdrop(&c, scene)
        return
      }
      switch layer {
      case "sky":
        var w = c
        StudioWeather.sky(&w, t: t, weather: weather, night: night, bought: window != nil)
        eachBay { StudioWeather.sky(&$0, t: $1, weather: weather, night: night, bought: false) }
      case "city":
        if window == nil {
          for (i, dx) in ([0] + bays).enumerated() {
            var l = c
            l.translateBy(x: dx, y: 0)
            WindowCityLive.draw(&l, t: t, variant: i, night: night, weather: weather, lit: lit)
          }
        }
        var w = c
        StudioWeather.outside(&w, t: t, weather: weather, night: night, window: window)
        eachBay { StudioWeather.outside(&$0, t: $1, weather: weather, night: night, window: nil) }
      default:
        if RoomScene.of(room) == .cabin { KoaCanvas.draw(LivePlans.fire(t: t, light: !night), in: &c) }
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

extension StudioLive {
  /// Phần động ngoài trời của một bối cảnh: mây, mưa, tuyết, sương trong khung trời của nó; cực quang trên hồ; tàu và đèn
  /// báo của thành phố.
  private func backdrop(_ c: inout GraphicsContext, _ scene: RoomScene) {
    let air = scene.panes(room, reach: reach, falling: false)
    if layer == "sky" {
      if scene == .cabin, night, weather == .clear {
        let plan = LivePlans.aurora(t: t, reach: 110 + reach)
        for pane in air {
          var soft = c
          soft.clip(to: Path { p in p.addLines(pane.clip.map { CGPoint(x: $0.x, y: $0.y) }); p.closeSubpath() })
          soft.addFilter(.blur(radius: 4 * k))
          let m = RoomScene.vista
          soft.concatenate(CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]))
          soft.drawLayer { KoaCanvas.draw(plan, in: &$0) }
        }
      }
      for (i, pane) in air.enumerated() {
        var w = c
        StudioWeather.sky(&w, t: t + 37 * Double(i), weather: weather, night: night, bought: false, pane: pane)
      }
      return
    }
    if scene == .rooftop { street(&c) } else { lake(&c) }
    let window = scene == .cabin ? "mountain" : nil
    for (i, pane) in air.enumerated() {
      var w = c
      StudioWeather.outside(&w, t: t + 37 * Double(i), weather: weather, night: night, window: window, pane: pane, part: .air)
    }
    for (i, pane) in scene.panes(room, reach: reach, falling: true).enumerated() {
      var w = c
      StudioWeather.outside(&w, t: t + 37 * Double(i), weather: weather, night: night, window: window, pane: pane, part: .falling, glass: false)
    }
  }

  /// Xe trên cầu: đèn pha đi tới, đèn hậu đi ra, mỗi xe một tốc độ và khoảng cách nên có lúc dồn lúc thưa. Trên trời thỉnh
  /// thoảng có trực thăng bay ngang, xa hơn là máy bay nháy đèn.
  private func traffic(_ c: inout GraphicsContext) {
    func h(_ i: Int, _ k: Double) -> Double { let v = sin(Double(i) * 127.1 + k * 311.7) * 43758.5453; return v - v.rounded(.down) }
    let from = -60 - reach, span = 510 + 2 * reach, y = RoomScene.trainY - 1.2
    for i in 0..<Int(20 * span / 510) {
      let coming = h(i, 2) < 0.5, speed = (7 + 8 * h(i, 3)) * (coming ? -1 : 1)
      var x = (h(i, 4) * span + speed * (still ? 0 : t)).truncatingRemainder(dividingBy: span)
      if x < 0 { x += span }
      let at = CGRect(x: from + x - 1.1, y: y - (coming ? 0 : 0.9), width: 2.2, height: 1.5)
      let lamp = !night ? Color(red: 0.36, green: 0.4, blue: 0.48) : coming ? Color(red: 1, green: 0.95, blue: 0.82) : Color(red: 0.95, green: 0.32, blue: 0.28)
      c.fill(Path(ellipseIn: at), with: .color(lamp))
    }
    guard !still else { return }
    // máy bay: chấm nháy, bay chếch lên rất chậm
    let fly = (t / 70).truncatingRemainder(dividingBy: 1), px = from + span * fly, py = -70 - 60 * fly
    c.fill(Path(ellipseIn: CGRect(x: px - 0.8, y: py - 0.8, width: 1.6, height: 1.6)), with: .color(.white.opacity(night ? 0.85 : 0.6)))
    if night, sin(t * 5) > 0.75 { c.fill(Path(ellipseIn: CGRect(x: px - 2.2, y: py - 0.9, width: 1.8, height: 1.8)), with: .color(Color(red: 1, green: 0.35, blue: 0.35))) }
    // trực thăng
    let turn = t.truncatingRemainder(dividingBy: 46)
    guard turn < 26 else { return }
    let u = turn / 26, x = from + span * (1 - u), hy = 34 + 10 * sin(u * 5) - 16 * u
    var d = c
    d.translateBy(x: x, y: hy)
    d.rotate(by: .degrees(-4))
    let body = night ? Color(red: 0.08, green: 0.09, blue: 0.18) : Color(red: 0.3, green: 0.34, blue: 0.42)
    var hull = Path()
    hull.move(to: CGPoint(x: -7, y: 0))
    hull.addCurve(to: CGPoint(x: 2, y: -2.6), control1: CGPoint(x: -7, y: -2.4), control2: CGPoint(x: -3, y: -3.4))
    hull.addLine(to: CGPoint(x: 13, y: -1.6))
    hull.addLine(to: CGPoint(x: 15, y: -5))
    hull.addLine(to: CGPoint(x: 16, y: -0.6))
    hull.addLine(to: CGPoint(x: 3, y: 1.6))
    hull.addCurve(to: CGPoint(x: -7, y: 0), control1: CGPoint(x: -1, y: 3), control2: CGPoint(x: -6.6, y: 2.6))
    d.fill(hull, with: .color(body))
    d.fill(Path(ellipseIn: CGRect(x: -6.2, y: -1.8, width: 4, height: 2.6)), with: .color(night ? Color(red: 1, green: 0.86, blue: 0.6) : Color(red: 0.75, green: 0.87, blue: 0.95)))
    let blade = 9 + 2.4 * sin(t * 37)
    d.fill(Path(ellipseIn: CGRect(x: -blade, y: -5, width: 2 * blade, height: 1.1)), with: .color(body.opacity(0.7)))
    if sin(t * 6) > 0.5 { d.fill(Path(ellipseIn: CGRect(x: 15, y: -1.4, width: 2, height: 2)), with: .color(Color(red: 1, green: 0.35, blue: 0.35))) }
  }

  /// Xuồng trôi: bóng và gợn nước, thân (hình tính sẵn), dây buộc vào cầu.
  private func boat(_ c: inout GraphicsContext) {
    let r = RoomScene.ride(t: t), m = r.matrix
    c.fill(Path(ellipseIn: CGRect(x: r.middle - 30, y: 154, width: 60, height: 12)), with: .color(.black.opacity(night ? 0.3 : 0.14)))
    var ripple = Path()
    for (x, y, w) in [(-36.0, 157.6 + r.lift * 0.4, 12.0), (22, 158.4 - r.lift * 0.4, 15), (-14, 163, 20)] {
      ripple.move(to: CGPoint(x: r.middle + x, y: y))
      ripple.addLine(to: CGPoint(x: r.middle + x + w, y: y))
    }
    c.stroke(ripple, with: .color(.white.opacity(night ? 0.26 : 0.6)), lineWidth: 1)
    var hull = c
    hull.concatenate(CGAffineTransform(a: m[0], b: m[1], c: m[2], d: m[3], tx: m[4], ty: m[5]))
    KoaCanvas.draw(LivePlans.hull(light: !night), in: &hull)
    var rope = Path()
    rope.move(to: CGPoint(x: r.bow.x, y: r.bow.y))
    rope.addQuadCurve(to: CGPoint(x: r.post.x, y: r.post.y), control: CGPoint(x: (r.bow.x + r.post.x) / 2, y: (r.bow.y + r.post.y) / 2 + r.sag))
    c.stroke(rope, with: .color(night ? Color(hex: "#A89484") : Color(hex: "#EAD9BC")), lineWidth: 1)
  }

  /// Biển quảng cáo trên nóc nhà (`StudioBillboard`). Sau này gói miễn phí thấy quảng cáo ở đây, gói trả phí giữ áp phích.
  private func signs(_ c: inout GraphicsContext) {
    let f = RoomScene.posterFrame
    var m = c
    m.translateBy(x: f.x, y: f.y)
    StudioBillboard.draw(&m, posters: posters, t: t, light: !night, still: still)
  }

  /// Vệt trăng hay nắng lấp lánh trên hồ, và đom đóm ở bìa rừng ban đêm.
  private func lake(_ c: inout GraphicsContext) {
    let at = RoomScene.glimmer, bright = (weather == .clear ? 1.0 : 0.4) * (night ? RoomScene.moonlight(room) : 1)
    for i in 0..<16 {
      let u = Double(i) / 15, y = at.y + 5 + 120 * u * u, wide = 5 + 26 * u
      let x = at.x + sin(t * 0.9 + Double(i) * 1.7) * wide * 0.35, w = wide * (0.45 + 0.4 * sin(t * 1.3 + Double(i) * 2.3))
      let tint = night ? Color(red: 1, green: 0.93, blue: 0.74) : Color.white
      c.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y, width: max(1, w), height: 0.9 + 1.2 * u), cornerRadius: 1), with: .color(tint.opacity(bright * (0.75 - 0.4 * u))))
    }
    boat(&c)
    guard night, weather != .rain, weather != .snow else { return }
    for i in 0..<9 {
      let s = Double(i), blink = max(0, sin(t * (0.7 + 0.09 * s) + s * 2.4))
      let x = 20 + (s * 47).truncatingRemainder(dividingBy: 150) + 9 * sin(t * 0.3 + s), y = 125 + (s * 31).truncatingRemainder(dividingBy: 90) + 6 * sin(t * 0.5 + s * 1.3)
      for (r, a) in [(4.5, 0.18), (1.3, 0.95)] {
        c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(red: 0.95, green: 1, blue: 0.6).opacity(a * blink)))
      }
    }
  }

  /// Tàu trên cao chạy ngang rồi nghỉ, đổi chiều mỗi lượt; đèn báo trên nóc hai toà cao nhấp nháy chậm.
  private func street(_ c: inout GraphicsContext) {
    for (i, b) in RoomScene.beacons.enumerated() {
      let on = still ? 1 : max(0, sin(t * 1.5 + Double(i) * 1.7))
      c.fill(Path(ellipseIn: CGRect(x: b.x - 1.6, y: b.y - 1.6, width: 3.2, height: 3.2)), with: .color(Color(red: 1, green: 0.42, blue: 0.4).opacity(0.25 + 0.75 * on)))
    }
    signs(&c)
    traffic(&c)
    guard !still else { return }
    let period = 24.0, run = 8.0, turn = t.truncatingRemainder(dividingBy: period), long = 132.0
    guard turn < run else { return }
    let from = -20 - reach - long, span = 430 + 2 * reach + long
    let ahead = (t / period).rounded(.down).truncatingRemainder(dividingBy: 2) == 0
    let u = turn / run, x = from + span * (ahead ? u : 1 - u), y = RoomScene.trainY - 12
    let body = Path(roundedRect: CGRect(x: x, y: y, width: long, height: 12), cornerRadius: 4)
    c.fill(body, with: .color(night ? Color(red: 0.2, green: 0.23, blue: 0.42) : Color(red: 0.93, green: 0.95, blue: 0.98)))
    var glass = Path()
    for i in 0..<14 { glass.addRoundedRect(in: CGRect(x: x + 5 + Double(i) * 9, y: y + 3, width: 6.6, height: 4), cornerSize: CGSize(width: 1, height: 1)) }
    c.fill(glass, with: .color(night ? Color(red: 1, green: 0.86, blue: 0.62) : Color(red: 0.45, green: 0.62, blue: 0.75)))
    c.fill(Path(CGRect(x: x + 4, y: y + 9, width: long - 8, height: 1)), with: .color(Color(red: 1, green: 0.6, blue: 0.32)))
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
  var sun = 1.0

  var body: some View {
    // xuồng nhà gỗ trôi ở lớp động (`StudioLive.lake`)
    var still = options
    still.boat = false
    if layer == "floor" { still.sun = sun }
    return picture(StudioPlans.tall(still, layer, reach: reach))
  }

  private func picture(_ plan: [KoaPaint.Op]) -> some View {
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

/// Hình đã tính sẵn của phần động: thân xuồng, một vòng lửa (15 hình mỗi giây), cực quang (12 hình mỗi giây, vốn nhoè và
/// chậm). Phân tích lại đường vẽ mỗi khung làm phòng nhà gỗ tốn gấp năm phòng thường.
@MainActor enum LivePlans {
  private static var hulls: [Bool: [KoaPaint.Op]] = [:]
  private static var logo: [KoaPaint.Op]?
  private static var flames: [Int: [KoaPaint.Op]] = [:]
  private static var sky: (key: String, plan: [KoaPaint.Op])?

  private static func plan(_ kids: [KoaRender.Element]) -> [KoaPaint.Op] { KoaPaint.plan(KoaRender.Element("Svg", kids: kids)) }

  static func hull(light: Bool) -> [KoaPaint.Op] {
    if let p = hulls[light] { return p }
    let p = plan(RoomScene.hull(light: light))
    hulls[light] = p
    return p
  }

  /// Logo trên biển quảng cáo.
  static func mark() -> [KoaPaint.Op] {
    if let logo { return logo }
    let p = plan(RoomScene.posterMark())
    logo = p
    return p
  }

  static func fire(t: Double, light: Bool) -> [KoaPaint.Op] {
    let i = Int((t * 15).rounded(.down)) % Int(RoomScene.fireLoop * 15)
    if let p = flames[i] { return p }
    let p = plan(RoomScene.fire(t: Double(i) / 15, light: light))
    flames[i] = p
    return p
  }

  static func aurora(t: Double, reach: Double) -> [KoaPaint.Op] {
    let i = Int((t * 12).rounded(.down)), key = "\(i).\(reach)"
    if let sky, sky.key == key { return sky.plan }
    let p = plan(KoaVista.aurora(t: Double(i) / 12, light: false, reach: reach))
    sky = (key, p)
    return p
  }
}

/// Những thứ động ngay quanh Koa của một bối cảnh, vẽ trên đồ đạc và dưới bóng Koa. Sân thượng: loa khẽ đập nhịp, ánh đèn
/// xe lướt trên sàn ướt; vành bục và đèn kệ đứng yên (Kiệt 24/12). Nhà gỗ: ánh lửa bập bùng hắt lên bục, tàn lửa bay.
struct RoomNearLife: View {
  let t: Double
  let k: Double
  let room: StudioScene.Options

  var body: some View {
    Canvas { ctx, _ in
      var c = ctx
      c.scaleBy(x: k, y: k)
      switch RoomScene.of(room) {
      case .rooftop: rooftop(&c)
      case .cabin: cabin(&c)
      case nil: break
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func soft(_ c: inout GraphicsContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ tint: Color) {
    var g = c
    g.translateBy(x: x, y: y)
    g.scaleBy(x: rx, y: ry)
    g.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(Gradient(colors: [tint, tint.opacity(0)]), center: .zero, startRadius: 0, endRadius: 1))
  }

  private func rooftop(_ c: inout GraphicsContext) {
    let night = !room.light
    // ánh đèn xe lướt rất nhẹ trên sàn ướt trước bục
    for i in 0..<2 {
      let s = Double(i), wide = 620.0
      var x = (t * (15 + 8 * s) * (i == 1 ? -1 : 1) + 260 * s).truncatingRemainder(dividingBy: wide)
      if x < 0 { x += wide }
      soft(&c, x - 115, 590 + 14 * s, 24 + 7 * s, 120, Color(red: 1, green: 0.84, blue: 0.62).opacity(night ? 0.14 : 0.08))
    }
    // màng loa khẽ đập theo nhạc
    guard room.decor["shelf"] == nil else { return }
    let beat = t * 1.6, r = 3 + 0.9 * exp(-5 * (beat - beat.rounded(.down)))
    c.fill(Path(ellipseIn: CGRect(x: 40 - r, y: 240 - r, width: 2 * r, height: 2 * r)), with: .color(night ? Color(red: 0.42, green: 0.45, blue: 0.58) : Color(red: 0.5, green: 0.54, blue: 0.66)))
  }

  private func cabin(_ c: inout GraphicsContext) {
    guard room.decor["shelf"] == nil else { return }
    let flick = 0.72 + 0.16 * sin(t * 7.3) + 0.12 * sin(t * 12.7 + 1), fire = Color(red: 1, green: 0.55, blue: 0.22)
    soft(&c, 112, 408, 96, 26, fire.opacity((room.light ? 0.12 : 0.34) * flick))
    soft(&c, 74, 440, 100, 34, fire.opacity((room.light ? 0.07 : 0.2) * flick))
    // tàn lửa thoát ra, bay lượn lên rồi tắt
    for i in 0..<7 {
      let s = Double(i), life = (t * (0.13 + 0.02 * s) + s * 0.37).truncatingRemainder(dividingBy: 1)
      let x = 60 + 7 * s + 26 * life + 7 * sin(t * 1.4 + s * 2), y = 338 - 150 * life, r = 1.3 * (1 - 0.5 * life)
      c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(Color(red: 1, green: 0.78, blue: 0.42).opacity(0.95 * sin(.pi * min(1, life * 1.15 + 0.02)) * (room.light ? 0.6 : 1))))
    }
  }
}
