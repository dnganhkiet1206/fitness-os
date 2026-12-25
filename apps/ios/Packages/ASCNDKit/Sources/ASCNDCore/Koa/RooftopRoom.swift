import Foundation

/// The city rooftop: an open-air gym under a glass and steel canopy, with a tall lit city all around.
///
/// Sân thượng giữa thành phố (Kiệt 24/12/2026: "sân tập là sân thượng nhưng xung quanh là thành phố", rồi "pha chút hơi hướng
/// của New York, hướng thực tại, không quá game"). Mái kính che sân nên mưa rơi ngoài phố còn Koa vẫn khô. Phố lúc chạng
/// vạng: đèn cửa sổ một tông ấm, sương che phần chân nhà để Koa và bảng số nổi lên.
enum RooftopRoom {
  typealias Element = KoaRender.Element
  typealias B = KoaBedroom

  /// Mép trên lan can kính, mép trên tường chắn, đường tàu trên cao.
  static let rail = 236.0, parapet = 300.0, track = 150.0
  static let beacons = [(x: 306.0, y: -172.0), (x: 204.0, y: -62.0)]
  static let moon = (x: 250.0, y: -34.0), sun = (x: 252.0, y: -20.0)
  /// Phần trăng được chiếu sáng, 0…1.
  static func lit(_ o: StudioScene.Options) -> Double { (1 - cos(2 * .pi * o.moon)) / 2 }

  private static func hue(_ o: StudioScene.Options) -> (cyan: String, amber: String, pink: String) {
    o.light ? ("#EFFBFF", "#FFFFFF", "#F7D9E6") : ("#9CCFE0", "#FFC98A", "#E0909C")
  }

  static func sky(_ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [Element] {
    let left = -60 - reach, wide = 510 + 2 * reach, l = o.light
    var out: [Element] = [
      Element("Defs", kids: [B.linear("tallSky", c.sky), B.glow("roofMoon", c.moon, l ? 0.9 : 0.5), B.glow("roofHaze", l ? "#FFE9D2" : "#F0916F", l ? 0.5 : 0.5)]),
      B.rect(left, -340, wide, 710, "url(#tallSky)"),
    ]
    if c.stars {
      for i in 0..<Int(34 * wide / 510) {
        let r = 0.4 + 0.7 * CabinRoom.noise(i, 3)
        out.append(B.ellipse(left + CabinRoom.noise(i, 1) * wide, -330 + CabinRoom.noise(i, 2) * 320, r, r, "#FFFFFF", opacity: 0.35 + 0.5 * CabinRoom.noise(i, 4)))
      }
    }
    out.append(B.ellipse(250, 250, 300 + reach, 190, "url(#roofHaze)"))
    if l { return out + [B.ellipse(sun.x, sun.y, 62, 62, "url(#roofMoon)"), B.ellipse(sun.x, sun.y, 17, 17, c.moon)] }
    // trăng theo đúng pha hôm nay, giữa hai toà tháp
    let glow = lit(o)
    out += [B.ellipse(moon.x, moon.y, 78, 78, "url(#roofMoon)", opacity: 0.3 + 0.7 * glow), B.path(StudioScene.moonPath(cx: moon.x, cy: moon.y, r: 19, phase: o.moon), "#FBEFDF")]
    if glow > 0.9 { for (dx, dy, r) in [(-6.0, -6.0, 4.2), (6, 4, 5.2), (-4, 8, 2.8)] { out.append(B.ellipse(moon.x + dx, moon.y + dy, r, r * 0.86, "#D9C6BE", opacity: 0.45)) } }
    return out
  }

  private enum Top { case flat, setback, tank, slant }
  private struct Tower { var x: Double, top: Double, w: Double, crown: Top, tone: Int }

  /// Hình khối của một toà kiểu New York: giật cấp Art Deco, nhà gạch có gờ mái, mái xiên.
  private static func outline(_ t: Tower) -> String {
    let r = t.x + t.w, s = t.w * 0.16
    switch t.crown {
    case .flat: return "M\(t.x) 330V\(t.top)H\(r)V330Z"
    case .slant: return "M\(t.x) 330V\(t.top + t.w * 0.5)L\(r) \(t.top)V330Z"
    case .setback: return "M\(t.x) 330V\(t.top + 40)H\(t.x + s)V\(t.top + 16)H\(t.x + 2 * s)V\(t.top)H\(r - 2 * s)V\(t.top + 16)H\(r - s)V\(t.top + 40)H\(r)V330Z"
    case .tank: return "M\(t.x) 330V\(t.top)H\(t.x - 1.6)v-3.4H\(r + 1.6)v3.4H\(r)V330Z"
    }
  }

  /// Bồn nước bằng gỗ trên nóc nhà, chân `y`.
  private static func tank(_ x: Double, _ y: Double, _ s: Double, _ wood: String, _ dark: String) -> [Element] {
    [
      B.line("M\(x - 5 * s) \(y)V\(y - 9 * s)M\(x + 5 * s) \(y)V\(y - 9 * s)M\(x) \(y)V\(y - 9 * s)M\(x - 5 * s) \(y - 1)L\(x + 5 * s) \(y - 8 * s)M\(x + 5 * s) \(y - 1)L\(x - 5 * s) \(y - 8 * s)", dark, width: 0.9),
      B.rect(x - 7 * s, y - 21 * s, 14 * s, 12.4 * s, wood), B.rect(x + 2 * s, y - 21 * s, 5 * s, 12.4 * s, "#000000", opacity: 0.18), B.path("M\(x - 8 * s) \(y - 21 * s)L\(x) \(y - 28 * s)L\(x + 8 * s) \(y - 21 * s)Z", dark),
      B.line("M\(x - 7 * s) \(y - 17.4 * s)h\(14 * s)M\(x - 7 * s) \(y - 13 * s)h\(14 * s)", dark, width: 0.7, opacity: 0.8),
    ]
  }

  /// Cửa sổ thẳng hàng như nhà thật: cùng một cỡ, cùng một tông ấm, chỉ khác sáng hay tắt.
  private static func windows(_ t: Tower, seed: Int, share: Double, lit: inout String, off: inout String) {
    let inset = t.crown == .setback ? t.w * 0.16 : 0, from = t.top + (t.crown == .setback ? 44 : t.crown == .slant ? t.w * 0.5 + 6 : 8)
    let n = max(2, Int((t.w - 6) / 6)), gap = (t.w - 6) / Double(n)
    func row(_ y: Double, _ a: Int, _ b: Int, _ r: Int) {
      for i in a..<b {
        let d = "M\(t.x + 3 + (Double(i) + 0.5) * gap - 1.2) \(y)h2.4v3.6h-2.4Z"
        // cả tầng cùng sáng ở vài nơi, còn lại lác đác
        let floorOn = CabinRoom.noise(seed + r, 51) > 0.9
        if floorOn || CabinRoom.noise(seed * 31 + r, i + 5) < share { lit += d } else { off += d }
      }
    }
    var y = from, r = 0
    while y < 200 { row(y, 0, n, r); y += 7.6; r += 1 }
    if inset > 0, n > 4 { for k in 0..<3 { row(t.top + 20 + Double(k) * 7.6, 1, n - 1, r + k) } }
  }

  /// Phố kiểu New York lúc chạng vạng, chỉ pha chút cyber ở màu trời và biển sáng (Kiệt 24/12: "hướng thực tại, không
  /// quá game"): nhà xa là bóng, nhà gần có cửa sổ thẳng hàng, tháp Art Deco, bồn nước trên nóc, cầu treo và tàu trên cao.
  static func city(_ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [Element] {
    let left = -60 - reach, right = 450 + reach, wide = right - left, l = o.light
    let fog = l ? "#E6ECF0" : "#4B3C62"
    let faces = l ? [("#8FA6BF", "#C4D0DA"), ("#B79A8A", "#D3C6BD"), ("#A5AEBB", "#CDD4DA")] : [("#1C2347", "#3C3559"), ("#332643", "#4A3857"), ("#252A49", "#413A5C")]
    var defs: [Element] = [
      StudioTall.fade("roofMist", l ? "#F2EAE2" : "#A8647F", 0, l ? 0.34 : 0.3), StudioTall.fade("roofFog", fog, 0, l ? 0.86 : 0.86),
      B.linear("roofMid", [(0, l ? "#A9BCD0" : "#2B2C5C"), (1, l ? "#D9DFE5" : "#5C4270")]),
    ]
    for (i, f) in faces.enumerated() { defs.append(B.linear("roofFace\(i)", [(0, f.0), (1, f.1)])) }
    var out: [Element] = [Element("Defs", kids: defs)]
    var far = "", x = left, i = 0
    while x < right {
      let w = 13 + 15 * CabinRoom.noise(i, 11), top = 40 + 100 * CabinRoom.noise(i, 12)
      far += "M\(x) 330V\(top)H\(x + w)V330Z"
      if CabinRoom.noise(i, 13) > 0.72 { far += "M\(x + w * 0.25) \(top)v-7h\(w * 0.5)v7ZM\(x + w / 2 - 0.5) \(top - 7)v-12h1v12Z" }
      x += w - 1; i += 1
    }
    out += [B.path(far, c.far, opacity: l ? 0.5 : 0.62), B.rect(left, 50, wide, 260, "url(#roofMist)")]
    // giữa
    var body = "", lit = "", off = ""
    x = left - 6; i = 0
    while x < right {
      let t = Tower(x: x, top: 52 + 80 * CabinRoom.noise(i, 22), w: 30 + 16 * CabinRoom.noise(i, 21), crown: [.setback, .flat, .setback, .slant][i % 4], tone: 0)
      body += outline(t)
      windows(t, seed: i + 5, share: 0.12, lit: &lit, off: &off)
      x += t.w + 5 + 9 * CabinRoom.noise(i, 24); i += 1
    }
    out += [B.path(body, "url(#roofMid)"), B.path(lit, l ? "#FFFFFF" : "#FFCF94", opacity: l ? 0.3 : 0.42), B.rect(left, 80, wide, 230, "url(#roofMist)")]
    out += empire(o) + chrysler(o)
    // gần: đặt tay quanh khung cửa, hai bên lặp theo hạt
    var near: [Tower] = [
      Tower(x: 228, top: 104, w: 44, crown: .tank, tone: 1), Tower(x: 326, top: 112, w: 50, crown: .flat, tone: 2), Tower(x: -26, top: 34, w: 48, crown: .setback, tone: 0),
      Tower(x: 30, top: 124, w: 44, crown: .tank, tone: 1), Tower(x: 128, top: 78, w: 48, crown: .setback, tone: 2),
    ]
    var a = 390.0, b = -34.0
    i = 0
    func extra(_ x: Double, _ w: Double) -> Tower { Tower(x: x, top: 10 + 100 * CabinRoom.noise(i, 32), w: w, crown: [.setback, .tank, .flat][i % 3], tone: i % 3) }
    while a < right { let w = 40 + 16 * CabinRoom.noise(i, 31); near.append(extra(a, w)); a += w + 14; i += 1 }
    while b > left { let w = 40 + 16 * CabinRoom.noise(i, 31); b -= w + 14; near.append(extra(b, w)); i += 1 }
    lit = ""; off = ""
    var dark = ""
    for (n, t) in near.enumerated() {
      out.append(B.path(outline(t), "url(#roofFace\(t.tone))"))
      let cut = t.crown == .setback ? 40.0 : 0, r = t.x + t.w
      dark += "M\(r - t.w * 0.2) 330V\(t.top + cut)H\(r)V330Z"
      windows(t, seed: n + 60, share: 0.3, lit: &lit, off: &off)
      if t.crown == .tank { out += tank(t.x + t.w * 0.62, t.top - 3, 0.95, l ? "#94694A" : "#4A3140", l ? "#5E4636" : "#1B1530") }
    }
    out += [
      B.path(dark, "#000000", opacity: l ? 0.08 : 0.2), B.path(off, l ? "#53657C" : "#0E1230", opacity: l ? 0.26 : 0.34), B.path(lit, l ? "#FFFFFF" : "#FFD9A0", opacity: l ? 0.62 : 0.86),
    ]
    out += bridge(left: left, right: right, l)
    // sương sông dâng: dưới mặt cầu chỉ còn bóng nhà, cho Koa và bảng số nổi lên
    return out + [B.rect(left, 112, wide, 92, "url(#roofFog)"), B.rect(left, 204, wide, 130, fog, opacity: 0.86)] + host(l, fog: fog) + billboard(o)
  }

  /// Tháp giật cấp kiểu Empire State: gờ dọc chạy suốt thân, đỉnh được rọi đèn trắng ấm, cột ăng-ten.
  private static func empire(_ o: StudioScene.Options) -> [Element] {
    let l = o.light, cx = 306.0, stone = l ? "#C9BBA9" : "#3A3A66", rim = l ? "#FFFFFF" : "#8E88B8"
    let d = "M\(cx - 33) 330V84H\(cx - 26)V22H\(cx - 20)V-40H\(cx - 14.5)V-66H\(cx - 9.5)V-84H\(cx + 9.5)V-66H\(cx + 14.5)V-40H\(cx + 20)V22H\(cx + 26)V84H\(cx + 33)V330Z"
    let back = "M\(cx + 12) 330V22H\(cx + 26)V84H\(cx + 33)V330ZM\(cx + 8) 22V-40H\(cx + 20)V22ZM\(cx + 5) -40V-84H\(cx + 9.5)V-66H\(cx + 14.5)V-40Z"
    var piers = "", lit = ""
    for i in -7...7 {
      let x = cx + Double(i) * 4.2, w = abs(Double(i)) * 4.2
      let top = w < 9 ? -80.0 : w < 14 ? -62 : w < 19.5 ? -36 : w < 25.5 ? 26 : 88
      piers += "M\(x) \(top)V320"
      var y = top + 5
      while y < 200 { if CabinRoom.noise(i + 40, Int(y) + 300) < 0.24 { lit += "M\(x + 1.2) \(y)h1.8v3h-1.8Z" }; y += 6.4 }
    }
    return [
      Element("Defs", kids: [B.glow("empireGlow", "#FFE3B8", l ? 0 : 0.5), B.linear("empireStone", [(0, l ? "#DCCFBE" : "#6E6488"), (0.3, stone), (1, l ? "#D6D3D0" : "#564370")]), StudioTall.fade("empireFlood", "#FFE8C6", l ? 0.2 : 0.95, 0)]),
      B.ellipse(cx, -78, 52, 62, "url(#empireGlow)"), B.line("M\(cx) -112V-172", l ? "#8E99A8" : "#8E88B8", width: 1.6), B.line("M\(cx) -112V-134", l ? "#A9B1BC" : "#C9BFD8", width: 3),
      B.path(d, "url(#empireStone)"), B.path(back, "#000000", opacity: l ? 0.1 : 0.22), B.line(piers, l ? "#8F8577" : "#1C1C42", width: 0.8, opacity: l ? 0.42 : 0.6), B.path(lit, l ? "#FFFFFF" : "#FFD9A0", opacity: l ? 0.5 : 0.8),
      // đỉnh: cột neo khí cầu có cửa sáng, mái vòm
      B.path("M\(cx - 6.5) -84V-104Q\(cx - 5) -112 \(cx) -113Q\(cx + 5) -112 \(cx + 6.5) -104V-84Z", l ? "#D6CBBC" : "#B9A9B4"), B.line("M\(cx - 3) -86V-103M\(cx) -86V-105M\(cx + 3) -86V-103", l ? "#FFFFFF" : "#FFF3DC", width: 1.4, opacity: 0.9),
      B.path("M\(cx - 14.5) -40V-66H\(cx - 9.5)V-84H\(cx + 9.5)V-66H\(cx + 14.5)V-40H\(cx + 20)V-6H\(cx - 20)V-40Z", "url(#empireFlood)"),
      B.line("M\(cx - 33) 84H\(cx - 26)M\(cx - 26) 22H\(cx - 20)M\(cx - 20) -40H\(cx - 14.5)M\(cx - 14.5) -66H\(cx - 9.5)M\(cx - 9.5) -84H\(cx + 9.5)M\(cx + 20) 22H\(cx + 26)M\(cx + 26) 84H\(cx + 33)", rim, width: 1, opacity: 0.7),
    ]
  }

  /// Tháp có chóp vảy kiểu Chrysler: vòm lồng nhau, cửa tam giác sáng, mũi nhọn.
  private static func chrysler(_ o: StudioScene.Options) -> [Element] {
    let l = o.light, cx = 204.0
    var arcs = "", lamps = ""
    for (k, q) in [(13.0, -2.0), (10, -13), (7, -24)].enumerated() {
      arcs += "M\(cx - q.0) \(q.1)A\(q.0) \(q.0 * 1.15) 0 0 1 \(cx + q.0) \(q.1)"
      for i in -(2 - k)...(2 - k) { let a = Double(i) * 0.5, px = cx + q.0 * 0.78 * sin(a), py = q.1 - q.0 * 0.86 * cos(a); lamps += "M\(px - 1.3) \(py + 2.2)L\(px) \(py - 1.6)L\(px + 1.3) \(py + 2.2)Z" }
    }
    var piers = "", lit = ""
    for i in -3...3 {
      let x = cx + Double(i) * 4.4
      piers += "M\(x) 12V320"
      var y = 16.0
      while y < 200 { if CabinRoom.noise(i + 80, Int(y)) < 0.26 { lit += "M\(x + 1.3) \(y)h1.8v3h-1.8Z" }; y += 6.4 }
    }
    let steel = l ? "#C6CFD8" : "#5A5A86"
    return [
      Element("Defs", kids: [B.linear("chrysler", [(0, l ? "#B9C2CC" : "#33335E"), (1, l ? "#D3D8DD" : "#533F6C")])]),
      B.path("M\(cx - 21) 330V70H\(cx - 17)V10H\(cx + 17)V70H\(cx + 21)V330Z", "url(#chrysler)"), B.path("M\(cx + 8) 330V10H\(cx + 17)V70H\(cx + 21)V330Z", "#000000", opacity: l ? 0.08 : 0.2),
      B.line(piers, l ? "#8793A2" : "#1A1A40", width: 0.8, opacity: 0.5), B.path(lit, l ? "#FFFFFF" : "#FFD9A0", opacity: l ? 0.5 : 0.8),
      B.path("M\(cx - 15) 12V0Q\(cx - 13) -26 \(cx - 5) -38Q\(cx - 1.4) -46 \(cx) -62Q\(cx + 1.4) -46 \(cx + 5) -38Q\(cx + 13) -26 \(cx + 15) 0V12Z", steel), B.line(arcs, l ? "#FFFFFF" : "#B9B2D6", width: 1, opacity: 0.75),
      B.path(lamps, l ? "#FFF8E8" : "#FFE3B4", opacity: 0.95), B.path("M\(cx + 5) 12Q\(cx + 9) -20 \(cx + 0.4) -56Q\(cx + 1.4) -46 \(cx + 5) -38Q\(cx + 13) -26 \(cx + 15) 0V12Z", "#000000", opacity: l ? 0.1 : 0.22),
    ]
  }

  /// Nóc nhà đỡ biển: mặt sân thượng ở `roof` (mép sau) tới `roof + 6` (mép trước), chân giàn đứng giữa mặt ấy.
  private static let roof = 106.0

  /// The building that carries the billboard. It stands in front of the bridge and the river mist, so its roof, its parapet
  /// and the feet of the steel frame can all be seen.
  ///
  /// Toà nhà gạch đỡ biển quảng cáo (Kiệt 24/12: "biển quảng cáo k giống như đang đứng trên toà nhà"): đứng trước cầu và
  /// sương, rộng hơn biển, có mặt sân thượng, tường chắn mái, gờ mái, bồn nước đứng cạnh biển trên cùng mặt nóc.
  private static func host(_ l: Bool, fog: String) -> [Element] {
    let x = 308.0, w = 78.0, r = x + w, side = 11.0, back = roof, front = roof + 6, cap = front + 5
    let brick = l ? "#B98468" : "#5A3A4E", low = l ? "#C9A08A" : "#4A3554", trim = l ? "#E9DCCB" : "#8A6A78", deck = l ? "#8D857D" : "#2C2338"
    var on = "", off = "", sill = ""
    for row in 0..<13 {
      let y = cap + 11 + Double(row) * 11
      for col in 0..<6 {
        let wx = x + 6 + Double(col) * 10.2
        if CabinRoom.noise(col + 210, row + 40) < 0.36 { on += "M\(wx) \(y)h5.4v6.6h-5.4Z" } else { off += "M\(wx) \(y)h5.4v6.6h-5.4Z" }
        sill += "M\(wx - 0.6) \(y + 7.2)h6.6"
      }
    }
    return [
      Element("Defs", kids: [B.linear("hostFace", [(0, brick), (0.6, low), (1, fog)])]),
      // mặt sân thượng nhìn chếch từ trên xuống
      B.path("M\(x + 3) \(back)H\(r - 3)L\(r) \(front)H\(x)Z", deck), B.line("M\(x + 3) \(back)H\(r - 3)", l ? "#C9BFB4" : "#6A5468", width: 1.2),
      B.path("M\(x) \(front)H\(r)V330H\(x)Z", "url(#hostFace)"), B.path("M\(r - side) \(front)H\(r)V330H\(r - side)Z", "#000000", opacity: l ? 0.14 : 0.26),
      B.path(off, l ? "#5E5A66" : "#1C1632", opacity: l ? 0.55 : 0.8), B.path(on, l ? "#FBF3E4" : "#FFD08A", opacity: l ? 0.75 : 0.92), B.line(sill, trim, width: 0.8, opacity: 0.5),
      // gờ mái nhô ra, bóng của nó đổ xuống tường
      B.rect(x, cap, w, 3.4, "#000000", opacity: 0.22), B.rect(x - 2, front - 0.4, w + 4, 3, trim), B.rect(x - 1, front + 2.6, w + 2, 2.4, trim, opacity: 0.7),
    ] + tank(r - 10, back + 4.2, 0.86, l ? "#94694A" : "#6A4650", l ? "#5E4636" : "#241A34")
  }

  /// Khung áp phích trên nóc nhà bên phải.
  static let poster = (x: 321.0, y: 44.0, w: 43.0, h: 54.0)

  /// Biển quảng cáo dựng trên giàn thép ở nóc nhà, đèn rọi từ dưới lên. App vẽ các tấm động đè lên trong khung (`RoofSign`).
  private static func billboard(_ o: StudioScene.Options) -> [Element] {
    let p = poster, l = o.light, iron = l ? "#4C5361" : "#12142C", b = p.y + p.h
    var out: [Element] = [Element("Defs", kids: [B.glow("posterGlow", "#FFD6A0", l ? 0 : 0.34)]), B.ellipse(p.x + p.w / 2, p.y + p.h / 2, 48, 52, "url(#posterGlow)")]
    // hai hàng chân: hàng trước đứng gần mép trước của mặt nóc, hàng sau chống chéo ở mép sau
    let near = roof + 4.6, far = roof + 1, feet = [5.0, 16, 27, 38]
    let front = feet.map { "M\(p.x + $0) \(b)V\(near)" }.joined(), brace = feet.map { "M\(p.x + $0) \(b)L\(p.x + $0 + 4) \(far)" }.joined()
    let plates = feet.map { "M\(p.x + $0 - 2) \(near)h4" }.joined()
    out += [
      B.ellipse(p.x + p.w / 2 + 2, near + 0.4, 25, 1.5, "#000000", opacity: 0.3),
      B.line(brace, iron, width: 0.9, opacity: 0.8), B.line(front, iron, width: 1.6), B.line(plates, iron, width: 1.6),
      B.rect(p.x - 2, p.y - 2, p.w + 4, p.h + 4, iron, r: 0.8), B.rect(p.x - 4, b + 3, p.w + 8, 1.6, iron),
    ]
    out += art(light: l)
    for x in [p.x + 8, p.x + 22, p.x + 36] { out += [B.line("M\(x) \(b + 3)L\(x) \(b + 7)", iron, width: 1), B.rect(x - 2.4, b + 0.6, 4.8, 2.2, l ? "#D9DDE4" : "#FFE9C8", r: 1)] }
    return out
  }

  /// Logo ASCND in trên áp phích, gốc toạ độ ở giữa logo.
  static let mark = Element("G", matrix: [0.25, 0, 0, 0.25, 0, 0], kids: [Element("Path", ["d": .string(RoomLook.logo), "fill": .string("#F1E6D3"), "fillRule": .string("evenodd")])])

  /// Tấm áp phích trong ảnh tĩnh (thẻ cửa hàng, ảnh chia sẻ): logo trên nền kem.
  private static func art(light l: Bool) -> [Element] {
    let p = poster, cx = p.x + p.w / 2, b = p.y + p.h
    return [
      B.rect(p.x, p.y, p.w, p.h, "#F1E6D3"), B.ellipse(cx, p.y + 23, 15.5, 15.5, "#E2673A"), Element("G", matrix: [1, 0, 0, 1, cx, p.y + 23.4], kids: [mark]),
      B.rect(p.x + 7, b - 9, 29, 1.8, "#23304A"), B.rect(p.x + 7, b - 5.8, 15, 1.8, "#E2673A"), B.rect(p.x, p.y, p.w, p.h, l ? "#FFFFFF" : "#0B1030", opacity: l ? 0.05 : 0.1),
    ]
  }

  /// Cầu treo bắc qua sông: trụ đá có hai vòm nhọn, dây võng mắc bóng đèn, tàu và xe chạy trên mặt cầu.
  private static func bridge(left: Double, right: Double, _ l: Bool) -> [Element] {
    let stone = l ? "#B7A690" : "#3A2E48", steel = l ? "#6E7683" : "#1A1834", bulb = l ? "#FFFFFF" : "#FFE2B0", span = 330.0, top = 92.0
    let first = 88 - span * ((88 - left) / span).rounded(.up)
    var cable = "", drop = "", beads = "", towers: [Element] = []
    for t in stride(from: first, to: right + span, by: span) {
      cable += "M\(t) \(top + 2)Q\(t + span / 2) \(track * 2 - top - 8) \(t + span) \(top + 2)"
      for i in 1..<30 {
        let u = Double(i) / 30, x = t + span * u, y = top + 2 + 4 * (track - 5 - top) * u * (1 - u)
        drop += "M\(x) \(y)V\(track)"
        if i % 2 == 0 { beads += "M\(x - 0.9) \(y)a0.9 0.9 0 1 0 1.8 0a0.9 0.9 0 1 0 -1.8 0Z" }
      }
      towers += [
        Element("Path", ["d": .string("M\(t - 12) 330V\(top + 3)H\(t - 13.4)V\(top)H\(t + 13.4)V\(top + 3)H\(t + 12)V330ZM\(t - 8) \(track)V\(top + 22)Q\(t - 7.4) \(top + 14) \(t - 4.8) \(top + 11)Q\(t - 2.2) \(top + 14) \(t - 1.6) \(top + 22)V\(track)ZM\(t + 1.6) \(track)V\(top + 22)Q\(t + 2.2) \(top + 14) \(t + 4.8) \(top + 11)Q\(t + 7.4) \(top + 14) \(t + 8) \(top + 22)V\(track)Z"), "fill": .string(stone), "fillRule": .string("evenodd")]),
        B.rect(t - 13.4, top, 26.8, 1.2, "#FFFFFF", opacity: l ? 0.5 : 0.2),
      ]
    }
    var truss = "M\(left) \(track + 8)H\(right)"
    for x in stride(from: left, to: right, by: 10) { truss += "M\(x) \(track + 8)L\(x + 5) \(track + 2)L\(x + 10) \(track + 8)" }
    return towers + [
      B.line(drop, steel, width: 0.6, opacity: l ? 0.55 : 0.7), B.line(cable, steel, width: 1.8), B.path(beads, bulb, opacity: 0.95),
      B.rect(left, track, right - left, 2.4, steel), B.line(truss, steel, width: 1),
    ]
  }

  /// Sàn đá còn ướt: đèn phố soi xuống thành vệt dài.
  static func wet(_ o: StudioScene.Options, left: Double, wide: Double) -> [Element] {
    let l = o.light, k = hue(o)
    var defs: [Element] = [], out: [Element] = []
    for (i, colour) in [l ? "#FFFFFF" : k.cyan, l ? "#FFF1DE" : k.pink, l ? "#FFFFFF" : k.amber, l ? "#FFFFFF" : "#8E86C4"].enumerated() { defs.append(B.glow("roofWet\(i)", colour, l ? 0.5 : 0.3)) }
    // (x ở chân tường, màu, nửa rộng, tâm, nửa cao)
    let marks: [(Double, Int, Double, Double, Double)] = [(318, 0, 17, 540, 200), (354, 1, 24, 520, 170), (199, 2, 15, 600, 180), (266, 3, 34, 570, 170), (120, 0, 14, 610, 170), (40, 1, 26, 530, 190), (78, 2, 12, 640, 130), (232, 1, 12, 650, 120)]
    for (x, tone, rx, y, ry) in marks { out.append(B.ellipse(195 + (x - 195) * 1.12, y, rx, ry, "url(#roofWet\(tone))")) }
    return [Element("Defs", kids: defs)] + out
  }

  static func wall(_ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [Element] {
    let left = -60 - reach, right = 450 + reach, wide = right - left, l = o.light
    var out: [Element] = []
    // mái kính: tấm kính hơi ám màu, thanh đỡ chạy về phía người xem
    out.append(B.rect(left, -340, wide, 154, l ? "#DCEBF5" : "#1B2146", opacity: l ? 0.35 : 0.42))
    var ribs = "", shine = ""
    for i in -8...8 { let x = 195 + Double(i) * 62, far = 195 + (x - 195) * 1.75; ribs += "M\(x) -186L\(far) -340"; shine += "M\(x + 16) -186L\(195 + (x + 16 - 195) * 1.75) -340" }
    out += [B.line(shine, "#FFFFFF", width: 5, opacity: l ? 0.16 : 0.04), B.line(ribs, c.frame, width: 4), B.line("M\(left) -250H\(right)", c.frame, width: 3)]
    // khung thép mảnh đỡ bảng logo và khung mốc: phố mở ra cả hai bên
    out += [B.rect(6, -186, 5, 424, c.frame), B.rect(6.6, -186, 1, 424, "#FFFFFF", opacity: 0.24), B.rect(6, 60, 174, 4, c.frame), B.rect(6, 60, 174, 1, "#FFFFFF", opacity: l ? 0.4 : 0.24)]
    // lan can kính
    out += [B.rect(left, rail, wide, parapet - rail, l ? "#EAF6FB" : "#7FA8D8", opacity: l ? 0.34 : 0.13)]
    var glint = ""
    for x in stride(from: left + 30, to: right, by: 96) { glint += "M\(x) 298L\(x + 34) 238H\(x + 48)L\(x + 14) 298Z" }
    out += [B.path(glint, "#FFFFFF", opacity: l ? 0.3 : 0.06)]
    // cột, xà, thanh đỡ bảng số
    func post(_ x: Double, _ w: Double) {
      out.append(contentsOf: [B.rect(x, -186, w, 550, c.frame), B.rect(x + 1, -186, 1.3, 550, "#FFFFFF", opacity: l ? 0.4 : 0.22), B.rect(x + w - 2.4, -186, 2.4, 550, "#000000", opacity: 0.2)])
    }
    for x in stride(from: 178.0 - 204 * ((178 - left) / 204).rounded(.down), to: right, by: 204) { post(x, 8) }
    out += [B.rect(182, 172, 204, 5, c.frame), B.rect(182, 172, 204, 1, "#FFFFFF", opacity: l ? 0.4 : 0.2)]
    out += [
      B.rect(left, rail - 4, wide, 5.5, c.frame), B.rect(left, rail - 4, wide, 1.2, "#FFFFFF", opacity: l ? 0.5 : 0.3),
      B.rect(left, -190, wide, 18, c.frame), B.rect(left, -190, wide, 1.4, "#FFFFFF", opacity: l ? 0.4 : 0.2), B.rect(left, -174, wide, 2.4, c.led, opacity: l ? 0.7 : 0.9),
      // tường chắn bê tông, một dải sáng dưới gờ
      B.rect(left, parapet, wide, 62, c.panel), B.rect(left, parapet - 3, wide, 7, c.rail), B.rect(left, parapet - 3, wide, 1.4, "#FFFFFF", opacity: l ? 0.6 : 0.2),
      B.rect(left, 304, wide, 6, c.led, opacity: l ? 0.12 : 0.16), B.rect(left, 304, wide, 1.5, c.led, opacity: l ? 0.55 : 0.85),
    ]
    var joints = ""
    for x in stride(from: left + 16, to: right, by: 82) { joints += "M\(x) 306V360" }
    out.append(B.line(joints, "#000000", width: 1.2, opacity: l ? 0.18 : 0.36))
    return out + StudioTall.sign(o, c)
  }

  // MARK: - Đồ tặng kèm

  /// Thanh đèn LED treo hai cáp chụm về trục treo của phòng.
  static func lamp(_ o: StudioScene.Options, _ c: RoomLook.Theme) -> [Element] {
    var out: [Element] = [Element("Defs", kids: [B.glow("tallHalo", c.glow, 0.5)])]
    if o.lamp { out.append(B.ellipse(195, -58, 130, 70, "url(#tallHalo)")) }
    out += [
      B.line("M195 -360V-128", c.frame, width: 2.2), B.line("M195 -128L144 -74M195 -128L246 -74", c.frame, width: 1.4), B.rect(190, -131, 10, 6, c.frame, r: 2),
      B.rect(131, -75, 128, 13, "#1D2136", r: 4), B.rect(133, -74, 124, 1.6, "#FFFFFF", r: 0.8, opacity: 0.3), B.rect(135, -65, 120, 6, o.lamp ? c.cone : "#B9C0D0", r: 3),
    ]
    if o.lamp { out += [B.rect(131, -67, 128, 12, c.cone, r: 6, opacity: 0.3), B.rect(139, -64, 112, 2.6, "#FFFFFF", r: 1.3)] }
    return out
  }

  /// Giá thép ngoài trời, ba tầng đúng mặt đỡ của kệ gốc; đĩa tạ dựng ở đáy.
  static func shelf(_ o: StudioScene.Options) -> [Element] {
    let l = o.light, steel = l ? "#59607A" : "#2A2F47", edge = l ? "#A3ABC2" : "#6B7497", dark = l ? "#363B50" : "#141728", glow = l ? "#FFFFFF" : "#FFD9A6", hot = "#F2763A"
    var out: [Element] = [B.ellipse(72, 394, 66, 6, "#000000", opacity: l ? 0.16 : 0.36)]
    // đĩa tạ dựng nghiêng, mỗi đĩa một viền
    for (i, q) in [(108.0, 17.5), (90, 17.5), (72, 17.5), (54, 14), (38, 14)].enumerated() {
      let y = 391 - q.1
      out += [B.ellipse(q.0 + 3, y, q.1 * 0.62, q.1, dark), B.ellipse(q.0, y, q.1 * 0.62, q.1, steel), StudioTall.ring(q.0, y, q.1 * 0.5, q.1 * 0.8, [hot, glow, edge, hot, edge][i], 1.6, 0.85), B.ellipse(q.0, y, q.1 * 0.18, q.1 * 0.3, dark)]
    }
    for x in [14.0, 124] {
      out += [B.rect(x, 236, 7, 157, dark, r: 1), B.rect(x, 236, 4.6, 157, steel, r: 1), B.rect(x + 0.6, 238, 1, 153, edge, opacity: 0.8), B.rect(x - 3, 390, 13, 3.4, dark, r: 1)]
      for y in stride(from: 262.0, to: 384, by: 8.4) { out.append(B.ellipse(x + 2.6, y, 1, 1.2, dark)) }
    }
    for y in [250.0, 300, 350] {
      out += [B.rect(12, y, 122, 6.5, dark, r: 1.2), B.rect(12, y, 122, 4.4, steel, r: 1.2), B.rect(13, y, 120, 1.1, edge, r: 0.5), B.rect(22, y + 6.6, 102, 5, glow, r: 2.5, opacity: l ? 0.14 : 0.2), B.rect(22, y + 6.6, 102, 1.5, glow, r: 0.7, opacity: l ? 0.7 : 0.95)]
    }
    // tầng trên: loa nhỏ ở góc trái, chừa chỗ hai cúp
    out += [B.rect(27, 226, 26, 24, dark, r: 4), B.rect(28, 227, 24, 1.4, edge, r: 0.7, opacity: 0.7), StudioTall.ring(40, 240, 6.6, 6.6, edge, 1.4, 0.9), B.ellipse(40, 240, 3, 3, steel), B.ellipse(40, 230.6, 1.7, 1.7, edge), B.ellipse(49, 230.4, 0.9, 0.9, glow)]
    // tầng giữa: tạ lục giác
    for x in [38.0, 72, 106] {
      out.append(B.rect(x - 7, 290.6, 14, 3.6, edge, r: 1.4))
      for s in [-1.0, 1] { out += [B.path("M\(x + s * 11 - 5) 288L\(x + s * 11 - 3) 284H\(x + s * 11 + 3)L\(x + s * 11 + 5) 288V296L\(x + s * 11 + 3) 300H\(x + s * 11 - 3)L\(x + s * 11 - 5) 296Z", dark), B.rect(x + s * 11 - 3.4, 288, 1.4, 8, edge, opacity: 0.6)] }
    }
    // tầng dưới: ấm tạ, chỗ cúp, ấm tạ nhỏ, bình nước
    for (x, k, tone) in [(36.0, 1.0, hot), (92, 0.82, glow)] {
      out += [StudioTall.ring(x, 350 - 21 * k, 6.4 * k, 6.4 * k, dark, 3.2 * k, 1), B.path("M\(x) \(350 - 20 * k)C\(x + 10 * k) \(350 - 20 * k) \(x + 12.5 * k) \(350 - 13 * k) \(x + 11.5 * k) \(350 - 7 * k)Q\(x + 10.5 * k) 350 \(x + 5 * k) 350H\(x - 5 * k)Q\(x - 10.5 * k) 350 \(x - 11.5 * k) \(350 - 7 * k)C\(x - 12.5 * k) \(350 - 13 * k) \(x - 10 * k) \(350 - 20 * k) \(x) \(350 - 20 * k)Z", dark), B.rect(x - 9 * k, 350 - 9 * k, 18 * k, 2.4, tone, r: 1), B.ellipse(x - 4 * k, 350 - 14 * k, 2 * k, 2.8 * k, edge, opacity: 0.4)]
    }
    out += [B.rect(109, 328, 10, 22, l ? "#D7EDF3" : "#3F6E86", r: 3, opacity: 0.95), B.rect(110.5, 324, 7, 5, dark, r: 1.4), B.rect(109, 338, 10, 12, glow, r: 3, opacity: 0.4), B.rect(110.4, 330, 1.4, 17, "#FFFFFF", r: 0.7, opacity: 0.5)]
    return out
  }

  /// Bồn cỏ lau: lá cong nghiêng cả khóm khi bị chạm.
  static func plant(_ o: StudioScene.Options, sway: Double) -> [Element] {
    let l = o.light, tones = l ? ["#5E9A78", "#83B892", "#3F7A5B"] : ["#3E7360", "#5E9A82", "#27503F"], plume = l ? "#EADFC9" : "#B9A9C0"
    var out: [Element] = [], blades = ["", "", ""], heads = "", stems = ""
    for i in 0..<27 {
      let u = Double(i) / 26 * 2 - 1, k = CabinRoom.noise(i, 51), h = 58 + 26 * k - 14 * abs(u)
      let lean = u * 30 + (k - 0.5) * 12 + sway * (0.6 + 0.6 * k), x = 316 + u * 13
      let tip = (x: x + lean, y: 382 - h)
      blades[i % 3] += "M\(x - 1.3) 384Q\(x + lean * 0.15) \(382 - h * 0.7) \(tip.x) \(tip.y)Q\(x + lean * 0.15 + 2.6) \(382 - h * 0.66) \(x + 1.3) 384Z"
      if i % 5 == 2 {
        let top = (x: x + lean * 0.7, y: 372 - h)
        stems += "M\(x) 384Q\(x + lean * 0.12) \(382 - h * 0.6) \(top.x) \(top.y)"
        heads += "M\(top.x) \(top.y + 2)q\(lean * 0.05 + 0.6) -9 \(lean * 0.16) -17"
      }
    }
    out.append(B.line(stems, tones[1], width: 1))
    for i in [2, 0, 1] { out.append(B.path(blades[i], tones[i])) }
    out.append(B.line(heads, plume, width: 3.2, opacity: 0.9))
    return out + [
      B.rect(292, 379, 48, 23, l ? "#7B8398" : "#2B3049", r: 2), B.rect(292, 379, 48, 3, l ? "#B9C0D0" : "#626B8C", r: 1.4), B.rect(334, 382, 6, 20, "#000000", opacity: 0.18),
      B.rect(296, 397.5, 40, 1.4, l ? "#4CC9DB" : "#6BE4F2", r: 0.7, opacity: 0.85),
    ]
  }

  static func ball(_ o: StudioScene.Options) -> [Element] {
    let l = o.light
    return [
      Element("Defs", kids: [Element("RadialGradient", ["id": .string("roofBall"), "cx": .number(0.36), "cy": .number(0.3), "r": .number(0.8)], kids: [(0.0, l ? "#F4F7FB" : "#8E98B8"), (0.6, l ? "#BCC5D6" : "#525B7C"), (1, l ? "#8590A8" : "#282E48")].map { Element("Stop", ["offset": .number($0.0), "stopColor": .string($0.1)]) })]),
      B.ellipse(358, 402, 26, 4.5, "#000000", opacity: l ? 0.18 : 0.38), B.ellipse(358, 377, 25, 25, "url(#roofBall)"),
      B.line("M334.4 369Q358 379 381.6 369M333 378Q358 389 383 378M335.6 388Q358 397 380.4 388", l ? "#7F8BA6" : "#1E2338", width: 1, opacity: 0.5), B.ellipse(349, 366, 6, 4, "#FFFFFF", opacity: 0.2),
    ]
  }

  static let night = RoomLook.Theme(
    wall: ("#23284A", "#1A1D38"), slat: "#2C3252", gap: "#12152A", led: "#FFD9A6", panel: "#30344E", rail: "#4B5170",
    frame: "#1A1E34", sill: "#4B5170", sky: [(0, "#070B24"), (0.34, "#161C4C"), (0.56, "#38306A"), (0.76, "#84507E"), (0.9, "#CF7B74"), (1, "#F2AE7C")], moon: "#FFD9F2", far: "#3F3A70", city: "#16223F", lit: "#7FE0EE", stars: true,
    floor: ("#34385A", "#14172E"), plank: "#10121E", rug: "#2F5A48", trim: "#D5E6DC", shade: ("#3A3F5C", "#1A1E34"), cone: "#E8F1FF", glow: "#7C93E8",
    beam: "#9DBBE8", beamAlpha: 0, plate: "#141322", neon: "#FF9A52", rim: "#6BE4F2", props: RoomLook.night.props)

  static let day = RoomLook.Theme(
    wall: ("#DDE6EF", "#C9D3DF"), slat: "#C3CCDA", gap: "#8E9AAF", led: "#FFFFFF", panel: "#D3D7E0", rail: "#EEF1F6",
    frame: "#59617A", sill: "#A9B1C2", sky: [(0, "#3F96E6"), (0.45, "#86C6F4"), (0.76, "#CFE9F6"), (0.92, "#FFE6CC"), (1, "#FFD9B8")], moon: "#FFF8E2", far: "#B4CBE0", city: "#9DB8D8", lit: "#F4FAFF", stars: false,
    floor: ("#D3D6DF", "#AEB2C0"), plank: "#7C8194", rug: "#5F9A78", trim: "#FFFFFF", shade: ("#77716F", "#3B3837"), cone: "#F2F8FF", glow: "#DCEBFF",
    beam: "#FFF3C8", beamAlpha: 0.06, plate: "#2B2E44", neon: "#FF9A52", rim: "#3FC2D6", props: RoomLook.day.props)
}
