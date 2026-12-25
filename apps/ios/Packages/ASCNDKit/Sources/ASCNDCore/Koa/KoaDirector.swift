import Foundation

/// Koa's behaviour director in the room: each behaviour states why, when and for how long.
///
/// Đạo diễn hành vi của Koa trong phòng (29/10, phần 2) — thay cho đi dạo ngẫu nhiên.
///
/// Mỗi hành vi (`Behavior`) nói rõ: VÌ SAO (`why`), đi ĐÂU (`target`), NHÌN gì (`gaze`),
/// CẢM XÚC nào của hệ có sẵn (`expression` / `gesture`), ĐI kiểu gì (`style`), LÀM gì khi
/// tới (`action`), BAO LÂU (`duration`), XONG khi nào, và việc TIẾP THEO (`next`).
///
/// Bộ lập lịch: chấm điểm từng việc có thể làm theo khí sắc (`KoaCompanion.Affect`), khoảng
/// cách, độ mới và giờ giấc, cộng cooldown riêng và phạt lặp lại. Đứng yên lâu là bình thường
/// (`rest`), nhất là khi ít năng lượng. Yêu
/// cầu từ người dùng / sự kiện thật chỉ ngắt việc đang làm ở ĐIỂM AN TOÀN (hai chân chạm
/// sàn, không giữa cú nhảy) — không có hai việc giành điều khiển.
///
/// Mỗi khi bắt đầu một việc, cơ thể chuyển theo thứ tự: mắt → mặt → đầu → thân → chân.
public enum KoaDirector {
  public enum Kind: String, Sendable, Hashable, CaseIterable {
    /// (a) Mở phòng / chạm Koa: nhìn người xem trước, đi tới chỗ gần người xem, vui, ở lại.
    case greet
    /// (b) Diễn một cảnh ngắn trên bục (`KoaPlay`). Thay cho đi ra cây / sau kệ (Kiệt 24/12).
    case play
    /// (c) Tự hào — CHỈ khi có buổi tập hoàn thành thật hôm nay.
    case proud
    /// Người dùng chạm sàn: đi tới đó.
    case walkTo
    /// Về chỗ đứng gốc trên bục.
    case home
    /// Đứng yên (lâu cũng được), chỉ mắt / đầu sống.
    case rest
    /// Đứng tại chỗ, quay người nhìn một đồ vật rồi ngoái lại người xem.
    case lookAround
    /// Người xem vừa ghé lại / chạm lần nữa: chỉ nhìn, không đi, không làm trò.
    case notice
    /// Người dùng quay lại sau nhiều ngày không tập: mừng, không trách (`Moment.comeback`).
    case welcome
  }

  public enum Action: Sendable, Hashable {
    case none
    case perform(KoaPlay.Scene, KoaPlay.Visitor)
    /// Đứng trước người xem, vui.
    case friendly
    /// Tạo dáng tự hào (ta-da), rồi liếc bảng hạng.
    case proudPose
  }

  public struct Behavior: Sendable {
    public var kind: Kind
    public var why: String
    public var target: KoaRoomMap.Spot?
    public var anchor: KoaRoomMap.Anchor?
    public var gaze: KoaGaze.Target
    public var expression: KoaFlags.Expression?
    public var gesture: KoaGesture?
    public var style: KoaWalk.Style
    public var action: Action
    /// Ở lại bao lâu sau khi tới / làm xong (giây).
    public var duration: Double
    public var next: [Kind]
  }

  /// Ngữ cảnh mà app đưa vào mỗi khung.
  public struct Context: Sendable, Hashable {
    /// Koa đang đứng (ngồi thiền / cầm tạ thì không đi).
    public var canWalk = true
    /// Cảm xúc hiện tại là dáng ngồi (ngủ, thiền, cầm tạ): Koa phải về bục rồi mới ngồi, không
    /// ngồi ngay giữa sàn sau đồ đạc. `Frame.settled` báo đã về tới nơi.
    public var settle = false
    /// Giờ ngủ: chỗ về là cửa phòng ngủ thay vì bục.
    public var bedtime = false
    /// Khoảnh khắc thật chưa phản ứng (`KoaCompanion.Memory.moment`), một lần theo khoá.
    public var moment: KoaCompanion.Moment?
    /// Khí sắc hiện tại, tính từ ký ức.
    public var affect = KoaCompanion.Affect()
    /// Người xem đang không nhìn sân khấu (cuộn xuống đọc thẻ): Koa không đi lại, không kéo
    /// mắt khỏi nội dung — chỉ đứng, thở, chớp mắt.
    public var quiet = false
    /// Khuya (22–6 giờ): Koa trầm hơn, nghỉ lâu hơn, ít đi lại.
    public var night = false
    /// The exercise ball in the room as seen from the podium, and which small visitor suits the weather and the hour.
    ///
    /// Quả bóng của phòng nhìn từ chỗ Koa đứng, và vị khách hợp trời lúc này (`KoaPlay.Visitor.suited`).
    public var ball = KoaPlay.Ball.offstage
    public var guest = KoaPlay.Visitor.butterfly
    public init() {}
  }

  public enum Request: Sendable, Hashable {
    /// Mở phòng sau khi đi vắng / chạm Koa: chào đầy đủ. Vừa chào xong (`greetCooldown`) thì
    /// tự thành `.notice` — không chào đi chào lại.
    case greet
    /// Mở lại ngay sau khi rời phòng: chỉ nhìn.
    case notice
    case walkTo(KoaRoomMap.Spot)
    /// Có gì đổi ở đồ vật này (đổi số trên bảng, vừa dọn kệ): Koa ngoái nhìn.
    case look(String)
    /// Diễn ngay một cảnh (nút soát của bản Debug, test).
    case play(KoaPlay.Scene)
  }

  /// Một khung cho app vẽ.
  public struct Frame: Sendable {
    public var walk: KoaWalk.Pose?
    public var x: Double
    /// Chân trên màn (toạ độ phòng).
    public var screenY: Double
    public var depth: Double
    public var plane: KoaRoomMap.Plane
    public var scale: Double
    public var gaze: KoaGaze.Output
    public var expression: KoaFlags.Expression?
    /// Khẩu hình lúc nói — chỉ miệng, mắt giữ theo `expression` (app gán khi có bóng thoại).
    public var mouth: KoaFlags.Expression? = nil
    /// Đang có câu thoại: nét mặt của câu thắng nét mặt của bài tập (app gán).
    public var speaking = false
    public var gesture: KoaGesture?
    public var gestureAmount: Double
    /// Độ hiện của dáng của ngày (`gesture` truyền từ phòng, vd. hờn dỗi), 0…1: nhường dần
    /// khi đi hay khi hành vi có mặt / dáng riêng, rồi hiện lại dần — không bật tắt.
    public var dayAmount: Double
    /// Đang di chuyển thật (đi, nhảy, đang quay). `walk` có thể khác `nil` cả khi đứng yên
    /// mà người còn quay một bên.
    public var moving: Bool
    /// Lá cây rung (độ) — khi Koa lại gần / ngửi.
    public var plantSway: Double
    /// Koa đã tới chỗ cần tới (bục, hay cửa phòng ngủ) và đứng yên: dáng ngồi được hiện.
    public var settled: Bool
    /// Khung Koa bắt đầu phản ứng với khoảnh khắc này (app ghi vào ký ức).
    public var reacted: KoaCompanion.Moment?
    /// Đồng hồ của các nhịp nghỉ (thở, lắc tai gốc), ms: nhanh lên sau khi đi, không đều nhẹ.
    public var idleClock: Double
    /// The scene being performed: body motion, arms and props. Its face and gaze are already in `expression` and `gaze`.
    ///
    /// Cảnh đang diễn: thân, tay và đồ của cảnh; nét mặt và ánh nhìn đã nằm sẵn trong `expression`, `gaze`.
    public var play: KoaPlay.Frame? = nil
    public var scene: KoaPlay.Scene? = nil
    /// Arms of the answer to a touch; the scene's own arms win.
    ///
    /// Tay của phản ứng khi bị chạm (`KoaTapAct`).
    public var touchLimbs: KoaLimbs? = nil
    public var limbs: KoaLimbs? { play == nil ? touchLimbs : play?.limbs }
    /// Tiếng của cảnh trong khung này; cảnh bị ngắt thì `cut` để app tắt nhạc.
    public var sounds: [KoaPlay.Sound] = []
    public var cut = false
    // debug
    public var behavior: String
    public var why: String
    public var style: String
    public var target: KoaRoomMap.Spot?
    public var path: [KoaRoomMap.Spot]
  }

  enum Phase: Sendable, Hashable {
    /// Mắt → mặt → đầu → thân trước khi chân đi.
    case lead(Double)
    case travel
    /// Làm việc ở nơi đến; số giây đã làm.
    case act(Double)
    case dwell(Double)
  }

  struct Running: Sendable {
    var b: Behavior
    var phase: Phase
    var legs: [KoaRoomMap.Leg]
    var expressionOn = false
  }

  /// A scene under way. `left` counts the seconds since it was cut short, from the frame it was cut at.
  ///
  /// Cảnh đang diễn; `left` là số giây kể từ lúc bị ngắt, tính từ khung `from`.
  struct Playing: Sendable {
    let scene: KoaPlay.Scene
    let guest: KoaPlay.Visitor
    var t = 0.0
    var left: Double?
    var at = KoaPlay.Frame()
    /// Khung lúc bị ngắt.
    var from = KoaPlay.Frame()
  }

  /// Giữa hai lần chào đầy đủ (giây đồng hồ đạo diễn).
  static let greetCooldown = 45.0
  /// Sau khi người xem đặt Koa ở đâu: ở yên đó ít nhất chừng này giây.
  static let settleAfterUser = 25.0

  /// Vừa được chạm: chừng này giây Koa chú ý người xem, không tự đi.
  static let attentive = 12.0

  /// Cooldown riêng (giây).
  static let cooldowns: [Kind: Double] = [.play: 40, .lookAround: 18, .home: 20, .greet: 40, .rest: 0]

  /// Một cú giật tai: bật ra rồi rung nhẹ về chỗ (độ theo giây).
  enum KoaFlick {
    static let length = 0.42
    static func angle(_ t: Double) -> Double {
      let u = t / length
      guard u < 1 else { return 0 }
      return 8 * sin(Double.pi * 2 * u * 1.5) * exp(-3.5 * u)
    }
  }

  public struct Director: Sendable {
    public var walker: KoaWalk.Walker
    public var gaze: KoaGaze.State
    public private(set) var plane: KoaRoomMap.Plane = .stage
    var running: Running?
    var pending: Request?
    var rng: KoaGaze.Random
    var clock = 0.0
    var lastUser = -1000.0
    var lastRun: [Kind: Double] = [:]
    /// Lịch sử gần (để phạt lặp lại): hành vi, và đồ vật đã ghé.
    public private(set) var history: [Kind] = []
    public private(set) var visited: [String] = []
    /// Lần cuối xem từng đồ vật (đồng hồ đạo diễn).
    var seenAt: [String: Double] = [:]
    var expression: KoaFlags.Expression?
    var gesture: KoaGesture?
    var gestureAmount = 0.0
    var gestureWant = 0.0
    var dayAmount = 1.0
    var plantKick: Double?
    /// Phía bị chạm của cây: 1 = từ bên trái (lá ngả sang phải trước), −1 = từ bên phải.
    var plantSide = 1.0
    /// Khoảnh khắc đã phản ứng trong lần chạy này (app ghi ký ức sau một khung).
    var reacted: Set<KoaCompanion.Moment> = []
    var fresh: KoaCompanion.Moment?
    var lastTouch = -1000.0
    /// Đã ngồi xuống (`Context.settle`): giữ tới khi hết dáng ngồi, không đứng lên ngồi xuống
    /// mỗi lần người nhích nhẹ.
    var seated = false
    var seatedForBed = false
    /// Sau khi đi / nhảy, 0…1: thở nhanh rồi lắng dần.
    public private(set) var exertion = 0.0
    var idleClock = 0.0
    var nextFlick = 5.0
    var flick: (left: Bool, t: Double)?
    var playing: Playing?
    /// Lần cuối diễn từng cảnh (đồng hồ đạo diễn), để cảnh lâu chưa diễn được ưu tiên.
    var playedAt: [KoaPlay.Scene: Double] = [:]
    var cutNow = false

    public init(seed: UInt64 = 7) {
      walker = KoaWalk.Walker(
        x: KoaRoomMap.stageMark.x, y: KoaRoomMap.stageMark.d, elevation: KoaRoomMap.stageHeight)
      gaze = KoaGaze.State(seed: seed)
      rng = KoaGaze.Random(seed: seed &* 31)
    }

    public var current: Kind? { running?.b.kind }
    /// Cảnh đang diễn (không tính lúc đang thu dọn vì bị ngắt).
    public var scene: KoaPlay.Scene? { playing.flatMap { $0.left == nil ? $0.scene : nil } }

    /// Hai chân trên sàn, và cảnh đang diễn dừng được ở khung này.
    var free: Bool { walker.atSafePoint && (playing.map { $0.left != nil || KoaPlay.canLeave($0.scene, $0.at) } ?? true) }

    /// Ngắt cảnh: từ đây chân hạ về bục, đồ của cảnh tự rời đi.
    mutating func cutScene() {
      guard playing != nil, playing!.left == nil else { return }
      playing!.left = 0
      playing!.from = playing!.at
      cutNow = true
    }

    /// Yêu cầu từ người dùng / sự kiện thật. Việc đang làm chỉ nhường ở điểm an toàn.
    public mutating func request(_ r: Request) {
      // chạm liên tục khi đang chào: không chồng thêm
      if r == .greet || r == .notice, running?.b.kind == .greet { return }
      if r == .greet || r == .notice { lastTouch = clock }
      if r == .greet, let t = lastRun[.greet], clock - t < greetCooldown {
        pending = .notice
        return
      }
      pending = r
    }

    /// Người xem đang chạm / kê tay lên Koa: chú ý tới họ, không tự đi chỗ khác.
    public mutating func interacted() { lastTouch = clock }
    public mutating func blink() { gaze.blinkNow() }
    /// Look at the viewer before talking to them.
    ///
    /// Sắp nói thì nhìn người xem, không nói chuyện với chậu cây (22/12, đề xuất 4.3).
    public mutating func attend() {
      gaze.look(.user, from: (walker.x, walker.y - walker.elevation), turn: walker.pose.turn)
    }

    /// Người xem chạm vào cây (04/11): lá rung, ngả ra xa phía ngón tay trước.
    /// `fromLeft`: chạm bên trái thân cây.
    public mutating func touchPlant(fromLeft: Bool) {
      plantKick = clock
      plantSide = fromLeft ? 1 : -1
    }

    /// Nhớ lại đồ vật đã ghé trước khi rời phòng.
    public mutating func recall(visited v: [String]) {
      visited = v
      for name in v { seenAt[name] = clock - 60 }
    }

    /// Đứng ngay ở một chỗ (Giảm chuyển động, trở lại phòng).
    public mutating func place(_ s: KoaRoomMap.Spot) {
      let p = KoaRoomMap.clamp(s)
      plane = p.plane
      walker.place(at: p.x, p.d, elevation: p.plane == .stage ? KoaRoomMap.stageHeight : 0)
      running = nil
      pending = nil
      cutNow = playing != nil
      playing = nil
    }

    // MARK: Lập lịch

    public func spot() -> KoaRoomMap.Spot { KoaRoomMap.Spot(plane, walker.x, walker.y) }

    /// Phạt lặp lại nhẹ: phạt nặng theo danh sách gần đây làm chuỗi việc thành một vòng cố định
    /// (30/10: 6 bước lặp mãi, xoay đúng thứ tự đồ vật).
    static func penalty(_ x: Kind, in list: [Kind]) -> Double {
      if list.last == x { return 0.35 }
      return list.suffix(3).contains(x) ? 0.75 : 1
    }

    /// Độ mới của một đồ vật theo thời gian thật: vừa xem thì nhạt, sau ~4 phút mới như lần đầu.
    func novelty(_ a: KoaRoomMap.Anchor) -> Double {
      if visited.last == a.name { return 0.1 }
      guard let t = seenAt[a.name] else { return 1 }
      return min(1, 0.15 + (clock - t) / 240)
    }

    func onCooldown(_ k: Kind) -> Bool {
      guard let t = lastRun[k] else { return false }
      return clock - t < (cooldowns[k] ?? 0)
    }

    /// Chỗ nghỉ của Koa: sân khấu, trừ lúc tới giờ đi ngủ.
    func restSpot(_ ctx: Context) -> KoaRoomMap.Spot {
      if ctx.settle { return ctx.bedtime ? KoaRoomMap.door : KoaRoomMap.stageMark }
      return KoaRoomMap.stageMark
    }

    /// Đang đứng ở chỗ cần về lúc tới giờ ngồi.
    func atSpot(_ s: KoaRoomMap.Spot) -> Bool {
      plane == s.plane && hypot(walker.x - s.x, walker.y - s.d) <= 12
    }

    /// Đồ vật này hấp dẫn cỡ nào lúc này: khí sắc trung tính thì như nhau, mỗi món được ưu tiên
    /// theo một khí sắc riêng.
    func interest(_ a: KoaRoomMap.Anchor, _ ctx: Context) -> Double {
      let e = ctx.affect
      switch a.action {
      case .inspect: return (0.8 + 0.8 * e.pride + (e.energy > 0.7 ? 0.3 : 0)) * (e.calm ? 0.5 : 1)
      case .read: return 0.8 + 1.2 * e.pride
      case .gaze: return 0.8 + max(0, 0.6 - e.energy) + (e.calm ? 0.6 : 0) + (ctx.night ? 0.4 : 0)
      case .sniff: return 0.8 + (e.calm ? 0.3 : 0)
      }
    }

    /// Điểm của một đồ vật để ngoái nhìn.
    func score(_ a: KoaRoomMap.Anchor, _ ctx: Context) -> Double { interest(a, ctx) * novelty(a) }

    /// How much Koa feels like performing a scene now: nothing strenuous when it is late, on a rest day or when energy is
    /// low, and the scene seen longest ago comes first.
    ///
    /// Muốn diễn cảnh này cỡ nào: khuya, ngày nghỉ hay ít sức thì không diễn cảnh tốn sức; cảnh lâu chưa diễn được ưu tiên.
    func score(_ s: KoaPlay.Scene, _ ctx: Context) -> Double {
      let e = ctx.affect
      if s.isIntense, ctx.night || e.calm || e.energy < 0.4 { return 0 }
      if s == .groove, ctx.night || e.energy < 0.25 { return 0 }
      let fresh = playedAt[s].map { min(1, 0.1 + (clock - $0) / 300) } ?? 1
      switch s {
      case .rope, .ball: return fresh * (0.7 + 0.5 * e.energy)
      case .flip: return fresh * (0.6 + 0.4 * e.energy + 0.6 * e.pride)
      case .groove: return fresh * (0.8 + 0.4 * e.warmth)
      case .visitor: return fresh * (0.8 + (e.calm ? 0.4 : 0))
      }
    }

    mutating func make(_ k: Kind, ctx: Context, anchor: KoaRoomMap.Anchor? = nil, scene: KoaPlay.Scene? = nil) -> Behavior? {
      let here = spot()
      switch k {
      case .greet:
        return Behavior(
          kind: .greet, why: "người xem vừa mở phòng / chạm Koa", target: KoaRoomMap.user, anchor: nil, gaze: .user,
          expression: .grin, gesture: nil, style: .friendly, action: .friendly, duration: rng.range(6, 10),
          next: [.rest, .play])
      case .notice:
        return Behavior(
          kind: .notice, why: "người xem ghé lại", target: nil, anchor: nil, gaze: .user, expression: nil,
          gesture: nil, style: .adjust, action: .none, duration: rng.range(2.5, 4), next: [.rest])
      case .proud:
        // kỷ lục: rạng rỡ hơn buổi tập thường. Lên hạng mới bật nhảy (`cheer` là dáng giữa không
        // trung, giữ lâu thành lơ lửng nên chỉ vài giây)
        let up = ctx.moment == .rankUp, big = up || ctx.moment == .record
        return Behavior(
          kind: .proud, why: big ? "kỷ lục / lên hạng thật" : "có buổi tập hoàn thành thật hôm nay",
          target: KoaRoomMap.stageMark, anchor: nil, gaze: .user, expression: big ? .delighted : .grin,
          gesture: up ? .cheer : .taDa, style: .purposeful, action: .proudPose,
          duration: up ? rng.range(0.8, 1.4) : rng.range(4, 6), next: [.rest])
      case .welcome:
        return Behavior(
          kind: .welcome, why: "người dùng quay lại sau mấy ngày", target: KoaRoomMap.user, anchor: nil, gaze: .user,
          expression: .happy, gesture: nil, style: .friendly, action: .friendly, duration: rng.range(5, 8),
          next: [.rest])
      case .play:
        guard let scene else { return nil }
        return Behavior(
          kind: .play, why: "diễn cảnh \(scene.rawValue)", target: KoaRoomMap.stageMark, anchor: nil, gaze: .user,
          expression: nil, gesture: nil, style: .friendly, action: .perform(scene, ctx.guest), duration: 0.4, next: [.rest])
      case .home:
        let t = restSpot(ctx)
        guard hypot(here.x - t.x, here.d - t.d) > 12 || plane != t.plane else { return nil }
        return Behavior(
          kind: .home, why: ctx.settle ? "tới giờ ngồi, về bục" : "về chỗ nghỉ", target: t, anchor: nil, gaze: .ahead,
          // đi về ngủ: lim dim, không nhắm mắt mà đi
          expression: ctx.settle && ctx.bedtime ? .sleepy : nil, gesture: nil, style: .relaxed, action: .none, duration: rng.range(1, 2), next: [.rest])
      case .rest:
        // đứng cạnh cửa sổ thì nhìn ra ngoài; vừa được chạm thì nhìn người xem
        let window = KoaRoomMap.anchor("window")
        let byWindow = window.map { plane == $0.stand.plane && hypot(here.x - $0.stand.x, here.d - $0.stand.d) < 30 } ?? false
        let social = clock - lastTouch < attentive || rng.next() < 0.45 + 0.45 * ctx.affect.warmth
        let g: KoaGaze.Target =
          byWindow && !social ? .point(x: window!.look.x, y: window!.look.y) : social ? .user : .ahead
        let calmer = 1 + (ctx.night ? 1 : 0) + max(0, 0.6 - ctx.affect.energy) * 2
        return Behavior(
          kind: .rest, why: "đứng nghỉ", target: nil, anchor: nil, gaze: g,
          expression: nil, gesture: nil, style: .casual, action: .none, duration: rng.range(16, 34) * calmer,
          next: [.rest, .play, .lookAround, .home])
      case .lookAround:
        guard let a = anchor else { return nil }
        return Behavior(
          kind: .lookAround, why: "nhìn quanh: \(a.name)", target: nil, anchor: a, gaze: .point(x: a.look.x, y: a.look.y),
          expression: nil, gesture: nil, style: .adjust, action: .none, duration: rng.range(2, 3.5), next: [.rest])
      case .walkTo:
        return nil
      }
    }

    mutating func pick(ctx: Context, after: Behavior?) -> Behavior? {
      var kinds = (after?.next ?? [.rest, .play]).filter { !onCooldown($0) }
      if !ctx.canWalk || ctx.quiet { kinds = kinds.filter { $0 == .rest || $0 == .lookAround } }
      // sân khấu khuất / vừa được đặt chỗ / vừa được chạm: ở yên, không tự đi
      if ctx.quiet || clock - lastUser < settleAfterUser || clock - lastTouch < attentive { kinds = [.rest] }
      if kinds.isEmpty { kinds = [.rest] }
      // Nghỉ thì nghỉ trên bục (Kiệt 23/12: "sao koa đứng lủi thủi 1 góc vậy"): lỡ đứng dưới sàn thì
      // về, kể cả lúc khuya hay vừa được chạm. Chỗ người dùng vừa đặt Koa thì ở lại hết `settleAfterUser`.
      if ctx.canWalk, !ctx.quiet, !ctx.settle, plane == .floor, clock - lastUser >= settleAfterUser { kinds = [.home] }
      let e = ctx.affect
      let night = ctx.night ? 0.4 : 1.0
      var best: (Kind, KoaRoomMap.Anchor?, Double)?
      var show: KoaPlay.Scene?
      func consider(_ k: Kind, _ a: KoaRoomMap.Anchor?, _ v: Double, _ noise: Double) {
        let w = v * Self.penalty(k, in: history) * noise
        if w > (best?.2 ?? 0) { best = (k, a, w) }
      }
      for k in kinds {
        switch k {
        case .rest:
          // nghỉ nối nghỉ được, nhưng lâu quá thì cũng muốn nhúc nhích (trừ khi rất ít sức)
          let long = history.suffix(3) == [.rest, .rest, .rest] && e.energy > 0.4 ? 0.5 : 1
          consider(k, nil, (1.0 + 1.2 * (1 - e.energy) + (e.calm ? 0.4 : 0)) * long, rng.range(0.55, 1.45))
        case .play:
          for s in KoaPlay.Scene.allCases {
            let was = best?.2
            consider(k, nil, score(s, ctx) * (0.6 + e.energy) * night, rng.range(0.55, 1.45))
            if best?.2 != was { show = s }
          }
        case .lookAround:
          for a in KoaRoomMap.anchors {
            consider(k, a, score(a, ctx) * 0.5 * night, rng.range(0.55, 1.45))
          }
        case .home:
          let t = restSpot(ctx), here = spot()
          let away = hypot(here.x - t.x, here.d - t.d) > 12 || plane != t.plane
          if away { consider(k, nil, 0.7 + 0.8 * (1 - e.energy), rng.range(0.55, 1.45)) }
        default: break
        }
      }
      return best.flatMap { make($0.0, ctx: ctx, anchor: $0.1, scene: show) } ?? make(.rest, ctx: ctx)
    }

    mutating func start(_ b: Behavior) {
      cutScene()
      var legs: [KoaRoomMap.Leg] = []
      if let t = b.target {
        let here = spot()
        let goal = KoaRoomMap.clamp(t)
        if goal.plane != plane || hypot(goal.x - here.x, goal.d - here.d) > 2 { legs = KoaRoomMap.route(from: here, to: goal) }
      }
      // gần thì bước chỉnh chỗ, không cần "đi"
      var b = b
      if let t = b.target, plane == t.plane, hypot(t.x - walker.x, t.d - walker.y) < 24, b.kind != .greet {
        b.style = .adjust
      }
      running = Running(b: b, phase: .lead(0), legs: legs)
      lastRun[b.kind] = clock
      history.append(b.kind)
      if history.count > 8 { history.removeFirst(history.count - 8) }
      if let a = b.anchor {
        seenAt[a.name] = clock
        if b.kind == .lookAround {
          visited.append(a.name)
          if visited.count > 6 { visited.removeFirst(visited.count - 6) }
        }
      }
      walker.tuning.apply(b.style)
      // mắt trước tiên
      gaze.look(b.gaze, from: (walker.x, walker.y - walker.elevation), turn: walker.pose.turn)
      gestureWant = 0
    }

    // MARK: Khung

    public mutating func step(_ dt: Double, ctx: Context) -> Frame {
      clock += dt
      fresh = nil
      cutNow = false
      if ctx.moment == nil { reacted = [] }
      // chuyện thật vừa xảy ra: ngắt việc đang làm ở điểm an toàn, một lần. Sân khấu khuất thì
      // đợi người xem quay lại, ăn mừng cho không ai xem là vô nghĩa
      if let m = ctx.moment, !reacted.contains(m), ctx.canWalk, !ctx.quiet, free {
        if let b = make(m == .comeback ? .welcome : .proud, ctx: ctx) {
          pending = nil
          reacted.insert(m)
          fresh = m
          start(b)
        }
      }
      // tới giờ ngồi: đi về bục trước, không ngồi tại chỗ (Kiệt 30/10). Khuất thì đợi
      let rest = restSpot(ctx)
      // đang ngồi trên bục mà tới giờ ngủ: chỗ nghỉ đã đổi, phải đứng dậy đi tới đó
      if ctx.bedtime != seatedForBed { seated = false }
      seatedForBed = ctx.bedtime
      seated = ctx.settle && (seated || (atSpot(rest) && !walker.isMoving && playing == nil))
      if ctx.settle, !atSpot(rest), !ctx.quiet, free, running?.b.kind != .home, let b = make(.home, ctx: ctx) {
        pending = nil
        start(b)
      }
      // người xem chạm Koa, sân khấu khuất, hay tới giờ ngồi: thôi diễn
      if scene != nil, clock - lastTouch < 0.5 || ctx.quiet || !ctx.canWalk || ctx.settle, free {
        cutScene()
        running = nil
      }
      // yêu cầu: chỉ nhận ở điểm an toàn
      if let r = pending, free {
        pending = nil
        switch r {
        case .greet: if let b = make(.greet, ctx: ctx), ctx.canWalk { start(b) } else { gaze.look(.user, from: (walker.x, walker.y), turn: 0) }
        case .notice: if let b = make(.notice, ctx: ctx) { start(b) }
        case .look(let name):
          if let a = KoaRoomMap.anchor(name), let b = make(.lookAround, ctx: ctx, anchor: a) { start(b) }
        case .play(let s):
          if ctx.canWalk, let b = make(.play, ctx: ctx, scene: s) { start(b) }
        case .walkTo(let s):
          if ctx.canWalk {
            lastUser = clock
            let far = hypot(s.x - walker.x, s.d - walker.y) > 60 || s.plane != plane
            start(
              Behavior(
                kind: .walkTo, why: "người xem chạm sàn", target: s, anchor: nil, gaze: .point(x: s.x, y: KoaRoomMap.screenY(s)),
                expression: nil, gesture: nil, style: far ? .purposeful : .casual, action: .none,
                duration: rng.range(1.5, 3), next: [.rest, .lookAround]))
          }
        }
      }
      if running == nil, let b = pick(ctx: ctx, after: nil) { start(b) }
      if var r = running { advance(&r, dt, ctx: ctx) }

      // đứng yên: trọng tâm dịch rất chậm, hai nhịp lệch nhau để không đều như máy
      walker.idleShift = 0.9 * sin(clock * 0.53) * (0.6 + 0.4 * sin(clock * 0.19 + 1.3)) * (1 - min(1, walker.weight * 2))
      walker.step(dt)
      exertion = max(0, min(1, exertion + dt * (walker.isHopping ? 0.5 : walker.speed > 4 ? 0.14 : -0.05)))
      // nhịp nghỉ: thở nhanh sau khi đi rồi lắng, chậm khi ít năng lượng, và không đều nhẹ để
      // vòng lặp của bản vẽ không lộ
      let drift = 0.08 * sin(clock * 0.37) * sin(clock * 0.11 + 0.7)
      idleClock += dt * 1000 * (0.9 + 0.2 * ctx.affect.energy + 0.5 * exertion + drift)
      // gesture hiện dần / tắt dần
      // dáng của ngày tắt hẳn rồi dáng của hành vi mới hiện — hai dáng không chồng nhau
      let acting = expression != nil || gesture != nil || playing != nil
      let dayWant = acting ? 0 : 1 - walker.weight * 0.85
      dayAmount += (dayWant - dayAmount) * min(1, 8 * dt)
      let want = dayAmount < 0.05 ? gestureWant : min(gestureWant, gestureAmount)
      gestureAmount += (want - gestureAmount) * min(1, 5 * dt)
      if gestureAmount < 0.01, gestureWant == 0 { gesture = nil }

      let head = (walker.x, walker.y - walker.elevation)
      let g = gaze.step(dt, koa: head, turn: walker.pose.turn)
      // lá cây: rung khi Koa đi sát, ngửi, hay người xem chạm (04/11: từng lá theo `StudioScene.leafAngle`).
      // `sway` là thời gian từ lúc chạm, mang dấu của phía bị chạm; bậc 1/30 giây để bộ nhớ đệm kế
      // hoạch vẽ của phòng dùng lại được
      var sway = 0.0
      if let k = plantKick {
        let t = clock - k
        sway = plantSide * max(1, (t * 30).rounded()) / 30
        if t > StudioScene.leafSettle { plantKick = nil }
      }
      if plane == .floor, hypot(walker.x - 300, walker.y - 378) < 34, walker.speed > 4, plantKick == nil {
        plantKick = clock
        plantSide = walker.x < 300 ? 1 : -1
      }
      var p = walker.pose
      // tai: dựng khi tự hào, hơi cụp khi ít năng lượng; thỉnh thoảng giật một bên, không đều
      let ears = 3 * max(0, 0.6 - ctx.affect.energy) - 2.5 * ctx.affect.pride
      p.earLeft = ears
      p.earRight = ears
      nextFlick -= dt
      if nextFlick <= 0, flick == nil, walker.speed < 1 {
        flick = (rng.next() < 0.5, 0)
        nextFlick = rng.range(4, 16)
      }
      if var f = flick {
        f.t += dt
        let a = KoaFlick.angle(f.t)
        if f.left { p.earLeft += a } else { p.earRight += a }
        flick = f.t < KoaFlick.length ? f : nil
      }
      let sounds = perform(dt, ctx: ctx)
      if let play = playing?.at { p = p.adding(play.pose) }
      var path: [KoaRoomMap.Spot] = []
      for leg in running?.legs ?? [] {
        switch leg {
        case .walk(let pts): path += pts
        case .hop(let a, let b): path += [a, b]
        }
      }
      var out = Frame(
        // còn quay một bên thì vẫn đưa dáng xuống: bỏ dáng ngay lúc dừng quay làm mặt / tai /
        // bụng bật về giữa một khung, rồi bật lại khi quay về (Kiệt 30/10: "bị giật")
        walk: p, x: walker.x, screenY: walker.y - walker.elevation, depth: walker.y,
        plane: plane, scale: walker.scale, gaze: g, expression: seated ? nil : expression, gesture: gesture,
        gestureAmount: gestureAmount, dayAmount: dayAmount, moving: walker.isMoving, plantSway: sway,
        settled: seated || (!ctx.settle && atSpot(KoaRoomMap.stageMark)),
        reacted: fresh, idleClock: idleClock, behavior: running?.b.kind.rawValue ?? "-",
        why: running?.b.why ?? "", style: walker.tuning.style.name, target: running?.b.target, path: path)
      out.sounds = sounds
      out.cut = cutNow
      if let now = playing {
        out.play = now.at
        out.scene = now.scene
        // vào cảnh thì ánh nhìn chuyển dần sang việc đang làm, ra thì trả dần
        let k = now.left.map { 1 - KoaPlay.ease($0 / 0.42) } ?? KoaPlay.ease(now.t / 0.35)
        if let look = now.at.look {
          func mix(_ a: KoaMath.Gaze, _ far: Double) -> KoaMath.Gaze {
            KoaMath.Gaze(x: a.x + (look.x * far - a.x) * k, y: a.y + (look.y * far - a.y) * k, k: a.k)
          }
          out.gaze.eyes = mix(g.eyes, 1)
          out.gaze.head = mix(g.head, 0.8)
        }
        if now.left == nil, !seated { out.expression = now.at.expression }
      }
      return out
    }

    /// Một khung của cảnh đang diễn; trả tiếng vừa tới lượt.
    mutating func perform(_ dt: Double, ctx: Context) -> [KoaPlay.Sound] {
      guard var now = playing else { return [] }
      if let s = now.left {
        now.left = s + dt
        now.at = KoaPlay.leave(now.from, after: s + dt, ball: ctx.ball)
        playing = s + dt >= KoaPlay.leaving ? nil : now
        return []
      }
      let was = now.t
      now.t += dt
      now.at = KoaPlay.frame(now.scene, at: min(now.t, now.scene.length), ball: ctx.ball, guest: now.guest)
      if now.scene.isIntense { exertion = min(1, exertion + dt * 0.11) }
      playing = now.t >= now.scene.length ? nil : now
      return KoaPlay.sounds(now.scene, from: was, to: now.t)
    }

    mutating func advance(_ r: inout Running, _ dt: Double, ctx: Context) {
      let b = r.b
      switch r.phase {
      case .lead(let t0):
        let t = t0 + dt
        // mặt (0,15 s) → đầu (lò xo của gaze đang theo) → thân (0,35 s) → chân (0,55 s)
        if t >= 0.15, !r.expressionOn {
          r.expressionOn = true
          expression = b.expression
        }
        if t >= 0.35, t0 < 0.35 {
          let dir = turnToward(b)
          if let dir { walker.turnInPlace(to: dir) }
        }
        if t >= 0.55 {
          r.phase = r.legs.isEmpty ? .act(0) : .travel
          if !r.legs.isEmpty { startLeg(&r) }
        } else {
          r.phase = .lead(t)
        }
      case .travel:
        let busy = walker.target != nil || walker.isHopping || walker.speed > 0.5
        if !busy {
          if !r.legs.isEmpty { r.legs.removeFirst() }
          if r.legs.isEmpty {
            r.phase = .act(0)
            // tới nơi: quay về phía đích nhìn
            walker.faceTurn = turnToward(b)
          } else {
            startLeg(&r)
          }
        }
      case .act(let t0):
        let t = t0 + dt
        // cảnh vừa bị ngắt còn đang thu dọn: đợi xong mới diễn cảnh mới
        if case .perform = b.action, t0 == 0, playing != nil { break }
        act(b, t0, t)
        r.phase = t >= actLength(b) ? .dwell(0) : .act(t)
      case .dwell(let t0):
        let t = t0 + dt
        // ở lại: dáng biểu cảm (nếu có) hiện dần; chỉ mắt / đầu sống
        if b.gesture != nil {
          gesture = b.gesture
          gestureWant = 1
        }
        if t >= b.duration {
          // xong: dáng tắt dần, mặt về cảm xúc của ngày, mặt quay về người xem
          gestureWant = 0
          expression = nil
          walker.faceTurn = nil
          lastRun[b.kind] = clock
          running = nil
          if let next = pick(ctx: ctx, after: b) { start(next) }
          return
        }
        r.phase = .dwell(t)
      }
      running = r
    }

    func actLength(_ b: Behavior) -> Double {
      switch b.action {
      case .none: return 0.3
      case .friendly: return 1.2
      case .proudPose: return 1.6
      case .perform(let scene, _): return scene.length
      }
    }

    /// Hành động ở nơi đến: nhìn, nghiêng đầu, ngoái lại — mỗi đoạn một đích nhìn.
    mutating func act(_ b: Behavior, _ t0: Double, _ t: Double) {
      func at(_ s: Double) -> Bool { t0 < s && t >= s }
      let koa = (walker.x, walker.y - walker.elevation)
      let turn = walker.pose.turn
      switch b.action {
      case .none:
        if b.kind == .lookAround, at(0.1) { gaze.glance(at: b.gaze, koa: koa, turn: turn, for: 1.2) }
      case .friendly:
        if at(0) {
          walker.faceTurn = 0
          gaze.look(.user, from: koa, turn: turn)
        }
      case .proudPose:
        if at(0) {
          walker.faceTurn = 0
          gaze.look(.user, from: koa, turn: turn)
          gesture = b.gesture
          gestureWant = 1
        }
        // liếc bảng hạng rồi về người xem
        if at(1.0) { gaze.glance(at: .point(x: 321 + StudioScene.boardShift, y: 276 + StudioScene.boardLift), koa: koa, turn: turn, for: 0.6) }
      case .perform(let scene, let guest):
        if t0 == 0 {
          walker.faceTurn = 0
          playing = Playing(scene: scene, guest: guest)
          playedAt[scene] = clock
        }
      }
    }

    /// Hướng quay về phía đích (đích nhìn hay chỗ đến), `nil` = nhìn thẳng.
    func turnToward(_ b: Behavior) -> Double? {
      let tx: Double
      switch b.gaze {
      case .user: return 0
      case .ahead:
        guard let t = b.target else { return nil }
        tx = t.x
      case .point(let x, _): tx = x
      }
      let dx = tx - walker.x
      if abs(dx) < 10 { return 0 }
      return max(-0.8, min(0.8, dx / 60))
    }

    mutating func startLeg(_ r: inout Running) {
      guard let leg = r.legs.first else { return }
      switch leg {
      case .walk(let pts):
        guard let last = pts.last else { return }
        walker.walk(via: pts.dropLast().map { ($0.x, $0.d) }, to: last.x, last.d)
        plane = last.plane
      case .hop(_, let to):
        walker.hop(to: to.x, to.d, elevation: to.plane == .stage ? KoaRoomMap.stageHeight : 0)
        plane = to.plane
      }
    }
  }
}
