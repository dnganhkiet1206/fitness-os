import Foundation

/// The wall display under the window: a wide gym timer with a title, one big value, a line that explains it and a meter.
///
/// Bảng số trên tường (Kiệt 23/12/2026: "vẽ lại bảng neon và cái nút … ký hiệu phải có ý nghĩa và dễ hiểu, thông tin rõ
/// ràng hơn, nhiều chức năng hơn"). Bảng cũ chỉ có một chữ, một số và mấy vạch không tên, lại nằm sau tai Koa. Nay treo
/// thẳng dưới ô cửa, trên tầm tai Koa. Mỗi trang: biểu tượng + tên trang, số lớn, một câu giải thích, thanh tiến độ.
/// Hai nút dưới mép: nguồn (tắt / bật) và sang trang. Ba kiểu vỏ (gốc, neon, vàng) dùng chung một bố cục.
public enum RoomPanel {
  typealias Element = KoaRender.Element

  /// Khung bảng trong toạ độ phòng. Mọi thứ gắn với bảng (vùng chạm, vết nứt, cảnh sửa, bụi, góc máy) đọc từ đây.
  public static let rect = (x: 212.0, y: 184.0, w: 144.0, h: 50.0)
  /// Tâm hai nút và bán kính.
  public static let power = (x: 301.0, y: 242.0), next = (x: 337.0, y: 242.0)
  public static let buttonR = 5.6
  /// Đáy hộp nút: chỗ thấp nhất của bảng.
  public static let bottom = rect.y + rect.h + 14.5

  struct Ink {
    let plate: String, edge: String, value: String, title: String, text: String, meter: String, track: String, good: String
    /// Màu ống neon; `nil` = vỏ không phát sáng.
    var tube: String?
    var brass = false
  }

  static func ink(_ style: String?, scene: RoomScene? = nil) -> Ink {
    if style == nil, let scene { return scene.board }
    switch style {
    case "neon":
      return Ink(
        plate: "#141014", edge: "#3A2A24", value: "#FFF1E4", title: "#FFB27A", text: "#E9CDB8", meter: "#FF9A52", track: "#3B2A24",
        good: "#8BE3A8", tube: "#FF9A52")
    case "gold":
      return Ink(
        plate: "#1A1613", edge: "#C79A4B", value: "#FFF3DA", title: "#E9C27A", text: "#DCCBB0", meter: "#E3B45C", track: "#3A3024",
        good: "#A5D6A0", brass: true)
    default:
      return Ink(
        plate: "#17171B", edge: "#4A4A52", value: "#F7F7F5", title: "#FFB27A", text: "#C9C8C6", meter: "#FF9A52", track: "#34343B",
        good: "#7FD79B")
    }
  }

  /// Cỡ chữ vừa bề ngang `width` (chữ đậm rộng khoảng `em` lần cỡ chữ).
  static func fit(_ s: String, _ size: Double, _ width: Double, em: Double = 0.56) -> Double {
    min(size, width / (em * Double(max(1, s.count))))
  }

  /// Width of a bold figure such as "+2%" in the system font. One average per letter is not enough here: "+" and "%" are
  /// wide, and the arrow in front of them ended up on top of the "+" (Kiệt 28/12).
  static func width(_ s: String, _ size: Double) -> Double {
    s.reduce(0) { $0 + ($1 == "%" ? 0.9 : ".,: ".contains($1) ? 0.32 : 0.66) } * size
  }

  static func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, _ colour: String, weight: Double = 700, anchor: String = "start") -> Element {
    Element(
      "Text",
      [
        "text": .string(s), "x": .number(x), "y": .number(y), "fontSize": .number(size), "fontWeight": .number(weight),
        "textAnchor": .string(anchor), "fill": .string(colour),
      ])
  }

  static func frame(_ inset: Double, _ colour: String, _ width: Double, _ opacity: Double = 1) -> Element {
    let r = rect
    return Element(
      "Rect",
      [
        "x": .number(r.x + inset), "y": .number(r.y + inset), "width": .number(r.w - 2 * inset), "height": .number(r.h - 2 * inset),
        "rx": .number(max(2, 7 - inset)), "fill": .string("none"), "stroke": .string(colour), "strokeWidth": .number(width),
        "opacity": .number(opacity),
      ])
  }

  /// Hình khối của bảng (vỏ và hộp nút): bụi chỉ bám trong hình này.
  static func silhouette(_ o: StudioScene.Options) -> [Element] {
    let r = rect
    return [KoaBedroom.rect(r.x, r.y, r.w, r.h, "#000000", r: 7)] + keys(o, ink(o.decor["board"], scene: RoomScene.of(o)))
  }

  static func tree(_ o: StudioScene.Options) -> [Element] {
    guard let board = o.board else { return [] }
    let c = ink(o.decor["board"], scene: RoomScene.of(o)), r = rect
    var out: [Element] = [
      // hai pát treo bám tường, bóng đổ, vỏ
      KoaBedroom.rect(r.x + 26, r.y - 5, 10, 8, "#26262B", r: 1.5), KoaBedroom.rect(r.x + r.w - 36, r.y - 5, 10, 8, "#26262B", r: 1.5),
      KoaBedroom.rect(r.x + 1.5, r.y + 5, r.w, r.h, "#000000", r: 8, opacity: o.light ? 0.18 : 0.36),
    ]
    if let tube = c.tube, !board.off {
      out += [frame(-4, tube, 7, 0.1), frame(-1.5, tube, 4, 0.18)]
    }
    out += keys(o, c)
    out += [
      KoaBedroom.rect(r.x, r.y, r.w, r.h, c.plate, r: 7), frame(0.7, c.edge, 1.4),
      KoaBedroom.rect(r.x + 7, r.y + 1.6, r.w - 14, 0.9, "#FFFFFF", r: 0.4, opacity: 0.22),
    ]
    if let tube = c.tube {
      out += [frame(3, board.off ? "#54423A" : tube, 1.5), frame(3, "#FFE7D3", 0.5, board.off ? 0 : 0.9)]
    }
    if c.brass {
      out.append(frame(3, c.edge, 0.7, 0.7))
      for (x, y) in [(5.0, 5.0), (r.w - 5, 5), (5, r.h - 5), (r.w - 5, r.h - 5)] {
        out.append(KoaBedroom.ellipse(r.x + x, r.y + y, 1.3, 1.3, "#F6DDA4"))
      }
    }
    guard !board.off else { return out }
    return out + page(board, c, light: o.light)
  }

  /// Nội dung của trang đang mở.
  static func page(_ board: StudioScene.Board, _ c: Ink, light: Bool) -> [Element] {
    let r = rect, x = r.x + 9, right = r.x + r.w - 9
    let d = board.detail
    var out: [Element] = icon(d?.symbol ?? .rank, x, r.y + 5, c.title)
    out.append(text(board.word, x + 12.5, r.y + 12.6, fit(board.word, 8.4, 84), c.title, weight: 800))
    // chấm trang: bảng có mấy trang, đang ở trang nào
    if let d, d.pages > 1 {
      for i in 0..<d.pages {
        let on = i == d.page
        out.append(KoaBedroom.ellipse(right - 1.5 - Double(d.pages - 1 - i) * 5.4, r.y + 9.6, on ? 1.8 : 1.3, on ? 1.8 : 1.3, on ? c.value : c.text, opacity: on ? 1 : 0.38))
      }
    }
    guard let d else {
      out.append(text(board.value, x, r.y + 32, 20, c.value, weight: 800))
      return out
    }
    let days = d.days.count == 7
    let side: Double = days ? 84 : d.aside.isEmpty ? 0 : 46
    out.append(text(board.value, x, r.y + (d.progress == nil ? 30.8 : 29.6), fit(board.value, d.progress == nil ? 18 : 16.5, r.w - 20 - side, em: 0.58), c.value, weight: 800))
    if days {
      out += week(d.days, c)
    } else if !d.aside.isEmpty {
      let colour = d.good ? c.good : c.text
      let size = fit(d.aside, 9.4, d.good ? 36 : 45)
      out.append(text(d.aside, right, r.y + 29.6, size, colour, weight: 700, anchor: "end"))
      if d.good {
        // mũi tên lên: chỉ có khi số thật sự tăng
        let ax = right - width(d.aside, size) - 6.5
        out.append(KoaBedroom.line("M\(ax) \(r.y + 29)V\(r.y + 22.6)M\(ax - 2.8) \(r.y + 25.4)L\(ax) \(r.y + 22.6)L\(ax + 2.8) \(r.y + 25.4)", colour, width: 1.5))
      }
    }
    let base: Double = d.progress == nil ? 42.6 : 39.6
    out.append(text(d.caption, x, r.y + base, fit(d.caption, 7.8, r.w - 18, em: 0.53), c.text, weight: 600))
    if let p = d.progress {
      let w = r.w - 18
      out += [
        KoaBedroom.rect(x, r.y + 42.8, w, 2.8, c.track, r: 1.4),
        KoaBedroom.rect(x, r.y + 42.8, max(2.8, w * min(1, max(0, p))), 2.8, c.meter, r: 1.4),
      ]
    }
    return out
  }

  /// Bảy ngày của tuần: chữ đầu ngày, bên dưới là trạng thái. Đặc = đã tập, vòng = còn trong lịch, gạch = nghỉ.
  static func week(_ days: [StudioScene.Board.Day], _ c: Ink) -> [Element] {
    let r = rect
    var out: [Element] = []
    for (i, d) in days.enumerated() {
      let x = r.x + r.w - 9 - 5 - Double(6 - i) * 12, y = r.y + 27
      out.append(text(d.letter, x, r.y + 20.6, 6.4, d.today ? c.value : c.text, weight: d.today ? 800 : 600, anchor: "middle"))
      switch d.mark {
      case .trained:
        out += [KoaBedroom.ellipse(x, y, 4, 4, c.meter), KoaBedroom.line("M\(x - 1.9) \(y + 0.1)L\(x - 0.5) \(y + 1.6)L\(x + 2) \(y - 1.5)", "#1A120E", width: 1.2)]
      case .planned:
        out.append(
          Element("Circle", ["cx": .number(x), "cy": .number(y), "r": .number(3.4), "fill": .string("none"), "stroke": .string(d.today ? c.value : c.text), "strokeWidth": .number(1.1), "opacity": .number(d.today ? 1 : 0.75)]))
      case .rest: out.append(KoaBedroom.rect(x - 2, y - 0.6, 4, 1.2, c.text, r: 0.6, opacity: 0.45))
      }
    }
    return out
  }

  /// Biểu tượng của trang, cùng hình với nút của phòng: lịch, khiên hạng, cúp, tạ. Vẽ trong ô 9,6.
  static func icon(_ s: StudioScene.Board.Symbol, _ x: Double, _ y: Double, _ colour: String) -> [Element] {
    let kids: [Element]
    switch s {
    case .today:
      kids = [
        Element("Circle", ["cx": .number(6), "cy": .number(6), "r": .number(2.3), "fill": .string(colour)]),
        KoaBedroom.line("M6 0.6V2M6 10V11.4M0.6 6H2M10 6H11.4M2.2 2.2L3.2 3.2M8.8 8.8L9.8 9.8M9.8 2.2L8.8 3.2M3.2 8.8L2.2 9.8", colour, width: 1.2),
      ]
    case .week:
      kids = [
        KoaBedroom.line("M1.2 2.4H10.8V11H1.2ZM3.8 0.8V3M8.2 0.8V3", colour, width: 1.3), KoaBedroom.rect(1.2, 2.4, 9.6, 2.6, colour),
        KoaBedroom.line("M3.8 7.6L5.4 9.2L8.4 6.4", colour, width: 1.2),
      ]
    case .rank:
      kids = [
        KoaBedroom.line("M6 0.8L10.6 2.4V6C10.6 8.7 8.6 10.4 6 11.4C3.4 10.4 1.4 8.7 1.4 6V2.4Z", colour, width: 1.3),
        KoaBedroom.path("M6 0.8V11.4C3.4 10.4 1.4 8.7 1.4 6V2.4Z", colour),
      ]
    case .record:
      kids = [
        KoaBedroom.path("M3 0.8H9V4.4C9 6.6 7.8 7.8 6.7 8.1V9.6H8.6V11.2H3.4V9.6H5.3V8.1C4.2 7.8 3 6.6 3 4.4Z", colour),
        KoaBedroom.line("M3 2H1.1C1.1 4.2 1.9 5.2 3.2 5.4M9 2H10.9C10.9 4.2 10.1 5.2 8.8 5.4", colour, width: 1.1),
      ]
    case .strength:
      kids = [KoaBedroom.path("M0.4 4.6H1.6V3H4V5.2H8V3H10.4V4.6H11.6V7.4H10.4V9H8V6.8H4V9H1.6V7.4H0.4Z", colour)]
    }
    return [Element("G", matrix: [0.8, 0, 0, 0.8, x, y], kids: kids)]
  }

  /// Hộp nút dưới mép bảng: nguồn bên trái, sang trang bên phải.
  static func keys(_ o: StudioScene.Options, _ c: Ink) -> [Element] {
    let r = rect, x = power.x - 13, w = next.x - power.x + 26, top = r.y + r.h - 4
    var out: [Element] = [
      KoaBedroom.rect(x + 1, top + 4, w, 17.5, "#000000", r: 6, opacity: o.light ? 0.16 : 0.32),
      KoaBedroom.rect(x, top, w, 18.5, "#26262B", r: 6), KoaBedroom.rect(x + 5, top + 17, w - 10, 0.8, "#FFFFFF", r: 0.4, opacity: 0.16),
      KoaBedroom.ellipse(next.x, next.y, buttonR, buttonR, "#0F0F12"), KoaBedroom.ellipse(next.x, next.y - 0.3, buttonR - 0.9, buttonR - 0.9, "#45454E"),
      KoaBedroom.line("M\(next.x - 1.2) \(next.y - 2.5)L\(next.x + 1.4) \(next.y)L\(next.x - 1.2) \(next.y + 2.5)", "#F1EFEC", width: 1.5),
    ]
    if o.boardButton { out += powerKey(on: o.board?.off != true) }
    return out
  }

  /// Nút nguồn. `press` 0…1 là độ lún lúc Koa bấm (`KoaRepairLayer`).
  public static func powerKey(on: Bool, press: Double = 0) -> [KoaRender.Element] {
    let x = power.x, y = power.y, colour = on ? "#7CF5A0" : "#8D8B92", face = (buttonR - 0.9) * (1 - 0.14 * press)
    return [
      KoaBedroom.ellipse(x, y, buttonR, buttonR, "#0F0F12"), KoaBedroom.ellipse(x, y - 0.3, face, face, press > 0.5 ? "#34343C" : "#45454E"),
      // ký hiệu nguồn quen thuộc: vòng hở và một vạch
      KoaBedroom.line("M\(x - 1.7) \(y - 1.7)A2.5 2.5 0 1 0 \(x + 1.7) \(y - 1.7)", colour, width: 1.1),
      KoaBedroom.line("M\(x) \(y - 3)V\(y - 0.4)", colour, width: 1.1),
    ]
  }
}
