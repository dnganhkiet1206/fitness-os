import Foundation

/// Koa's training in the room while a planned session is waiting: four exercises in turn, with a real rest between sets.
///
/// Every movement follows what the exercise does to the body: the feet stay on the floor, the bar travels with the hands,
/// and a deadlift starts and ends with the plates on the ground. Koa's head is large and the arms are short, so presses
/// overhead are left out: the bar would pass through the face.
///
/// Koa tập trong phòng lúc chờ buổi tập (Kiệt 24/12: "thêm một vài động tác gym … thay vì chỉ mỗi động tác cầm tạ đơn"):
/// gánh tạ (đã duyệt ở màn đăng nhập), cuốn tạ đơn, kéo tạ từ sàn, nâng tạ sang ngang.
public enum KoaLift {
  public enum Move: String, Sendable, CaseIterable {
    case squat, curl, deadlift, raise

    public var gesture: KoaGesture {
      switch self {
      case .squat: .rack
      case .curl: .curl
      case .deadlift: .pull
      case .raise: .raise
      }
    }
    /// Đòn tạ dài (vẽ riêng) hay tạ đơn (vẽ cùng bàn tay, `KoaRender.limb`).
    public var usesBarbell: Bool { self == .squat || self == .deadlift }
  }

  public struct Frame: Sendable, Equatable {
    public var move: Move
    /// `nil`: đang nghỉ giữa hai bài và tay đã buông.
    public var gesture: KoaGesture?
    public var amount = 0.0
    /// Tạ hiện bao nhiêu 0…1.
    public var load = 0.0
    /// Thân hạ xuống (đơn vị hình); bàn chân đứng yên.
    public var drop = 0.0
    /// Đòn tạ hạ xuống: như thân khi đang cầm, nằm ở sàn khi tay chưa nắm.
    public var barDrop = 0.0
    /// Độ võng của đòn tạ 0…1.
    public var whip = 0.0
    public var expression: KoaFlags.Expression = .grin
    public var resting = false
    /// Giây kể từ lúc bánh tạ chạm bục (bụi nhẹ toả ra); `nil` khi không có.
    public var landed: Double?
    /// Hơi thở ra ở đỉnh động tác, 0…1; `nil` khi không thở ra.
    public var breath: Double?
  }

  /// What is heard during a set; the app plays each one when the clock passes its mark. Every rep makes one sound of its
  /// own weight: the bar shifts at the bottom of a squat, plates meet the podium, a dumbbell settles in the hand.
  ///
  /// Tiếng của một nhịp tập (Kiệt 24/12: "k có hiệu ứng âm thanh hả"): mỗi lần nâng đúng một tiếng của tạ đang cầm.
  public enum Sound: Sendable, Hashable, CaseIterable { case grip, breath, bar, dumbbell, plates, down }

  /// Mỗi lần nâng: lúc gắng sức, rồi lúc thở ra ở đỉnh (giây, tính từ đầu lần).
  static func effort(_ m: Move) -> (from: Double, to: Double) {
    switch m {
    case .squat: (1.3, 2.4)
    case .deadlift: (0, 1.15)
    case .curl, .raise: (0, 1.0)
    }
  }
  static let exhale = 0.75
  static let dustTime = 0.6

  /// The face follows the set: easy at first, harder on the last two reps, breathless when the weight is down, then
  /// a calm smile. Only the last two reps change the face inside a rep, so it never flickers.
  ///
  /// Nét mặt theo hiệp tập (Kiệt 24/12: "các động tác phải đi đôi với biểu cảm"): hai lần đầu chăm chú, hai lần cuối
  /// nhắm tịt mắt gồng lúc nâng rồi phồng má thở ra (cùng một đôi mắt nên chuyển rất êm), buông tạ thì thở dốc rồi cười
  /// hiền. Không dùng nét nghiến răng `grit`: đứng cạnh các nét kia nó đọc ra giận dữ.
  static func face(_ k: Double, _ move: Move) -> KoaFlags.Expression {
    let work = grip + Double(reps) * rep
    if k >= work { return k < work + letGo + 1.7 ? .pant : k < turn - 1.6 ? .warm : .content }
    guard k >= grip else { return .content }
    let n = min(reps - 1, Int((k - grip) / rep)), p = k - grip - Double(n) * rep, hard = effort(move)
    guard n >= reps - 2 else { return .focus }
    if p < hard.from { return .focus }
    if p < hard.to { return .oof }
    // lần cuối thì phồng má tới lúc buông tạ
    return p < hard.to + 1 || n == reps - 1 ? .puff : .focus
  }

  /// Các tiếng nằm trong khoảng `(a, b]` giây. Hơi thở chỉ nghe ở hai lần cuối cho đỡ dồn dập.
  public static func sounds(from a: Double, to b: Double) -> [Sound] {
    guard b > a else { return [] }
    let n = (max(0, a) / turn).rounded(.down), work = grip + Double(reps) * rep
    let move = Move.allCases[Int(n) % Move.allCases.count]
    var marks: [(Double, Sound)] = [(grip * 0.35, .grip), (work + letGo * 0.55, .down)]
    for r in 0..<reps {
      let start = grip + Double(r) * rep
      if r >= reps - 2 { marks.append((start + effort(move).to, .breath)) }
      switch move {
      case .squat: marks.append((start + bottom, .bar))
      case .deadlift: marks.append((start + touchdown, .plates))
      case .curl, .raise: marks.append((start + settled, .dumbbell))
      }
    }
    return marks.filter { n * turn + $0.0 > a && n * turn + $0.0 <= b }.map(\.1)
  }
  /// Lúc bánh tạ chạm bục trong một lần kéo.
  static let touchdown = 2.94
  /// Đáy của một lần gánh, và lúc tạ đơn về tới đùi.
  static let bottom = 1.2, settled = 2.45

  /// Thân hạ sâu nhất; chân Koa ngắn nên chỉ chừng này (cùng số với màn đăng nhập).
  public static let dip = 15.0
  public static let reps = 4
  static let grip = 0.7, rep = 3.4, letGo = 0.7, rest = 5.2
  /// Một bài: nắm tạ, đủ số lần, buông, nghỉ.
  public static let turn = grip + Double(reps) * rep + letGo + rest

  static func ease(_ v: Double) -> Double { let k = min(1, max(0, v)); return k * k * (3 - 2 * k) }

  /// `t` giây từ lúc Koa bắt đầu tập.
  public static func frame(at t: Double) -> Frame {
    let n = Int((max(0, t) / turn).rounded(.down)), k = max(0, t) - Double(n) * turn
    let move = Move.allCases[n % Move.allCases.count]
    var f = Frame(move: move)
    let work = grip + Double(reps) * rep
    if k >= work + letGo {
      // nghỉ giữa hiệp: chống hông rồi buông tay trước bài sau
      let r = k - work - letGo
      f.resting = true
      f.expression = face(k, move)
      f.amount = ease((r - 0.2) / 0.6) * (1 - ease((r - rest + 0.7) / 0.6))
      f.gesture = f.amount > 0 ? .hips : nil
      return f
    }
    f.gesture = move.gesture
    f.expression = face(k, move)
    let on = k < grip ? ease(k / grip) : k < work ? 1 : 1 - ease((k - work) / letGo)
    f.load = k < grip ? ease(k / (grip * 0.5)) : k < work ? 1 : 1 - ease((k - work - letGo * 0.5) / (letGo * 0.5))
    let lifting = k >= grip && k < work
    let p = lifting ? (k - grip).truncatingRemainder(dividingBy: rep) : 0
    if lifting, k >= work - 2 * rep, case let b = (p - effort(move).to) / exhale, b > 0, b < 1 { f.breath = b }
    switch move {
    case .squat:
      f.amount = on
      let depth = lifting ? ease(p / 1.15) - ease((p - 1.4) / 1.0) : 0
      f.drop = dip * depth
      f.barDrop = f.drop
      f.whip = 0.25 + 0.6 * depth
    case .deadlift:
      f.amount = on
      // cúi xuống nắm tạ ở sàn; mỗi lần: đứng dậy, giữ, đặt xuống
      let up = lifting ? ease((p - 0.1) / 1.05) - ease((p - 1.85) / 1.15) : 0
      f.drop = lifting ? dip * (1 - up) : dip * on
      f.barDrop = dip * (1 - up)
      f.whip = 0.8 * up
      // từ lần thứ hai, `p` nhỏ vẫn còn bụi của lần vừa đặt xuống
      let since = p >= touchdown ? p - touchdown : k - grip >= rep ? p + rep - touchdown : dustTime
      if lifting, since < dustTime { f.landed = since }
    case .curl, .raise:
      f.amount = lifting ? ease(p / 1.0) - ease((p - 1.35) / 1.25) : 0
    }
    return f
  }
}
