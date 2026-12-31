import ASCNDCore
import Observation
import SwiftUI
import os

/// Signpost của Koa (30/10): Instruments › os_signpost / Points of Interest, phân loại "Koa".
/// Bao từng bước đạo diễn (`director`) và từng lần dựng hình (`figure`). Gần như không tốn gì
/// khi không ghi.
enum KoaSignpost {
  static let poster = OSSignposter(subsystem: "com.ascnd.fitnessos", category: "Koa")
}

/// Koa có ý định trong phòng (29/10, phần 2): giữ `KoaDirector.Director` giữa các khung
/// của `TimelineView` (như `KoaClock` — ô nhớ, không phải trạng thái của view). Đạo diễn
/// quyết định Koa làm gì; view chỉ vẽ `Frame` của khung hiện tại.
@MainActor @Observable
final class KoaDirectorDriver {
  @ObservationIgnored private(set) var director = KoaDirector.Director(seed: UInt64.random(in: 1...UInt64.max))
  @ObservationIgnored private var last: Double?
  @ObservationIgnored private(set) var frame: KoaDirector.Frame?
  /// Ngữ cảnh của khung tới (app cập nhật).
  @ObservationIgnored var context = KoaDirector.Context()
  /// Có chuyển động thấy được (đi, nhảy, chớp mắt, mắt / đầu đang chuyển, dáng đang đổi, lá
  /// rung, vừa chạm Koa): đồng hồ theo tốc độ màn (120 khung / giây trên ProMotion — Kiệt 03/12).
  /// Còn lại (thở, nhún nhẹ khi đứng — vài phần mười điểm ảnh mỗi khung) 30 là đủ, không thấy
  /// khác, đỡ pin. Giữ nhịp nhanh thêm 0,25 giây sau chuyển động cuối để không nhấp nháy giữa hai
  /// nhịp. Chỉ đổi khi trạng thái đổi.
  private(set) var moving = false
  /// Koa đang ở chỗ gốc trên bục, dáng ngồi của cảm xúc được hiện (đọc trong `body`).
  private(set) var settled = true
  /// Koa đang ở bục hay sàn: gắn vào định danh sân khấu cho test giao diện.
  private(set) var plane = KoaRoomMap.Plane.stage
  /// Câu Koa đang nói; bóng thoại đọc chỗ này.
  private(set) var speech: KoaTalk.Beat?
  /// Co giãn khi nhảy và tiếp đất.
  @ObservationIgnored private(set) var squash = KoaSquash()
  /// Mặt của ngày: chỗ dựa khi Koa không làm gì.
  @ObservationIgnored var dayFace = KoaFlags.Expression.happy
  /// Câu chữ của một nhịp, có số thật; `nil` = không nói được câu này.
  @ObservationIgnored var lineOf: ((KoaTalk.Beat) -> String?)?
  @ObservationIgnored private var rest = KoaTalk.Rest()
  @ObservationIgnored private var talkStart = 0.0
  @ObservationIgnored private var talkPlan: KoaTalk.Schedule?
  @ObservationIgnored private var talkGreeting = false
  /// Chưa nói câu nào trong lần ghé này: mặt khác thường thì câu đầu giải thích nó (21/12).
  @ObservationIgnored private var talkOpening = false
  @ObservationIgnored private var talkLog = KoaTalk.Log(day: "")
  /// Đã tới chỗ đi ngủ. Tách khỏi `settled`: Koa đứng ở bục cũng là `settled`, nhưng phải đi tới đã.
  private(set) var inBed = false
  /// Lá cây đang rung (phòng vẽ sẵn bỏ phần từ chậu cây trở lên, lớp trên vẽ phần ấy).
  private(set) var swaying = false
  @ObservationIgnored private var lively = 0.0
  @ObservationIgnored private var boostUntil = 0.0
  @ObservationIgnored private var prevGaze: KoaGaze.Output?

  /// Người dùng chạm / kê lên Koa: phản ứng (nhảy, nhìn theo ngón tay) chạy theo tốc độ màn,
  /// và Koa chú ý tới họ thay vì tự đi chỗ khác.
  func boost() {
    boostUntil = Date.now.timeIntervalSinceReferenceDate + 1.5
    if !moving { moving = true }
    director.interacted()
  }

  /// Người xem chạm vào khóm lá: lá rung (đồng hồ theo tốc độ màn để lá lắc mượt).
  func touchPlant(fromLeft: Bool) {
    director.touchPlant(fromLeft: fromLeft)
    boostUntil = Date.now.timeIntervalSinceReferenceDate + StudioScene.leafSettle
    if !moving { moving = true }
  }

  // MARK: Ký ức

  @ObservationIgnored private var memory = KoaCompanion.Memory()
  @ObservationIgnored private var facts: KoaCompanion.Facts?
  @ObservationIgnored private var owner: String?
  @ObservationIgnored private var affectAt = 0.0

  private static func key(_ userId: String) -> String { "koa.companion.\(userId)" }

  /// Sự thật mới của ngày. Lần đầu theo tài khoản: đọc ký ức, Koa đứng lại chỗ cũ nếu vừa rời đi.
  func sync(_ f: KoaCompanion.Facts?, userId: String) {
    guard let f, !userId.isEmpty else { return }
    let now = Date.now.timeIntervalSince1970
    if owner != userId {
      owner = userId
      memory =
        UserDefaults.standard.data(forKey: Self.key(userId))
        .flatMap { try? JSONDecoder().decode(KoaCompanion.Memory.self, from: $0) } ?? .init()
      // giờ ngủ: Koa đã nằm sẵn trên giường (phòng đặt ở cửa phòng ngủ khi mở) — ký ức về muộn không được
      // kéo Koa về chỗ đứng cũ, không thì mỗi lần mở phòng Koa lại đi bộ sang ngủ từ đầu (21/12, video Kiệt)
      if !context.bedtime, let s = memory.resumeSpot(at: now) { place(s) }
      director.recall(visited: memory.visited)
    }
    memory.observe(f)
    // Mặt đổi sang một nét khác thường ngay lúc người xem đang ở phòng (tới giờ tập, buồn ngủ, xong hết việc):
    // nói lý do sớm, không để Koa đổi mặt mà im (Kiệt 21/12).
    if let old = facts, let why = KoaTalk.explains(f), why != KoaTalk.explains(old), !talkLog.today(f.day).said.contains(why) {
      talkPlan?.hurry(at: Date.timeIntervalSinceReferenceDate)
    }
    facts = f
    feel(now)
  }

  /// Khí sắc phai theo giờ thật: tính lại từ ký ức, không giữ trong trạng thái view.
  private func feel(_ now: Double) {
    affectAt = now
    guard let facts else { return }
    context.affect = memory.affect(facts, at: now)
    context.moment = memory.moment(facts)
    #if DEBUG
      if let forcedMoment { context.moment = forcedMoment }
    #endif
  }

  /// Được chạm: gần gũi hơn một chút.
  func touched() {
    guard let facts else { return }
    let now = Date.now.timeIntervalSince1970
    memory.touched(facts, at: now)
    feel(now)
  }

  /// Ghi ký ức, gồm chỗ đứng hiện tại (rời phòng, ra nền, sau mỗi khoảnh khắc).
  func save() {
    guard let owner else { return }
    memory.remember(director.spot(), visited: director.visited, at: Date.now.timeIntervalSince1970)
    if let data = try? JSONEncoder().encode(memory) { UserDefaults.standard.set(data, forKey: Self.key(owner)) }
  }

  // MARK: Máy quay

  @ObservationIgnored private var camera = KoaParallax.Camera()
  @ObservationIgnored private let tiltSensor = KoaTiltSensor()
  @ObservationIgnored private var tilt = 0.0
  /// Cú lắc máy mạnh chưa chuyển cho đèn trần (phòng đọc rồi xoá, `takeLampJolt`).
  @ObservationIgnored private var lampJolt: (strength: Double, direction: Double)?
  func takeLampJolt() -> (strength: Double, direction: Double)? {
    defer { lampJolt = nil }
    return lampJolt
  }
  /// Máy quay theo Koa; Koa đi ngủ thì máy về giữa và đứng yên để khớp cảnh ngủ (độ phóng không đổi, 21/12).
  @ObservationIgnored var framed = true
  /// Phòng có chiều sâu theo độ nghiêng máy; tắt thì cảm biến cũng nghỉ.
  @ObservationIgnored var spatial = true
  /// Khung máy quay hiện tại (`view` đọc mỗi khung, không phải trạng thái quan sát).
  var shot: KoaParallax.Shot {
    var s = camera.shot(tilt: tilt)
    let e = eased * eased * (3 - 2 * eased)
    s.pan *= e
    s.push *= e
    return s
  }
  /// Đang diễn sửa đồ / dọn bụi: máy quay của phòng đứng giữa. Hết cảnh thì nó trôi về chỗ của mình, không nhảy khung.
  @ObservationIgnored var held = false
  @ObservationIgnored private var eased = 1.0

  /// Khoảnh khắc thật: máy đẩy vào rồi lui ra.
  func pushIn() { camera.push() }

  /// Koa đã sang phòng ngủ: máy về giữa ngay.
  func restCamera() { camera.rest() }

  /// Khung này có chuyển động thấy được không.
  static func lively(_ f: KoaDirector.Frame, prev: KoaGaze.Output?) -> Bool {
    if f.play != nil || f.moving || f.gaze.blink > 0 || f.gaze.settling || f.plantSway != 0 { return true }
    if f.dayAmount > 0.02 && f.dayAmount < 0.98 { return true }
    if f.gestureAmount > 0.01 && f.gestureAmount < 0.99 { return true }
    guard let p = prev else { return true }
    let d =
      abs(f.gaze.eyes.x - p.eyes.x) + abs(f.gaze.eyes.y - p.eyes.y) + abs(f.gaze.head.x - p.head.x)
      + abs(f.gaze.head.y - p.head.y)
    // mắt liếc nhỏ / đầu trôi nhẹ: 30 khung là đủ; chỉ cú quay nhìn lớn mới cần 60
    return d > 0.05
  }
  /// Chỗ đứng khi đồng hồ dừng (Giảm chuyển động): view đọc chỗ này, vì không có khung mới.
  private(set) var placed: KoaRoomMap.Spot?

  #if DEBUG
    /// Kịch bản đo hiệu năng cố định (chỉ bản Debug, cờ chạy `-koaBench rest|walk|floor`):
    /// `rest` đứng yên (không đi), `walk` đi qua lại giữa hai điểm trên bục mãi, `floor` như
    /// thế trên sàn (lớp che đồ vật bật). Hạt cố định. `live` chỉ mở thẳng phòng, Koa chạy như
    /// thật (ký ức, khí sắc) — để soát tay và quay video.
    enum Bench: String { case rest, walk, floor, live }
    static let bench: Bench? = {
      let a = ProcessInfo.processInfo.arguments
      guard let i = a.firstIndex(of: "-koaBench"), i + 1 < a.count else { return nil }
      return Bench(rawValue: a[i + 1])
    }()
    /// Soát hình khoảnh khắc khi không có sự kiện thật hôm nay (`-koaMoment record`), chỉ bản
    /// Debug. Không ghi vào ký ức.
    @ObservationIgnored private var forcedMoment: KoaCompanion.Moment? = {
      let a = ProcessInfo.processInfo.arguments
      guard let i = a.firstIndex(of: "-koaMoment"), i + 1 < a.count else { return nil }
      return KoaCompanion.Moment(rawValue: a[i + 1])
    }()
    /// Soát cảnh diễn (`-koaPlay rope`, `-koaPlay all`): cứ xong một cảnh là diễn tiếp.
    @ObservationIgnored private var showcase: [KoaPlay.Scene] = {
      let a = ProcessInfo.processInfo.arguments
      guard let i = a.firstIndex(of: "-koaPlay"), i + 1 < a.count else { return [] }
      return KoaPlay.Scene(rawValue: a[i + 1]).map { [$0] } ?? KoaPlay.Scene.allCases
    }()
    @ObservationIgnored private var benchLeg = false
    @ObservationIgnored private var benchAsked = false
    @ObservationIgnored private var benchAskedDuring: KoaDirector.Kind?
  #endif

  init() {
    #if DEBUG
      if Self.bench != nil, Self.bench != .live { director = KoaDirector.Director(seed: 42) }
    #endif
  }

  /// Một khung: tiến đồng hồ tới `date`.
  func step(_ date: Date, heroWidth: Double) -> KoaDirector.Frame {
    #if DEBUG
      if let b = Self.bench, b != .live {
        context.canWalk = b != .rest
        context.moment = nil
        // hỏi lại khi việc đang làm đổi mà chưa phải đi (lời chào lúc mở phòng có thể đè yêu cầu)
        if director.current == .walkTo || director.current != benchAskedDuring { benchAsked = false }
        if b != .rest, director.current != .walkTo, !benchAsked {
          benchLeg.toggle()
          benchAsked = true
          benchAskedDuring = director.current
          let spot =
            b == .walk
            ? KoaRoomMap.Spot(.stage, benchLeg ? 120 : 270, 440) : KoaRoomMap.Spot(.floor, benchLeg ? 160 : 285, 372)
          director.request(.walkTo(spot))
        }
      }
    #endif
    #if DEBUG
      if let next = showcase.first, director.current == .rest {
        showcase = showcase.dropFirst() + [next]
        director.request(.play(next))
      }
    #endif
    // cỡ hình thật trên màn (gồm phóng theo cấp) — để bước chân tính đúng đơn vị, không trượt
    director.walker.tuning.heroWidth = heroWidth
    let now = date.timeIntervalSinceReferenceDate
    let dt = last.map { min(0.1, max(0, now - $0)) } ?? 0
    last = now
    let sp = KoaSignpost.poster.beginInterval("director")
    var f = director.step(dt, ctx: context)
    KoaSignpost.poster.endInterval("director", sp)
    alive(&f, dt: dt, at: now)
    sound(f)
    frame = f
    if plane != f.plane { plane = f.plane }
    camera.step(dt, koaX: f.x, framed: framed)
    eased = held ? 0 : min(1, eased + dt / 0.8)
    if spatial {
      tilt = tiltSensor.read(dt, at: now)
      if let j = tiltSensor.jolt(at: now) { lampJolt = j }
    } else {
      tiltSensor.stop()
      tilt = 0
    }
    let wall = Date.now.timeIntervalSince1970
    #if DEBUG
      if f.reacted != nil, forcedMoment != nil { return f }
    #endif
    if f.play?.landed.map({ $0.force > 0.9 && $0.since < 0.03 }) == true { camera.push() }
    if let m = f.reacted, let facts {
      if m == .rankUp || m == .record { KoaSound.react("yay") }
      camera.push()
      memory.react(m, facts, at: wall)
      feel(wall)
      save()
    } else if wall - affectAt > 30 {
      feel(wall)
    }
    if Self.lively(f, prev: prevGaze) || camera.settling { lively = now + 0.25 }
    prevGaze = f.gaze
    let fast = now < lively || now < boostUntil
    let sway = f.plantSway != 0
    let bed = f.settled && context.bedtime
    if fast != moving || sway != swaying || f.settled != settled || bed != inBed {
      // không đổi trạng thái quan sát giữa lúc SwiftUI đang dựng view
      Task { @MainActor in
        self.moving = fast
        self.swaying = sway
        self.settled = f.settled
        self.inBed = bed
      }
    }
    return f
  }

  /// Đồng hồ dừng (Giảm chuyển động, rời màn): lần chạy sau bắt đầu lại từ mốc mới.
  func pause() {
    last = nil
    KoaSound.endScene()
    tiltSensor.stop()
    tilt = 0
  }

  func request(_ r: KoaDirector.Request) { director.request(r) }

  /// Một lượt ở phòng bắt đầu: Koa có thể nói vài câu.
  func openTalk(greeting: Bool, userId: String, day: String) {
    let now = Date.timeIntervalSinceReferenceDate
    talkPlan = KoaTalk.Schedule(openedAt: now)
    talkGreeting = greeting
    talkOpening = true
    let saved = UserDefaults.standard.data(forKey: Self.talkKey(userId))
      .flatMap { try? JSONDecoder().decode(KoaTalk.Log.self, from: $0) }
    talkLog = (saved ?? KoaTalk.Log(day: day, userId: userId)).today(day)
    talkLog.userId = userId
    camera.reveal()
  }

  /// Chạm vào một chỗ trên người Koa (Kiệt 04/11): chọc xong (giật mình tại chỗ) là nét mặt của
  /// chỗ ấy kèm tiếng koala kiểu mèo Tom, rồi câu nói. Chạm lại khi đang nói: thay câu.
  func tapped(_ zone: KoaTap.Zone, left: Bool = false) {
    let now = Date.timeIntervalSinceReferenceDate
    tapStreak = now - lastTap < 12 ? tapStreak + 1 : 0
    lastTap = now
    let (topic, voice) = KoaTap.reaction(zone, streak: tapStreak)
    touchAct = (zone, left, tapStreak, 0)
    boostUntil = max(boostUntil, now + KoaTapAct.length(zone) + 0.3)
    let probe = KoaTalk.Beat(topic: topic, variant: Int.random(in: 0..<KoaTalk.variants(topic)))
    let beat = KoaTalk.Beat(topic: topic, variant: probe.variant, line: lineOf?(probe) ?? "")
    // chuyển mặt tự nhiên: giật mình nhẹ, chớp mắt, đổi nét mặt lúc mắt đang khép (kỹ thuật chớp của
    // phim hoạt hình), rồi mới có tiếng và lời
    director.blink()
    KoaSound.react(voice, delay: 0.2)
    // KOA-T48: chạm dồn (cách nhau < 110 ms) chỉ ra MỘT câu — lượt trước chưa kịp nói thì bị huỷ.
    pendingTalk?.cancel()
    pendingTalk = Task { @MainActor [weak self] in
      guard (try? await Task.sleep(for: .milliseconds(110))) != nil, let self else { return }
      self.talkStart = Date.timeIntervalSinceReferenceDate
      self.speech = beat
      self.tapTalks += 1
      KoaSound.talk(beat)
    }
  }

  /// Số câu đã nói vì chạm (test KOA-T48: chạm dồn chỉ ra một câu).
  @ObservationIgnored private(set) var tapTalks = 0
  /// Câu đang chờ nói sau cú chạm (KOA-T48).
  @ObservationIgnored private var pendingTalk: Task<Void, Never>?
  @ObservationIgnored private var tapStreak = 0
  /// Phản ứng của thân đang diễn (`KoaTapAct`).
  @ObservationIgnored private var touchAct: (zone: KoaTap.Zone, left: Bool, streak: Int, t: Double)?
  @ObservationIgnored private var lastTap = 0.0

  /// Người xem chạm cúp / khung mốc trong phòng (#792): Koa kể ngay, thay câu đang nói (người xem
  /// vừa hỏi). Không tính vào lịch nói. Câu hiện trong bóng thoại là của phòng (`shelfLine`).
  func tell(_ line: String, topic: KoaTalk.Topic = .shelf) {
    speak(KoaTalk.Beat(topic: topic, variant: 0, line: line))
  }

  private static func talkKey(_ userId: String) -> String { "koa.talk.\(userId)" }

  /// Bàn chân nào đang ở trên không (đã nhấc rõ, chưa chạm lại), và lá cây có đang rung không.
  @ObservationIgnored private var airborne = (left: false, right: false)
  @ObservationIgnored private var lastSway = false

  /// Tiếng của khung (04/11, Kiệt): bàn chân chạm sàn là một bước nhẹ (bục là ván gỗ), nhảy
  /// lên / xuống bục có tiếng gió nhẹ, lá cây bắt đầu rung thì sột soạt.
  private func sound(_ f: KoaDirector.Frame) {
    let left = f.walk?.left.lift ?? 0, right = f.walk?.right.lift ?? 0
    let landed = (left < 0.05 && airborne.left) || (right < 0.05 && airborne.right)
    airborne = (left > 1.5 || (airborne.left && left >= 0.05), right > 1.5 || (airborne.right && right >= 0.05))
    if landed { KoaSound.step(wood: f.plane == .stage) }
    if f.plane != plane { KoaSound.play(.hop) }
    let swaying = f.plantSway != 0
    if swaying, !lastSway { KoaSound.play(.rustle) }
    lastSway = swaying
    var ball = false
    if case .ball = f.play?.prop { ball = true }
    for s in f.sounds {
      KoaSound.scene(s, on: ball)
      // cú tiếp đất nặng của vòng lộn: đèn trần khẽ đu
      if s == .thud { lampJolt = (0.5, 1) }
    }
    if f.cut { KoaSound.endScene() }
  }

  /// `now` là đồng hồ của nhịp gọi tới (`step` / `quietTick`), cùng đồng hồ mà nhịp sau dùng để
  /// tắt bóng thoại. Lấy giờ thật ở đây thì hai đồng hồ lệch nhau: test truyền giờ giả bị đỏ trên
  /// máy CI chậm (#840).
  private func speak(_ beat: KoaTalk.Beat, at now: Double = Date.timeIntervalSinceReferenceDate) {
    talkStart = now
    if beat.topic != .shelf { director.attend() }
    if !KoaFlags.eyesClosed(KoaTalk.face(beat.topic).peak) { director.blink() }
    Task { @MainActor in self.speech = beat }
    KoaSound.talk(beat)
  }

  /// Thân đáp lại cú chạm. Đang giữa một cảnh thì đợi cảnh rời đi xong (chưa tới một giây) rồi mới đáp.
  private func answer(_ f: inout KoaDirector.Frame, dt: Double) {
    guard var act = touchAct, f.play == nil else { return }
    act.t += dt
    touchAct = act.t < KoaTapAct.length(act.zone) ? act : nil
    // tay chân chỉ rảnh khi Koa đứng yên và không ngồi, không cầm tạ
    let a = KoaTapAct.frame(act.zone, left: act.left, streak: act.streak, at: act.t, free: !f.moving && !context.settle)
    f.walk = (f.walk ?? KoaWalk.Pose()).adding(a.pose)
    f.touchLimbs = a.limbs
    if let look = a.look {
      func mix(_ g: KoaMath.Gaze, _ far: Double) -> KoaMath.Gaze {
        KoaMath.Gaze(x: g.x + (look.x * far - g.x) * look.k, y: g.y + (look.y * far - g.y) * look.k, k: max(g.k, look.k))
      }
      f.gaze.eyes = mix(f.gaze.eyes, 1)
      f.gaze.head = mix(f.gaze.head, 0.6)
    }
  }

  /// Phần sống của mỗi khung: nói, mặt có nhịp, co giãn. Đạo diễn lo đi đâu, đây lo mặt và thân.
  private func alive(_ f: inout KoaDirector.Frame, dt: Double, at now: Double) {
    answer(&f, dt: dt)
    let hop = f.depth - f.screenY - (f.plane == .stage ? KoaRoomMap.stageHeight : 0)
    squash.step(dt, hop: hop)
    #if DEBUG
      if let b = Self.bench, b != .live { return }
    #endif
    if let beat = speech {
      let t = now - talkStart
      if t >= beat.seconds {
        // về mặt thường cũng qua một cái chớp, không bật mặt
        if KoaTap.Zone.allCases.contains(where: { $0.topic == beat.topic }) || beat.topic == .pokeNose { director.blink() }
        Task { @MainActor in self.speech = nil }
      } else {
        let raw = f.expression
        // mặt giữ nét của câu, miệng mấp máy theo chữ (Kiệt 04/11: có bóng thoại là miệng cử động)
        f.expression = beat.face(at: t)
        f.mouth = beat.mouth(at: t)
        f.speaking = true
        // phản ứng khi bị chạm: nét mặt của chỗ chạm thắng dáng của ngày (dáng mệt đè mắt, miệng)
        if KoaTap.Zone.allCases.contains(where: { $0.topic == beat.topic }) || beat.topic == .pokeNose {
          f.dayAmount = 0
          f.gestureAmount = 0
        }
        rest.speaking(dt, raw: raw, face: f.expression ?? .content)
        // nói là miệng nói: người gần như yên, đầu chỉ gật rất nhẹ theo câu
        if f.mouth != nil { f.gaze.head.y += 0.012 * sin(t * 3.4) }
        return
      }
    }
    // đang diễn: mặt và mắt theo cảnh, không chen câu nói
    if f.scene != nil, f.play != nil {
      rest.speaking(dt, raw: f.expression, face: f.expression ?? .content)
      return
    }
    // Đã ngồi xuống / cầm tạ rồi thì nói được (21/12; trước cả hai dáng ấy bị cấm nói nên Koa mệt hay đợi tập mà im)
    if let plan = talkPlan, plan.due(at: now), !f.moving, f.settled || !context.settle, !context.bedtime, let facts {
      nextLine(plan, facts: facts, at: now)
    }
    let face = rest.step(dt, raw: f.expression, day: dayFace)
    f.expression = face
    if rest.blinkDue { director.blink() }
  }

  private func nextLine(_ plan: KoaTalk.Schedule, facts: KoaCompanion.Facts, at now: Double) {
    var plan = plan
    talkLog = talkLog.today(facts.day)
    // KOA-T50: dựng câu TRƯỚC khi ghi "đã nói". Chủ đề thiếu số liệu (câu `nil`) không bị đốt cả ngày — thử
    // chủ đề khác; không còn chủ đề nào nói được thì im lượt này.
    var tried: Set<KoaTalk.Topic> = []
    var found: (KoaTalk.Topic, KoaTalk.Beat)?
    for _ in 0..<8 {
      guard let topic = KoaTalk.pick(facts, log: talkLog, greeting: talkGreeting, opening: talkOpening, skip: tried) else { break }
      var random = SystemRandomNumberGenerator()
      for variant in KoaTalk.order(topic, last: talkLog.last(topic), using: &random) {
        guard let line = lineOf?(KoaTalk.Beat(topic: topic, variant: variant)) else { continue }
        found = (topic, KoaTalk.Beat(topic: topic, variant: variant, line: line))
        break
      }
      if found != nil { break }
      tried.insert(topic)
    }
    guard let (topic, beat) = found else {
      plan.spoke(at: now, seconds: 0)
      talkPlan = plan
      return
    }
    talkGreeting = false
    talkOpening = false
    talkLog.note(topic, milestoneIsRecord: facts.milestoneIsRecord)
    talkLog.used(topic, variant: beat.variant)
    if !talkLog.userId.isEmpty, let data = try? JSONEncoder().encode(talkLog) {
      UserDefaults.standard.set(data, forKey: Self.talkKey(talkLog.userId))
    }
    plan.spoke(at: now, seconds: beat.seconds)
    talkPlan = plan
    speak(beat, at: now)
  }

  /// Giảm chuyển động (#799): đồng hồ dựng hình dừng (`step` không chạy) nhưng Koa vẫn nói theo
  /// lịch của lượt ở phòng — chỉ phần lời nói: tới lượt thì nói, hết câu thì thôi. Không đi, mặt
  /// không nhịp. Phòng gọi mỗi giây khi Giảm chuyển động bật.
  func quietTick(_ date: Date) {
    let now = date.timeIntervalSinceReferenceDate
    if let beat = speech {
      if now - talkStart >= beat.seconds { speech = nil }
      return
    }
    if let plan = talkPlan, plan.due(at: now), !context.bedtime, let facts {
      nextLine(plan, facts: facts, at: now)
    }
  }

  /// Giảm chuyển động: đứng ngay ở chỗ chạm, không đi.
  func place(_ s: KoaRoomMap.Spot) {
    director.place(s)
    frame = nil
    placed = KoaRoomMap.clamp(s)
    settled = s == KoaRoomMap.stageMark || s == KoaRoomMap.door
    inBed = s == KoaRoomMap.door
  }
}
