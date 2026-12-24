import ASCNDCore
import ASCNDDesignSystem
import RealityKit
import SwiftUI

/// One medal in the hand: drag to spin it, pinch to look closer, turn it over.
///
/// Xem huy chương 3D (Kiệt 23/12: "nhấn vào huy chương để xem huy chương ở dạng 3d"). Thả tay thì nó quay theo đà rồi
/// dừng ở mặt gần nhất. Chưa đạt vẫn xem được, bằng sắt mộc.
struct Medal3DView: View {
  struct Item: Identifiable, Equatable {
    let key: String
    let tier: Awards.Tier
    let title: String
    let desc: String
    /// `nil` khi chưa đạt.
    let day: String?
    let earned: Bool
    /// Chưa đạt thì kèm số đã làm: "Chưa đạt, 1 / 3".
    var status = ""
    var id: String { key }
  }

  let item: Item

  private enum Phase { case loading, ready, failed }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var phase: Phase = .loading
  @State private var spin = MedalSpin()
  @State private var showsBack = false
  @State private var touched = false
  @State private var lastDrag: CGSize = .zero
  @State private var zoom: CGFloat = 1
  @GestureState private var pinch: CGFloat = 1
  /// Khung chừa cho huy chương và khung cả màn: khối 3D vẽ trên cả màn nhưng đứng đúng giữa khung ấy.
  @State private var slot: CGRect = .zero
  @State private var page: CGRect = .zero

  /// Đang phóng to thì chữ và nút dưới nhường chỗ cho huy chương.
  private var closeUp: Bool { zoom * pinch > 1.05 }

  var body: some View {
    VStack(spacing: DS.Spacing.lg) {
      HStack {
        Spacer()
        Button { dismiss() } label: {
          Image(systemName: "xmark")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 44, height: 44)
            .background(DS.Color.card.swiftUI, in: Circle())
        }
        .accessibilityLabel(Text(String(localized: "common.close")))
        .accessibilityIdentifier("medal3d.close")
      }
      stage
      VStack(spacing: DS.Spacing.sm) {
        Text(verbatim: item.title)
          .font(.title.bold())
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: item.desc)
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        HStack(spacing: 6) {
          if !item.earned { Image(systemName: "lock.fill").accessibilityHidden(true) }
          Text(verbatim: item.day ?? (item.status.isEmpty ? String(localized: "aw.locked") : item.status))
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .multilineTextAlignment(.center)
      .opacity(closeUp ? 0 : 1)
      .allowsHitTesting(false)
      Button(action: flip) {
        Label(
          showsBack ? String(localized: "aw.3d.front") : String(localized: "aw.3d.back"),
          systemImage: "arrow.trianglehead.2.clockwise.rotate.90"
        )
        .font(DS.TextStyle.body.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, 22)
        .frame(minHeight: 48)
        .background(DS.Color.card.swiftUI, in: Capsule())
      }
      .opacity(phase == .ready && !closeUp ? 1 : 0)
      .disabled(phase != .ready || closeUp)
      .accessibilityIdentifier("medal3d.flip")
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { medal.ignoresSafeArea() }
    .background { DS.Color.background.swiftUI.ignoresSafeArea() }
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: closeUp)
    .onChange(of: slot) { _, _ in place() }
    .onChange(of: page) { _, _ in place() }
    .task(id: item.id) { await load() }  // load-task: tệp trong app, không gọi mạng
  }

  /// The medal is drawn over the whole screen, behind the words, so a close look is never cut off by a box.
  ///
  /// Trước 23/12 khối 3D nằm trong khung giữa trang: phóng to là bị cắt vuông bốn cạnh (Kiệt báo).
  private var medal: some View {
    RealityView { content in
      content.camera = .virtual
      content.add(spin.camera)
      content.add(spin.lamp)
      content.add(spin.root)
      spin.follow = content.subscribe(to: SceneEvents.Update.self) { [spin] event in
        MainActor.assumeIsolated { spin.tick(Float(event.deltaTime)) }
      }
    }
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page = $0 }
    .opacity(phase == .ready ? 1 : 0)
    .contentShape(Rectangle())
    .gesture(drag.simultaneously(with: magnify))
    .simultaneousGesture(TapGesture(count: 2).onEnded { zoomTo(zoom > 1 ? 1 : 1.8) })
    .onChange(of: zoom * pinch) { _, z in spin.scale = Float(min(max(z, 0.8), Self.maxZoom)) }
    .accessibilityHidden(true)
  }

  private static let maxZoom: CGFloat = 2.2

  private func zoomTo(_ z: CGFloat) {
    touched = true
    zoom = z
  }

  private func place() {
    guard slot.width > 0, page.height > 0 else { return }
    spin.fit(slot: slot, page: page)
  }

  private var stage: some View {
    ZStack {
      // Ảnh phẳng đứng sẵn đúng chỗ, nên không có lúc nào trống; khối 3D hiện dần lên thay.
      KoaMedal(key: item.key, earned: item.earned)
        .padding(DS.Spacing.lg)
        .opacity(phase == .ready ? 0 : 1)
      Color.clear
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { slot = $0 }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: "\(item.title). \(item.desc)"))
        .accessibilityValue(Text(showsBack ? String(localized: "aw.3d.back") : String(localized: "aw.3d.front")))
        .accessibilityAdjustableAction { _ in flip() }
        .accessibilityIdentifier("medal3d.stage")
    }
    .allowsHitTesting(false)
    .frame(maxWidth: 620, maxHeight: .infinity)
    .overlay(alignment: .bottom) {
      if phase == .ready, !touched, !closeUp {
        Label(String(localized: "aw.3d.hint"), systemImage: "hand.draw")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .transition(.opacity)
          .accessibilityHidden(true)
      }
    }
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: touched)
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: phase == .ready)
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 2)
      .onChanged { g in
        touched = true
        spin.drag(dx: Float(g.translation.width - lastDrag.width), dy: Float(g.translation.height - lastDrag.height))
        lastDrag = g.translation
      }
      .onEnded { g in
        lastDrag = .zero
        // Giảm chuyển động: thả tay là về mặt gần nhất, không quay theo đà.
        showsBack = spin.release(speed: reduceMotion ? 0 : Float(g.velocity.width))
      }
  }

  private var magnify: some Gesture {
    MagnifyGesture()
      .updating($pinch) { g, state, _ in state = g.magnification }
      .onEnded { g in zoomTo(min(max(zoom * g.magnification, 1), Self.maxZoom)) }
  }

  private func flip() {
    touched = true
    showsBack.toggle()
    spin.turn(toBack: showsBack, animated: !reduceMotion)
  }

  private func load() async {
    guard phase != .ready else { return }
    do {
      async let studio = Medal3DModel.studio()
      let medal = try await Medal3DModel.load(
        key: item.key, tier: item.tier, earned: item.earned)
      spin.hold(medal, light: try await studio, sways: !reduceMotion)
      phase = .ready
    } catch {
      // Ảnh phẳng ở lại: người dùng vẫn thấy huy chương, chỉ không xoay được.
      phase = .failed
    }
  }
}

/// How the medal turns: follows the finger, keeps its momentum, then settles on the nearer face.
///
/// Chuyển động của huy chương. Góc tính bằng radian; 0 là mặt trước, π là mặt sau.
@MainActor final class MedalSpin {
  let root = Entity()
  let camera = Entity(components: PerspectiveCameraComponent(near: 0.1, far: 80, fieldOfViewInDegrees: 24))
  /// Một đèn chiếu từ trên trái, thêm vào ánh sáng phản chiếu của phòng: hình nổi mới có bên sáng bên tối.
  let lamp: Entity = {
    let e = Entity(components: DirectionalLightComponent(color: .white, intensity: 2600))
    e.look(at: .zero, from: [-2.2, 3, 4], relativeTo: nil)
    return e
  }()
  var follow: EventSubscription?
  var scale: Float = 1
  private var shownScale: Float = 1

  private var yaw: Float = -0.5, pitch: Float = 0.12
  private var speed: Float = 0
  private var held = false
  private var coasting = false
  private var target: Float = 0
  private var sways = false
  private var clock: Float = 0

  /// Places the camera so the medal just fills `slot` while the picture covers the whole `page`.
  ///
  /// Góc nhìn 24° là theo chiều dọc của cả màn: lùi máy cho huy chương vừa khung, rồi dời máy để nó đứng giữa khung.
  func fit(slot: CGRect, page: CGRect) {
    let room = Float(max(min(slot.width, slot.height), 80) / page.height)
    let half: Float = tan(12 * .pi / 180)
    let distance = 1.12 / half / room
    let down = Float((slot.midY - page.midY) / page.height), right = Float((slot.midX - page.midX) / page.height)
    camera.position = [-right * 2 * distance * half, down * 2 * distance * half, distance + 0.2]
  }

  func hold(_ medal: Entity, light: EnvironmentResource, sways: Bool) {
    root.children.removeAll()
    root.addChild(medal)
    let sky = Entity()
    sky.components.set(ImageBasedLightComponent(source: .single(light), intensityExponent: 1.9))
    root.parent?.addChild(sky) ?? root.addChild(sky)
    for part in medal.children { part.components.set(ImageBasedLightReceiverComponent(imageBasedLight: sky)) }
    self.sways = sways
    if !sways { yaw = 0; pitch = 0 }
    pose()
  }

  func drag(dx: Float, dy: Float) {
    held = true
    coasting = false
    sways = false
    yaw += dx * 0.0105
    pitch = min(max(pitch + dy * 0.0085, -1.1), 1.1)
    pose()
  }

  /// → đang về mặt sau hay không.
  func release(speed v: Float) -> Bool {
    held = false
    speed = min(max(v * 0.0105, -14), 14)
    coasting = abs(speed) > 0.6
    // Điểm dừng: chỗ đà sẽ đưa tới, làm tròn về mặt gần nhất.
    let end = yaw + (coasting ? speed / 2.4 : 0)
    target = (end / .pi).rounded() * .pi
    return Int((target / .pi).rounded()) % 2 != 0
  }

  func turn(toBack: Bool, animated: Bool) {
    sways = false
    coasting = false
    speed = 0
    let half = (yaw / .pi).rounded()
    let isBack = Int(half) % 2 != 0
    target = (isBack == toBack ? half : half + 1) * .pi
    if !animated {
      yaw = target
      pitch = 0
      pose()
    }
  }

  func tick(_ dt: Float) {
    let dt = min(dt, 1 / 20)
    shownScale += (scale - shownScale) * (1 - exp(-16 * dt))
    guard !held else { return pose() }
    clock += dt
    if coasting {
      yaw += speed * dt
      speed *= exp(-2.4 * dt)
      if abs(speed) < 0.6 { coasting = false }
    } else {
      // Lúc mới mở nó lắc rất nhẹ cho ánh sáng lướt qua mặt kim loại.
      let rest = target + (sways ? 0.30 * sin(clock * 0.8 - 0.9) : 0)
      let ease = 1 - exp(-4.5 * dt)
      yaw += (rest - yaw) * ease
    }
    pitch += ((sways ? 0.07 * sin(clock * 0.55) : 0) - pitch) * (1 - exp(-3 * dt))
    pose()
  }

  private func pose() {
    root.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw, axis: [0, 1, 0])
    root.scale = .init(repeating: shownScale)
  }
}
