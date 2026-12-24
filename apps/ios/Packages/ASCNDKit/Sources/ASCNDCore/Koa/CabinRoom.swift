import Foundation

/// The lakeside cabin: a timber porch open to the same mountain and lake as the bedroom, with a stone hearth burning.
///
/// Nhà gỗ bên hồ (Kiệt 24/12/2026). Bản đầu giữ bố cục tường + cửa sổ của phòng thành phố nên "không khác gì phòng cũ nhưng
/// được thay tường"; giờ là hiên mở: rừng thông bên trái, núi và hồ bên phải, lò sưởi đá thay kệ. Chỗ treo bảng logo,
/// bảng số, mặt đỡ cúp và bục giữ nguyên nên cảnh hỏng / sửa đồ và đường đi của Koa dùng chung.
public enum CabinRoom {
  typealias Element = KoaRender.Element
  typealias B = KoaBedroom

  /// Thu cảnh núi của phòng ngủ: bờ xa ở y 100, đỉnh núi giữa khoảng trống bên phải.
  static let zoom = 0.8, shore = 100.0, summit = 285.0
  /// Chân hiên: hết phần nhìn ra ngoài.
  static let foot = 352.0
  static let sun = (x: 214.0, y: -16.0)

  /// Số giả ngẫu nhiên cố định 0…1.
  static func noise(_ i: Int, _ j: Int = 0) -> Double {
    let v = sin(Double(i) * 127.1 + Double(j) * 311.7) * 43758.5453
    return v - v.rounded(.down)
  }

  static func sky(_ o: StudioScene.Options, reach: Double) -> [Element] {
    let left = -60 - reach, right = 450 + reach
    var out: [Element] = [
      Element("Defs", kids: [KoaVista.skyGradient(light: o.light), B.glow("cabinMoon", o.light ? "#FFF3CF" : "#F2E3B3", o.light ? 0.95 : 0.45)]),
      B.rect(left, -240, right - left, 350, "url(#vistaSky)"),
    ]
    if !o.light {
      for i in 0..<Int(80 * (right - left) / 510) {
        let r = 0.4 + 0.8 * pow(noise(i, 3), 3)
        out.append(B.ellipse(left + noise(i, 1) * (right - left), -190 + pow(noise(i, 2), 1.3) * 250, r, r, "#FFFFFF", opacity: 0.4 + 0.5 * noise(i, 4)))
      }
    }
    let r = 15.0
    out.append(B.ellipse(sun.x, sun.y, r * 4, r * 4, "url(#cabinMoon)"))
    out.append(o.light ? B.ellipse(sun.x, sun.y, r, r, "#FFF8E2") : B.path(StudioScene.moonPath(cx: sun.x, cy: sun.y, r: r, phase: o.moon), "#F6EACB"))
    return out
  }

  /// Thông năm tầng, tán rủ.
  private static func pine(_ x: Double, _ y: Double, _ h: Double, _ wide: Double) -> String {
    var d = "M\(x - h * 0.012) \(y)H\(x + h * 0.012)V\(y - h * 0.2)H\(x - h * 0.012)Z"
    for (a, b, k) in [(1.0, 0.72, 0.36), (0.86, 0.55, 0.56), (0.7, 0.38, 0.74), (0.54, 0.22, 0.88), (0.38, 0.06, 1.0)] {
      let w = h * wide * k, foot = y - h * b
      d += "M\(x) \(y - h * a)Q\(x + w * 0.3) \(foot - h * 0.1) \(x + w) \(foot)Q\(x + w * 0.5) \(foot - h * 0.012) \(x) \(foot + h * 0.024)Q\(x - w * 0.5) \(foot - h * 0.012) \(x - w) \(foot)Q\(x - w * 0.3) \(foot - h * 0.1) \(x) \(y - h * a)Z"
    }
    return d
  }

  /// Núi bên kia hồ, mặt hồ rộng, cầu gỗ và xuồng, rừng thông bờ gần bên trái.
  static func view(_ o: StudioScene.Options, reach: Double) -> [Element] {
    let left = -60 - reach, right = 450 + reach, wide = right - left, l = o.light
    func back(_ x: Double) -> Double { (x - summit) / zoom + KoaVista.summit.x }
    var out: [Element] = [
      Element("Defs", kids: KoaVista.gradients(light: l) + [
        B.linear("cabinLake", l ? [(0, "#A9D6E6"), (0.3, "#6FB3CF"), (1, "#2F7D9C")] : [(0, "#5C67A8"), (0.3, "#303D7C"), (1, "#121A44")]),
        StudioTall.fade("cabinMist", l ? "#FFF6E6" : "#8F86C4", l ? 0.5 : 0.34, 0), B.glow("cabinLantern2", "#FFC36B", 0.75),
      ]),
      Element("G", matrix: [zoom, 0, 0, zoom, summit - KoaVista.summit.x * zoom, shore - 238 * zoom], kids: KoaVista.mountains(light: l, left: back(left), right: back(right))),
      B.rect(left, shore, wide, foot - shore, "url(#cabinLake)"),
    ]
    // núi và trăng soi xuống hồ
    out += [
      B.path("M176 \(shore)L236 142L268 170L\(summit) 196L306 168L340 140L392 \(shore)Z", l ? "#4E7FA6" : "#1E2A5E", opacity: 0.42),
      B.path("M262 166L\(summit) 196L300 172L292 176L286 170L276 178L270 168Z", "#FFFFFF", opacity: l ? 0.4 : 0.2),
      B.rect(left, shore, wide, 34, "url(#cabinMist)"),
    ]
    // hàng cây bờ xa: thông xanh xen thông rụng lá vàng mùa thu
    var green = "", gold = ""
    for (i, x) in stride(from: left, to: right, by: 7.5).enumerated() where !(200...262).contains(x) {
      let d = pine(x + 3 * noise(i, 71), shore + 3 * noise(i, 72), 13 + 13 * noise(i, 73), 0.24)
      if noise(i, 74) > 0.72 { gold += d } else { green += d }
    }
    out += [B.path(green, l ? "#3F7A66" : "#141C48"), B.path(gold, l ? "#E0A33E" : "#2A2A58"), B.rect(left, shore + 1.5, wide, 1.6, l ? "#E9F4EE" : "#8E9AD8", opacity: 0.5)]
    // gợn nước: xa ngắn và dày, gần dài và thưa
    var near = "", far = ""
    for i in 0..<Int(54 * wide / 510) {
      let u = pow(noise(i, 81), 1.5), y = shore + 8 + u * 236, w = 8 + 46 * u * (0.5 + noise(i, 82)), x = left + noise(i, 83) * wide
      if u < 0.3 { far += "M\(x) \(y)h\(w)" } else { near += "M\(x) \(y)h\(w)" }
    }
    out += [B.line(far, "#FFFFFF", width: 0.8, opacity: l ? 0.5 : 0.2), B.line(near, "#FFFFFF", width: 1.3, opacity: l ? 0.34 : 0.12)]
    out += dock(l) + (o.boat ? canoe(l) : []) + forest(o, left: left, right: right)
    return out
  }

  /// Cầu gỗ chạy ra hồ, hai đèn bão ở đầu cầu.
  private static func dock(_ l: Bool) -> [Element] {
    let top = l ? "#B98A5C" : "#4A3546", side = l ? "#7A5434" : "#271C2E", post = l ? "#6A4629" : "#1F1626"
    func edge(_ v: Double) -> (a: Double, b: Double, y: Double) { (320 - 58 * v, 336 + 40 * v, 128 + 224 * v) }
    var gaps = "", posts = ""
    for i in 1..<17 { let e = edge(pow(Double(i) / 17, 2)); gaps += "M\(e.a) \(e.y)H\(e.b)" }
    for v in [0.0, 0.05, 0.16, 0.36] {
      let e = edge(v), h = 9 + 26 * v, w = 2 + 5 * v
      posts += "M\(e.a - w) \(e.y - h * 0.5)h\(w)v\(h * 1.5)h-\(w)ZM\(e.b) \(e.y - h * 0.5)h\(w)v\(h * 1.5)h-\(w)Z"
    }
    var out: [Element] = [
      B.path("M318 131H338L382 356H258Z", "#000000", opacity: l ? 0.16 : 0.3), B.path("M320 128H336L376 352H262Z", top), B.line(gaps, side, width: 1, opacity: 0.6),
      B.line("M320 128L262 352M336 128L376 352", side, width: 2), B.path(posts, post),
    ]
    for x in [318.6, 337.4] {
      if !l { out += [B.ellipse(x, 117, 15, 15, "url(#cabinLantern2)"), B.rect(x - 1.6, 136, 3.2, 26, "#FFC36B", r: 1.6, opacity: 0.35)] }
      out += [B.rect(x - 0.8, 118, 1.6, 8, post), B.rect(x - 2.2, 113, 4.4, 6, l ? "#FFF3D6" : "#FFD48A", r: 1.2), B.rect(x - 2.6, 111.6, 5.2, 1.8, post, r: 0.6)]
    }
    return out
  }

  /// Where the canoe floats at one moment.
  ///
  /// Chỗ của xuồng: phép dời của thân, mũi xuồng, cọc buộc và độ chùng của dây, giữa thân và độ nhô.
  public struct Ride: Sendable {
    public let matrix: [Double]
    public let bow: (x: Double, y: Double), post: (x: Double, y: Double)
    public let sag: Double, middle: Double, lift: Double
  }

  /// Xuồng buộc vào cầu: chạy qua lại, nhấp nhô, nghiêng nhẹ; dây chùng khi gần cầu, căng dần khi trôi xa.
  static func ride(_ t: Double) -> Ride {
    let dx = -17 + 15 * sin(t * 0.3) + 3 * sin(t * 0.71), dy = 1.1 * sin(t * 1.15), a = 0.028 * sin(t * 0.9 + 0.6)
    let px = 263.0, py = 152.0, bow = (x: 292.6 + dx, y: 141.6 + dy + 30 * a), post = (x: 316.0, y: 138.0)
    return Ride(
      matrix: [cos(a), sin(a), -sin(a), cos(a), px + dx - px * cos(a) + py * sin(a), py + dy - px * sin(a) - py * cos(a)],
      bow: bow, post: post, sag: max(2, 13 - (post.x - bow.x) * 0.2), middle: px + dx, lift: dy)
  }

  /// Thân xuồng, mái chèo nằm gọn trong lòng.
  static func hull(_ l: Bool) -> [Element] {
    let wood = l ? "#C99763" : "#80594A", dark = l ? "#8A5C36" : "#4E352F"
    return [
      // lòng xuồng, hai băng ghế
      B.path("M232 140Q242 144 263 144.4Q284 144 294 140Q287 150 263 150.6Q239 150 232 140Z", l ? "#7A3022" : "#451B24"),
      B.path("M246 144.2H250V149.8H246ZM275 144.2H279V149.8H275Z", wood),
      // mái chèo gác trên hai băng ghế: tay nắm, cán, bản chèo
      B.line("M242.5 146.2L268 147", dark, width: 1.5), B.line("M242.4 144.8V147.6", dark, width: 1.6),
      B.path("M267 146.4Q271 144.6 277 145Q281.4 145.6 281.4 147.4Q281 149 276.6 149.2Q271 149.2 267 147.8Z", wood), B.line("M268 147.1L279 147.3", dark, width: 0.6),
      // thân trước che nửa dưới lòng xuồng
      B.path("M232 140Q239 150 263 150.6Q287 150 294 140Q293.6 153 281 157.4H245Q232.4 153 232 140Z", l ? "#D8563C" : "#8E3A3E"),
      B.path("M234.6 148.4Q246 154 263 154Q280 154 291.4 148.4Q288.6 155 281 157.4H245Q237.4 155 234.6 148.4Z", l ? "#B63F2A" : "#6E2A33"),
      B.line("M232 140Q239 150 263 150.6Q287 150 294 140", l ? "#FFD9B0" : "#D89A78", width: 1.3),
    ]
  }

  /// Một khung tĩnh của xuồng, cho ảnh của tiệm và ảnh chia sẻ.
  private static func canoe(_ l: Bool) -> [Element] {
    let r = ride(12)
    return [
      B.ellipse(r.middle, 160, 30, 6, "#000000", opacity: l ? 0.14 : 0.3), Element("G", matrix: r.matrix, kids: hull(l)),
      B.line("M\(r.bow.x) \(r.bow.y)Q\((r.bow.x + r.post.x) / 2) \((r.bow.y + r.post.y) / 2 + r.sag) \(r.post.x) \(r.post.y)", l ? "#EAD9BC" : "#A89484", width: 1),
    ]
  }

  /// Rừng thông bờ gần: ba lớp đậm dần, nắng xiên qua kẽ cây ban ngày.
  private static func forest(_ o: StudioScene.Options, left: Double, right: Double) -> [Element] {
    let l = o.light
    var out: [Element] = [B.path("M\(left) 172Q90 168 146 184Q196 200 214 236Q224 280 246 \(foot)H\(left)Z", l ? "#6E9A62" : "#141D3E"), B.path("M\(left) 214Q90 206 150 232Q184 262 200 \(foot)H\(left)Z", l ? "#4F7F52" : "#0F1631")]
    var rows = ["", "", ""], gold = "", trim = ""
    func grove(_ from: Double, _ to: Double, _ seed: Int) {
      for (k, gap, y, h) in [(0, 17.0, 186.0, 150.0), (1, 27.0, 212.0, 128.0), (2, 41.0, 254.0, 126.0)] {
        for (i, x) in stride(from: from, to: to, by: gap).enumerated() {
          let n = noise(i + seed, 90 + k), tall = h * (0.72 + 0.4 * n), px = x + 9 * n, py = y + 10 * n, d = pine(px, py, tall, 0.19)
          // mặt cây phía hồ bắt sáng, để từng cây tách khỏi nhau
          if k > 0 { for (b, w) in [(0.72, 0.36), (0.55, 0.56), (0.38, 0.74), (0.22, 0.88)] { trim += "M\(px + 1) \(py - tall * (b + 0.12))Q\(px + tall * 0.19 * w * 0.4) \(py - tall * (b + 0.08)) \(px + tall * 0.19 * w * 0.92) \(py - tall * b - 0.6)" } }
          if k == 1, noise(i + seed, 95) > 0.6 { gold += d } else { rows[k] += d }
        }
      }
    }
    grove(left, 168, 0)
    if right > 470 { grove(430, right, 50) }
    out += [
      B.path(rows[0], l ? "#8DB9A0" : "#2C3A6E", opacity: 0.95), B.path(gold, l ? "#D99A3A" : "#2B2A52"), B.path(rows[1], l ? "#4E8A68" : "#1B2752"),
    ]
    if l { out.append(B.path("M\(sun.x) \(sun.y)L-40 214L14 262ZM\(sun.x) \(sun.y)L62 300L98 318ZM\(sun.x) \(sun.y)L140 330L160 334Z", "#FFF4CF", opacity: 0.2)) }
    out += [B.path(rows[2], l ? "#2F6A4E" : "#0E1636"), B.line(trim, l ? "#D9EFC0" : "#8C9BE0", width: 1, opacity: l ? 0.34 : 0.26)]
    return out
  }

  /// Hiên gỗ: mái ván, xà trước có dây đèn, cột tròn có thanh chống xiên, lan can đan chéo.
  static func wall(_ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [Element] {
    let left = -60 - reach, right = 450 + reach, wide = right - left, l = o.light, eave = -130.0
    var out: [Element] = [
      Element("Defs", kids: [
        B.linear("tallWall", [(0, c.wall.1), (1, c.wall.0)]), StudioTall.fade("tallSlatShade", "#000000", l ? 0.24 : 0.5, 0),
        B.linear("cabinPost", [(0, l ? "#8A5E3A" : "#3A2417"), (0.34, l ? "#D3A271" : "#8A5E3E"), (1, l ? "#7E5433" : "#2E1C12")], horizontal: true),
        B.glow("cabinBead", "#FFC877", l ? 0.35 : 0.8),
      ]),
      B.rect(left, -340, wide, 340 + eave, "url(#tallWall)"),
    ]
    // ván mái chạy về phía người xem
    var seams = "", lit = ""
    for i in stride(from: left - 200, to: right + 200, by: 30) { let far = 195 + (i - 195) * 1.7; seams += "M\(i) \(eave)L\(far) -340"; lit += "M\(i + 2) \(eave)L\(far + 3) -340" }
    out += [B.line(seams, "#000000", width: 1.6, opacity: l ? 0.24 : 0.46), B.line(lit, "#FFFFFF", width: 0.9, opacity: l ? 0.34 : 0.1)]
    // lan can: tay vịn, thanh dưới, đan chéo
    let cap = 238.0, low = 330.0
    var cross = ""
    for x in stride(from: 191.0 - 60 * ((191 - left) / 60).rounded(.up), to: right, by: 60) { cross += "M\(x) \(cap + 6)L\(x + 60) \(low)M\(x + 60) \(cap + 6)L\(x) \(low)" }
    out += [
      B.line(cross, "#000000", width: 6, opacity: l ? 0.12 : 0.24), B.line(cross, l ? "#A8774A" : "#5E3F2A", width: 4.4), B.line(cross, "#FFFFFF", width: 0.8, opacity: l ? 0.3 : 0.12),
      B.rect(left, low, wide, 7, c.rail), B.rect(left, low, wide, 1.4, "#FFFFFF", opacity: l ? 0.4 : 0.16),
      B.rect(left, cap + 8, wide, 5, "#000000", opacity: l ? 0.12 : 0.26), B.rect(left, cap, wide, 9, c.rail, r: 2), B.rect(left, cap, wide, 2, "#FFFFFF", r: 1, opacity: l ? 0.5 : 0.2),
      // mép sàn hiên
      B.rect(left, foot - 4, wide, 16, l ? "#8F6339" : "#3E2818"), B.rect(left, foot - 4, wide, 1.6, "#FFFFFF", opacity: l ? 0.4 : 0.14),
    ]
    // thanh treo bảng số và khung mốc
    for (a, b, y) in [(184.0, 372.0, 166.0), (left, 184.0, 62.0)] {
      out += [B.rect(a, y, b - a, 6, c.rail, r: 2), B.rect(a, y, b - a, 1.4, "#FFFFFF", r: 0.7, opacity: l ? 0.4 : 0.2), B.rect(a, y + 4.4, b - a, 1.6, "#000000", opacity: 0.2)]
    }
    // cột và thanh chống
    let posts = stride(from: 177.0 - 191 * ((177 - left) / 191).rounded(.down), to: right, by: 191).map { $0 }
    for x in posts {
      for (side, from) in [(-1.0, x + 2), (1.0, x + 12)] {
        let d = "M\(from) -56L\(from + side * 52) \(eave + 8)"
        out += [B.line(d, l ? "#8A5E3A" : "#3A2417", width: 9), B.line(d, l ? "#C29362" : "#7A5538", width: 6), B.line(d, "#FFFFFF", width: 1, opacity: 0.16)]
      }
    }
    for x in posts {
      out += [
        B.rect(x + 3, eave, 15, foot - eave, "#000000", opacity: l ? 0.12 : 0.24), B.rect(x, eave, 14, foot - eave, "url(#cabinPost)"),
        B.line("M\(x + 5) \(eave + 30)V120M\(x + 9) 20V\(foot - 20)", "#000000", width: 0.7, opacity: 0.24), B.rect(x - 2, foot - 14, 18, 12, l ? "#5E5650" : "#2B2624", r: 1.5),
      ]
    }
    // xà trước và dây đèn thả võng
    out += [
      B.rect(left, eave + 14, wide, 9, "#000000", opacity: l ? 0.12 : 0.26), B.rect(left, eave - 6, wide, 21, c.rail), B.rect(left, eave - 6, wide, 2, "#FFFFFF", opacity: l ? 0.44 : 0.18),
      B.rect(left, eave + 10, wide, 5, "#000000", opacity: 0.2), B.line("M\(left) \(eave + 1)H\(right)M\(left) \(eave + 6)H\(right)", "#000000", width: 0.6, opacity: 0.2),
    ]
    var wire = "", beads: [Element] = []
    for x in posts + [posts.last! + 191, posts[0] - 191] {
      let a = x + 7, y = eave + 16
      wire += "M\(a) \(y)Q\(a + 95.5) \(y + 62) \(a + 191) \(y)"
      for i in 1..<9 {
        let u = Double(i) / 9, px = a + 191 * u, py = y + 124 * u * (1 - u)
        // chừa chỗ đèn vòng gỗ
        guard abs(px - 195) > 74 else { continue }
        if o.lamp || l { beads.append(B.ellipse(px, py + 5, 13, 13, "url(#cabinBead)")) }
        beads += [B.rect(px - 1.3, py, 2.6, 3.4, "#2A1D14"), B.ellipse(px, py + 6, 2.7, 3.4, l ? "#FFF6E0" : "#FFE2A8")]
      }
    }
    out.append(B.line(wire, "#2A1D14", width: 1.1, opacity: 0.8))
    out += beads
    // khung gỗ sau biển logo, biển vẫn đúng chỗ
    // treo từ mặt dưới xà bằng hai thanh sắt, không chạy lên mái; nằm giữa hai thanh chống
    let s = StudioTall.sign, iron = l ? "#3B332E" : "#1E1916"
    for x in [66.0, 114] {
      out += [
        B.line("M\(x) \(eave + 14)V\(s.y - 6)", iron, width: 2.4), B.rect(x - 6, eave + 11, 12, 5, iron, r: 1.2),
        StudioTall.ring(x, eave + 19, 2.6, 2.6, iron, 1.6, 1), B.rect(x - 5, s.y - 12, 10, 6, iron, r: 1.2),
      ]
    }
    out += [
      B.rect(s.x - 7, s.y - 2, s.w + 14, s.h + 14, "#000000", r: 8, opacity: l ? 0.2 : 0.4),
      B.rect(s.x - 7, s.y - 7, s.w + 14, s.h + 14, c.sill, r: 6), B.rect(s.x - 7, s.y - 7, s.w + 14, 2, "#FFFFFF", r: 1, opacity: 0.25),
      B.line("M\(s.x - 7) \(s.y + 40)h7M\(s.x + s.w) \(s.y + 70)h7", "#000000", width: 0.8, opacity: 0.3),
    ]
    out += StudioTall.sign(o, c, cables: false)
    return out + StudioTall.dust(o, layer: "wall", skin: StudioScene.skin(o)) + fire(t: 0.6, light: l)
  }

  // MARK: - Lò sưởi

  /// Miệng lò, vẽ ở tầng tường; khối đá của `shelf` chừa đúng lỗ này.
  private static let mouth = "M36 350V300A37 22 0 0 1 110 300V350Z"

  /// Lửa trong lò ở giây `t`: than, củi, ba lớp lưỡi lửa, tàn bay.
  /// Mọi nhịp là bội của một vòng `fireLoop` giây nên vòng sau nối liền vòng trước.
  static let fireLoop = 4.0
  static func fire(t: Double, light: Bool) -> [Element] {
    let w = 2 * Double.pi / fireLoop, flick = 0.82 + 0.1 * sin(t * w * 5) + 0.08 * sin(t * w * 8 + 1)
    var out: [Element] = [
      Element("Defs", kids: [B.glow("hearthGlow", "#FF8A32", 0.85)]),
      B.rect(30, 272, 86, 80, "#1C100B"), B.line("M36 292H110M36 306H110M36 320H110M52 278V292M88 278V292M70 292V306M60 306V320M96 306V320", "#4A2A1A", width: 1, opacity: 0.6),
      B.ellipse(73, 334, 46, 44, "url(#hearthGlow)", opacity: flick),
    ]
    func tongue(_ x: Double, _ w: Double, _ h: Double, _ s: Double) -> String {
      let y = 346.0
      return "M\(x - w) \(y)C\(x - w * 1.2) \(y - h * 0.42) \(x - w * 0.1 + s * 0.6) \(y - h * 0.52) \(x + s * 1.7) \(y - h)C\(x + w * 0.35 + s) \(y - h * 0.62) \(x + w * 1.25) \(y - h * 0.4) \(x + w) \(y)Z"
    }
    let layers: [(String, [(Double, Double, Double)])] = [
      ("#E2492A", [(50, 10, 34), (63, 12, 50), (78, 12, 56), (92, 10, 38)]), ("#FF8B36", [(56, 9, 32), (71, 11, 45), (86, 9, 34)]), ("#FFCB62", [(63, 7, 24), (76, 8, 32)]), ("#FFF1C2", [(70, 5, 15)]),
    ]
    for (n, layer) in layers.enumerated() {
      var d = ""
      for (i, q) in layer.1.enumerated() {
        let p = Double(i) * 2.1 + Double(n) * 0.9
        d += tongue(q.0, q.1, q.2 * (0.86 + 0.15 * sin(t * w * 3 + p) + 0.06 * sin(t * w * 7 + p * 2)), 3.4 * sin(t * w * 2 + p))
      }
      out.append(B.path(d, layer.0, opacity: n == 0 ? 0.92 : 0.96))
    }
    // củi bắt chéo trước ngọn lửa, đầu cháy đỏ
    out += [
      B.line("M46 347L98 339", "#3A2014", width: 8), B.line("M50 338L102 347", "#4C2C1B", width: 8), B.line("M50 335.4L102 344.4", "#E8743A", width: 1.4, opacity: 0.4 + 0.5 * flick), B.ellipse(73, 350, 34, 4, "#FF7A2E", opacity: 0.7 * flick),
    ]
    for i in 0..<6 {
      let life = (t / fireLoop * Double(1 + i % 3) + noise(i, 7)).truncatingRemainder(dividingBy: 1)
      out.append(B.ellipse(56 + 34 * noise(i, 8) + 4 * sin(t * w * 2 + Double(i)), 330 - 46 * life, 0.9, 0.9, "#FFD98A", opacity: 0.9 * (1 - life)))
    }
    return out
  }

  // MARK: - Đồ tặng kèm

  /// Vành gỗ treo bốn xích, sáu bóng. Trục treo và vệt sáng của phòng giữ nguyên.
  static func lamp(_ o: StudioScene.Options, _ c: RoomLook.Theme) -> [Element] {
    let cy = -66.0, rx = 60.0, ry = 12.0, h = 9.0, iron = "#1E1A18"
    func bulb(_ deg: Double) -> [Element] {
      let a = deg * .pi / 180, x = 195 + rx * cos(a), y = cy + ry * sin(a), s = 0.92 + 0.1 * sin(a)
      var e: [Element] = o.lamp ? [B.ellipse(x, y - 14, 17 * s, 17 * s, "url(#cabinBulb)")] : []
      e += [
        B.rect(x - 3 * s, y - 8 * s, 6 * s, 9 * s, iron, r: 1),
        B.path("M\(x) \(y - 23 * s)Q\(x + 6 * s) \(y - 14 * s) \(x + 2.4 * s) \(y - 8 * s)H\(x - 2.4 * s)Q\(x - 6 * s) \(y - 14 * s) \(x) \(y - 23 * s)Z", o.lamp ? "#FFF1CC" : (o.light ? "#F4EBDD" : "#8E857C")),
      ]
      return e
    }
    let side = "M\(195 - rx) \(cy)A\(rx) \(ry) 0 0 0 \(195 + rx) \(cy)V\(cy + h)A\(rx) \(ry) 0 0 1 \(195 - rx) \(cy + h)Z"
    var out: [Element] = [Element("Defs", kids: [B.glow("tallHalo", c.glow, 0.5), B.glow("cabinBulb", "#FFCF8A", 0.75), B.linear("cabinRing", [(0, "#5B3B26"), (0.4, "#9A6B45"), (1, "#4E3220")], horizontal: true)])]
    if o.lamp { out.append(B.ellipse(195, -58, 130, 86, "url(#tallHalo)")) }
    out += [B.line("M195 -360V-126", iron, width: 2.4), B.ellipse(195, -124, 5, 4, iron)]
    out.append(B.line("M195 -123L\(195 - 52) \(cy - 7)M195 -123L\(195 + 52) \(cy - 7)M195 -123L176 \(cy + 11)M195 -123L214 \(cy + 11)", iron, width: 1.5))
    out += [195.0, 255, 315].flatMap(bulb)
    out += [
      StudioTall.ring(195, cy, rx, ry, "#4A301F", 7, 1), StudioTall.ring(195, cy - 1.4, rx + 1, ry, "#C08E60", 1.4, 0.7),
      B.path(side, "url(#cabinRing)"), B.line("M\(195 - rx) \(cy + 0.6)A\(rx) \(ry) 0 0 0 \(195 + rx) \(cy + 0.6)", "#D9AB7C", width: 1.2, opacity: 0.7),
      B.line("M\(195 - rx) \(cy + 5)A\(rx) \(ry) 0 0 0 \(195 + rx) \(cy + 5)", "#000000", width: 0.7, opacity: 0.25),
    ]
    out += [135.0, 75, 15].flatMap(bulb)
    return out + StudioTall.dust(o, layer: "lamp", skin: StudioScene.skin(o))
  }

  /// Lò sưởi đá thay kệ: mặt lò ở y 250 và bậc trước lò ở y 350 là hai mặt đỡ cúp của kệ gốc. Củi xếp ở hốc dưới.
  static func shelf(_ o: StudioScene.Options) -> [Element] {
    let l = o.light, wood = l ? "#C99A67" : "#8C6241", dark = l ? "#8A5E3A" : "#4A3020", pale = l ? "#E6C294" : "#B5855A"
    let iron = l ? "#4A4C58" : "#33343D", mid = l ? "#7F8494" : "#696C7B", mortar = l ? "#938879" : "#2B2521"
    let tones = l ? ["#D8D0C4", "#C6BCAE", "#DED7CC", "#B9AE9F", "#CFC2B0"] : ["#6A625B", "#5C554F", "#776D64", "#524B46", "#6B5D50"]
    var out: [Element] = [
      Element("Defs", kids: [B.glow("hearthSpill", "#FF9A46", l ? 0.24 : 0.6), B.glow("cabinLantern", "#FFC36B", l ? 0 : 0.6)]),
      B.ellipse(74, 394, 76, 7, "#000000", opacity: l ? 0.18 : 0.36), B.ellipse(84, 402, 104, 20, "url(#hearthSpill)"),
      Element("Path", ["d": .string("M8 256H138V394H8Z" + mouth), "fill": .string(mortar), "fillRule": .string("evenodd")]),
    ]
    // đá xây hai bên miệng lò và dải trên
    var edge = "", foot = ""
    func block(_ a: Double, _ y: Double, _ w: Double, _ h: Double, _ seed: Int) {
      let j = { (k: Int) in 1.5 * noise(seed, k) }, b = a + w, u = y + h
      out.append(B.path("M\(a + 3) \(y + j(1))L\(b - 3) \(y + j(2))Q\(b) \(y) \(b - j(3)) \(y + 4)L\(b) \(u - 4)Q\(b) \(u) \(b - 4) \(u - j(4))L\(a + 4) \(u)Q\(a) \(u) \(a + j(5)) \(u - 4)L\(a) \(y + 4)Q\(a) \(y) \(a + 3) \(y + j(1))Z", tones[Int(noise(seed, 60) * 4.99)]))
      edge += "M\(a + 4) \(y + 1.6)H\(b - 4)"; foot += "M\(a + 4) \(u - 1.4)H\(b - 4)"
    }
    for (i, q) in [(9.0, 258.0, 22.0, 15.0), (33, 258, 18, 9), (95, 258, 17, 9), (114, 258, 23, 15), (9, 275, 15, 17), (122, 275, 15, 17), (9, 294, 17, 14), (120, 294, 17, 18), (9, 310, 15, 19), (122, 314, 15, 15), (9, 331, 17, 18), (120, 331, 17, 18)].enumerated() { block(q.0, q.1, q.2, q.3, i + 3) }
    for (i, q) in [(9.0, 358.0, 23.0, 17.0), (9, 377, 23, 16), (114, 358, 23, 15), (114, 375, 23, 18)].enumerated() { block(q.0, q.1, q.2, q.3, i + 31) }
    out += [B.line(edge, "#FFFFFF", width: 1, opacity: l ? 0.5 : 0.14), B.line(foot, "#000000", width: 1.3, opacity: l ? 0.1 : 0.22)]
    // vòm đá quanh miệng lò
    for i in 0..<9 {
      let a = Double.pi * (1 + Double(i) / 9 + 0.008), b = Double.pi * (1 + Double(i + 1) / 9 - 0.008)
      func p(_ t: Double, _ k: Double) -> String { "\(73 + (37 + k) * cos(t)) \(300 + (22 + k) * sin(t))" }
      out.append(B.path("M\(p(a, 0.6))L\(p(a, 12))L\(p(b, 12))L\(p(b, 0.6))Z", i == 4 ? (l ? "#EFE8DC" : "#8A7F74") : tones[(i * 2 + 1) % 5]))
    }
    // ánh lửa hắt lên mép đá
    out.append(Element("Path", ["d": .string("M36 350V300A37 22 0 0 1 110 300V350"), "fill": .string("none"), "stroke": .string("#FF9A46"), "strokeWidth": .number(1.6), "opacity": .number(l ? 0.5 : 0.85)]))
    // hốc củi
    out.append(B.rect(34, 359, 78, 34, l ? "#4A382B" : "#17100C", r: 2))
    for (i, q) in [(44.0, 384.0, 8.5), (62, 384, 8.5), (80, 383, 9.0), (99, 384, 8.5), (53, 369, 8.0), (71, 368, 8.5), (90, 369, 8.0)].enumerated() {
      out += [B.ellipse(q.0, q.1, q.2, q.2, dark), B.ellipse(q.0, q.1, q.2 - 1.5, q.2 - 1.5, i % 3 == 0 ? pale : wood), StudioTall.ring(q.0 + 0.6, q.1, q.2 * 0.5, q.2 * 0.5, dark, 0.7, 0.6)]
    }
    // mặt lò bằng gỗ nguyên khối, bậc đá trước lò
    out += [
      B.rect(8, 259, 130, 5, "#000000", opacity: 0.24), B.rect(2, 250, 142, 9.5, dark, r: 2.4), B.rect(2, 250, 142, 6.6, wood, r: 2.4), B.rect(4, 250, 138, 1.6, pale, r: 0.8), B.line("M20 253.6H64M88 254.4H130", dark, width: 0.7, opacity: 0.6),
      B.rect(4, 357, 138, 4, "#000000", opacity: 0.22), B.rect(2, 350, 142, 7.5, tones[3], r: 2), B.rect(2, 350, 142, 2, l ? "#F2ECE2" : "#94887B", r: 1),
    ]
    // đèn bão trên mặt lò, chừa chỗ hai cúp
    if !l { out.append(B.ellipse(30, 234, 26, 24, "url(#cabinLantern)")) }
    out += [
      B.line("M24 224Q30 214 36 224", iron, width: 1.4), B.rect(23, 223, 14, 4, iron, r: 1.4), B.rect(24, 227, 12, 18, l ? "#F6E7C6" : "#FFD48A", r: 2, opacity: l ? 0.9 : 1),
      B.path("M30 231Q33.4 237 30 242Q26.6 237 30 231Z", l ? "#E0A25A" : "#FFF6DE"), B.line("M27 227V245M33 227V245", iron, width: 0.8), B.rect(22, 245, 16, 5, iron, r: 1.4),
    ]
    // ấm tạ và tạ tay đứng trên bậc, hai bên miệng lò
    out += [
      StudioTall.ring(21, 330, 6, 6, iron, 3, 1), B.path("M21 331C30 331 32.5 338 31.6 343.6Q30.6 350 25.6 350H16.4Q11.4 350 10.4 343.6C9.5 338 12 331 21 331Z", iron), B.ellipse(17.4, 339, 2.4, 3.8, mid, opacity: 0.55),
      B.rect(121, 328, 6, 16, pale, r: 2), B.rect(115, 341, 18, 9, iron, r: 2.4), B.rect(116.4, 342.4, 15, 1.6, mid, r: 0.8), B.rect(115, 323, 18, 9, iron, r: 2.4), B.rect(116.4, 324.4, 15, 1.6, mid, r: 0.8),
    ]
    return out
  }

  /// Thông non trong giỏ mây; `sway` là góc nghiêng (độ) khi bị chạm.
  static func plant(_ o: StudioScene.Options, sway: Double) -> [Element] {
    let l = o.light, a = l ? "#4F8A63" : "#3C6A4E", b = l ? "#3B7050" : "#2A4F3B", tip = l ? "#8CBB95" : "#6A9A78"
    let wick = l ? "#C99E6B" : "#94704A", weave = l ? "#94683F" : "#5C4129"
    var tree: [Element] = [B.rect(314.4, 366, 3.6, 18, l ? "#7A5236" : "#4A3222")]
    for (i, t) in [(372.0, 32.0, 27.0), (357, 28, 24), (342, 23, 22), (328, 17, 20), (315, 11, 17)].enumerated() {
      let (y, w, h) = t, n = 6 - i
      var d = "M316 \(y - h)L\(316 + w) \(y - 1)"
      for k in 0..<n { let x = 316 + w - (2 * w) * (Double(k) + 1) / Double(n); d += "Q\(x + w / Double(n)) \(y - 5) \(x) \(k == n - 1 ? y - 1 : y + 1.5)" }
      tree += [B.path(d + "Z", i % 2 == 0 ? b : a), B.line("M316 \(y - h + 2)L\(316 - w * 0.66) \(y - 5)M316 \(y - h + 6)L\(316 - w * 0.2) \(y - 3)", tip, width: 1.2, opacity: 0.55)]
    }
    let r = sway * .pi / 180, px = 316.0, py = 384.0
    let m = [cos(r), sin(r), -sin(r), cos(r), px - px * cos(r) + py * sin(r), py - px * sin(r) - py * cos(r)]
    var out = [Element("G", matrix: m, kids: tree)]
    out += [B.path("M300 380H332L329 401Q316 405 303 401Z", wick), B.ellipse(316, 380, 16, 3.6, weave)]
    var w = ""
    for y in [385.0, 390, 395] { w += "M\(301 + (y - 380) * 0.14) \(y)Q316 \(y + 4) \(331 - (y - 380) * 0.14) \(y)" }
    for x in stride(from: 304.0, through: 328, by: 4) { w += "M\(x) 383L\(316 + (x - 316) * 0.84) 402" }
    return out + [B.line(w, weave, width: 0.9, opacity: 0.7)]
  }

  /// Bóng tập bọc da, khâu múi.
  static func ball(_ o: StudioScene.Options) -> [Element] {
    let l = o.light
    return [
      Element("Defs", kids: [Element("RadialGradient", ["id": .string("cabinBall"), "cx": .number(0.36), "cy": .number(0.3), "r": .number(0.8)], kids: [(0.0, l ? "#D89A66" : "#B87A4C"), (0.6, l ? "#A9683C" : "#7E4C2C"), (1, l ? "#74421F" : "#442616")].map { Element("Stop", ["offset": .number($0.0), "stopColor": .string($0.1)]) })]),
      B.ellipse(355, 402, 24, 4.5, "#000000", opacity: l ? 0.18 : 0.36), B.ellipse(355, 380, 22, 22, "url(#cabinBall)"),
      B.line("M355 358Q341 380 355 402M355 358Q369 380 355 402M333.4 376Q355 386 376.6 376", l ? "#F0D2A8" : "#D6A878", width: 1.1, opacity: 0.6), B.ellipse(347, 370, 5, 3.4, "#FFFFFF", opacity: 0.16),
    ]
  }

  static let night = RoomLook.Theme(
    wall: ("#4B3526", "#38271D"), slat: "#6A625B", gap: "#2B2521", led: "#FFC58A", panel: "#3A281D", rail: "#7A5538",
    frame: "#3B271A", sill: "#8A6040", sky: RoomLook.night.sky, moon: "#F2E3B3", far: "#3C4683", city: "#16223F", lit: "#FFCB80", stars: true,
    floor: ("#7B5638", "#39261A"), plank: "#1C110A", rug: "#8B6A55", trim: "#E0C9A6", shade: ("#5C4030", "#2A1C14"), cone: "#FFDDA6", glow: "#FFB15C",
    beam: "#9DBBE8", beamAlpha: 0.1, plate: "#1B1418", neon: "#FF9A52", rim: "#FFB45A", props: RoomLook.night.props)

  static let day = RoomLook.Theme(
    wall: ("#EBD3B2", "#DDBF97"), slat: "#D1C7BA", gap: "#A3988A", led: "#FFF6E6", panel: "#D5B48B", rail: "#B78A5C",
    frame: "#7C5636", sill: "#C29362", sky: RoomLook.day.sky, moon: "#FFF6D6", far: "#A3B9D9", city: "#9DB8D8", lit: "#F4FAFF", stars: false,
    floor: ("#D2A978", "#A87B50"), plank: "#6A4527", rug: "#C9A98C", trim: "#F7EBD8", shade: ("#8A6242", "#5B3D28"), cone: "#FFF0C9", glow: "#FFE3A8",
    beam: "#FFF3C8", beamAlpha: 0.5, plate: "#33272C", neon: "#FF9A52", rim: "#FFB020", props: RoomLook.day.props)
}
