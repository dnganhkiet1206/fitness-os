import Foundation

/// The light that reaches Koa from the place it stands in: the window, the lamp, the hearth, the city, and the stage under its feet.
/// The colours come from the room itself (`RoomLook`, `KoaPlatform`), so a new backdrop or stage lights Koa without a new drawing.
///
/// `tone` colours the volume of the fur (`KoaPlush`). `beams` are painted once over the whole figure, clothes included, only where
/// Koa already is, so the joints between parts never show.
///
/// Ánh sáng của bối cảnh hắt lên Koa (Kiệt 26/12/2026, lúc duyệt mẫu có khối: "koa phải nhận đc ánh sáng từ bối cảnh xung quanh").
/// Màu lấy từ chính căn phòng nên bối cảnh hay sân khấu mới cũng tự hắt sáng.
public struct KoaAmbience: Sendable, Hashable {
  /// One light: full strength at `from`, gone at `to`. Points are in the 240 × 300 frame of the figure.
  public struct Beam: Sendable, Hashable {
    public let colour: String, opacity: Double
    public let fromX: Double, fromY: Double, toX: Double, toY: Double
    /// Lửa: sáng tối theo ngọn lửa trong lò.
    public var flickers = false

    init(_ colour: String, _ opacity: Double, from: (Double, Double), to: (Double, Double), flickers: Bool = false) {
      self.colour = colour
      self.opacity = opacity
      (fromX, fromY) = from
      (toX, toY) = to
      self.flickers = flickers
    }
  }

  struct Tone: Sendable, Hashable {
    let shade: String, lamp: String
    /// Lớp màu phủ đều lên lông; đều nên chỗ các mảnh cùng lông nối nhau không lộ.
    var wash: String?
    var washed = 0.0
  }

  let tone: Tone
  public let beams: [Beam]

  /// How strong a beam is at each part of its way, shared by every place that paints it.
  public static let falloff: [(at: Double, k: Double)] = [(0, 1), (0.25, 0.62), (0.6, 0.2), (1, 0)]

  /// The hearth's own rhythm (`CabinRoom.fire`), so Koa brightens when the flames do. Seconds.
  public static func flicker(_ t: Double) -> Double {
    let w = 2 * Double.pi / CabinRoom.fireLoop
    return 0.82 + 0.1 * sin(t * w * 5) + 0.08 * sin(t * w * 8 + 1)
  }

  /// The same light for a figure that is drawn flipped, so each lamp stays on its own side of the room.
  public var mirrored: KoaAmbience {
    KoaAmbience(tone: tone, beams: beams.map { Beam($0.colour, $0.opacity, from: (240 - $0.fromX, $0.fromY), to: (240 - $0.toX, $0.toY), flickers: $0.flickers) })
  }

  // MARK: - Nơi

  /// Trên trang và thẻ, không có phòng quanh Koa: ban ngày nắng từ góc phải trên, ban đêm một đèn trung tính.
  public static func page(light: Bool) -> KoaAmbience {
    light
      ? KoaAmbience(
        tone: day, beams: [Beam("#FFF7E6", 0.24, from: (240, 0), to: (125, 150)), Beam("#4A3B2B", 0.18, from: (0, 300), to: (115, 150))])
      : KoaAmbience(tone: Tone(shade: "#2A2433", lamp: "#FFF3E2"), beams: [Beam("#FFF3E2", 0.12, from: (210, 0), to: (120, 150))])
  }

  /// The sun behind Koa on the sign-in screen: a warm edge on both sides.
  public static let sunrise = KoaAmbience(
    tone: Tone(shade: "#3A1D18", lamp: "#FFD9A8", wash: "#A0521E", washed: 0.1),
    beams: [
      Beam("#FF9A45", 0.42, from: (4, 110), to: (112, 130)), Beam("#FF9A45", 0.42, from: (236, 110), to: (128, 130)),
      Beam("#2A120A", 0.16, from: (120, 300), to: (120, 190)),
    ])

  /// The bedroom: morning light from the window by day; by night the moon, or the bedside lamp's warm air.
  public static func bedroom(light: Bool) -> KoaAmbience {
    light
      ? KoaAmbience(tone: day, beams: [Beam("#FFF3D6", 0.26, from: (240, 0), to: (120, 150)), Beam("#5A4636", 0.14, from: (0, 300), to: (115, 150))])
      : KoaAmbience(
        tone: Tone(shade: "#1C1D38", lamp: "#DCE4FF", wash: "#4C5590", washed: 0.12), beams: [Beam("#A9C2F2", 0.2, from: (236, 10), to: (115, 140))])
  }

  /// The training room or a backdrop, with its weather and the stage in use.
  public static func room(_ o: StudioScene.Options, weather: KoaWeather) -> KoaAmbience {
    let c = RoomLook.theme(o), scene = RoomScene.of(o), clear = weather == .clear
    var beams: [Beam] = []
    var tone = o.light ? day : night
    if o.light {
      // trời trong: nắng của phòng; trời xấu: ánh trời xám đều từ cửa sổ, không có mảng nắng
      if clear {
        beams.append(Beam(c.beam, scene == .rooftop ? 0.36 : 0.32, from: (240, 0), to: (110, 150)))
      } else {
        beams.append(Beam(weather == .snow ? "#F4FAFF" : "#D7E1EA", 0.24, from: (236, 0), to: (110, 150)))
        tone.wash = "#74879C"
        tone.washed = weather == .snow ? 0.05 : 0.1
      }
      if scene == .rooftop { beams.append(Beam("#BFE0FA", 0.22, from: (0, 40), to: (110, 130))) }
      if scene == .cabin {
        if clear { tone.wash = "#C48A4E"; tone.washed = 0.05 }
        beams.append(Beam("#FF9A46", 0.26, from: (6, 230), to: (112, 160), flickers: true))
      }
    } else {
      switch scene {
      case .rooftop:
        // ngoài trời đêm: thành phố xanh tím một bên, chân trời hoàng hôn bên kia
        tone = Tone(shade: "#17183A", lamp: "#E3E9FF", wash: "#4F5598", washed: 0.16)
        beams.append(Beam(c.glow, 0.36, from: (6, 90), to: (115, 140)))
        beams.append(Beam(clear ? "#F2A07C" : "#8E9AC0", clear ? 0.32 : 0.2, from: (234, 100), to: (126, 145)))
      case .cabin:
        beams.append(Beam("#FF8A32", 0.52, from: (4, 225), to: (122, 140), flickers: true))
        beams.append(Beam(c.beam, clear ? 0.34 : 0.16, from: (236, 20), to: (128, 130)))
      case nil:
        beams.append(Beam(c.led, 0.34, from: (20, 0), to: (122, 140)))
        beams.append(Beam(c.beam, clear ? 0.28 : 0.12, from: (238, 40), to: (128, 140)))
      }
    }
    // mặt sân khấu hắt màu của nó lên chân và gấu quần
    let floor = o.stage.bounce(light: o.light)
    beams.append(Beam(floor.colour, floor.opacity, from: (120, 300), to: (120, 214)))
    return KoaAmbience(tone: tone, beams: beams)
  }

  static let day = Tone(shade: "#45455F", lamp: "#FFF8EA")
  static let night = Tone(shade: "#2E1F2B", lamp: "#FFE6C4", wash: "#8A5A3A", washed: 0.1)
}

extension KoaPlatform {
  /// What the top of the stage sends back up: its own colour, or the light set into its edge.
  ///
  /// Màu mặt bục hắt lên Koa; bục có dải đèn thì hắt màu đèn.
  func bounce(light: Bool) -> (colour: String, opacity: Double) {
    switch self {
    case .oak: (light ? "#E3BA84" : "#D08A4E", light ? 0.34 : 0.38)
    case .trunk: (light ? "#DDA367" : "#D8843F", light ? 0.34 : 0.4)
    case .rubber: (light ? "#4A4E57" : "#1B1C20", light ? 0.24 : 0.34)
    case .marble: (light ? "#FFFFFF" : "#D2CDCB", light ? 0.4 : 0.26)
    case .night: (light ? "#C3D6F5" : "#A9C8FF", light ? 0.24 : 0.34)
    case .sunset: (light ? "#C9643C" : "#C4602F", light ? 0.32 : 0.36)
    case .champion: (light ? "#D0A455" : "#DDB263", light ? 0.26 : 0.3)
    case .deck: (light ? "#9FD9E4" : "#5CD6E8", light ? 0.24 : 0.28)
    }
  }
}
