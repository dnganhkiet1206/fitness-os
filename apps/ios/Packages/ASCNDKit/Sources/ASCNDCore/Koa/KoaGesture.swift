/// Koa's expressive gestures: extra rotations / offsets per body part.
///
/// Dáng biểu cảm mới của Koa (24/10, Kiệt duyệt hướng mock "dáng hài hước như
/// Duolingo"): mỗi dáng là phép xoay / dời THÊM cho từng mảng, chồng lên tư thế đứng,
/// dáng nghỉ và đèn của bản vẽ — tay giữ đúng hình tay gốc (chỉ xoay quanh vai),
/// đầu xoay quanh chỗ tiếp thân, bóng cằm đi theo đầu để không lộ "cổ".
public enum KoaGesture: String, Sendable, Hashable, CaseIterable {
  /// Dang tay "ta-da".
  case taDa
  /// Bật nhảy ăn mừng, giơ tay.
  case cheer
  /// Nghiêng đầu, mắt nhìn sang.
  case curious
  /// One arm up, saying hello. Same shoulder turn as `cheer`, the other arm hangs as drawn.
  ///
  /// Giơ một tay chào (22/12): góc tay của `cheer`, tay kia buông như bản vẽ.
  case hey
  /// One arm out to the side, presenting what stands next to Koa. Same shoulder turn as `taDa`.
  ///
  /// Chìa một tay sang bên, giới thiệu thứ ở cạnh Koa (22/12): góc tay của `taDa`.
  case show
  // Đã bỏ (21/12, Kiệt: "dáng koa lỗi bỏ luôn"): `flop` (mệt lả) và `pout` (hờn dỗi) — mí sụp, mày chùng, giữ cả
  // ngày mà không nói gì, đọc ra Koa chán ghét người dùng.

  public var expression: KoaFlags.Expression {
    switch self {
    case .taDa: .confident
    case .cheer: .delighted
    case .curious: .surprised
    case .hey: .grin
    case .show: .happy
    }
  }

  /// Nét mặt riêng của dáng — đúng tổ hợp mắt / mí / lông mày / miệng của mock Kiệt duyệt
  /// (biểu cảm có sẵn gần nhất lệch: "mệt" ra cười khẩy, "giận" ra quát).
  public var face: Set<String> {
    switch self {
    // 21/12: cười thật (`mouthGrin`, mày `browArc`). Trước là mày nhạt gần như không thấy, vẽ đè lên mũ, và một vệt
    // hồng không viền thay cho miệng.
    case .taDa: ["eyesArc", "browArc", "mouthGrin"]
    case .cheer: ["eyesStar", "browArc", "mouthGrin"]
    case .curious: ["eyesWide", "browRaised", "mouthO"]
    case .hey: ["eyesArc", "browArc", "mouthGrin"]
    case .show: ["eyesOpen", "browArc", "mouthSmile"]
    }
  }

  /// Cờ nét mặt của bản vẽ — tắt hết rồi bật đúng `face`.
  static let facePrefixes = ["eyes", "lids", "brow", "mouth", "show", "faceGym"]

  /// Tay giơ lên đè lên má: vẽ tay SAU đầu trong cây sẽ bị che — vẽ một lớp tay riêng ở trên.
  public var armsFront: Bool { flipsArms }

  /// Nét mờ quanh nửa bàn tay khi tay đè lên mặt / bụng (Kiệt: tay liền thân, chỉ nét mờ).
  public var pawOutline: Bool { flipsArms }

  static func rot(_ deg: Double, _ cx: Double, _ cy: Double) -> KoaMath.Mat {
    KoaMath.opMat(KoaScene.Op("r", [deg, cx, cy]))
  }

  static func move(_ x: Double, _ y: Double) -> KoaMath.Mat { [1, 0, 0, 1, x, y] }

  /// Vai trái / phải của bản vẽ (`REST` của `koa-pose.ts`).
  static let shoulderL = (80.0, 178.0)
  static let shoulderR = (160.0, 178.0)
  /// Chỗ đầu tiếp thân.
  static let neck = (120.0, 166.0)

  var arms: (left: Double, right: Double)? {
    switch self {
    case .taDa: (90, -90)
    case .cheer: (108, -108)
    case .curious: (6, 0)
    case .hey: (108, 0)
    case .show: (0, -90)
    }
  }

  var head: KoaMath.Mat? {
    switch self {
    case .taDa: Self.rot(-4, Self.neck.0, Self.neck.1)
    case .curious: Self.rot(-9, Self.neck.0, Self.neck.1)
    case .hey: Self.rot(5, Self.neck.0, Self.neck.1)
    case .show: Self.rot(4, Self.neck.0, Self.neck.1)
    case .cheer: nil
    }
  }

  /// Tay giơ lên: LẬT tay theo chính trục vai → bàn tay (Kiệt 24/10: tay giơ bị ngược
  /// chiều) để đường cong của bàn tay quay đúng hướng khi đã xoay lên.
  var flipsArms: Bool { self != .curious }

  static let sleevedArms: (left: Double, right: Double) = (46, -46)
  static let sleevedTops: Set<String> = ["tee", "hoodie", "halfzip", "tet"]

  /// Phép đối xứng qua trục vai → bàn tay của tay gốc.
  static func flip(left: Bool) -> KoaMath.Mat {
    let sx = left ? 80.0 : 160.0, sy = 182.0
    let deg = left ? 117.35 : 62.65
    return KoaMath.opsMat(
      [
        KoaScene.Op("t", [sx, sy]), KoaScene.Op("r", [deg]), KoaScene.Op("s", [1, -1]), KoaScene.Op("r", [-deg]),
        KoaScene.Op("t", [-sx, -sy]),
      ], 0, 0)
  }

  /// Mép ngoài nằm TRONG đường viền thân / tay gốc — không nhô ra khỏi nét vẽ (Kiệt 25/10).
  /// Tò mò nghiêng đầu sang trái: má phải nhấc lên, hở chỗ nối với vai phải — mảng lấp
  /// riêng phía phải, nằm sau đầu (Kiệt 25/10).
  public static let curiousFill =
    "M132 156 C 147 153 160 157 167 166 C 169 170 169 174 167 178 C 155 176 143 175 132 174 Z"

  /// Tư thế đứng gốc hở một khe tối nhỏ giữa đỉnh tay và cằm (Kiệt khoanh 25/10) —
  /// nhấc tay lên 4 đơn vị thay vì vẽ che.
  public static let idleArmLift: KoaMath.Mat = [1, 0, 0, 1, 0, -4]

  /// Dáng có nghiêng đầu → cần mảng vai / gáy lấp chỗ nối.
  public var tiltsHead: Bool { head != nil }

  /// Lấp kẽ hở dưới cằm (Kiệt 25/10): từ mép ngoài vai, CHÉO lên vào gáy — vai dốc,
  /// mảnh, nằm sau đầu (bản vai to trông như Koa bị làm sao).
  public static let neckFill =
    "M73 168 C 82 163 92 160 102 158 C 112 155 128 155 138 158 C 148 160 158 163 167 168 C 165 173 162 177 158 180 C 140 176 100 176 82 180 C 78 177 75 173 73 168 Z"

  /// Ma trận thêm cho một lớp — theo `id`, theo tên `bind` (tay của tủ đồ là nhóm
  /// `armRankL` / `armRankR`: xoay cả tay lẫn nếp vai), hay bóng cằm (lớp không tên).
  /// `ground` < 1 (Koa đang đi): phần rời sàn của dáng (bật nhảy, chân co) nhường dần
  /// cho dáng đi — chân phải chạm sàn.
  ///
  /// `amount` < 1: dáng hiện dần (Koa có ý định, 29/10) — mọi góc / độ dời nhân với `amount`,
  /// nên dáng chuyển mượt chứ không bật tắt. Tay lật (ta-da, ăn mừng) chỉ lật khi đã quá nửa.
  ///
  /// `sleeved`: Koa wears a top with sleeves. The sleeve is drawn for a hanging arm; turned above the shoulder and
  /// mirrored, its hem became a sharp torn corner (21/12). With sleeves the arms open wide and lower instead.
  /// Áo có tay: dang rộng và thấp hơn, không lật tay — ống tay không còn chìa góc nhọn như bị rách.
  public func matrix(
    id: String?, bind: String?, d: String?, ground: Double = 1, amount: Double = 1, sleeved: Bool = false
  ) -> KoaMath.Mat? {
    let a = max(0, min(1, amount))
    let flipsArms = self.flipsArms && !sleeved
    // tay buông (góc 0) giữ nguyên bản vẽ: không lật, không dang theo ống tay
    if let own = arms, bind == "armRankL" && own.left == 0 || bind == "armRankR" && own.right == 0 { return nil }
    if let arms = sleeved && self.flipsArms ? Self.sleevedArms : arms {
      if bind == "armRankL" {
        // tò mò: tay trái nhích lên gần cổ (Kiệt 25/10)
        let lift = self == .curious ? Self.move(a, a) : KoaMath.identity
        let r = KoaMath.mul(lift, Self.rot(arms.left * a, Self.shoulderL.0, Self.shoulderL.1))
        return flipsArms && a >= 0.5 ? KoaMath.mul(r, Self.flip(left: true)) : r
      }
      if bind == "armRankR" {
        let r = Self.rot(arms.right * a, Self.shoulderR.0, Self.shoulderR.1)
        return flipsArms && a >= 0.5 ? KoaMath.mul(r, Self.flip(left: false)) : r
      }
    }
    switch id {
    case "HEADRIG": return headMat(a)
    case "FACE":
      switch self {
      case .curious: return Self.move(-5 * a, 0)
      default: return nil
      }
    case "POSERIG": return self == .cheer ? Self.move(0, -26 * ground * a) : nil
    // cả bàn chân (bóng, nếp, ống quần, giày) cùng xoay; trước chỉ xoay mảng chân nên bóng và vạch nằm lại dưới
    // chân như vết lỗi (21/12)
    case "FOOT_L": return self == .cheer ? Self.rot(14 * ground * a, 104, 256) : nil
    case "FOOT_R": return self == .cheer ? Self.rot(-14 * ground * a, 136, 256) : nil
    default: break
    }
    // bóng cằm trên thân đi theo đầu — nghiêng đầu không lộ "cổ"
    if head != nil, d?.hasPrefix("M85 174") == true { return headMat(a) }
    return nil
  }

  /// Đầu ở độ hiện `a` (a = 1 đúng `head`).
  func headMat(_ a: Double) -> KoaMath.Mat? {
    guard head != nil else { return nil }
    if a >= 1 { return head }
    switch self {
    case .taDa: return Self.rot(-4 * a, Self.neck.0, Self.neck.1)
    case .curious: return Self.rot(-9 * a, Self.neck.0, Self.neck.1)
    case .hey: return Self.rot(5 * a, Self.neck.0, Self.neck.1)
    case .show: return Self.rot(4 * a, Self.neck.0, Self.neck.1)
    case .cheer: return nil
    }
  }

  /// Vùng nửa bàn tay (phía ngoài khuỷu) trong toạ độ của chính tay — nét mờ chỉ ở đây,
  /// vai vẫn liền thân.
  public static func pawClip(left: Bool) -> String {
    let sx = left ? 80.0 : 160.0, ex = left ? 62.0 : 178.0, px = left ? 50.0 : 190.0
    let sy = 182.0, ey = 212.0, py = 240.0
    var vx = px - sx, vy = py - sy
    let l = (vx * vx + vy * vy).squareRoot()
    vx /= l
    vy /= l
    let nx = -vy, ny = vx
    let a = (ex + nx * 200, ey + ny * 200), b = (ex - nx * 200, ey - ny * 200)
    let c = (b.0 + vx * 200, b.1 + vy * 200), d = (a.0 + vx * 200, a.1 + vy * 200)
    func p(_ q: (Double, Double)) -> String { "\(q.0) \(q.1)" }
    return "M\(p(a)) L\(p(b)) L\(p(c)) L\(p(d)) Z"
  }
}
