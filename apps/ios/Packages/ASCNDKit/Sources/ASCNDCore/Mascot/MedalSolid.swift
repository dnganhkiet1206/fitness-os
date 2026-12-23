import Foundation

/// The solid of one medal: a grid of heights plus a signed distance to the silhouette, turned into a closed mesh (raised
/// front, wall, flat back). Files come from `tools/koa-medals/solid.py`; the silhouette may have holes and thin bars, so
/// the outline is traced through the cells (marching squares) instead of being cut by a texture.
///
/// Khối của một huy chương 3D. Khung là −1…1 mỗi chiều, y lên trên, mặt trước nhìn về +z. Kích cỡ và thứ tự tam giác kiểm
/// bằng `MedalSolidTests`.
public struct MedalSolid: Sendable {
  public struct Part: Sendable {
    public var positions: [SIMD3<Float>] = []
    public var normals: [SIMD3<Float>] = []
    public var uvs: [SIMD2<Float>] = []
    public var indices: [UInt32] = []
  }

  /// Where text fits on the back, in 0…1 of the front picture, y down.
  ///
  /// Chỗ khắc chữ mặt sau, theo ảnh mặt trước.
  public struct Plaque: Sendable, Equatable {
    public let x: Double, y: Double, width: Double, height: Double
  }

  public let grid: Int
  public let rise: Float
  public let plaque: Plaque
  let heights: [UInt8]
  let edge: [UInt8]

  public enum Failure: Error { case malformed }

  /// `bytes` is the decompressed file: u16 grid, f32 rise, 4 × u16 plaque (of 1024), then heights and distances.
  ///
  /// `bytes` là tệp đã giải nén, số viết theo thứ tự byte nhỏ trước.
  public init(bytes: [UInt8]) throws {
    guard bytes.count > 14 else { throw Failure.malformed }
    func u16(_ i: Int) -> Int { Int(bytes[i]) | Int(bytes[i + 1]) << 8 }
    let n = u16(0)
    guard n >= 2, bytes.count == 14 + 2 * n * n else { throw Failure.malformed }
    grid = n
    rise = Float(bitPattern: UInt32(u16(2)) | UInt32(u16(4)) << 16)
    guard rise.isFinite, rise >= 0, rise < 1 else { throw Failure.malformed }
    let r = (0..<4).map { Double(u16(6 + $0 * 2)) / 1024 }
    plaque = Plaque(x: r[0], y: r[1], width: r[2], height: r[3])
    heights = Array(bytes[14..<(14 + n * n)])
    edge = Array(bytes[(14 + n * n)...])
  }

  /// Distance to the silhouette in cells at a point of the front picture (0…1, y down); positive is metal.
  ///
  /// Khoảng cách tới mép, tính bằng ô lưới; dương là có kim loại.
  public func inset(_ x: Double, _ y: Double) -> Double {
    let n = Double(grid - 1)
    let px = min(max(x, 0), 1) * n, py = min(max(y, 0), 1) * n
    let i = min(Int(px), grid - 2), j = min(Int(py), grid - 2)
    let fx = px - Double(i), fy = py - Double(j)
    func at(_ a: Int, _ b: Int) -> Double { (Double(edge[b * grid + a]) - 128) / 16 }
    return (at(i, j) * (1 - fx) + at(i + 1, j) * fx) * (1 - fy) + (at(i, j + 1) * (1 - fx) + at(i + 1, j + 1) * fx) * fy
  }

  public func mesh(thickness: Float) -> (front: Part, wall: Part, back: Part) {
    var front = Part(), wall = Part(), back = Part()
    let n = grid
    // Đỉnh dùng chung: nút lưới (0), điểm cắt trên cạnh ngang (1), trên cạnh dọc (2).
    var shared = [Int32](repeating: -1, count: 3 * n * n)
    var wallTop: [Int32: UInt32] = [:]
    let step = 2 / Float(n - 1)

    func vertex(_ kind: Int, _ i: Int, _ j: Int) -> Int32 {
      let slot = kind * n * n + j * n + i
      if shared[slot] >= 0 { return shared[slot] }
      var t: Float = 0
      let a = j * n + i, b = kind == 1 ? a + 1 : a + n
      if kind > 0 {
        let da = Float(edge[a]) - 127.5, db = Float(edge[b]) - 127.5
        t = da / (da - db)
      }
      let x = Float(i) + (kind == 1 ? t : 0), y = Float(j) + (kind == 2 ? t : 0)
      let h = kind == 0 ? Float(heights[a]) : Float(heights[a]) * (1 - t) + Float(heights[b]) * t
      let id = Int32(front.positions.count)
      let u = x / Float(n - 1), v = 1 - y / Float(n - 1)
      front.positions.append([x * step - 1, 1 - y * step, h / 255 * rise])
      front.normals.append([0, 0, 1])
      front.uvs.append([u, v])
      back.positions.append([x * step - 1, 1 - y * step, -thickness])
      back.normals.append([0, 0, -1])
      back.uvs.append([1 - u, v])
      shared[slot] = id
      return id
    }

    func rim(_ v: Int32, _ out: SIMD3<Float>) -> UInt32 {
      if let i = wallTop[v] {
        wall.normals[Int(i)] += out
        wall.normals[Int(i) + 1] += out
        return i
      }
      let i = UInt32(wall.positions.count)
      wall.positions += [front.positions[Int(v)], back.positions[Int(v)]]
      wall.uvs += [front.uvs[Int(v)], front.uvs[Int(v)]]
      wall.normals += [out, out]
      wallTop[v] = i
      return i
    }

    for j in 0..<(n - 1) {
      for i in 0..<(n - 1) {
        // ngược chiều kim đồng hồ khi nhìn từ trước: dưới trái, dưới phải, trên phải, trên trái
        let corner = [(i, j + 1), (i + 1, j + 1), (i + 1, j), (i, j)]
        let cut = [(1, i, j + 1), (2, i + 1, j), (1, i, j), (2, i, j)]
        let inside = corner.map { edge[$0.1 * n + $0.0] >= 128 }
        guard inside.contains(true) else { continue }
        var ring: [Int32] = [], leaving: Int32?, firstEnter: Int32?
        var walls: [(Int32, Int32)] = []
        for k in 0..<4 {
          if inside[k] { ring.append(vertex(0, corner[k].0, corner[k].1)) }
          guard inside[k] != inside[(k + 1) % 4] else { continue }
          let v = vertex(cut[k].0, cut[k].1, cut[k].2)
          ring.append(v)
          if inside[k] {
            leaving = v
          } else if let from = leaving {
            walls.append((from, v))
            leaving = nil
          } else {
            firstEnter = v
          }
        }
        if let from = leaving, let to = firstEnter { walls.append((from, to)) }
        for k in 1..<max(2, ring.count - 1) where ring.count > 2 {
          let (a, b, c) = (UInt32(ring[0]), UInt32(ring[k]), UInt32(ring[k + 1]))
          front.indices += [a, b, c]
          back.indices += [a, c, b]
        }
        for (a, b) in walls {
          let d = front.positions[Int(b)] - front.positions[Int(a)]
          let length = (d.x * d.x + d.y * d.y).squareRoot()
          guard length > 1e-6 else { continue }
          let out = SIMD3<Float>(d.y / length, -d.x / length, 0)
          let p = rim(a, out), q = rim(b, out)
          wall.indices += [p + 1, q + 1, q, p + 1, q, p]
        }
      }
    }
    for i in wall.normals.indices {
      let v = wall.normals[i], l = (v.x * v.x + v.y * v.y).squareRoot()
      wall.normals[i] = l > 1e-6 ? v / l : [0, 1, 0]
    }
    return (front, wall, back)
  }
}
