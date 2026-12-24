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
  }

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
      f.amount = ease((r - 0.2) / 0.6) * (1 - ease((r - rest + 0.7) / 0.6))
      f.gesture = f.amount > 0 ? .hips : nil
      return f
    }
    f.gesture = move.gesture
    // tập vui và chăm chú; chỉ lần cuối mới nghiến răng. Mặt "chăm chú" có sẵn nhìn như đang cau có.
    f.expression = .happy
    let on = k < grip ? ease(k / grip) : k < work ? 1 : 1 - ease((k - work) / letGo)
    f.load = k < grip ? ease(k / (grip * 0.5)) : k < work ? 1 : 1 - ease((k - work - letGo * 0.5) / (letGo * 0.5))
    let lifting = k >= grip && k < work
    let p = lifting ? (k - grip).truncatingRemainder(dividingBy: rep) : 0
    // lần cuối nặng nhất
    if k >= work - rep, k < work { f.expression = .grit }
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
    case .curl, .raise:
      f.amount = lifting ? ease(p / 1.0) - ease((p - 1.35) / 1.25) : 0
    }
    return f
  }
}
