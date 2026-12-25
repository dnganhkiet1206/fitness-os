import Foundation

/// The city seen through the arched window of Koa's home studio.
///
/// Four depths make the view: pale towers in the haze, a middle row of houses with a lit and a shaded side, two landmark
/// towers with their own shapes, and a river with a cable-stayed bridge in front of them; tree tops close the picture at the
/// sill. Everything is seen from a few floors up and stays calm enough for Koa to be the focus of the room.
///
/// Thành phố sau cửa sổ phòng tập tại nhà (Kiệt 24/12/2026: "mấy toà nhà phía sau chưa đủ ấn tượng và đẹp vẽ lại nhé"). Trước là
/// mấy khối chữ nhật phẳng. Song cửa ở x 260 và 314 nên hai toà tháp chính đứng giữa ô kính, không bị song cắt.
enum WindowCity {
  typealias Element = KoaRender.Element
  typealias B = KoaBedroom

  static let left = 172.0, right = 402.0, shore = 124.0, quay = 139.0

  static func tubesX(_ n: Int) -> Double? { n == 0 ? 287 : n.isMultiple(of: 2) ? nil : 233 }
  static func sailX(_ n: Int) -> Double? { n == 0 ? 236 : n.isMultiple(of: 2) ? 292 : nil }
  static func pylonX(_ n: Int) -> Double { n == 0 ? 340 : 232 }

  /// Cửa sổ của tháp tắt bật theo nhịp riêng ban đêm; app vẽ (`WindowCityLive`).
  static func blinks(_ n: Int) -> [(x: Double, y: Double)] {
    guard let cx = tubesX(n) else { return [] }
    return (0..<18).map { i in
      let t = tube[[4, 3, 2, 4, 1, 0][i % 6]], rows = (shore - t.top - 22) / 5
      return (cx + t.x - t.w / 2 + 1 + Double(i % 3) * t.w * 0.31, t.top + 14 + (rows * CabinRoom.noise(i, 98)).rounded(.down) * 5)
    }
  }
  /// Năm ống của tháp bó ống: lệch tâm, đỉnh, bề ngang; ống sau vẽ đè ống trước.
  private static let tube: [(x: Double, top: Double, w: Double)] = [(-17, -28, 9), (17, -44, 9), (-9, -72, 9.4), (9, -88, 9.4), (0, -108, 10)]

  private enum Skin { case bands, grid, balcony }
  private struct House { var x: Double, top: Double, w: Double, skin: Skin, tone: Int, roof: Int }

  static func scene(light l: Bool, theme c: RoomLook.Theme, bays: [Double]) -> [Element] {
    let tones = l
      ? [("#EAD8C2", "#D3B99C"), ("#DDE7EF", "#B4C6D6"), ("#DDA98C", "#C08B70"), ("#9DBAD2", "#7E9EBB")]
      : [("#4A3A5C", "#2E2743"), ("#32406A", "#202B4E"), ("#5A3B50", "#38283F"), ("#2A3A63", "#1A2546")]
    var defs: [Element] = [
      StudioTall.fade("cityHaze", l ? "#FFF3DC" : "#E98A63", 0, l ? 0.75 : 0.5), StudioTall.fade("cityFlood", "#FFE2B4", l ? 0.12 : 0.7, 0),
      B.linear("cityWater", l ? [(0, "#CFE6F2"), (1, "#86B7D4")] : [(0, "#C9785F"), (0.5, "#5C4668"), (1, "#22305A")]),
      B.linear("cityGlass", l ? [(0, "#6FA9D8"), (0.45, "#A8D0EA"), (1, "#DCEBF2")] : [(0, "#22345F"), (0.6, "#3F4A7C"), (1, "#8A5E78")]),
      B.linear("cityGlassDark", l ? [(0, "#4C86B8"), (0.6, "#7FB1D3"), (1, "#B9D3E2")] : [(0, "#15224A"), (0.6, "#2A3462"), (1, "#5C4668")]),
    ]
    for (i, t) in tones.enumerated() {
      defs += [B.linear("cityFace\(i)", [(0, t.0), (1, l ? "#F3E9DA" : "#6A4C66")]), B.linear("citySide\(i)", [(0, t.1), (1, l ? "#E0D2C0" : "#4C3A58")])]
    }
    var out: [Element] = [Element("Defs", kids: defs)]
    for (n, dx) in ([0] + bays).enumerated() { out.append(Element("G", matrix: [1, 0, 0, 1, dx, 0], kids: view(l, c, variant: n))) }
    return out
  }

  /// Một ô cửa. `variant` 0 là ô chính; các ô thêm trên màn rộng là phần khác của cùng thành phố.
  private static func view(_ l: Bool, _ c: RoomLook.Theme, variant n: Int) -> [Element] {
    let seed = 100 * n
    var out: [Element] = []
    // hai dãy nhà xa trong sương
    for (row, a) in [(0, 0.5), (1, 0.85)] {
      var d = "", x = left, i = 0
      while x < right {
        let w = 9 + 11 * CabinRoom.noise(seed + i, 70 + row), h = (row == 0 ? 74 : 46) + 52 * CabinRoom.noise(seed + i, 72 + row)
        let top = shore - h, cut = CabinRoom.noise(seed + i, 74 + row)
        d += cut > 0.66 ? "M\(x) \(shore)V\(top + 5)L\(x + w) \(top)V\(shore)Z" : cut > 0.4 ? "M\(x) \(shore)V\(top + 6)h\(w * 0.22)v-6h\(w * 0.56)v6h\(w * 0.22)V\(shore)Z" : "M\(x) \(shore)V\(top)H\(x + w)V\(shore)Z"
        x += w + (cut > 0.8 ? 4 : 0); i += 1
      }
      out += [B.path(d, row == 0 ? c.far : c.city, opacity: a * (row == 0 ? 0.8 : 0.55)), B.rect(left, 40, right - left, shore - 40, "url(#cityHaze)", opacity: 0.55)]
    }
    let main = n == 0
    if let x = tubesX(n) { out += tubes(x, l, seed) }
    // dãy nhà bên sông
    let homes: [House] = main
      ? [
        House(x: 176, top: 78, w: 32, skin: .grid, tone: 2, roof: 2), House(x: 209, top: 66, w: 21, skin: .balcony, tone: 0, roof: 1), House(x: 252, top: 82, w: 22, skin: .balcony, tone: 1, roof: 1),
        House(x: 303, top: 93, w: 16, skin: .grid, tone: 2, roof: 0), House(x: 320, top: 58, w: 24, skin: .bands, tone: 3, roof: 3), House(x: 346, top: 81, w: 17, skin: .grid, tone: 0, roof: 2),
        House(x: 364, top: 64, w: 34, skin: .balcony, tone: 1, roof: 1),
      ]
      : others(n, seed: seed)
    for (i, h) in homes.enumerated() { out += house(h, l, c, seed: seed + i * 17) }
    if let x = sailX(n) { out += sail(x, l, seed) }
    out += river(l, seed, pylon: pylonX(n)) + shoreline(l, seed)
    return out
  }

  /// Dãy nhà của một ô thêm.
  private static func others(_ n: Int, seed: Int) -> [House] {
    let skins: [Skin] = [.grid, .balcony, .bands]
    return (0..<7).map { i -> House in
      let x: Double = 174 + Double(i) * 32 + 4 * CabinRoom.noise(seed + i, 80)
      let top: Double = 56 + 38 * CabinRoom.noise(seed + i, 81), w: Double = 22 + 9 * CabinRoom.noise(seed + i, 82)
      return House(x: x, top: top, w: w, skin: skins[(i + n) % 3], tone: (i * 3 + n) % 4, roof: (i + n) % 4)
    }
  }

  // MARK: - Nhà

  private static func house(_ h: House, _ l: Bool, _ c: RoomLook.Theme, seed: Int) -> [Element] {
    let side = h.w * 0.2, face = h.w - side, r = h.x + h.w, base = shore + 2
    var out: [Element] = [
      // mặt trái khuất nắng, mặt phải hứng sáng
      B.rect(h.x, h.top, side, base - h.top, "url(#citySide\(h.tone))"), B.rect(h.x + side, h.top, face, base - h.top, "url(#cityFace\(h.tone))"),
    ]
    let a = h.x + side + 2, b = r - 2, glass = l ? "#7FA3C0" : "#141D3E", on = l ? "#FFFFFF" : c.lit
    var dark = "", lit = "", slab = "", green = ""
    switch h.skin {
    case .grid:
      let n = max(2, Int((b - a) / 4.6)), step = (b - a) / Double(n)
      var y = h.top + 6, k = 0
      while y < base - 5 {
        for i in 0..<n {
          let d = "M\(a + (Double(i) + 0.5) * step - 1.3) \(y)h2.6v3.6h-2.6Z"
          if CabinRoom.noise(seed + k, i + 90) < (l ? 0.2 : 0.42) { lit += d } else { dark += d }
        }
        y += 6.4; k += 1
      }
    case .bands:
      var y = h.top + 6, k = 0
      while y < base - 4 {
        dark += "M\(h.x + side) \(y)H\(r)v3H\(h.x + side)Z"
        let from = a + (b - a) * 0.7 * CabinRoom.noise(seed + k, 91), w = 3 + 8 * CabinRoom.noise(seed + k, 92)
        if CabinRoom.noise(seed + k, 93) < (l ? 0.3 : 0.7) { lit += "M\(from) \(y)H\(min(b, from + w))v3H\(from)Z" }
        y += 5.6; k += 1
      }
    case .balcony:
      var y = h.top + 7, k = 0
      while y < base - 5 {
        let n = max(2, Int((b - a) / 6)), step = (b - a) / Double(n)
        for i in 0..<n {
          let d = "M\(a + Double(i) * step + 0.8) \(y)h\(step - 1.6)v4h-\(step - 1.6)Z"
          if CabinRoom.noise(seed + k, i + 94) < (l ? 0.16 : 0.4) { lit += d } else { dark += d }
          if CabinRoom.noise(seed + k, i + 95) > 0.6 { green += "M\(a + (Double(i) + 0.3) * step) \(y + 4.2)q1.4 -3 2.8 0Z" }
        }
        slab += "M\(h.x + side - 0.6) \(y + 4.6)H\(r + 1)"
        y += 7.4; k += 1
      }
    }
    out += [B.path(dark, glass, opacity: l ? 0.6 : 0.72), B.path(lit, on, opacity: l ? 0.75 : 0.95)]
    if !slab.isEmpty { out += [B.line(slab, l ? "#FFFFFF" : "#8A7896", width: 0.9, opacity: l ? 0.9 : 0.6), B.path(green, l ? "#5FA06A" : "#2B4A48")] }
    // gờ mái và đồ trên nóc
    out.append(B.rect(h.x - 0.8, h.top - 1.6, h.w + 1.6, 2, l ? "#FFFFFF" : "#8C7C9C", opacity: l ? 0.85 : 0.6))
    let box = l ? "#C9C2BA" : "#3A3350", top = h.top - 1.6
    switch h.roof {
    case 1:
      // vườn trên mái
      for i in 0..<Int(h.w / 5) { out.append(B.ellipse(h.x + 3 + Double(i) * 5, top - 0.4, 2.8, 2.2 + 1.2 * CabinRoom.noise(seed, i), l ? (i % 2 == 0 ? "#6BAA72" : "#8BC08A") : "#2A4A4C")) }
    case 2: out += [B.rect(h.x + h.w * 0.5, top - 5, h.w * 0.32, 5, box), B.rect(h.x + h.w * 0.18, top - 3, 4, 3, box)]
    case 3: out += [B.rect(h.x + h.w * 0.3, top - 4, h.w * 0.44, 4, box), B.line("M\(h.x + h.w * 0.52) \(top - 4)v-15", l ? "#8EA3B6" : "#7C789C", width: 0.9), B.ellipse(h.x + h.w * 0.52, top - 19, 1, 1, "#FF6A55")]
    default: break
    }
    return out
  }

  /// Toà tháp bó ống: năm ống kính cao thấp khác nhau, ống giữa có cột ăng-ten.
  private static func tubes(_ cx: Double, _ l: Bool, _ seed: Int) -> [Element] {
    var out: [Element] = [], lit = "", fins = "", floors = ""
    for (i, t) in tube.enumerated() {
      let x = cx + t.0 - t.2 / 2, r = x + t.2
      out += [
        B.path("M\(x) \(shore + 2)V\(t.1 + 5)Q\(x) \(t.1) \(x + 4) \(t.1)H\(r)V\(shore + 2)Z", i % 2 == 0 ? "url(#cityGlass)" : "url(#cityGlassDark)"),
        B.rect(x, t.1 + 5, 1.8, shore - t.1 - 3, "#000000", opacity: l ? 0.1 : 0.24), B.rect(r - 1.6, t.1 + 1, 1.6, shore - t.1, "#FFFFFF", opacity: l ? 0.6 : 0.2),
        B.path("M\(x) \(t.1 + 30)V\(t.1 + 5)Q\(x) \(t.1) \(x + 4) \(t.1)H\(r)V\(t.1 + 30)Z", "url(#cityFlood)"),
      ]
      fins += "M\(x + t.2 * 0.36) \(t.1 + 4)V\(shore)M\(x + t.2 * 0.64) \(t.1 + 4)V\(shore)"
      var y = t.1 + 14, k = 0
      while y < shore - 4 {
        if k % 4 == 3 { floors += "M\(x) \(y - 1.4)H\(r)" }
        for j in 0..<3 where CabinRoom.noise(seed + i * 40 + k, j + 96) < (l ? 0.07 : 0.34) { lit += "M\(x + 1 + Double(j) * t.2 * 0.31) \(y)h1.9v2.6h-1.9Z" }
        y += 5; k += 1
      }
    }
    out += [
      B.line(fins, l ? "#FFFFFF" : "#0F1A3C", width: 0.5, opacity: l ? 0.5 : 0.6), B.line(floors, l ? "#4C86B8" : "#0F1A3C", width: 0.7, opacity: 0.35), B.path(lit, l ? "#FFFFFF" : "#FFD79C", opacity: l ? 0.8 : 0.95),
      B.line("M\(cx) -108V-140", l ? "#7F9DB8" : "#9A94BE", width: 1.3), B.line("M\(cx) -108V-120", l ? "#DCE8F1" : "#C9BFD8", width: 2.6), B.ellipse(cx, -140, 1.2, 1.2, "#FF6A55"),
    ]
    return out
  }

  /// Toà tháp cánh buồm: thân cong vuốt lên đỉnh, sân tròn nhô ra ở hai phần ba chiều cao.
  private static func sail(_ cx: Double, _ l: Bool, _ seed: Int) -> [Element] {
    let foot = shore + 2, tip = -12.0
    // mép trái và mép phải của thân ở độ cao `k` 0 (chân) … 1 (đỉnh)
    func edge(_ k: Double) -> (l: Double, r: Double) { (cx - 15 * (1 - pow(k, 2.6)) + 3 * k, cx + 14 * (1 - pow(k, 3.4)) + 5 * k) }
    let steps = 18
    var ls: [String] = [], rs: [String] = [], mid: [String] = [], floors = "", lit = ""
    for i in 0...steps {
      let k = Double(i) / Double(steps), y = foot + (tip - foot) * k, e = edge(k)
      ls.append("\(e.l) \(y)"); rs.append("\(e.r) \(y)"); mid.append("\(e.l + (e.r - e.l) * 0.4) \(y)")
    }
    for i in 1..<32 {
      let k = Double(i) / 33, y = foot + (tip - foot) * k, e = edge(k), w = e.r - e.l
      floors += "M\(e.l) \(y)Q\(e.l + w * 0.4) \(y + 1.6) \(e.r) \(y)"
      for j in 0..<6 where w > 8 && CabinRoom.noise(seed + i, j + 97) < (l ? 0.1 : 0.4) { lit += "M\(e.l + w * (0.08 + 0.15 * Double(j))) \(y - 2.9)h\(w * 0.1)v2h-\(w * 0.1)Z" }
    }
    let pad = 34.0, e = edge((pad - foot) / (tip - foot))
    return [
      B.path("M" + ls.joined(separator: "L") + "L" + mid.reversed().joined(separator: "L") + "Z", "url(#cityGlassDark)"),
      B.path("M" + mid.joined(separator: "L") + "L" + rs.reversed().joined(separator: "L") + "Z", "url(#cityGlass)"),
      B.line(floors, l ? "#FFFFFF" : "#101A3C", width: 0.6, opacity: l ? 0.55 : 0.6), B.path(lit, l ? "#FFFFFF" : "#FFD79C", opacity: l ? 0.8 : 0.95),
      B.line("M" + rs.joined(separator: "L"), "#FFFFFF", width: 1, opacity: l ? 0.9 : 0.4), B.line("M" + mid.joined(separator: "L"), "#FFFFFF", width: 0.6, opacity: l ? 0.5 : 0.18),
      B.line("M\(cx + 4) \(tip + 2)V-32", l ? "#7F9DB8" : "#9A94BE", width: 1),
      B.path("M\(e.r - 3) \(pad + 5)L\(e.r + 5) \(pad + 0.6)V\(pad - 0.6)L\(e.r - 3) \(pad + 0.4)Z", l ? "#5F88A8" : "#1A2546"),
      B.ellipse(e.r + 1, pad, 9.5, 2.2, l ? "#EFF5F9" : "#6B6A95"), B.ellipse(e.r + 1, pad - 0.5, 7, 1.3, l ? "#B9CEDD" : "#3A4270"),
    ]
  }

  // MARK: - Sông, cầu, hàng cây

  private static func river(_ l: Bool, _ seed: Int, pylon px: Double) -> [Element] {
    let deck = 118.0, top = 72.0, steel = l ? "#FFFFFF" : "#B9AEC9", road = l ? "#E4DCD0" : "#5A4A66"
    var stays = "", glints = "", lamps = "", posts = ""
    for i in 1...7 {
      let d = Double(i) * 9.4, y = top + 4 + Double(i) * 1.3
      stays += "M\(px) \(y)L\(px - d) \(deck)M\(px) \(y)L\(px + d) \(deck)"
    }
    for i in 0..<26 {
      let x = left + (right - left) * CabinRoom.noise(seed + i, 85), y = shore + 3 + (quay - shore - 2) * CabinRoom.noise(seed + i, 86)
      glints += "M\(x) \(y)h\(3 + 9 * CabinRoom.noise(seed + i, 87))"
    }
    for i in 0..<12 { let x = left + 8 + Double(i) * 19.6; lamps += "M\(x - 0.8) \(deck - 3.4)h1.6v1.6h-1.6Z"; posts += "M\(x) \(deck)v-2.6" }
    return [
      B.rect(left, 76, right - left, shore - 74, "url(#cityHaze)", opacity: 0.5),
      B.rect(left, shore, right - left, quay - shore + 14, "url(#cityWater)"),
      // bóng hai tháp và trụ cầu trên mặt nước
      B.rect(px - 2, shore + 1, 4, 12, steel, opacity: 0.3), B.line(glints, l ? "#FFFFFF" : "#FFCB80", width: 0.9, opacity: l ? 0.8 : 0.55),
      B.line(stays, steel, width: 0.55, opacity: l ? 0.95 : 0.7),
      B.path("M\(px - 4.4) \(shore + 3)L\(px - 1.5) \(top)H\(px + 1.5)L\(px + 4.4) \(shore + 3)H\(px + 2)L\(px) \(top + 24)L\(px - 2) \(shore + 3)Z", steel),
      B.rect(left, deck, right - left, 2.6, road), B.rect(left, deck + 2.6, right - left, 1.2, "#000000", opacity: l ? 0.16 : 0.34),
      B.line(posts, steel, width: 0.5, opacity: 0.7), B.path(lamps, l ? "#FFFFFF" : "#FFE2AE"), B.ellipse(px, top - 1.4, 0.9, 0.9, "#FF6A55"),
    ]
  }

  /// Bờ gần: kè đá, rồi tán cây hai lớp chạm bậu cửa.
  private static func shoreline(_ l: Bool, _ seed: Int) -> [Element] {
    var out: [Element] = [B.rect(left, quay, right - left, 3, l ? "#EADFCF" : "#57496A"), B.rect(left, quay + 3, right - left, 24, l ? "#7FB07E" : "#1E3440")]
    let trees: [[String]] = l ? [["#7FB97F", "#93C68C"], ["#4F9462", "#63A56D"]] : [["#27464C", "#2E4F50"], ["#16303A", "#1C3A42"]]
    for row in 0..<2 {
      let colours = trees[row]
      var x = left, i = 0
      while x < right {
        let r = 7 + 4.5 * CabinRoom.noise(seed + i, 88 + row), y = quay + (row == 0 ? 8 : 17) + 3 * CabinRoom.noise(seed + i, 89 + row)
        out.append(B.ellipse(x, y, r, r * 0.86, colours[i % 2]))
        // nắng đậu trên tán
        out.append(B.ellipse(x + r * 0.24, y - r * 0.34, r * 0.5, r * 0.32, l ? "#C5E3A8" : "#4A6E66", opacity: l ? 0.5 : 0.4))
        x += r * 1.35; i += 1
      }
    }
    return out
  }
}
