import ASCNDCore
import RealityKit
import UIKit

/// Builds the RealityKit entity of one struck medal from the files made by `tools/koa-medals/solid.py`: a solid with the
/// same relief and colours as the flat picture, and a hammered back that carries only the app's mark.
///
/// Dựng huy chương 3D. Mặt sau chỉ có logo, không khắc chữ (Kiệt 23/12: app có nhiều thứ tiếng, và tên app có thể đổi).
enum Medal3DModel {
  enum Failure: Error { case missing(String) }

  static let thickness: Float = 0.11

  @MainActor static func load(key: String, tier: Awards.Tier, earned: Bool) async throws -> Entity {
    let made = try await Task.detached(priority: .userInitiated) {
      try prepare(key: key, tier: tier, earned: earned)
    }.value
    async let color = texture(made.color, .color)
    async let normal = texture(made.normal, .normal)
    async let rough = texture(made.rough, .raw)
    async let backColor = texture(made.backColor, .color)
    async let backNormal = texture(made.backNormal, .normal)

    var face = PhysicallyBasedMaterial()
    face.metallic = 1.0
    face.baseColor = .init(texture: .init(try await color))
    face.normal = .init(texture: .init(try await normal))
    face.roughness = .init(scale: 1, texture: .init(try await rough))
    var back = PhysicallyBasedMaterial()
    back.metallic = 1.0
    back.baseColor = .init(texture: .init(try await backColor))
    back.normal = .init(texture: .init(try await backNormal))
    back.roughness = 0.36
    var wall = PhysicallyBasedMaterial()
    wall.metallic = 1.0
    wall.baseColor = .init(tint: UIColor(cgColor: metal(tier, earned: earned)))
    wall.roughness = 0.3
    if !earned {
      // Chưa đạt: than mờ, không phải kim loại. Trước 23/12 nó chỉ mất màu mà vẫn bóng, nên dưới đèn nhìn hệt huy chương bạc.
      face = matte(face)
      back = matte(back)
      wall = matte(wall)
    }

    let medal = Entity()
    for (part, material) in [(made.mesh.front, face), (made.mesh.wall, wall), (made.mesh.back, back)] {
      medal.addChild(ModelEntity(mesh: try await mesh(part), materials: [material]))
    }
    return medal
  }

  /// The same material with its shine taken away, for a medal that is not earned yet.
  private static func matte(_ material: PhysicallyBasedMaterial) -> PhysicallyBasedMaterial {
    var m = material
    m.metallic = 0.0
    m.roughness = 0.95
    m.specular = 0.15
    return m
  }

  /// A studio made of soft boxes, drawn here so no photo is needed. Polished metal is only as good as what it reflects.
  ///
  /// Phòng chụp giả cho kim loại phản chiếu: hộp đèn lớn trên cao, dải mảnh hai bên, nền tối để có tương phản.
  @MainActor static func studio() async throws -> EnvironmentResource {
    let size = CGSize(width: 1024, height: 512)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let picture = UIGraphicsImageRenderer(size: size, format: format).image { c in
      let g = c.cgContext
      let sky = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [UIColor(white: 0.62, alpha: 1).cgColor, UIColor(white: 0.26, alpha: 1).cgColor, UIColor(white: 0.10, alpha: 1).cgColor] as CFArray,
        locations: [0, 0.5, 1])
      if let sky { g.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 512), options: []) }
      func box(_ r: CGRect, _ white: CGFloat, _ blur: CGFloat) {
        g.saveGState()
        g.setShadow(offset: .zero, blur: blur, color: UIColor(white: white, alpha: 1).cgColor)
        g.setFillColor(UIColor(white: white, alpha: 1).cgColor)
        g.addPath(UIBezierPath(roundedRect: r, cornerRadius: 16).cgPath)
        g.fillPath()
        g.restoreGState()
      }
      // Lặp quanh vòng để góc quay nào cũng có đèn lướt qua.
      for x in stride(from: CGFloat(0), to: 1024, by: 512) {
        box(CGRect(x: x + 60, y: 70, width: 170, height: 130), 1, 26)
        box(CGRect(x: x + 330, y: 120, width: 34, height: 220), 0.95, 14)
        box(CGRect(x: x + 420, y: 60, width: 60, height: 90), 0.8, 20)
        box(CGRect(x: x + 120, y: 400, width: 240, height: 22), 0.55, 18)
      }
    }
    guard let cg = picture.cgImage else { throw Failure.missing("studio") }
    return try await EnvironmentResource(equirectangular: cg)
  }

  // MARK: - Chuẩn bị (ngoài luồng chính)

  private struct Made: @unchecked Sendable {
    let mesh: (front: MedalSolid.Part, wall: MedalSolid.Part, back: MedalSolid.Part)
    let color: CGImage, normal: CGImage, rough: CGImage, backColor: CGImage, backNormal: CGImage
  }

  private static func prepare(key: String, tier: Awards.Tier, earned: Bool) throws -> Made {
    let solid = try solid(key)
    let color = try image("\(key)_color")
    let engraved = try engrave(solid: solid, metal: metal(tier, earned: earned))
    return Made(
      mesh: solid.mesh(thickness: thickness), color: earned ? color : try dull(color), normal: try image("\(key)_normal"),
      rough: try image("\(key)_rough"), backColor: engraved.color, backNormal: engraved.normal)
  }

  static func solid(_ key: String) throws -> MedalSolid {
    guard let url = Bundle.main.url(forResource: key, withExtension: "medalsolid") else { throw Failure.missing(key) }
    let raw = try (try Data(contentsOf: url) as NSData).decompressed(using: .zlib) as Data
    return try MedalSolid(bytes: [UInt8](raw))
  }

  static func image(_ name: String) throws -> CGImage {
    guard let url = Bundle.main.url(forResource: name, withExtension: "heic"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { throw Failure.missing(name) }
    return image
  }

  /// Màu kim loại chính của hạng (như `tools/koa-medals/paint.py`); chưa đạt thì là than mờ.
  private static func metal(_ tier: Awards.Tier, earned: Bool) -> CGColor {
    guard earned else { return CGColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1) }
    return switch tier {
    case .bronze: CGColor(red: 0.81, green: 0.58, blue: 0.42, alpha: 1)
    case .silver: CGColor(red: 0.83, green: 0.84, blue: 0.85, alpha: 1)
    case .gold: CGColor(red: 0.95, green: 0.78, blue: 0.47, alpha: 1)
    case .platinum: CGColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 1)
    }
  }

  /// Bản chưa đạt: cùng hình, rút hết màu, còn một dải xám than hẹp để hình nổi vẫn đọc được.
  private static func dull(_ image: CGImage) throws -> CGImage {
    let (w, h) = (image.width, image.height)
    guard
      let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { throw Failure.missing("dull") }
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    c.setFillColor(gray: 0.12, alpha: 0.78)
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    guard let out = c.makeImage() else { throw Failure.missing("dull") }
    return out
  }

  /// Cuts the mark, a ring around it and an inner border into the back: draws a depth picture, then turns its slope into
  /// a normal map.
  ///
  /// Khắc chìm logo, vòng quanh logo và đường viền vào mặt sau rèn búa.
  private static func engrave(solid: MedalSolid, metal: CGColor) throws -> (color: CGImage, normal: CGImage) {
    let n = 768
    guard
      let c = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { throw Failure.missing("engrave") }
    c.setFillColor(gray: 0, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: n, height: n))
    // Mặt sau lật ngang so với ảnh mặt trước. Hình thủng nhiều quá thì không có chỗ, để trơn.
    let p = solid.plaque
    let side = CGFloat(min(p.width, p.height)) * CGFloat(n)
    if side >= 60 {
      let middle = CGPoint(x: CGFloat(1 - p.x - p.width / 2) * CGFloat(n), y: CGFloat(p.y + p.height / 2) * CGFloat(n))
      UIGraphicsPushContext(c)
      c.saveGState()
      c.translateBy(x: 0, y: CGFloat(n))
      c.scaleBy(x: 1, y: -1)
      c.setStrokeColor(gray: 1, alpha: 1)
      for (r, w) in [(0.485, 0.016), (0.445, 0.006)] {
        c.setLineWidth(side * w)
        c.strokeEllipse(in: CGRect(x: middle.x - side * r, y: middle.y - side * r, width: side * r * 2, height: side * r * 2))
      }
      let mark = side * 0.62
      UIImage(named: "BrandMark")?.withTintColor(.white, renderingMode: .alwaysOriginal)
        .draw(in: CGRect(x: middle.x - mark / 2, y: middle.y - mark * 0.53, width: mark, height: mark))
      c.restoreGState()
      UIGraphicsPopContext()
    }
    guard let data = c.data else { throw Failure.missing("engrave") }
    let ink = data.bindMemory(to: UInt8.self, capacity: n * n)
    var cut = [Float](repeating: 0, count: n * n), depth = cut
    for y in 0..<n {
      for x in 0..<n {
        let inset = solid.inset(1 - Double(x) / Double(n - 1), Double(y) / Double(n - 1))
        cut[y * n + x] = max(Float(ink[y * n + x]) / 255, Float(max(0, 1 - abs(inset - 4.2) / 0.55)))
        depth[y * n + x] = cut[y * n + x]
      }
    }
    // vết búa: chỏm cầu nông, đặt theo dãy số tất định để lần nào mở cũng là một huy chương
    var seed: UInt32 = 20_261_223
    func next(_ top: Int) -> Int {
      seed = seed &* 1_664_525 &+ 1_013_904_223
      return Int(seed >> 8) % top
    }
    for _ in 0..<900 {
      let (cx, cy, r) = (next(n), next(n), 14 + next(16))
      for y in max(0, cy - r)...min(n - 1, cy + r) {
        for x in max(0, cx - r)...min(n - 1, cx + r) {
          let q = 1 - Float((x - cx) * (x - cx) + (y - cy) * (y - cy)) / Float(r * r)
          if q > 0 { depth[y * n + x] = max(depth[y * n + x], q * 0.9) }
        }
      }
    }
    var color = [UInt8](repeating: 255, count: n * n * 4), normal = color
    let rgb = (metal.components ?? [1, 1, 1, 1]).map { Float($0) }
    for y in 0..<n {
      for x in 0..<n {
        let i = y * n + x
        let l = y * n + max(x - 1, 0), r = y * n + min(x + 1, n - 1), u = max(y - 1, 0) * n + x, d = min(y + 1, n - 1) * n + x
        // khắc chìm: cao độ = −độ sâu
        var v = SIMD3<Float>((cut[r] - cut[l]) * 0.9 + (depth[r] - depth[l]) * 0.55, (cut[u] - cut[d]) * 0.9 + (depth[u] - depth[d]) * 0.55, 1)
        v /= (v.x * v.x + v.y * v.y + 1).squareRoot()
        let shade = (1 - 0.74 * min(1, cut[i])) * (1 - 0.07 * depth[i])
        for k in 0..<3 {
          color[i * 4 + k] = UInt8(max(0, min(255, rgb[k] * shade * 255)))
          normal[i * 4 + k] = UInt8(max(0, min(255, (v[k] * 0.5 + 0.5) * 255)))
        }
      }
    }
    return (try picture(color, n), try picture(normal, n))
  }

  private static func picture(_ bytes: [UInt8], _ n: Int) throws -> CGImage {
    guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
      let image = CGImage(
        width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)
    else { throw Failure.missing("picture") }
    return image
  }

  @MainActor private static func texture(_ image: CGImage, _ semantic: TextureResource.Semantic) async throws -> TextureResource {
    try await TextureResource(image: image, options: .init(semantic: semantic, mipmapsMode: .allocateAndGenerateAll))
  }

  @MainActor private static func mesh(_ part: MedalSolid.Part) async throws -> MeshResource {
    var d = MeshDescriptor()
    d.positions = MeshBuffers.Positions(part.positions)
    d.normals = MeshBuffers.Normals(part.normals)
    d.textureCoordinates = MeshBuffers.TextureCoordinates(part.uvs)
    d.primitives = .triangles(part.indices)
    return try await MeshResource(from: [d])
  }
}
