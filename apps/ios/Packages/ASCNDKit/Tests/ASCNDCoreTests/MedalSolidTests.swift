import Foundation
import Testing

@testable import ASCNDCore

struct MedalSolidTests {
  /// Vành khuyên trên lưới n × n: có mép ngoài và một lỗ.
  private func ring(_ n: Int = 64) -> [UInt8] {
    var b: [UInt8] = [UInt8(n), 0]
    withUnsafeBytes(of: Float(0.1).bitPattern.littleEndian) { b += $0 }
    for v in [256, 512, 128, 64] { b += [UInt8(v & 255), UInt8(v >> 8)] }
    b += [UInt8](repeating: 255, count: n * n)
    let c = Double(n - 1) / 2
    for j in 0..<n {
      for i in 0..<n {
        let r = ((Double(i) - c) * (Double(i) - c) + (Double(j) - c) * (Double(j) - c)).squareRoot()
        b.append(UInt8(max(0, min(255, 128 + 16 * min(c * 0.9 - r, r - c * 0.4)))))
      }
    }
    return b
  }

  private func area(_ p: MedalSolid.Part) -> Float {
    stride(from: 0, to: p.indices.count, by: 3).reduce(0) { sum, t in
      let a = p.positions[Int(p.indices[t])], b = p.positions[Int(p.indices[t + 1])], c = p.positions[Int(p.indices[t + 2])]
      return sum + ((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) / 2
    }
  }

  @Test func faceAreasMatchTheRingAndPointOppositeWays() throws {
    let m = try MedalSolid(bytes: ring()).mesh(thickness: 0.1)
    let want = Float.pi * (0.81 - 0.16)
    #expect(abs(area(m.front) - want) < 0.02 * want)
    #expect(abs(area(m.back) + want) < 0.02 * want)
  }

  @Test func theSolidIsClosed() throws {
    let m = try MedalSolid(bytes: ring()).mesh(thickness: 0.1)
    // Mỗi cạnh có hướng phải gặp đúng một cạnh ngược hướng: kín, không lật mặt nào.
    struct Edge: Hashable { let a: SIMD3<Float>, b: SIMD3<Float> }
    var open: [Edge: Int] = [:]
    for p in [m.front, m.wall, m.back] {
      for t in stride(from: 0, to: p.indices.count, by: 3) {
        for k in 0..<3 {
          let a = p.positions[Int(p.indices[t + k])], b = p.positions[Int(p.indices[t + (k + 1) % 3])]
          open[Edge(a: a, b: b), default: 0] += 1
          open[Edge(a: b, b: a), default: 0] -= 1
        }
      }
    }
    #expect(open.values.allSatisfy { $0 == 0 })
  }

  @Test func wallsFaceOutwards() throws {
    let w = try MedalSolid(bytes: ring()).mesh(thickness: 0.1).wall
    for (p, n) in zip(w.positions, w.normals) {
      let r = (p.x * p.x + p.y * p.y).squareRoot()
      let dot = (p.x * n.x + p.y * n.y) / r
      #expect(r > 0.65 ? dot > 0.8 : dot < -0.8)
    }
  }

  @Test func insetAndPlaqueReadBack() throws {
    let s = try MedalSolid(bytes: ring())
    #expect(s.inset(0.5, 0.5) < 0)
    #expect(s.inset(0.5 + 0.325, 0.5) > 3)
    #expect(s.plaque == .init(x: 0.25, y: 0.5, width: 0.125, height: 0.0625))
  }

  @Test func brokenFilesAreRefused() {
    #expect(throws: MedalSolid.Failure.self) { try MedalSolid(bytes: []) }
    #expect(throws: MedalSolid.Failure.self) { try MedalSolid(bytes: Array(ring().dropLast())) }
  }
}
