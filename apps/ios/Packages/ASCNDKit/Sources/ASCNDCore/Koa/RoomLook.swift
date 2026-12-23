import Foundation

/// The colours of Koa's living room. Every room theme sold in the shop owns a complete set for day and for night (wall,
/// window, sky, floor, lamp, furniture), so changing the theme changes the whole room and not just a tint.
///
/// Bảng màu của phòng Koa (Kiệt 23/12/2026: thiết kế lại phòng). Trước đây bốn chủ đề chỉ khác nhau màu tường nên mua
/// về nhìn y hệt nhau. Chỉ phòng của app dùng (`StudioScene.Options.look`); cảnh RN giữ màu gốc nên golden không đổi.
public enum RoomLook {
  public struct Theme: Sendable {
    /// Tường: trên → dưới.
    var wall: (String, String)
    /// Vách nan gỗ: nan, khe, dải đèn dọc cạnh vách.
    var slat: String, gap: String, led: String
    /// Ốp chân tường và nẹp.
    var panel: String, rail: String
    /// Khung cửa kim loại, bậu gỗ.
    var frame: String, sill: String
    var sky: [(Double, String)], moon: String, far: String, city: String, lit: String, stars: Bool
    var floor: (String, String), plank: String, rug: String, trim: String
    /// Đèn thả: mặt sáng, mặt tối của chao; luồng sáng; quầng.
    var shade: (String, String), cone: String, glow: String
    /// Nắng / trăng hắt từ cửa sổ xuống sàn.
    var beam: String, beamAlpha: Double
    /// Bảng hiệu: tấm nền và ống neon.
    var plate: String, neon: String
    /// Viền sáng của bục.
    var rim: String
    /// Màu đồ đạc: màu gốc của tranh → màu của chủ đề.
    var props: [String: String]
  }

  /// The app logo as a neon tube, in a 100 × 100 box around (0, 0). Traced from `BrandMark`: no words on the wall, so the
  /// sign needs no translation and follows a change of name.
  ///
  /// Logo app thành ống neon (Kiệt 23/12: thay chữ bằng logo, không khắc chữ).
  static let logo = "M42.6 32.5L41.7 32.5L36.8 31.6L29.3 29.9L26.5 28.5L24.3 26.7L22.6 24.4L2.0 -10.9L1.2 -11.7L0.0 -12.1L-1.3 -11.8L-2.1 -10.9L-22.8 24.3L-24.6 26.8L-27.5 29.0L-30.9 30.3L-42.0 32.6L-42.8 32.5L-43.1 31.9L-40.8 27.5L-7.8 -30.3L-6.4 -31.7L-4.4 -32.6L2.9 -32.7L4.5 -32.5L6.1 -31.8L7.2 -30.8L8.1 -29.6L42.0 29.7L43.0 31.6L42.9 32.2ZM1.2 30.6L-0.7 30.7L-2.6 30.3L-5.1 29.0L-6.5 27.5L-7.4 25.9L-7.8 24.2L-7.8 22.3L-8.1 22.2L-9.3 22.4L-10.6 22.0L-11.4 21.5L-12.2 20.7L-12.6 19.9L-12.8 19.0L-12.5 17.2L-12.8 16.2L-12.7 15.4L-12.1 13.9L-10.9 12.6L-9.0 12.0L-7.0 12.1L-5.4 13.2L-4.2 14.8L-1.7 14.1L-0.1 13.9L1.4 14.1L3.9 14.8L4.8 13.5L5.8 12.6L6.8 12.1L8.4 11.9L9.6 12.1L10.5 12.6L11.9 14.1L12.4 15.1L12.5 16.1L12.2 17.2L12.5 18.1L12.5 19.3L12.0 20.6L11.2 21.5L10.3 22.0L9.0 22.4L7.6 22.3L7.6 23.9L7.3 25.5L6.8 26.7L5.9 28.0L4.9 28.9L3.6 29.8ZM-3.7 23.5L-3.3 22.9L-3.3 22.2L-3.8 21.7L-4.5 21.7L-4.9 22.3L-4.8 23.2L-4.2 23.6ZM0.0 27.8L0.9 27.6L1.7 26.8L1.9 25.9L1.9 23.6L1.4 22.3L0.7 21.7L-0.1 21.5L-1.0 21.8L-1.8 22.6L-2.1 23.5L-2.1 25.9L-1.5 27.2L-0.9 27.7ZM4.3 23.5L4.8 22.9L4.7 22.0L4.2 21.6L3.6 21.6L3.1 22.3L3.1 23.0L3.8 23.6Z"

  static func theme(_ o: StudioScene.Options) -> Theme {
    let table = o.light ? day : night
    return table[o.skin] ?? table["default"]!
  }

  /// Colours the app needs for the live effects it draws over the room: the neon's halo, lit city windows, the haze in
  /// front of the back wall, and the floor below the picture.
  ///
  /// Màu cho phần động app vẽ đè lên tranh (quầng neon, đèn nhà, sương, phần sàn dưới mép tranh).
  public static func live(_ o: StudioScene.Options) -> (neon: String, lit: String, haze: String, floor: String) {
    let t = theme(o)
    return (t.neon, t.lit, o.light ? t.cone : t.led, t.floor.1)
  }

  /// Màu một chi tiết đồ đạc trong phòng của app; màu lạ thì theo luật cũ của ban ngày.
  static func prop(_ s: String, _ o: StudioScene.Options) -> String {
    theme(o).props[s] ?? (o.light ? StudioScene.dayColors[s] ?? s : s)
  }

  /// The view outside a bought window keeps its own colours at night and gets a real daytime at day.
  ///
  /// Cảnh biển / núi: đêm giữ màu gốc, ban ngày có trời xanh, biển sáng, đồi xanh (trước đây ban ngày vẫn là biển đêm).
  static func scenery(_ s: String, light: Bool) -> String { light ? dayView[s] ?? s : s }
  private static let dayView = [
    "#0F142E": "#7CBDF4", "#7B61FF": "#BFE2FB", "#FF9A7A": "#FFE6BE", "#1B2B5A": "#4BA6D8", "#0D1838": "#2F82BC",
    "#8F83FF": "#D9F0FF", "#2E7D7A": "#BFE2FB", "#4FE3B0": "#FFFFFF", "#3A4566": "#8398BC", "#E4E9F5": "#FFFFFF",
    "#212B4E": "#6FA083", "#151A33": "#3E7257", "#FFC24D": "#FFF3C4",
  ]

  /// Đồ đạc theo vai trò. Khoá là màu trong `StudioSceneData`.
  static func furniture(
    wood: (String, String, String, String), iron: (String, String, String), accent: (String, String),
    grip: (String, String), pot: (String, String, String), ball: (String, String, String, String),
    bottle: (String, String), panel: String, gear: String, podium: String, leaf: (String, String, String) = ("#4E9A62", "#7CC08A", "#2A5E3C"),
    label: String
  ) -> [String: String] {
    [
      "#A88BC0": wood.0, "#7A5A86": wood.1, "#4C3763": wood.2, "#2B1F3D": wood.3,
      "#2A2D45": iron.0, "#55597E": iron.1, "#15172A": iron.2,
      "#A99BFF": accent.0, "#7B61FF": accent.1, "#8F83FF": label, "#B9BEDA": grip.0, "#6A6F8E": grip.1,
      "#8A6AB0": pot.0, "#5A3F7A": pot.1, "#36254D": pot.2,
      "#B7AAFF": ball.0, "#6D5BD0": ball.1, "#3A2E8F": ball.2, "#C9C0FF": ball.3,
      "#1C2140": bottle.0, "#343B6A": bottle.1, "#151A33": panel, "#212B4E": gear, "#2C2439": podium,
      "#3D8254": leaf.0, "#63A877": leaf.1, "#245437": leaf.2,
    ]
  }

  static let night: [String: Theme] = [
    // Phòng gốc: gym riêng lúc chạng vạng. Gỗ óc chó, gốm kem, cam than hồng của app, trời xanh sâu làm nền đối.
    "default": Theme(
      wall: ("#43303A", "#2C2029"), slat: "#6B4436", gap: "#2B1B1C", led: "#FFB066", panel: "#3A2830", rail: "#6B4A40",
      frame: "#17131A", sill: "#8A5A3E",
      sky: [(0, "#0D1C38"), (0.5, "#28466F"), (0.8, "#96607A"), (1, "#F79A62")], moon: "#FFF1D6", far: "#3C5880",
      city: "#16223F", lit: "#FFCB80", stars: true, floor: ("#8A5A3F", "#3B2320"), plank: "#24130F", rug: "#B4502F",
      trim: "#F6C98A", shade: ("#F4BE68", "#8F5A22"), cone: "#FFDDA6", glow: "#FFB15C", beam: "#9DBBE8", beamAlpha: 0.1,
      plate: "#1B1418", neon: "#FF9A52", rim: "#FFB45A",
      props: furniture(
        wood: ("#E3B184", "#B07A50", "#744A34", "#432820"), iron: ("#3B3B46", "#74747F", "#1D1D24"), accent: ("#FFAD7A", "#F2763A"),
        grip: ("#D9D3CB", "#8D8782"), pot: ("#F3E6D3", "#D9C3A7", "#93795F"), ball: ("#FFC7A0", "#F07C42", "#9C421B", "#FFEBDD"),
        bottle: ("#23222B", "#45434F"), panel: "#1F191E", gear: "#40373C", podium: "#35272B", label: "#FFC98F")),
    // Đêm: neon tím và xanh lạnh, thành phố khuya.
    "night": Theme(
      wall: ("#1B1F52", "#1D1648"), slat: "#2A2770", gap: "#121238", led: "#63DCFF", panel: "#1E1B55", rail: "#4640A0",
      frame: "#0C0D28", sill: "#3E3A8E", sky: [(0, "#060922"), (0.6, "#1C1A60"), (1, "#6A47B4")], moon: "#DDE4FF", far: "#302F86",
      city: "#0D0F38", lit: "#8FE6FF", stars: true, floor: ("#35307A", "#110E30"), plank: "#080720", rug: "#5438B8", trim: "#63DCFF",
      shade: ("#7C74E8", "#2E2670"), cone: "#A9C4FF", glow: "#7FA6FF", beam: "#8FB4FF", beamAlpha: 0.14, plate: "#0E0E2C",
      neon: "#B794FF", rim: "#63DCFF",
      props: furniture(
        wood: ("#8E86E0", "#5650A8", "#393380", "#211D55"), iron: ("#2A2D55", "#6469A8", "#14162F"), accent: ("#8FE9FF", "#3FC4F0"),
        grip: ("#C4CBF2", "#7178AE"), pot: ("#A58BFF", "#6E52D0", "#3E2C8A"), ball: ("#B8F1FF", "#46BFE8", "#17628F", "#E9FBFF"),
        bottle: ("#1B1F4A", "#3A4290"), panel: "#111233", gear: "#2B2F6B", podium: "#231F55", leaf: ("#3E8F86", "#6FC9B8", "#1F5551"),
        label: "#A9A2FF")),
    // Hoàng hôn: trời hồng cam rực, đất nung và san hô.
    "sunset": Theme(
      wall: ("#7E3F52", "#4C2741"), slat: "#96504A", gap: "#4E2535", led: "#FFD084", panel: "#5E2F47", rail: "#A8626A",
      frame: "#2C1426", sill: "#B06A55", sky: [(0, "#5A3180"), (0.4, "#D0587E"), (0.72, "#FF925E"), (1, "#FFDB8A")], moon: "#FFEFC0",
      far: "#B4507A", city: "#57265A", lit: "#FFE4A8", stars: false, floor: ("#B56C52", "#532A38"), plank: "#34151F", rug: "#E46470",
      trim: "#FFE0AE", shade: ("#FFB98A", "#A04A4A"), cone: "#FFE0B0", glow: "#FFA06A", beam: "#FFB27A", beamAlpha: 0.2,
      plate: "#2A1222", neon: "#FF8FAE", rim: "#FFC06A",
      props: furniture(
        wood: ("#F6C49A", "#CB8257", "#8C4E3C", "#54292C"), iron: ("#4A3346", "#8E6B84", "#291A28"), accent: ("#FFB3C0", "#F2607F"),
        grip: ("#F0DAD0", "#A98A88"), pot: ("#FBE3D0", "#E7AE92", "#A6614F"), ball: ("#FFD0D8", "#F4758F", "#A63A58", "#FFF2F4"),
        bottle: ("#3A1E36", "#6B3B60"), panel: "#331728", gear: "#5C3148", podium: "#4B2638", label: "#FFC2A8")),
    // Vô địch: đen than, đá tối và vàng đúc.
    "champion": Theme(
      wall: ("#29262A", "#171518"), slat: "#3A322A", gap: "#141110", led: "#FFE09A", panel: "#201D1F", rail: "#8A6B32",
      frame: "#0B0A0C", sill: "#5C4A2A", sky: [(0, "#04060E"), (0.6, "#161F3A"), (1, "#4C4766")], moon: "#FFF6DC", far: "#28324F",
      city: "#0A0E1B", lit: "#FFE6A3", stars: true, floor: ("#4A4037", "#171311"), plank: "#080606", rug: "#191619", trim: "#E3B85A",
      shade: ("#FFE08C", "#8A661E"), cone: "#FFE9B8", glow: "#FFD36A", beam: "#C9D4F0", beamAlpha: 0.08, plate: "#0E0C0E",
      neon: "#FFD97A", rim: "#FFD97A",
      props: furniture(
        wood: ("#8A744A", "#453B30", "#26211D", "#121010"), iron: ("#D9A93F", "#FFE39A", "#8A6416"), accent: ("#FFE9AE", "#D9A93F"),
        grip: ("#6B6660", "#3A3734"), pot: ("#4A4544", "#2A2727", "#151313"), ball: ("#FFEDB8", "#D9A93F", "#7E5A12", "#FFF9E4"),
        bottle: ("#151316", "#3A363A"), panel: "#131113", gear: "#3A3228", podium: "#1D1A1B", label: "#E9C46A")),
  ]

  static let day: [String: Theme] = [
    "default": Theme(
      wall: ("#FBF4E9", "#F0E2CE"), slat: "#E6C49B", gap: "#C99F73", led: "#FFF3DC", panel: "#EAD6BB", rail: "#D1AC82",
      frame: "#5A4A40", sill: "#C08F63", sky: [(0, "#7FC0F5"), (0.6, "#C2E2FA"), (1, "#FFEBC2")], moon: "#FFF6D6", far: "#C3D8EE",
      city: "#9DB8D8", lit: "#F4FAFF", stars: false, floor: ("#E6BE92", "#C08C60"), plank: "#7A4C2C", rug: "#E37B4B", trim: "#FFF1DE",
      shade: ("#F0A25E", "#B8622E"), cone: "#FFF0C9", glow: "#FFE3A8", beam: "#FFF3C8", beamAlpha: 0.5, plate: "#33272C",
      neon: "#FF9A52", rim: "#FFB020",
      props: furniture(
        wood: ("#F5DDBA", "#DDB284", "#BC8A5C", "#94683F"), iron: ("#5E6274", "#9AA0B5", "#3E4152"), accent: ("#F6A67C", "#E0703C"),
        grip: ("#C4C8D4", "#7E8496"), pot: ("#FFFFFF", "#F0E4D4", "#C3AE95"), ball: ("#FFD0B0", "#EE8450", "#B55425", "#FFFFFF"),
        bottle: ("#3A3F5C", "#5A608A"), panel: "#4A3B38", gear: "#7A675C", podium: "#C39C74", label: "#FFD9B0")),
    "night": Theme(
      wall: ("#F2F3FD", "#DEE0F5"), slat: "#CDCFEE", gap: "#A6A9D6", led: "#FFFFFF", panel: "#D3D5EE", rail: "#A9ACDA",
      frame: "#44467A", sill: "#9A9CCB", sky: [(0, "#7DB2F5"), (0.6, "#C5DCFF"), (1, "#EADFFF")], moon: "#FFFFFF", far: "#C9CFF2",
      city: "#9FA6DE", lit: "#FFFFFF", stars: false, floor: ("#CFC6EC", "#9C90CC"), plank: "#544A8A", rug: "#7768E4", trim: "#FFFFFF",
      shade: ("#9D92F2", "#5B4EC0"), cone: "#FFFFFF", glow: "#D8DCFF", beam: "#FFFFFF", beamAlpha: 0.45, plate: "#26235A",
      neon: "#B794FF", rim: "#6A5CF0",
      props: furniture(
        wood: ("#FBF9FF", "#D9D3F0", "#ADA4D6", "#7D74AE"), iron: ("#5C609A", "#A3A8DC", "#3C3F70"), accent: ("#8FE0F7", "#2FA9D6"),
        grip: ("#D8DCF5", "#8A8FBE"), pot: ("#FFFFFF", "#D9D0FF", "#A294E0"), ball: ("#C4F0FC", "#48B9E0", "#1B7299", "#FFFFFF"),
        bottle: ("#3A3F80", "#6A72C8"), panel: "#33316A", gear: "#6A6CA6", podium: "#A79FD0", label: "#C9C4FF")),
    "sunset": Theme(
      wall: ("#FFF0E6", "#FAD8C9"), slat: "#F0BEA2", gap: "#D8947A", led: "#FFF6E0", panel: "#F3C6B4", rail: "#DC9C88",
      frame: "#6B3B44", sill: "#CF8468", sky: [(0, "#FFB9A6"), (0.55, "#FFDDB4"), (1, "#FFF3CE")], moon: "#FFFFFF", far: "#F7C3B4",
      city: "#E59C9A", lit: "#FFF6E0", stars: false, floor: ("#EDB596", "#C67E66"), plank: "#7E3E36", rug: "#EA6A80", trim: "#FFF2E4",
      shade: ("#FF9F86", "#C24E58"), cone: "#FFF0D8", glow: "#FFD0B0", beam: "#FFF1D0", beamAlpha: 0.5, plate: "#4A2030",
      neon: "#FF8FAE", rim: "#FF8A5C",
      props: furniture(
        wood: ("#FFE2C8", "#EAB08C", "#C67F60", "#965442"), iron: ("#7A5A70", "#B796AC", "#513A4A"), accent: ("#FFB3C0", "#EE5C7C"),
        grip: ("#EED8D4", "#A98A92"), pot: ("#FFFFFF", "#FFDCCB", "#DDA48E"), ball: ("#FFD5DC", "#F27590", "#B2405E", "#FFFFFF"),
        bottle: ("#6B3B54", "#A8668A"), panel: "#5E2C3C", gear: "#96606A", podium: "#D3907A", label: "#FFD0C0")),
    "champion": Theme(
      wall: ("#FCFAF4", "#ECE5D6"), slat: "#4A423A", gap: "#25201C", led: "#FFE6A8", panel: "#E3D9C4", rail: "#C9A24E",
      frame: "#2A2522", sill: "#B08A3E", sky: [(0, "#8CC4F2"), (0.6, "#D3E8F8"), (1, "#FFF0CC")], moon: "#FFF8E0", far: "#CBD9E6",
      city: "#A5B9CE", lit: "#FFFFFF", stars: false, floor: ("#F3EEE3", "#CFC3AC"), plank: "#A08E6C", rug: "#2B2624", trim: "#E3B85A",
      shade: ("#F2CC6E", "#A67C24"), cone: "#FFF3D2", glow: "#FFE7A8", beam: "#FFF7DA", beamAlpha: 0.55, plate: "#1C1816",
      neon: "#FFD97A", rim: "#E0AC36",
      props: furniture(
        wood: ("#8A744A", "#4A4038", "#2E2824", "#1A1614"), iron: ("#D9A93F", "#FFE39A", "#8A6416"), accent: ("#FFE39A", "#D9A93F"),
        grip: ("#6B6660", "#3A3734"), pot: ("#FFFFFF", "#EFE9DD", "#BDB19A"), ball: ("#FFEDB8", "#DDB04A", "#8E681A", "#FFFFFF"),
        bottle: ("#2A2624", "#5C544E"), panel: "#231F1D", gear: "#6B5C3E", podium: "#D8CCB4", label: "#F0CE7A")),
  ]
}
