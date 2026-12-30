#if DEBUG
  import RealityKit
  import UIKit
  import simd

  /// Where the brand mark sits on each piece of equipment. The mark is added when the app opens a model, so moving it or
  /// changing the brand needs no re-export of the models and no re-render of any exercise.
  ///
  /// Chỗ gắn logo trên từng dụng cụ (mét, hệ trục của chính dụng cụ, y hướng lên). Điểm nằm đúng trên mặt phẳng, đo bằng tia
  /// chiếu lên khối. Bánh tạ đòn tự đo ở `FigureStage.plateFace`. Tay kéo cáp và cần đẩy không có mặt phẳng nào đủ rộng:
  /// logo nằm ở trụ máy hoặc ghế đi cùng.
  @MainActor
  enum FigureLogo {
    struct Spot {
      let at: SIMD3<Float>
      let out: SIMD3<Float>
      let up: SIMD3<Float>
      let size: Float
    }

    static func add(_ key: String, to holder: Entity, material: PhysicallyBasedMaterial) {
      for s in spots[key] ?? [] {
        let e = ModelEntity(mesh: .generatePlane(width: s.size, height: s.size), materials: [material])
        e.name = name
        e.orientation = simd_quatf(simd_float3x3(simd_cross(s.up, s.out), s.up, s.out))
        e.position = s.at + s.out * 0.0015
        holder.addChild(e)
      }
    }

    /// Hexagonal dumbbell heads: turns each mark by steps of 60° until it stands as upright as it can.
    ///
    /// Đầu tạ lục giác: cầm kiểu nào thì logo cũng gần đứng thẳng.
    static func upright(_ tool: Entity) {
      for e in tool.children where e.name == name {
        let base = e.orientation
        let turns = (0..<6).map { base * simd_quatf(angle: Float($0) * .pi / 3, axis: [0, 0, 1]) }
        e.orientation = turns.max { tool.orientation.act($0.act([0, 1, 0])).y < tool.orientation.act($1.act([0, 1, 0])).y } ?? base
      }
    }

    private static let name = "BrandMark"

    static let spots: [String: [Spot]] = [
      "cable_tower": [
        Spot(at: [0, 2.219, 1], out: [0, 0, 1], up: [0, 1, 0], size: 0.046),
        Spot(at: [0.12, 2.219, 0.91], out: [0, 0, -1], up: [0, 1, 0], size: 0.046),
      ],
      "calf_block": [
        Spot(at: [0, 0.045, 0.21], out: [0, 1, 0], up: [0, 0, -1], size: 0.07),
      ],
      "chest_seat": [
        Spot(at: [0.2, 0.415, 0.1], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.2, 0.415, 0.1], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 1.297, -0.65], out: [0, 0, -1], up: [0, 1, 0], size: 0.042),
      ],
      "curl_bench": [
        Spot(at: [0.21, 0.632, -0.17], out: [1, 0, 0], up: [0, 1, 0], size: 0.048),
        Spot(at: [-0.21, 0.632, -0.17], out: [-1, 0, 0], up: [0, 1, 0], size: 0.048),
      ],
      "curl_lever": [
        Spot(at: [-0.33, 0.31, 0], out: [-1, 0, 0], up: [0, 1, 0], size: 0.07),
      ],
      "dip_bars": [
        Spot(at: [0.287, 0.8, 0.46], out: [1, 0, 0], up: [0, 1, 0], size: 0.042),
        Spot(at: [-0.287, 0.8, 0.46], out: [-1, 0, 0], up: [0, 1, 0], size: 0.042),
      ],
      "dumbbell_12kg": [
        Spot(at: [0.15, 0, 0], out: [1, 0, 0], up: [0, 1, 0], size: 0.052),
        Spot(at: [-0.15, 0, 0], out: [-1, 0, 0], up: [0, 1, 0], size: 0.052),
      ],
      "ext_lever": [
        Spot(at: [-0.33, 0.31, 0], out: [-1, 0, 0], up: [0, 1, 0], size: 0.07),
      ],
      "ext_seat": [
        Spot(at: [0.21, 0.525, 0.17], out: [1, 0, 0], up: [0, 1, 0], size: 0.046),
        Spot(at: [-0.243, 0.525, 0.17], out: [-1, 0, 0], up: [0, 1, 0], size: 0.046),
        Spot(at: [0, 1.049, -0.355], out: [0, -0.242, -0.97], up: [0, 0.97, -0.242], size: 0.11),
      ],
      "flat_bench": [
        Spot(at: [0.15, 0.405, 0.42], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.15, 0.405, 0.42], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
      ],
      "fly_seat": [
        Spot(at: [0.2, 0.415, 0.1], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.2, 0.415, 0.1], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 1.767, -0.65], out: [0, 0, -1], up: [0, 1, 0], size: 0.042),
      ],
      "incline_bench": [
        Spot(at: [0.155, 0.395, 0.2], out: [1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [-0.155, 0.395, 0.2], out: [-1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [0, 1.023, -0.707], out: [0, -0.707, -0.707], up: [0, 0.707, -0.707], size: 0.1),
      ],
      "lat_seat": [
        Spot(at: [0.18, 0.425, -0.05], out: [1, 0, 0], up: [0, 1, 0], size: 0.036),
        Spot(at: [-0.18, 0.425, -0.05], out: [-1, 0, 0], up: [0, 1, 0], size: 0.036),
      ],
      "low_incline_bench": [
        Spot(at: [0.155, 0.395, 0.2], out: [1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [-0.155, 0.395, 0.2], out: [-1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [0, 0.798, -0.751], out: [0, -0.866, -0.5], up: [0, 0.5, -0.866], size: 0.11),
      ],
      "low_tower": [
        Spot(at: [0, 1.629, 0.995], out: [0, 0, 1], up: [0, 1, 0], size: 0.046),
        Spot(at: [0, 1.629, 0.905], out: [0, 0, -1], up: [0, 1, 0], size: 0.046),
      ],
      "plain_bench": [
        Spot(at: [0.15, 0.405, 0.42], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.15, 0.405, 0.42], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
      ],
      "press_seat": [
        Spot(at: [0, 0.658, -0.979], out: [0, -0.866, -0.5], up: [0, 0.5, -0.866], size: 0.12),
      ],
      "press_sled": [
        Spot(at: [0.48, 0.2, 0.13], out: [1, 0, 0], up: [0, 1, 0], size: 0.08),
        Spot(at: [-0.48, 0.2, 0.13], out: [-1, 0, 0], up: [0, 1, 0], size: 0.08),
      ],
      "pullup_bar": [
        Spot(at: [0.667, 1.95, 0.03], out: [0, 0, 1], up: [0, 1, 0], size: 0.045),
      ],
      "row_seat": [
        Spot(at: [0.15, 0.39, -0.09], out: [1, 0, 0], up: [0, 1, 0], size: 0.045),
        Spot(at: [-0.15, 0.39, -0.09], out: [-1, 0, 0], up: [0, 1, 0], size: 0.045),
      ],
      "row_tower": [
        Spot(at: [0, 1.629, 0.995], out: [0, 0, 1], up: [0, 1, 0], size: 0.046),
        Spot(at: [0, 1.629, 0.905], out: [0, 0, -1], up: [0, 1, 0], size: 0.046),
      ],
      "scurl_seat": [
        Spot(at: [0.243, 0.525, 0.17], out: [1, 0, 0], up: [0, 1, 0], size: 0.046),
        Spot(at: [-0.243, 0.525, 0.17], out: [-1, 0, 0], up: [0, 1, 0], size: 0.046),
        Spot(at: [0, 1.049, -0.355], out: [0, -0.242, -0.97], up: [0, 0.97, -0.242], size: 0.11),
      ],
      "shoulder_bench": [
        Spot(at: [0.14, 0.415, 0.2], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.14, 0.415, 0.2], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 1.047, -0.288], out: [0, -0.342, -0.94], up: [0, 0.94, -0.342], size: 0.11),
      ],
      "shoulder_seat": [
        Spot(at: [0.2, 0.415, 0.1], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.2, 0.415, 0.1], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 1.297, -0.65], out: [0, 0, -1], up: [0, 1, 0], size: 0.042),
      ],
      "smith_bar": [
        Spot(at: [0.752, 0.12, 0], out: [1, 0, 0], up: [0, 1, 0], size: 0.07),
        Spot(at: [-0.752, 0.12, 0], out: [-1, 0, 0], up: [0, 1, 0], size: 0.07),
      ],
      "smith_bench": [
        Spot(at: [0.15, 0.405, 0.42], out: [1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [-0.15, 0.405, 0.42], out: [-1, 0, 0], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 2.099, -0.025], out: [0, 0, 1], up: [0, 1, 0], size: 0.046),
      ],
      "smith_frame": [
        Spot(at: [0, 2.099, -0.369], out: [0, 0, 1], up: [0, 1, 0], size: 0.046),
        Spot(at: [0, 2.099, -0.449], out: [0, 0, -1], up: [0, 1, 0], size: 0.046),
      ],
      "steep_incline_bench": [
        Spot(at: [0.155, 0.395, 0.2], out: [1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [-0.155, 0.395, 0.2], out: [-1, 0, 0], up: [0, 1, 0], size: 0.044),
        Spot(at: [0, 1.182, -0.566], out: [0, -0.5, -0.866], up: [0, 0.866, -0.5], size: 0.1),
      ],
      "thrust_bench": [
        Spot(at: [0, 0.365, 0], out: [0, 0, 1], up: [0, 1, 0], size: 0.05),
        Spot(at: [0, 0.365, -0.29], out: [0, 0, -1], up: [0, 1, 0], size: 0.05),
      ],
    ]
  }
#endif
