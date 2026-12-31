#if DEBUG
  import RealityKit
  import UIKit
  import simd

  /// A cable machine around the figure: the wire runs from the bar in the hands to the wheel above, and the lifted part
  /// of the weight stack rises by exactly as much as the wire is pulled out. Same rule as `pull()` in
  /// `artifacts/exercise-visual-system/figure/film.py`.
  ///
  /// Máy cáp: dây nối thanh kéo với ròng rọc, khối tạ lên đúng bằng đoạn dây kéo ra. Trụ máy đứng trước mặt người tập
  /// nên mờ đi khi nhìn chính diện.
  @MainActor
  final class FigureCable {
    /// Trụ máy, khối tạ và đoạn dây chạy xuống khối tạ.
    let machine = Entity()
    /// Đoạn dây từ ròng rọc tới tay: luôn thấy rõ.
    let line: ModelEntity
    private let load: Entity
    private let drop: ModelEntity
    private let spec: FigureGuide.Cable
    private let pulley: SIMD3<Float>
    private let start: Float
    private var shown: Float = 1

    init(_ spec: FigureGuide.Cable, tower: Entity, load: Entity, bar: SIMD3<Float>) {
      var steel = PhysicallyBasedMaterial()
      steel.baseColor = .init(tint: UIColor(white: 0.62, alpha: 1))
      steel.roughness = 0.35
      steel.metallic = 0.6
      func wire() -> ModelEntity { ModelEntity(mesh: .generateCylinder(height: 1, radius: 0.0032), materials: [steel]) }
      self.spec = spec
      self.load = load
      line = wire()
      drop = wire()
      pulley = spec.pulley.vector + (spec.at?.vector ?? .zero)
      start = simd_distance(spec.pulley.vector + (spec.at?.vector ?? .zero), bar + spec.hook.vector)
      let place = spec.at?.vector ?? .zero
      for e in [tower, load, drop] { machine.addChild(e) }
      tower.position = place
      draw(bar: bar)
    }

    func draw(bar: SIMD3<Float>) {
      let hook = bar + spec.hook.vector, place = spec.at?.vector ?? .zero
      let up = max(simd_distance(pulley, hook) - start, 0)
      load.position = place + [0, up, 0]
      Self.stretch(line, from: hook, to: pulley)
      let high = spec.drop.vector + place
      Self.stretch(drop, from: [high.x, spec.top + place.y + up, high.z], to: high)
    }

    /// `yaw` 0 = nhìn chính diện: trụ máy chắn người tập nên gần như trong suốt.
    func face(yaw: Float) {
      let away = abs(remainder(yaw, 2 * .pi)) * 180 / .pi
      let u = min(max((away - 12) / 16, 0), 1)
      let clear: Float = 0.08 + 0.92 * u * u * (3 - 2 * u)
      guard abs(clear - shown) > 0.004 else { return }
      shown = clear
      if clear > 0.985 { machine.components.remove(OpacityComponent.self) }
      else { machine.components.set(OpacityComponent(opacity: clear)) }
    }

    private static func stretch(_ e: Entity, from a: SIMD3<Float>, to b: SIMD3<Float>) {
      let d = b - a, n = max(simd_length(d), 0.001)
      e.position = (a + b) / 2
      e.orientation = simd_quatf(from: [0, 1, 0], to: d / n)
      e.scale = [1, n, 1]
    }
  }

  extension [Float] {
    /// Ba số đầu; thiếu thì coi là 0.
    fileprivate var vector: SIMD3<Float> { count == 3 ? SIMD3(self[0], self[1], self[2]) : .zero }
  }
#endif
