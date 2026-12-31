#if DEBUG
  import RealityKit
  import UIKit
  import simd

  /// A resistance band held in both fists, redrawn for each pose. It runs straight between the hands, turns round the
  /// thumb side, passes through the fist and hangs from the little-finger side; the more it is stretched, the thinner.
  /// Same shape as `strip()` in `artifacts/exercise-visual-system/figure/pullapart.py`.
  ///
  /// Dây kháng lực nối hai nắm tay, vẽ lại theo từng tư thế: càng kéo càng mảnh, hai đầu thừa buông xuống.
  @MainActor
  final class FigureBand {
    let entity: ModelEntity
    private let mesh: LowLevelMesh
    private let rest: Float
    private static let bend = 9, ring = 12
    private static let rows = 3 + bend * 2 + 2  // giữa, hai khúc cong, đuôi, nắp đuôi
    private static let wide: Float = 0.026, thick: Float = 0.0045, tail: Float = 0.150, radius: Float = 0.014

    init?(rest: Float) async {
      let per = Self.rows * Self.ring
      var d = LowLevelMesh.Descriptor()
      d.vertexCapacity = per * 2
      d.vertexAttributes = [
        .init(semantic: .position, format: .float3, layoutIndex: 0, offset: 0),
        .init(semantic: .normal, format: .float3, layoutIndex: 0, offset: 12),
      ]
      d.vertexLayouts = [.init(bufferIndex: 0, bufferStride: 24)]
      d.indexCapacity = (Self.rows - 1) * Self.ring * 6 * 2
      d.indexType = .uint16
      guard let mesh = try? LowLevelMesh(descriptor: d) else { return nil }
      mesh.withUnsafeMutableIndices { raw in
        let out = raw.bindMemory(to: UInt16.self)
        var k = 0
        for side in 0..<2 {
          for i in 0..<(Self.rows - 1) {
            for j in 0..<Self.ring {
              let a = side * per + i * Self.ring + j, b = side * per + i * Self.ring + (j + 1) % Self.ring
              let quad = side == 0 ? [a, b, b + Self.ring, a, b + Self.ring, a + Self.ring] : [a, b + Self.ring, b, a, a + Self.ring, b + Self.ring]
              for v in quad { out[k] = UInt16(v); k += 1 }
            }
          }
        }
      }
      let box = BoundingBox(min: [-1.2, 0, -1.2], max: [1.2, 2.2, 1.2])
      mesh.parts.replaceAll([.init(indexOffset: 0, indexCount: d.indexCapacity, topology: .triangle, materialIndex: 0, bounds: box)])
      guard let resource = try? await MeshResource(from: mesh) else { return nil }
      var m = PhysicallyBasedMaterial()
      // Xanh thép: tách khỏi người than chì, nền sáng và nền tối. Không dùng cam, màu đó dành cho cơ.
      m.baseColor = .init(tint: UIColor(red: 0.50, green: 0.73, blue: 0.88, alpha: 1))
      m.roughness = 0.55
      m.metallic = 0.0
      m.faceCulling = .none
      self.mesh = mesh
      self.rest = rest
      entity = ModelEntity(mesh: resource, materials: [m])
    }

    private struct Row { var at: SIMD3<Float>; var across: SIMD3<Float>; var width: Float; var depth: Float }

    func draw(_ pack: FigurePack, at time: Double) {
      guard let p = pack.joint("bar", at: time), let q = pack.joint("tail", at: time), p.x > 0.01 else { return }
      let rows = path(p, q)
      mesh.withUnsafeMutableBytes(bufferIndex: 0) { raw in
        let out = raw.bindMemory(to: Float.self)
        for i in rows.indices {
          let along = simd_normalize(rows[min(i + 1, rows.count - 1)].at - rows[max(i - 1, 0)].at)
          let r = rows[i], n = simd_normalize(simd_cross(along, r.across))
          for j in 0..<Self.ring {
            let a = Float(j) / Float(Self.ring) * 2 * .pi, c = cos(a), s = sin(a)
            func soft(_ x: Float, _ e: Float) -> Float { x < 0 ? -pow(-x, e) : pow(x, e) }  // tiết diện chữ nhật bo góc
            let v = r.at + r.across * (r.width / 2 * soft(c, 0.5)) + n * (r.depth / 2 * soft(s, 0.5))
            var normal = along
            if i < rows.count - 1 { normal = simd_normalize(r.across * soft(c, 1.5) / r.width + n * soft(s, 1.5) / r.depth) }
            for side in 0..<2 {
              let o = (side * rows.count * Self.ring + i * Self.ring + j) * 6, sign: Float = side == 0 ? 1 : -1
              out[o] = v.x * sign
              out[o + 1] = v.y
              out[o + 2] = v.z
              out[o + 3] = normal.x * sign
              out[o + 4] = normal.y
              out[o + 5] = normal.z
            }
          }
        }
      }
    }

    /// Nửa trái của dây, từ giữa ngực ra tới đầu thừa.
    private func path(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> [Row] {
      let up = SIMD3<Float>(0, 1, 0), axis = simd_normalize(p - q), r = Self.radius
      let mid = SIMD3<Float>(0, p.y, p.z), inward = simd_normalize(mid - p)
      let out = simd_normalize(SIMD3<Float>(-axis.x, 0, -axis.z))
      let thin = (rest / p.x).squareRoot()
      func curve(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
        a * ((1 - t) * (1 - t)) + b * (2 * t * (1 - t)) + c * (t * t)
      }
      var rows: [Row] = []
      func add(_ at: SIMD3<Float>, free: Float, end: Float) {
        let fist = 1 - free - end
        rows.append(Row(at: at, across: up, width: Self.wide * (thin * free + 0.55 * fist + end), depth: Self.thick * (thin * free + 2.4 * fist + end)))
      }
      let start = p + inward * r
      for k in [Float(0), 0.5, 0.9] { add(mid + (start - mid) * k, free: 1, end: 0) }
      for i in 0..<Self.bend { let t = Float(i) / Float(Self.bend - 1); add(curve(start, p, p - axis * r, t), free: 1 - t, end: 0) }
      let from = rows.count
      for i in 0..<Self.bend { let t = Float(i) / Float(Self.bend - 1); add(curve(q + axis * r, q, q - up * r, t), free: 0, end: t) }
      add(q - up * Self.tail, free: 0, end: 1)
      for i in 0..<rows.count {
        let t = simd_normalize(rows[min(i + 1, rows.count - 1)].at - rows[max(i - 1, 0)].at)
        // Trên người dây dựng đứng; ở đuôi, bề rộng xoay theo khúc cong nên không bị xoắn.
        rows[i].across = i >= from ? simd_normalize(up * max(1 - t.y * t.y, 0).squareRoot() + out * -t.y) : simd_normalize(up - t * t.y)
      }
      var cap = rows[rows.count - 1]
      cap.width = 0.0005
      cap.depth = 0.0005
      cap.at.y -= 0.0005
      rows.append(cap)
      return rows
    }
  }
#endif
