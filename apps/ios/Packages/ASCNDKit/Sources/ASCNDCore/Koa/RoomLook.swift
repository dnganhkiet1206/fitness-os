import Foundation

/// The colours of Koa's living room: one set for day and one for night (wall, window, sky, floor, lamp, furniture).
/// Nothing sold in the shop changes them; a stage is an object of its own (`KoaPlatform`).
///
/// Bảng màu của phòng Koa. Kiệt 23/12/2026: "sân khấu không làm thay đổi màu của toàn bộ phòng" — ba bộ màu của các chủ
/// đề cũ (đêm, hoàng hôn, vô địch) đã bỏ. Chỉ phòng của app dùng (`StudioScene.Options.look`); cảnh RN giữ màu gốc nên golden không đổi.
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
    switch RoomScene.of(o) {
    case .cabin: o.light ? CabinRoom.day : CabinRoom.night
    case .rooftop: o.light ? RooftopRoom.day : RooftopRoom.night
    case nil: o.light ? day : night
    }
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

  // Kiệt 23/12: "phòng cần cải thiện để hợp với các sân khấu hơn". Sân khấu là thứ được nhìn, phòng là nền: gỗ khói,
  // tường xám ấm, thảm màu xám be (sân đen, trắng hay đỏ gạch đều tách ra được), đèn đen nhám. Cam của app chỉ còn là
  // màu nhấn: logo, đầu tạ, con lăn.
  static let night = Theme(
    wall: ("#40393A", "#2B2627"), slat: "#5C463A", gap: "#382C29", led: "#FFC58A", panel: "#352E2F", rail: "#5B4A42",
    frame: "#17151A", sill: "#7A5A45",
    sky: [(0, "#0D1C38"), (0.5, "#28466F"), (0.8, "#96607A"), (1, "#F79A62")], moon: "#FFF1D6", far: "#3C5880",
    city: "#16223F", lit: "#FFCB80", stars: true, floor: ("#6A5447", "#2E2524"), plank: "#1C1413", rug: "#8B8178",
    trim: "#D8CDBF", shade: ("#5C5759", "#242224"), cone: "#FFDDA6", glow: "#FFB15C", beam: "#9DBBE8", beamAlpha: 0.1,
    plate: "#1B1418", neon: "#FF9A52", rim: "#FFB45A",
    props: furniture(
      wood: ("#D6AF84", "#A27A55", "#6A4E3A", "#3B2B23"), iron: ("#3B3B46", "#74747F", "#1D1D24"), accent: ("#FFAD7A", "#F2763A"),
      grip: ("#D9D3CB", "#8D8782"), pot: ("#F3E6D3", "#D9C3A7", "#93795F"), ball: ("#C9C4BD", "#918B85", "#56514E", "#F1EDE7"),
      bottle: ("#23222B", "#45434F"), panel: "#1F191E", gear: "#40373C", podium: "#35272B", label: "#FFC98F"))

  static let day = Theme(
    wall: ("#F8F4EE", "#ECE5DB"), slat: "#E0C8A8", gap: "#BFA17C", led: "#FFF6E6", panel: "#E4DACD", rail: "#CBB59A",
    frame: "#4A4442", sill: "#C6A27C", sky: [(0, "#7FC0F5"), (0.6, "#C2E2FA"), (1, "#FFEBC2")], moon: "#FFF6D6", far: "#C3D8EE",
    city: "#9DB8D8", lit: "#F4FAFF", stars: false, floor: ("#DCC5A8", "#B79A7B"), plank: "#7D6149", rug: "#C9C0B4", trim: "#F7F1E8",
    shade: ("#77716F", "#3B3837"), cone: "#FFF0C9", glow: "#FFE3A8", beam: "#FFF3C8", beamAlpha: 0.5, plate: "#33272C",
    neon: "#FF9A52", rim: "#FFB020",
    props: furniture(
      wood: ("#F5DDBA", "#DDB284", "#BC8A5C", "#94683F"), iron: ("#5E6274", "#9AA0B5", "#3E4152"), accent: ("#F6A67C", "#E0703C"),
      grip: ("#C4C8D4", "#7E8496"), pot: ("#FFFFFF", "#F0E4D4", "#C3AE95"), ball: ("#EDEAE5", "#B9B3AC", "#827C76", "#FFFFFF"),
      bottle: ("#3A3F5C", "#5A608A"), panel: "#4A3B38", gear: "#7A675C", podium: "#C39C74", label: "#FFD9B0"))
}
