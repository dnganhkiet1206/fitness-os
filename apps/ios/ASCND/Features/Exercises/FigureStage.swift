#if DEBUG
  import Metal
  import RealityKit
  import SwiftUI
  import UIKit

  /// Clock and turntable of the figure screen. The room, the light and the camera direction stay still; only the
  /// figure turns. Not observable on purpose: it changes every frame and is read by `TimelineView`s.
  ///
  /// Đồng hồ và bàn xoay: phòng và ánh sáng đứng yên, chỉ người xoay (Kiệt duyệt 27/12).
  @MainActor
  final class FigurePlayer {
    struct Camera { var yaw: Float; var pitch: Float; var height: Float }
    static let fov: Float = 26
    /// Gần nhất còn thấy khoảng nửa người: gần hơn nữa thì mất ngữ cảnh của động tác.
    static let heights: ClosedRange<Float> = 1.4...4.8
    static func preset(_ v: FigureGuide.View) -> Camera {
      switch v {
      case .angle: Camera(yaw: -38 * .pi / 180, pitch: 9 * .pi / 180, height: 4.3)
      case .front: Camera(yaw: 0, pitch: 6 * .pi / 180, height: 4.3)
      case .side: Camera(yaw: -.pi / 2, pitch: 4 * .pi / 180, height: 3.4)
      case .back: Camera(yaw: .pi, pitch: 8 * .pi / 180, height: 4.3)
      }
    }

    var time = 0.0
    var running = true
    var speed = 0.5
    /// Chỗ cần nhìn của bước hiện tại (giây trong động tác): nhịp đầu đi chậm lại quanh đó, không dừng hẳn.
    var pause: Double?
    var secondary: Float = 0
    var equipment: Float = 1
    var center: SIMD3<Float> = .zero
    var secondaryGoal: Float = 0
    var equipmentGoal: Float = 1
    /// Độ cao chỗ đang nhìn gần, và phần đã chuyển tới đó (0 = neo ở bàn chân).
    var focus: Float = 1.3
    var focusGoal: Float = 0
    private var focused: Float = 0
    /// Khung nhìn lệch sang chỗ hai ngón chụm (mét, ngang và dọc).
    var pan: SIMD2<Float> = .zero
    var panGoal: SIMD2<Float> = .zero
    private var anchor: SIMD2<Float>?
    var now = preset(.angle)
    var goal = preset(.angle)
    var still = false  // Giảm chuyển động: góc nhìn đổi ngay, không trượt
    /// Khung màn hình (pt): cỡ, mép dưới thanh tiêu đề, chỗ đặt bàn chân.
    var size = CGSize(width: 390, height: 844)
    /// Cả người nằm gọn giữa tiêu đề và hàng nút; tắt khi người dùng tự phóng to hoặc bước cố ý nhìn gần.
    private var fits = true
    var headY: CGFloat = 110
    var floorY: CGFloat = 480
    /// Bài nằm: sàn dâng lên bao nhiêu phần chiều cao màn, để người ở giữa khung. 0 = bài đứng.
    var rise: Float = 0
    /// Hướng riêng của góc "chéo" (radian); bỏ trống thì theo góc chung.
    var angle: Float?

    static func near(_ a: Float, _ b: Float) -> Float {
      a + remainder(b - a, 2 * .pi)
    }

    /// Góc chuẩn của bài này: góc "chéo" có thể riêng, khi máy tập che người nhìn từ trước.
    func view(_ v: FigureGuide.View) -> Camera {
      var c = Self.preset(v)
      if v == .angle, let angle { c.yaw = angle }
      return c
    }

    func turn(to v: FigureGuide.View, height: Float? = nil) {
      let p = view(v)
      goal = Camera(yaw: Self.near(now.yaw, p.yaw), pitch: p.pitch, height: height ?? p.height)
      fits = goal.height >= 2.9
    }

    /// Phóng to vào đúng chỗ hai ngón chụm: điểm đó đứng yên dưới tay. Thu về cỡ thường thì khung tự về giữa.
    func zoom(by scale: Float, at p: CGPoint) {
      let x = Float((p.x - size.width / 2) / max(size.height, 1)), y = Float((p.y - size.height / 2) / max(size.height, 1))
      let from = lens.target
      let spot = anchor ?? [from.x + x * now.height, from.y - y * now.height]
      anchor = spot
      goal.height = min(max(now.height / scale, Self.heights.lowerBound), Self.heights.upperBound)
      now.height = goal.height
      fits = goal.height >= 3.3
      pan = .zero
      let middle = lens.target.y, free = min(max((3.4 - now.height) / 0.7, 0), 1)
      let reach = SIMD2<Float>(min(max(spot.x - x * now.height, -0.8), 0.8), min(max(spot.y + y * now.height, 0.2), 1.9) - middle)
      pan = reach * free
      panGoal = pan
    }

    func endZoom() { anchor = nil }

    /// Thả tay gần một góc chuẩn thì về đúng góc đó; trả góc vừa bắt được.
    func release(velocity: Float) -> FigureGuide.View? {
      goal.yaw += velocity
      for v in FigureGuide.View.allCases {
        let y = Self.near(goal.yaw, view(v).yaw)
        if abs(y - goal.yaw) < 14 * .pi / 180 { goal.yaw = y; return v }
      }
      return nil
    }

    func restart(pause: Double?) { time = 0; self.pause = pause }

    /// Eases down to a quarter of the pace around the point of the step and back up again. The figure used to freeze there for
    /// 2.2 s in every rep, which looked like the app hanging (Kiệt, 29/12/2026).
    private func pace(_ duration: Double) -> Double {
      guard let pause else { return 1 }
      let away = abs(remainder(time - pause, duration)) / 0.45
      guard away < 1 else { return 1 }
      return 0.25 + 0.75 * away * away * (3 - 2 * away)
    }

    func tick(_ dt: Double, duration: Double) {
      if running {
        time += dt * speed * pace(duration)
        if time >= duration {
          time -= duration
          pause = nil  // chỉ nhịp đầu của bước đi chậm, các nhịp sau chạy đều
        }
      }
      let k = still ? 1 : Float(1 - exp(-dt * 7))
      // Người đứng thẳng phải nằm gọn giữa tiêu đề và hàng nút, trừ khi người dùng tự phóng to.
      let room = Float(max(floorY - headY, 120) / max(size.height, 1))
      var height = fits && rise == 0 && focusGoal == 0 ? max(goal.height, 1.9 / room) : goal.height
      // Bài nằm vừa khung theo chiều ngang: màn rộng hơn iPhone thì lại gần thêm.
      if rise > 0 { height *= min(max(0.46 * Float(size.height / max(size.width, 1)), 0.7), 1) }
      now.yaw += (goal.yaw - now.yaw) * k
      now.pitch += (goal.pitch - now.pitch) * k
      now.height += (height - now.height) * k
      secondary += (secondaryGoal - secondary) * k
      equipment += (equipmentGoal - equipment) * k
      focused += (focusGoal - focused) * k
      pan += (panGoal - pan) * k
    }

    /// Bàn chân luôn đứng ở `floorY`; phóng to thì chuyển dần về giữa thân.
    var lens: (position: SIMD3<Float>, target: SIMD3<Float>) {
      let d = now.height / 2 / tan(Self.fov * .pi / 360)
      let w = rise > 0 ? 1 : min(max((now.height - 1.9) / 0.9, 0), 1)
      let feet = Float((floorY - size.height / 2) / max(size.height, 1) - CGFloat(rise)) * now.height
      let base = w * feet + (1 - w) * (0.80 - now.height * 0.115)
      // Chỗ cần nhìn nằm giữa thanh tiêu đề và hàng nút góc nhìn.
      let middle = Float(((headY + floorY) / 2 - size.height / 2) / max(size.height, 1)) * now.height
      let y = base + (focus + middle - base) * focused + pan.y
      return ([pan.x, y + sin(now.pitch) * d, cos(now.pitch) * d], [pan.x, y, 0])
    }

    /// Điểm trên người → điểm trên màn.
    func project(_ p: SIMD3<Float>) -> CGPoint? {
      let q = simd_quatf(angle: now.yaw, axis: [0, 1, 0]).act(p - center), l = lens
      return PinholeCamera(position: l.position, target: l.target, verticalFOVDegrees: Self.fov, size: size).project(q)
    }
  }

  /// The figure as RealityKit entities: a `LowLevelMesh` whose vertices a compute pass rewrites for each pose.
  ///
  /// Người mẫu trong RealityKit: lưới được GPU tính lại theo từng tư thế, CPU chỉ gửi vài trọng số.
  @MainActor
  final class FigureStage {
    let root = Entity()
    let turntable = Entity()
    private let content = Entity()
    private let camera = PerspectiveCamera()
    private let backdrop: ModelEntity
    private let figure: ModelEntity
    private var equipment: Entity?
    private var pair: [Entity] = []
    private var band: FigureBand?
    private var cable: FigureCable?
    /// Phần tạ được nhấc của máy có cột tạ sau lưng ghế (`FLoad` trong khối ghế).
    private var stack: Entity?
    private var stackRate: Float = 0
    private let pack: FigurePack
    private let mesh: LowLevelMesh
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLComputePipelineState
    private let positions: any MTLBuffer
    private let normals: any MTLBuffer
    private var shownTime = -1.0
    private var shownSecondary: Float = -1
    private var shownEquipment: Float = -1
    private var shownSize = CGSize.zero

    init?(pack: FigurePack) async {
      guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
        let library = device.makeDefaultLibrary(), let kernel = library.makeFunction(name: "ascndFigurePose"),
        let pipeline = try? await device.makeComputePipelineState(function: kernel)
      else { return nil }
      func buffer(_ span: [Int], _ bytes: Int) -> (any MTLBuffer)? {
        pack.motionData.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress! + span[0], length: span[1] * bytes, options: .storageModeShared) }
      }
      guard let positions = buffer(pack.motion.positions, 2), let normals = buffer(pack.motion.normals, 1),
        let mesh = try? Self.makeMesh(pack), let resource = try? await MeshResource(from: mesh),
        let materials = try? await Self.skin(library: library)
      else { return nil }
      self.pack = pack
      self.queue = queue
      self.pipeline = pipeline
      self.positions = positions
      self.normals = normals
      self.mesh = mesh
      figure = ModelEntity(mesh: resource, materials: materials)
      backdrop = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [Self.wall()])
      root.addChild(turntable)
      turntable.addChild(content)
      content.position.z = -(pack.guide.center ?? 0)
      content.addChild(figure)
      let layers = ModelSortGroup(depthPass: nil)
      if let ground = Self.ground() {
        ground.components.set(ModelSortGroupComponent(group: layers, order: 0))
        root.addChild(ground)  // đứng yên với phòng, không xoay theo người
      }
      if let shadow = Self.floorShadow(pack.guide) {
        shadow.components.set(ModelSortGroupComponent(group: layers, order: 1))
        shadow.position.z = pack.guide.center ?? 0
        content.addChild(shadow)
      }
      camera.camera.fieldOfViewInDegrees = FigurePlayer.fov
      camera.camera.fieldOfViewOrientation = .vertical
      backdrop.position = [0, 0, -30]
      camera.addChild(backdrop)
      root.addChild(camera)
      await light()
      if let key = pack.guide.equipment, let tool = await Self.tool(key) {
        if pack.guide.pair == true {
          let both = Entity()  // một nút cha để mờ cùng lúc
          pair = [tool, tool.clone(recursive: true)]
          pair.forEach { both.addChild($0) }
          equipment = both
        } else {
          if pack.joint("bar_axis", at: 0) != nil { pair = [tool] }  // một quả tạ, hai tay cùng giữ: cũng đặt theo hướng của bài
          equipment = tool
        }
        if let equipment { content.addChild(equipment); lit(equipment) }
      }
      if pack.guide.band == true, let strip = await FigureBand(rest: pack.joint("bar", at: 0)?.x ?? 0.2) {
        content.addChild(strip.entity)
        lit(strip.entity)
        band = strip
        equipment = strip.entity  // mờ đi như dụng cụ khác khi bước hướng dẫn cần
        strip.draw(pack, at: 0)
      }
      if let key = pack.guide.stand, let still = await Self.tool(key) {
        content.addChild(still)
        lit(still)
        if let plates = still.findEntity(named: "FLoad"), let from = pack.joint("bar", at: 0) {
          // Tay đi xa nhất thì tạ lên 26 cm; máy nào cũng còn chỗ trống phía trên.
          let far = (0..<pack.motion.frames).reduce(Float(0)) { m, f in
            max(m, simd_distance(pack.joint("bar", at: Double(f) / pack.motion.fps) ?? from, from))
          }
          stack = plates
          stackRate = far > 0.01 ? 0.26 / far : 0
        }
      }
      if let c = pack.guide.cable, let bar = pack.joint("bar", at: 0), let tower = await Self.tool(c.tower), let load = await Self.tool(c.load) {
        let machine = FigureCable(c, tower: tower, load: load, bar: bar)
        for e in [machine.machine, machine.line] { content.addChild(e); lit(e) }
        cable = machine
      }
      pose(weights: pack.weights(at: 0))
      if !pair.isEmpty {
        hold(at: pack.duration / 2)
        pair.forEach(FigureLogo.upright)
      }
    }

    private var studio: Entity?
    private func lit(_ e: Entity) {
      if let studio { e.components.set(ImageBasedLightReceiverComponent(imageBasedLight: studio)) }
      for c in e.children { lit(c) }
    }

    // MARK: mỗi khung

    func update(_ player: FigurePlayer) {
      if shownTime != player.time {
        shownTime = player.time
        pose(weights: pack.weights(at: player.time))
        if let band { band.draw(pack, at: player.time) }
        else if !pair.isEmpty { hold(at: player.time) }
        else if let bar = pack.joint("bar", at: player.time) {
          equipment?.position = bar
          cable?.draw(bar: bar)
        }
        if let stack, let bar = pack.joint("bar", at: player.time), let from = pack.joint("bar", at: 0) {
          // Luôn nhấc khỏi chồng 2 cm: cơ không được nghỉ giữa hai lần.
          stack.position.y = 0.02 + simd_distance(bar, from) * stackRate
        }
      }
      cable?.face(yaw: player.now.yaw)
      turntable.orientation = simd_quatf(angle: player.now.yaw, axis: [0, 1, 0])
      let l = player.lens
      camera.look(at: l.target, from: l.position, relativeTo: nil)
      if shownSize != player.size {
        shownSize = player.size
        let h = 2 * 30 * tan(FigurePlayer.fov * .pi / 360) * 1.02
        backdrop.scale = [h * Float(player.size.width / max(player.size.height, 1)), h, 1]
      }
      if abs(shownSecondary - player.secondary) > 0.002 {
        shownSecondary = player.secondary
        figure.model?.materials = (figure.model?.materials ?? []).enumerated().map { i, m in
          guard var c = m as? CustomMaterial else { return m }
          c.custom.value = [player.secondary, i == 1 ? 1 : 0, 0, 0]
          return c
        }
      }
      if abs(shownEquipment - player.equipment) > 0.004 {
        shownEquipment = player.equipment
        if player.equipment > 0.985 { equipment?.components.remove(OpacityComponent.self) }
        else { equipment?.components.set(OpacityComponent(opacity: player.equipment)) }
      }
    }

    /// Tạ đơn trong tay trái theo ba điểm của bài; tay phải là ảnh gương.
    private func hold(at t: Double) {
      guard let c = pack.joint("bar", at: t), let a = pack.joint("bar_axis", at: t), let p = pack.joint("bar_palm", at: t) else { return }
      for (e, side) in zip(pair, [Float(1), -1]) {
        let flip = SIMD3<Float>(side, 1, 1)
        let x = simd_normalize((a - c) * flip), out = (p - c) * flip
        let y = simd_normalize(out - x * simd_dot(out, x))
        e.position = c * flip
        e.orientation = simd_quatf(simd_float3x3(x, y, simd_cross(x, y)))
      }
    }

    private func pose(weights: [Float]) {
      guard let commands = queue.makeCommandBuffer(), let pass = commands.makeComputeCommandEncoder() else { return }
      let shapes = weights.enumerated().map { SIMD2<Float>($1 * pack.motion.position_scale[$0], $1 * pack.motion.normal_scale[$0]) }
      var size = SIMD2<UInt32>(UInt32(pack.motion.vertices), UInt32(pack.motion.shapes))
      pass.setComputePipelineState(pipeline)
      pass.setBuffer(mesh.replace(bufferIndex: 0, using: commands), offset: 0, index: 0)
      pass.setBuffer(positions, offset: 0, index: 1)
      pass.setBuffer(normals, offset: 0, index: 2)
      pass.setBytes(shapes, length: MemoryLayout<SIMD2<Float>>.stride * shapes.count, index: 3)
      pass.setBytes(&size, length: MemoryLayout<SIMD2<UInt32>>.stride, index: 4)
      pass.dispatchThreads(
        MTLSize(width: pack.motion.vertices, height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
      pass.endEncoding()
      commands.commit()
    }

    // MARK: dựng một lần

    private static func makeMesh(_ pack: FigurePack) throws -> LowLevelMesh {
      let h = pack.mesh, n = h.vertices
      var d = LowLevelMesh.Descriptor()
      d.vertexCapacity = n
      d.vertexAttributes = [
        .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
        .init(semantic: .normal, format: .float3, layoutIndex: 0, offset: 12),
        .init(semantic: .uv0, format: .float2, layoutIndex: 1, offset: 0),
        .init(semantic: .uv1, format: .float2, layoutIndex: 1, offset: 8),
        .init(semantic: .color, format: .float4, layoutIndex: 1, offset: 16),
      ]
      d.vertexLayouts = [.init(bufferIndex: 0, bufferStride: 24), .init(bufferIndex: 1, bufferStride: 32)]
      d.indexCapacity = h.indices
      d.indexType = .uint16
      let mesh = try LowLevelMesh(descriptor: d)
      let data = pack.meshData
      mesh.withUnsafeMutableIndices { out in
        data.withUnsafeBytes { out.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[h.triangles[0]..<h.triangles[0] + h.indices * 2])) }
      }
      func strongest(_ names: [String], _ v: Int, _ b: UnsafeRawBufferPointer) -> Float {
        names.reduce(0) { m, g in
          guard let i = h.groups.firstIndex(of: g) else { return m }
          return max(m, Float(b[h.lit[0] + i * n + v]) / 255)
        }
      }
      let logo = FigurePack.floats(data, h.logo_uv)
      let channels = data.withUnsafeBytes { neighbours(pack.guide.primary + pack.guide.secondary, h, $0) }
      mesh.withUnsafeMutableBytes(bufferIndex: 1) { out in
        let f = out.bindMemory(to: Float.self)
        data.withUnsafeBytes { b in
          for v in 0..<n {
            f[v * 8] = strongest(pack.guide.primary, v, b)
            f[v * 8 + 1] = strongest(pack.guide.secondary, v, b)
            f[v * 8 + 2] = logo[v * 2]
            f[v * 8 + 3] = logo[v * 2 + 1]
            for c in 0..<4 { f[v * 8 + 4 + c] = strongest(channels[c], v, b) }
          }
        }
      }
      let box = BoundingBox(min: [-1.2, -0.1, -1.9], max: [1.2, 2.4, 1.9])
      mesh.parts.replaceAll([
        .init(indexOffset: 0, indexCount: h.body_indices, topology: .triangle, materialIndex: 0, bounds: box),
        .init(indexOffset: h.body_indices * 2, indexCount: h.indices - h.body_indices, topology: .triangle, materialIndex: 1, bounds: box),
      ])
      return mesh
    }

    /// Splits the lit muscles over four colour channels so that two muscles that touch never share one: the shader draws a fine line where two channels
    /// are equal. Chia các cơ đang sáng vào bốn kênh, hai cơ sát nhau không chung kênh.
    private static func neighbours(_ names: [String], _ h: FigurePack.MeshHeader, _ b: UnsafeRawBufferPointer) -> [[String]] {
      let n = h.vertices
      let lit = names.compactMap { g in h.groups.firstIndex(of: g).map { (g, h.lit[0] + $0 * n) } }
      func shared(_ i: Int, _ j: Int) -> Int { stride(from: 0, to: n, by: 4).reduce(0) { $0 + (b[lit[i].1 + $1] > 60 && b[lit[j].1 + $1] > 60 ? 1 : 0) } }
      var channels = [[Int]](repeating: [], count: 4)
      for i in lit.indices {
        let costs = channels.map { $0.reduce(0) { $0 + shared(i, $1) } }
        channels[costs.firstIndex(of: costs.min() ?? 0) ?? 0].append(i)
      }
      return channels.map { $0.map { lit[$0].0 } }
    }

    private static func skin(library: any MTLLibrary) async throws -> [any RealityKit.Material] {
      let shader = CustomMaterial.SurfaceShader(named: "ascndFigureSurface", in: library)
      func make(_ color: UIColor, _ roughness: Float, cloth: Float) throws -> CustomMaterial {
        var m = try CustomMaterial(surfaceShader: shader, lightingModel: .lit)
        m.baseColor = .init(tint: color)
        m.roughness = .init(scale: roughness)
        m.custom.value = [0, cloth, 0, 0]
        return m
      }
      let body = try make(UIColor(red: 0.37, green: 0.375, blue: 0.40, alpha: 1), 0.42, cloth: 0)
      var shorts = try make(UIColor(red: 0.165, green: 0.165, blue: 0.18, alpha: 1), 0.72, cloth: 1)
      if let mark = await brandMark() { shorts.custom.texture = .init(mark) }
      return [body, shorts]
    }

    /// Ánh sáng mềm từ góc trên phải, đứng yên. Không phải đèn sân khấu (Kiệt 27/12).
    private func light() async {
      if let map = Self.softboxes(), let env = try? await EnvironmentResource(equirectangular: map) {
        let e = Entity()
        e.components.set(ImageBasedLightComponent(source: .single(env), intensityExponent: 2.75))
        root.addChild(e)
        studio = e
        lit(figure)
      }
      let key = DirectionalLight()
      key.light.color = UIColor(red: 1, green: 0.98, blue: 0.96, alpha: 1)
      key.light.intensity = 2600
      key.shadow = .init(maximumDistance: 9, depthBias: 1.5)
      key.look(at: [0, 0.8, 0], from: [1.5, 5.6, 2.3], relativeTo: nil)
      root.addChild(key)
    }

    /// Bầu trời ảo: nền tối, các hộp sáng mềm ở trên phải, hai viền sau lưng.
    private static func softboxes() -> CGImage? {
      let w = 512, h = 256
      guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      c.setFillColor(gray: 0.17, alpha: 1)
      c.fill(CGRect(x: 0, y: 0, width: w, height: h))
      // Tâm ảnh = hướng −z (sau lưng người khi đứng thẳng); mép = phía máy quay.
      func glow(_ u: CGFloat, _ v: CGFloat, _ r: CGFloat, _ g: CGFloat) {
        for shift in [-1.0, 0, 1.0] {
          let p = CGPoint(x: (u + shift) * CGFloat(w), y: v * CGFloat(h))
          let colors = [CGColor(gray: 1, alpha: g), CGColor(gray: 1, alpha: g * 0.8), CGColor(gray: 1, alpha: 0)] as CFArray
          guard let ramp = CGGradient(colorsSpace: nil, colors: colors, locations: [0, 0.55, 1]) else { return }
          c.drawRadialGradient(ramp, startCenter: p, startRadius: 0, endCenter: p, endRadius: r * CGFloat(w), options: [])
        }
      }
      glow(0.86, 0.74, 0.13, 1)
      glow(0.36, 0.62, 0.09, 0.95)
      glow(0.63, 0.58, 0.08, 0.8)
      glow(0.10, 0.60, 0.10, 0.25)
      return c.makeImage()
    }

    /// Nền trơn: tường và sàn một mảng, sáng nhẹ từ góc trên phải; nhiễu nhỏ để không bị vệt.
    static func wall() -> UnlitMaterial {
      let w = 390, h = 844
      var px = [UInt8](repeating: 255, count: w * h * 4)
      let stops: [(Double, SIMD3<Double>)] = [(0, [112, 111, 113]), (0.42, [78, 77, 79]), (1, [54, 54, 56])]
      var noise = SystemRandomNumberGenerator()
      for y in 0..<h {
        for x in 0..<w {
          let dx = Double(w - x) / Double(w) / 1.2, dy = Double(y) / Double(h) / 0.8
          let r = min((dx * dx + dy * dy).squareRoot(), 1)
          let i = r < stops[1].0 ? 0 : 1
          let u = (r - stops[i].0) / (stops[i + 1].0 - stops[i].0)
          let c = stops[i].1 + (stops[i + 1].1 - stops[i].1) * u + Double.random(in: 0..<1, using: &noise)
          for k in 0..<3 { px[(y * w + x) * 4 + k] = UInt8(min(max(c[k], 0), 255)) }
        }
      }
      var m = UnlitMaterial(applyPostProcessToneMap: false)
      if let image = Self.image(px, w, h), let t = try? TextureResource(image: image, options: .init(semantic: .color)) {
        m.color = .init(tint: .white, texture: .init(t))
      }
      return m
    }

    private static func image(_ px: [UInt8], _ w: Int, _ h: Int) -> CGImage? {
      guard let p = CGDataProvider(data: Data(px) as CFData) else { return nil }
      return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Mặt sàn mờ: sáng hơn tường một chút, trải hết chiều ngang và chỉ tan dần ra xa. Không thành hình tròn,
    /// để không giống vòng sáng sân khấu (Kiệt 27/12, 28/12).
    private static func ground() -> Entity? {
      let w = 256, h = 512, near = 4.0, far = -11.0, strength = 0.045
      var noise = SystemRandomNumberGenerator()
      var px = [UInt8](repeating: 0, count: w * h * 4)
      for y in 0..<h {
        let z = far + (near - far) * (Double(y) + 0.5) / Double(h)
        let u = min(max((z - far) / (2.0 - far), 0), 1)
        let fade: Double = u * u * (3 - 2 * u) * strength * 255
        for x in 0..<w {
          let a = UInt8(min(max(fade + Double.random(in: 0..<1, using: &noise), 0), 255))
          for k in 0..<4 { px[(y * w + x) * 4 + k] = a }  // trắng, nhân sẵn độ trong
        }
      }
      guard let image = image(px, w, h), let t = try? TextureResource(image: image, options: .init(semantic: .color)) else { return nil }
      var m = UnlitMaterial(applyPostProcessToneMap: false)
      m.color = .init(tint: .white, texture: .init(t))
      m.blending = .transparent(opacity: .init(floatLiteral: 1))
      let e = ModelEntity(mesh: .generatePlane(width: 24, depth: Float(near - far)), materials: [m])
      e.position = [0, 0, Float(near + far) / 2]
      return e
    }

    /// Bóng tiếp xúc mềm dưới người, không có vòng sáng trên sàn. Bóng nhỏ ở chỗ tay chân chạm sàn, vẽ chung một tấm: nhiều tấm trong suốt đè nhau thì
    /// tấm vẽ trước che mất tấm sau.
    private static func floorShadow(_ guide: FigureGuide) -> Entity? {
      let n = 256
      let scale = guide.shadow.flatMap { $0.count == 2 ? $0 : nil } ?? [1, 1]
      let wide = 1.7 * scale[0], deep = 1.3 * scale[1]
      let spots = (guide.contacts ?? []).filter { $0.count == 4 }.map { c -> SIMD4<Double> in
        let u = Double(c[0] / wide * 2), v = Double((c[1] - (guide.center ?? 0)) / deep * 2)
        return SIMD4(u, v, Double(c[2] / wide), Double(c[3] / deep))
      }
      func soft(_ dx: Double, _ dy: Double) -> Double {
        let r = max(0, 1 - (dx * dx + dy * dy).squareRoot())
        return r * r * (3 - 2 * r)
      }
      var px = [UInt8](repeating: 0, count: n * n * 4)
      for y in 0..<n {
        for x in 0..<n {
          let dx = (Double(x) + 0.5) / Double(n) * 2 - 1, dy = (Double(y) + 0.5) / Double(n) * 2 - 1
          var clear: Double = 1 - 0.62 * soft(dx, dy)
          for s in spots { clear *= 1 - 0.55 * soft((dx - s.x) / s.z, (dy - s.y) / s.w) }
          px[(y * n + x) * 4 + 3] = UInt8(255 * (1 - clear))
        }
      }
      guard let image = image(px, n, n), let t = try? TextureResource(image: image, options: .init(semantic: .color)) else { return nil }
      var m = UnlitMaterial(applyPostProcessToneMap: false)
      m.color = .init(tint: .white, texture: .init(t))
      m.blending = .transparent(opacity: .init(floatLiteral: 1))
      let e = ModelEntity(mesh: .generatePlane(width: wide, depth: deep), materials: [m])
      e.position.y = 0.002
      return e
    }

    private static func brandMark() async -> TextureResource? {
      guard let image = UIImage(named: "BrandMark", in: .main, compatibleWith: .init(userInterfaceStyle: .light))?.cgImage else { return nil }
      return try? await TextureResource(image: image, options: .init(semantic: .raw))
    }

    /// Logo trắng trên nền đen: độ trong của vật liệu PBR đọc kênh màu, không đọc alpha.
    private static func brandMask() async -> TextureResource? {
      let n = 256, box = CGRect(x: 0, y: 0, width: n, height: n)
      guard let mark = UIImage(named: "BrandMark", in: .main, compatibleWith: .init(userInterfaceStyle: .light))?.cgImage,
        let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return nil }
      c.draw(mark, in: box.insetBy(dx: 6, dy: 6))
      c.setBlendMode(.sourceIn)
      c.setFillColor(gray: 1, alpha: 1)
      c.fill(box)
      c.setBlendMode(.destinationOver)
      c.setFillColor(gray: 0, alpha: 1)
      c.fill(box)
      guard let image = c.makeImage() else { return nil }
      return try? await TextureResource(image: image, options: .init(semantic: .raw))
    }

    /// Mặt ngoài của bánh tạ (m từ tâm đòn): đo trên khối có bán kính lớn nhất, không ghi cứng.
    private static func plateFace(_ model: Entity) -> Float {
      var face: Float = 0.735
      func walk(_ e: Entity) {
        if e is ModelEntity || e.components.has(ModelComponent.self) {
          let b = e.visualBounds(recursive: false, relativeTo: model)
          if b.extents.y > 0.4, b.extents.x < 0.2 { face = max(abs(b.max.x), abs(b.min.x)) + 0.0015 }
        }
        for c in e.children { walk(c) }
      }
      walk(model)
      return face
    }

    /// Dụng cụ dùng chung của app, cộng logo (`FigureLogo`).
    private static func tool(_ key: String) async -> Entity? {
      guard let file = try? await Entity(named: "equipment_\(key)", in: .main), let model = file.findEntity(named: "EQ_\(key)") else { return nil }
      model.removeFromParent()
      model.transform = .identity
      let holder = Entity()
      holder.addChild(model)
      if let mark = await brandMask() {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: UIColor(white: 0.46, alpha: 1))  // thép xỉn, chìm hơn logo quần
        m.roughness = 0.45
        m.metallic = 0.35
        m.emissiveColor = .init(color: UIColor(white: 0.5, alpha: 1))
        m.emissiveIntensity = 0.08
        m.blending = .transparent(opacity: .init(scale: 1, texture: .init(mark)))
        m.opacityThreshold = 0.5  // cắt theo nét: phần trong suốt không còn bắt sáng thành khung vuông
        FigureLogo.add(key, to: holder, material: m)
        // Bánh tạ đòn: một logo mỗi bánh, chỉ ở mặt ngoài (Kiệt 27/12).
        for side in key.hasPrefix("barbell") ? [Float(1), -1] : [] {
          let e = ModelEntity(mesh: .generatePlane(width: 0.058, height: 0.058), materials: [m])
          e.orientation = simd_quatf(angle: side * .pi / 2, axis: [0, 1, 0])
          e.position = [side * plateFace(model), 0.130, 0]
          holder.addChild(e)
        }
      }
      return holder
    }
  }
#endif
