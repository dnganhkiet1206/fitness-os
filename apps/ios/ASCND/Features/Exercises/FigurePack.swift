#if DEBUG
  import Foundation
  import simd

  /// Data of the hand-made ASCND figure, written by `artifacts/exercise-visual-system/figure/export_app.py`:
  /// one shared mesh (`figure_mesh.bin`) and one motion file per exercise (`<id>_figure.bin`).
  ///
  /// Dữ liệu nhân vật tự nặn: lưới dùng chung cho mọi bài và một tệp chuyển động cho mỗi bài.
  struct FigurePack {
    struct MeshHeader: Decodable {
      let schema: Int, vertices: Int, body_vertices: Int, body_indices: Int, indices: Int
      let groups: [String]
      let mesh: String
      let triangles: [Int], lit: [Int], logo_uv: [Int]
    }
    struct MotionHeader: Decodable {
      let schema: Int, mesh: String, vertices: Int, shapes: Int, fps: Double, frames: Int
      let joints: [String]
      let phases: [Phase]
      let position_scale: [Float], normal_scale: [Float]
      let positions: [Int], normals: [Int], weights: [Int], joint_track: [Int]
    }
    /// `["down", 2.0]`: tên pha và số giây.
    struct Phase: Decodable, Equatable {
      enum Kind: String, Decodable { case top, down, bottom, up, ready, open, pull, push, squeeze, close, together }
      let kind: Kind
      let seconds: Double
      init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        kind = try c.decode(Kind.self)
        seconds = try c.decode(Double.self)
      }
    }

    let mesh: MeshHeader, meshData: Data
    let motion: MotionHeader, motionData: Data
    let guide: FigureGuide
    private let weights: [Float]
    private let track: [Float]

    var duration: Double { Double(motion.frames) / motion.fps }

    static func exists(_ id: String) -> Bool {
      Bundle.main.url(forResource: "\(id)_figure", withExtension: "bin") != nil
        && Bundle.main.url(forResource: "\(id)_guide", withExtension: "json") != nil
    }

    /// Đọc và giải nén; hỏng hoặc hai tệp không cùng lưới thì `nil` (màn lùi về bản 3D cũ).
    static func load(_ id: String) -> FigurePack? {
      guard let (mesh, meshData) = read("figure_mesh", MeshHeader.self),
        let (motion, motionData) = read("\(id)_figure", MotionHeader.self),
        mesh.schema == 1, motion.schema == 1, mesh.mesh == motion.mesh, mesh.vertices == motion.vertices,
        let url = Bundle.main.url(forResource: "\(id)_guide", withExtension: "json"),
        let json = try? Data(contentsOf: url),
        let guide = try? JSONDecoder().decode(FigureGuide.self, from: json), !guide.steps.isEmpty
      else { return nil }
      return FigurePack(
        mesh: mesh, meshData: meshData, motion: motion, motionData: motionData, guide: guide,
        weights: floats(motionData, motion.weights), track: floats(motionData, motion.joint_track))
    }

    private static func read<H: Decodable>(_ name: String, _ type: H.Type) -> (H, Data)? {
      guard let url = Bundle.main.url(forResource: name, withExtension: "bin"),
        let packed = try? Data(contentsOf: url),
        let raw = try? (packed as NSData).decompressed(using: .lzfse) as Data,
        raw.count > 8, raw.prefix(4) == Data("AFG1".utf8)
      else { return nil }
      let n = Int(raw.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
      guard raw.count >= 8 + n, let head = try? JSONDecoder().decode(type, from: raw.subdata(in: 8..<8 + n)) else { return nil }
      return (head, raw.subdata(in: 8 + n..<raw.count))
    }

    static func floats(_ data: Data, _ span: [Int]) -> [Float] {
      data.withUnsafeBytes { b in (0..<span[1]).map { b.loadUnaligned(fromByteOffset: span[0] + $0 * 4, as: Float.self) } }
    }

    /// The four frames around time `t` (seconds, looping) and the share of each: a uniform cubic B-spline, so speed
    /// changes evenly between the 24 stored frames a second instead of in steps on a 60 or 120 Hz screen.
    ///
    /// Bốn khung quanh thời điểm `t` và phần của từng khung: chuyển động liền mạch ở màn hình 120 Hz.
    private func frames(at t: Double) -> ([Int], SIMD4<Float>) {
      let n = motion.frames
      let f = (t / duration - floor(t / duration)) * Double(n)
      let a = min(Int(f), n - 1)
      let u = Float(f - Double(a)), v: Float = 1 - u
      let first: Float = v * v * v / 6
      let second: Float = (3 * u * u * u - 6 * u * u + 4) / 6
      let last: Float = u * u * u / 6
      let shares = SIMD4<Float>(first, second, 1 - first - second - last, last)
      return ([(a + n - 1) % n, a, (a + 1) % n, (a + 2) % n], shares)
    }

    func weights(at t: Double) -> [Float] {
      let (at, share) = frames(at: t), k = motion.shapes
      // tách từng bước: gộp một dòng thì trình biên dịch trên CI hết giờ suy luận kiểu (PR 1232)
      return (0..<k).map { (i: Int) -> Float in
        var sum: Float = 0
        for s in 0..<4 { sum += weights[at[s] * k + i] * share[s] }
        return sum
      }
    }

    /// Vị trí khớp trái (và tâm thanh đòn) theo tên, trong hệ của người mẫu.
    func joint(_ name: String, at t: Double) -> SIMD3<Float>? {
      guard let j = motion.joints.firstIndex(of: name) else { return nil }
      let (at, share) = frames(at: t), n = motion.joints.count * 3
      func p(_ f: Int) -> SIMD3<Float> {
        let o: Int = f * n + j * 3
        return SIMD3<Float>(track[o], track[o + 1], track[o + 2])
      }
      var sum = SIMD3<Float>()
      for s in 0..<4 { sum += p(at[s]) * share[s] }
      return sum
    }

    /// Pha đang chạy tại `t` và phần đã đi trong pha đó.
    func phase(at t: Double) -> (index: Int, progress: Double) {
      var rest = t - floor(t / duration) * duration
      for (i, p) in motion.phases.enumerated() {
        if rest < p.seconds || i == motion.phases.count - 1 { return (i, min(rest / p.seconds, 1)) }
        rest -= p.seconds
      }
      return (0, 0)
    }
  }

  /// Guidance of one exercise: one point per step, the view that shows it best, and the lines drawn on the body.
  ///
  /// Hướng dẫn của một bài (`<id>_guide.json`): mỗi bước một điều, góc nhìn rõ nhất, đường vẽ trên người.
  struct FigureGuide: Decodable {
    enum View: String, Decodable, CaseIterable { case angle, front, side, back }
    struct Words: Decodable { let title: String; let body: String }
    /// `a` → `b`: tên khớp, hoặc toạ độ; `axis` thay một trục bằng số cố định (vd. chiếu xuống sàn).
    struct Point: Decodable {
      let joint: String?
      let at: [Float]?
      let axis: [String: Float]?
    }
    struct Line: Decodable {
      enum Style: String, Decodable { case solid, dotted }
      let from: Point
      let to: Point
      let style: Style
      /// Chấm tròn ở đầu / cuối đường.
      let dots: [Bool]?
      /// Vẽ thêm bên phải người.
      let mirror: Bool?
    }
    struct Step: Decodable {
      let id: String
      let view: View
      /// Chiều cao khung nhìn (mét); nhỏ hơn = lại gần hơn.
      let height: Float
      /// Cần nhìn gần một chỗ (vd. bả vai): độ cao chỗ đó, mét. Bỏ trống thì khung neo ở bàn chân.
      let focus: Float?
      /// Giây dừng lại để nhìn rõ.
      let pause: Double?
      /// Làm mờ dụng cụ khi nó che điều cần nhìn.
      let fade_equipment: Bool?
      let lines: [Line]
      let text: [String: Words]
    }
    /// A cable machine: tower, lifted stack, and where the wire runs (metres, the figure's own axes).
    ///
    /// Máy cáp: trụ, phần tạ được nâng, và đường đi của dây.
    struct Cable: Decodable {
      let tower: String
      let load: String
      /// Chỗ dây rời ròng rọc, và chỗ dây chạy xuống khối tạ.
      let pulley: [Float]
      let drop: [Float]
      /// Mắt treo dây, tính từ tâm thanh kéo.
      let hook: [Float]
      /// Độ cao đỉnh khối tạ lúc nghỉ.
      let top: Float
      /// Cả máy dời đi bao nhiêu; bỏ trống thì đứng nguyên chỗ.
      let at: [Float]?
    }
    let schema: Int
    let primary: [String]
    let secondary: [String]
    /// Dụng cụ đi theo tay; bỏ trống cho bài chỉ dùng thân người.
    let equipment: String?
    /// Mỗi tay một cái (tạ đơn): đặt theo khớp `bar`, `bar_axis`, `bar_palm` của tay trái, tay phải là ảnh gương.
    let pair: Bool?
    /// Dây kháng lực nối hai nắm tay (khớp `bar` và `tail`), giãn theo tay.
    let band: Bool?
    /// Máy cáp kéo `equipment`.
    let cable: Cable?
    /// Bóng dưới sàn to hơn bóng người đứng bao nhiêu lần (ngang, dọc).
    let shadow: [Float]?
    /// Bóng nhỏ ở chỗ chạm sàn: x, z, rộng, dài (mét).
    let contacts: [[Float]]?
    /// Bài nằm: nâng sàn lên bao nhiêu phần chiều cao màn.
    let rise: Float?
    /// Vật đứng yên trên sàn (ghế, giá), xoay cùng người; không có thì bỏ trống.
    let stand: String?
    /// Chiều cao khung nhìn riêng cho từng góc, khi người nằm hay dụng cụ dài hơn mức chung.
    let heights: [String: Float]?
    /// Tâm xoay theo chiều trước–sau (mét, + về phía chân người nằm); bỏ trống thì xoay quanh bàn chân người đứng.
    let center: Float?
    /// Hướng riêng của góc "chéo" (độ, 0 = chính diện), khi máy tập che người nhìn từ trước.
    let yaw: Float?
    let steps: [Step]
  }
#endif
