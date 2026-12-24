import Foundation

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
  /// Both hands on the hips, chest out.
  ///
  /// Chống hông, ưỡn ngực (24/12).
  case hips
  /// Hands closed on a barbell across the shoulders. The bar itself belongs to the scene.
  ///
  /// Hai tay nắm đòn tạ gánh trên vai; đòn tạ do cảnh vẽ (`AuthScene`).
  case rack
  /// Both dumbbells curled to the shoulders; the elbows stay at the sides.
  ///
  /// Cuốn hai tạ đơn lên vai, khuỷu ép bên sườn (24/12, `KoaLift`).
  case curl
  /// Arms straight down in front of the thighs, closed on a bar.
  ///
  /// Hai tay duỗi thẳng trước đùi, nắm đòn tạ kéo từ sàn.
  case pull
  /// Dumbbells lifted out to the sides, no higher than the shoulders.
  ///
  /// Nâng hai tạ đơn sang ngang, không cao quá vai.
  case raise
  // Đã bỏ (24/12, Kiệt: "mỗi kiểu dáng phải có ý nghĩa và đảm bảo thẩm mỹ, nếu k đạt bỏ ngay"): gồng hai bắp tay (đầu Koa
  // to nên ra ôm má), giơ nắm đấm (không khác vẫy tay), khoanh tay (không mặc áo thì tay lẫn vào bụng), chống cằm (tay
  // Koa ngắn, không với tới cằm).
  // Đã bỏ (21/12, Kiệt: "dáng koa lỗi bỏ luôn"): `flop` (mệt lả) và `pout` (hờn dỗi) — mí sụp, mày chùng, giữ cả
  // ngày mà không nói gì, đọc ra Koa chán ghét người dùng.

  public var expression: KoaFlags.Expression {
    switch self {
    case .taDa: .confident
    case .cheer: .delighted
    case .curious: .surprised
    case .hey: .grin
    case .show: .happy
    case .hips: .gymFocus
    case .rack: .grit
    case .curl, .pull, .raise: .gymFocus
    }
  }

  /// Hai tay cầm tạ đơn, vẽ cùng bàn tay.
  var holdsDumbbells: Bool { self == .curl || self == .raise }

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
    default: Self.ownFace(expression)
    }
  }

  /// Cờ nét mặt của bản vẽ — tắt hết rồi bật đúng `face`.
  static let facePrefixes = ["eyes", "lids", "brow", "mouth", "show", "faceGym"]

  /// Tay giơ lên đè lên má: vẽ tay SAU đầu trong cây sẽ bị che — vẽ một lớp tay riêng ở trên.
  public var armsFront: Bool { limbs != nil && (overHead(left: true) || overHead(left: false)) }

  /// This arm lies across the clothes: on the hip or over the chest.
  ///
  /// Tay này nằm trên áo: chống hông hay vắt trước ngực.
  func overTop(left: Bool) -> Bool {
    switch self {
    case .hips: true
    case .hey: !left
    case .show: left
    default: false
    }
  }

  /// This hand can touch the cheek, so it is drawn above the head.
  ///
  /// Bàn tay này có thể chạm má / cằm: vẽ trên đầu.
  func overHead(left: Bool) -> Bool {
    switch self {
    case .hips, .curious: false
    default: !overTop(left: left)
    }
  }

  /// The faces of the newer gestures are the ones of an existing expression.
  static func ownFace(_ e: KoaFlags.Expression) -> Set<String> {
    Set(KoaFlags.flags(e, .idle, worn: [:]).filter { k, v in v.truthy && facePrefixes.contains { k.hasPrefix($0) } }.keys)
  }

  /// Bent arms of the pose, both written for the left side of the screen; `nil` keeps the arm as drawn.
  ///
  /// Tay có khuỷu của từng dáng (`KoaArm`), cả hai ghi theo bên trái màn hình; `nil`: tay buông của bản vẽ.
  public var limbs: (left: KoaArm?, right: KoaArm?)? {
    typealias P = KoaArm.Point
    let open = KoaArm(elbow: P(52, 188), hand: P(22, 168)), up = KoaArm(elbow: P(50, 172), hand: P(35, 137))
    let grip = KoaArm(elbow: P(50, 198), hand: P(34, 168))
    return switch self {
    case .taDa: (open, open)
    case .cheer: (up, up)
    case .curious: nil
    case .hey: (KoaArm(elbow: P(47, 184), hand: P(29, 150)), .hip)
    case .show: (.hip, KoaArm(elbow: P(52, 194), hand: P(19, 180)))
    case .hips: (.hip, .hip)
    case .rack: (grip, grip)
    case .curl: (KoaArm(elbow: P(53, 208), hand: P(46, 180)), KoaArm(elbow: P(53, 208), hand: P(46, 180)))
    case .pull: (KoaArm(elbow: P(56, 207), hand: P(68, 235)), KoaArm(elbow: P(56, 207), hand: P(68, 235)))
    case .raise: (KoaArm(elbow: P(54, 187), hand: P(23, 180)), KoaArm(elbow: P(54, 187), hand: P(23, 180)))
    }
  }

  /// The arm at this instant: fades in with `amount` and keeps moving a little while the clock runs.
  ///
  /// Tay ở khung này: hiện dần theo `amount`, và có nhịp riêng khi đồng hồ chạy (vẫy).
  func limb(left: Bool, amount: Double, t: Double) -> KoaArm? {
    guard let pair = limbs, var arm = left ? pair.left : pair.right else { return nil }
    let s = t / 1000
    switch self {
    case .hey where left:
      // vẫy ba cái rồi nghỉ
      let u = s.truncatingRemainder(dividingBy: 4.2)
      if u < 1.8 {
        let fade = sin(u / 1.8 * Double.pi), beat = sin(u / 0.6 * 2 * Double.pi)
        arm = arm.swung(13 * beat * fade)
      }
    default: break
    }
    return arm.mixed(from: .rest, max(0, min(1, amount)))
  }

  /// Whole-body lean around the feet, in degrees. A straight, symmetric stance reads as a blank mannequin.
  ///
  /// Thân ngả quanh hai bàn chân: đứng thẳng đối xứng trông như hình nộm.
  var lean: Double {
    switch self {
    case .taDa: -3
    case .hey: 4
    case .show: -4
    case .hips: -3
    case .curious, .cheer, .rack, .curl, .pull, .raise: 0
    }
  }

  /// Áo có ống tay: lúc mặc đồ tay mở vừa phải (`KoaDressing`).
  static let sleevedTops: Set<String> = ["tee", "hoodie", "halfzip", "tet"]

  static func rot(_ deg: Double, _ cx: Double, _ cy: Double) -> KoaMath.Mat {
    KoaMath.opMat(KoaScene.Op("r", [deg, cx, cy]))
  }

  static func move(_ x: Double, _ y: Double) -> KoaMath.Mat { [1, 0, 0, 1, x, y] }

  /// Vai trái / phải của bản vẽ (`REST` của `koa-pose.ts`).
  static let shoulderL = (80.0, 178.0)
  static let shoulderR = (160.0, 178.0)
  /// Chỗ đầu tiếp thân.
  static let neck = (120.0, 166.0)

  var head: KoaMath.Mat? {
    switch self {
    case .taDa: Self.rot(-4, Self.neck.0, Self.neck.1)
    case .curious: Self.rot(-9, Self.neck.0, Self.neck.1)
    case .hey: Self.rot(5, Self.neck.0, Self.neck.1)
    case .show: Self.rot(4, Self.neck.0, Self.neck.1)
    case .cheer, .rack, .curl, .pull, .raise: nil
    case .hips: headMat(1)
    }
  }

  /// Độ nghiêng đầu của các dáng 24/12.
  private var headTilt: Double {
    switch self {
    case .hips: 5
    default: 0
    }
  }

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

  /// Cấp cao nghiêng đầu: dốc từ má xuống bắp tay phải, che nấc giữa cầu vai và đỉnh tay (24/12).
  static func curiousSlope(_ t: Double) -> String {
    let x = 170 + 11 * t + 12 * (1 + 0.28 * t)
    return "M 150 150 L \(160 + 10 * t) \(150 - 6 * t) L \(x) 181 L 160 190 Z"
  }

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
  /// nên dáng chuyển mượt chứ không bật tắt. Tay có khuỷu (`limbs`) do `KoaRender.limb` vẽ, không qua đây.
  public func matrix(
    id: String?, bind: String?, d: String?, ground: Double = 1, amount: Double = 1
  ) -> KoaMath.Mat? {
    let a = max(0, min(1, amount))
    // tò mò: hai tay vẫn buông, tay trái nhích lên gần cổ (Kiệt 25/10)
    if self == .curious, bind == "armRankL" { return KoaMath.mul(Self.move(a, a), Self.rot(6 * a, Self.shoulderL.0, Self.shoulderL.1)) }
    switch id {
    case "HEADRIG": return headMat(a)
    case "FACE":
      switch self {
      case .curious: return Self.move(-5 * a, 0)
      default: return nil
      }
    case "POSERIG":
      if self == .cheer { return Self.move(0, -26 * ground * a) }
      return lean == 0 ? nil : Self.rot(lean * ground * a, 120, 293)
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
    if headTilt != 0 { return Self.rot(headTilt * a, Self.neck.0, Self.neck.1) }
    guard head != nil else { return nil }
    if a >= 1 { return head }
    switch self {
    case .taDa: return Self.rot(-4 * a, Self.neck.0, Self.neck.1)
    case .curious: return Self.rot(-9 * a, Self.neck.0, Self.neck.1)
    case .hey: return Self.rot(5 * a, Self.neck.0, Self.neck.1)
    case .show: return Self.rot(4 * a, Self.neck.0, Self.neck.1)
    default: return nil
    }
  }
}
