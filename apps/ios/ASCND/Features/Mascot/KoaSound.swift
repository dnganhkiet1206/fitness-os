import ASCNDCore
import AVFoundation
import os

/// Tiếng của phòng Koa (31/10, Kiệt): vài tiếng nhỏ cho Koa sống động hơn, chỉ khi người dùng chạm
/// hoặc ở khoảnh khắc lớn. Giọng Koa kiểu hoạt hình tự tổng hợp, công tắc là tiếng CC0 của Kenney
/// (`tools/koa-sound`). `.ambient`: im theo công tắc im lặng, không ngắt
/// nhạc đang nghe. Tắt được bằng nút loa trên thanh của phòng.
///
/// 04/11 (Kiệt): bước chân nhẹ (cả lúc chạy), tiếng nền ngày / đêm, tiếng lẻ thỉnh thoảng (xe xa, ván
/// kêu, đồng hồ, chim…), neon rè theo nhịp chớp, tiếng ngủ ở phòng ngủ; không có nhạc nền — tự tổng
/// hợp bằng `tools/koa-sound/room.py`.
@MainActor
enum KoaSound {
  enum Cue: String, CaseIterable {
    case boop1 = "koa-boop-1"
    case boop2 = "koa-boop-2"
    case boop3 = "koa-boop-3"
    case click = "koa-click"
    case land = "koa-land"
    case yawn = "koa-yawn"
    case cheer = "koa-cheer"
    case step1 = "koa-step-1"
    case step2 = "koa-step-2"
    case step3 = "koa-step-3"
    case stepWood1 = "koa-step-wood-1"
    case stepWood2 = "koa-step-wood-2"
    case rustle = "koa-rustle"
    case coin = "koa-coin"
    case sweep = "koa-sweep"
    case hop = "koa-hop"
    case car = "koa-car"
    case creak = "koa-creak"
    case buzz = "koa-buzz"
    case tick = "koa-tick"
    case bird = "koa-bird"
    case liftGrip = "koa-lift-grip"
    case liftBreath = "koa-lift-breath"
    case liftBar = "koa-lift-bar"
    case liftBell = "koa-lift-bell"
    case liftPlates = "koa-lift-set"
    case liftDown = "koa-lift-down"
    case playRope = "koa-play-rope"
    case playRoll = "koa-play-roll"
    case playBounce = "koa-play-bounce"
    case playSneeze = "koa-play-sneeze"
    case playSniff = "koa-play-sniff"
    case playGroove = "koa-play-groove"

    /// Độ to riêng: bước chân và tiếng lẻ của phòng nhỏ hơn hẳn giọng Koa.
    var volume: Float {
      switch self {
      case .step1, .step2, .step3, .stepWood1, .stepWood2: 0.13
      case .car, .creak, .buzz, .tick, .bird: 0.16
      case .rustle: 0.14
      case .hop: 0.25
      case .liftGrip, .liftBar, .liftBell: 0.26
      case .liftBreath: 0.24
      case .liftPlates, .liftDown: 0.36
      case .playRope, .playSniff: 0.13
      case .playRoll, .playBounce, .playSneeze: 0.2
      case .playGroove: 0.26
      default: 0.4
      }
    }
  }

  /// Chạm Koa: đổi tiếng, không lặp liền một tiếng.
  static func boop() {
    // tiếng game thay tiếng ừm giọng người (Kiệt 04/11: giọng gần người nghe đáng sợ)
    react(["hehe", "hm", "yay"].randomElement() ?? "hehe")
  }

  /// Bàn chân Koa chạm sàn (hay mặt bục gỗ): đổi bản, độ to lệch chút cho tự nhiên.
  private static var lastStep: Cue?
  private static var lastStepAt = 0.0
  static func step(wood: Bool, gain: Float = 1) {
    // không dồn dập: hai bước cách nhau ít nhất 0,22 giây (Kiệt 04/11: sinh động nhưng dễ chịu)
    let now = Date.timeIntervalSinceReferenceDate
    guard now - lastStepAt >= 0.22 else { return }
    lastStepAt = now
    let pool: [Cue] = wood ? [.stepWood1, .stepWood2] : [.step1, .step2, .step3]
    let cue = pool.filter { $0 != lastStep }.randomElement() ?? pool[0]
    lastStep = cue
    play(cue, gain: gain * Float.random(in: 0.8...1))
  }

  /// Koa đang tập: tiếng vừa đủ nghe trên loa điện thoại, mỗi lần lệch nhau một chút cho khỏi nghe như máy.
  static func lift(_ sound: KoaLift.Sound) {
    let cue: Cue = switch sound {
    case .grip: .liftGrip
    case .breath: .liftBreath
    case .bar: .liftBar
    case .dumbbell: .liftBell
    case .plates: .liftPlates
    case .down: .liftDown
    }
    play(cue, gain: Float.random(in: 0.75...1))
  }

  /// Tiếng của cảnh Koa diễn trên bục (`KoaPlay`).
  static func scene(_ sound: KoaPlay.Sound, on ball: Bool) {
    switch sound {
    case .hop: play(.hop, gain: 0.8)
    case .land: ball ? play(.playBounce, gain: 0.7) : step(wood: true, gain: 1.2)
    case .thud: play(.land, gain: 0.7)
    case .whoosh: reaction("koa-rx-whoosh", gain: 0.6)
    case .tick: play(.playRope, gain: Float.random(in: 0.8...1))
    case .roll: play(.playRoll)
    case .sneeze: play(.playSneeze)
    case .sniff: play(.playSniff)
    case .sparkle: reaction("koa-rx-sparkle", gain: 0.45)
    case .music: play(.playGroove)
    }
  }

  /// Cảnh bị ngắt: nhạc và tiếng lăn nhỏ dần rồi tắt.
  static func endScene() {
    for cue in [Cue.playGroove, .playRoll, .playSniff] {
      guard let p = players[cue], p.isPlaying else { continue }
      p.setVolume(0, fadeDuration: 0.35)
      Task {
        try? await Task.sleep(for: .seconds(0.4))
        // vừa phát lại thì `play` đã đặt lại độ to: để yên
        if p.volume == 0 { p.stop() }
      }
    }
  }

  nonisolated static let offKey = "koa.sound.off"

  private static var players: [Cue: AVAudioPlayer] = [:]

  private static var off: Bool { UserDefaults.standard.bool(forKey: offKey) }

  // MARK: - Phiên âm thanh (KOA-T28)

  private static let log = Logger(subsystem: "app.ascnd", category: "KoaSound")
  private static var activated = false
  private static var observers: [NSObjectProtocol] = []
  /// Tên tiếng đã báo thiếu (báo mỗi tên một lần).
  private(set) static var missing: Set<String> = []

  /// Phiên đã bật và vẫn là của Koa. Phiên là của CẢ app: micro (Kể cho Koa) đổi sang `.record` rồi tắt phiên
  /// (Devin #971) — thấy loại phiên khác thì bật lại, không tin cờ cũ.
  private static var ready: Bool { activated && AVAudioSession.sharedInstance().category == .ambient }
  private static var opening: Task<Void, Never>?

  /// Runs `run` once the audio session is on. Opening it talks to the audio server and took 140 ms on the main thread
  /// right as the room slid in, so the first time it opens in the background and `run` follows a moment later.
  ///
  /// Chạy `run` khi phiên âm thanh đã bật. Bật phiên phải hỏi máy chủ âm thanh, từng làm phòng Koa khựng 140 ms đúng
  /// lúc đang mở (đo 23/12) — nên bật ở nền, tiếng đầu tiên tới muộn một chút; những lần sau chạy ngay. Lỗi ghi log.
  private static func whenReady(_ run: @escaping @MainActor () -> Void) {
    if ready { return run() }
    let task = opening ?? Task {
      let failure = await Task.detached(priority: .userInitiated) { () -> String? in
        do {
          let session = AVAudioSession.sharedInstance()
          try session.setCategory(.ambient, options: .mixWithOthers)
          try session.setActive(true)
          return nil
        } catch {
          return error.localizedDescription
        }
      }.value
      if let failure { log.error("audio session: \(failure, privacy: .public)") } else { activated = true }
      observeSession()
      #if DEBUG
        for name in auditAssets(expectedAssets + reactionAssets) { report(name, "missing file") }
      #endif
      opening = nil
    }
    opening = task
    Task {
      await task.value
      run()
    }
  }

  /// Tiếng cảnh phản ứng mà các kịch bản dùng.
  static var reactionAssets: [String] {
    Array(Set(KoaReaction.Scene.allCases.flatMap { KoaPerformance.sounds($0).map(\.name) })).sorted()
  }

  /// Tiếng có trong gói mà chưa nơi nào dùng — để dành, ghi rõ để không thành tiếng "mồ côi" vô chủ:
  /// `koa-rx-ring` dành cho màn ăn mừng (KOA-T25).
  static let reservedAssets = ["koa-rx-ring"]

  private static func observeSession() {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default
    observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      let resume = ((note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt) ?? 0)
        & AVAudioSession.InterruptionOptions.shouldResume.rawValue != 0
      MainActor.assumeIsolated { interrupted(began: raw == AVAudioSession.InterruptionType.began.rawValue, resume: resume) }
    })
    observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
      let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      MainActor.assumeIsolated {
        // Rút tai nghe: Koa không bỗng nói ra loa ngoài.
        if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { hush() }
      }
    })
  }

  /// Bị ngắt: dừng giọng, tạm dừng nền; hết ngắt thì bật lại phiên và cho nền chạy tiếp.
  static func interrupted(began: Bool, resume: Bool) {
    if began {
      activated = false
      hush()
      ambience?.player.pause()
      snore?.pause()
    } else {
      whenReady {
        guard resume, roomOn, !off else { return }
        ambience?.player.play()
        snore?.play()
      }
    }
  }

  /// Dừng giọng đang nói.
  static func hush() {
    talking?.cancel()
    talking = nil
    for p in voices.values where p.isPlaying { p.stop() }
  }

  /// DEBUG: tiếng thiếu / tên tiếng không khớp được ghi log, mỗi tên một lần (trước đây im lặng).
  private static func report(_ name: String, _ why: String) {
    guard missing.insert(name).inserted else { return }
    log.error("\(why, privacy: .public): \(name, privacy: .public)")
    #if DEBUG
      print("KoaSound \(why): \(name)")
    #endif
  }

  /// Mọi tên tiếng code dùng — kiểm tài nguyên lúc mở app (DEBUG) và trong test.
  static var expectedAssets: [String] {
    Cue.allCases.map(\.rawValue) + KoaTalk.Syllable.allCases.map(\.rawValue)
      + ["koa-amb-day", "koa-amb-night", "koa-snore"]
      + ["giggle", "hehe", "hm", "mmm", "nonono", "oi", "ui", "yay"].map { "koa-v-\($0)" }
  }

  /// Tiếng dài nén `.m4a`, tiếng ngắn để `.wav` cho phát ngay (`tools/koa-sound/master.py`).
  static func url(_ name: String, bundle: Bundle = .main) -> URL? {
    bundle.url(forResource: name, withExtension: "wav") ?? bundle.url(forResource: name, withExtension: "m4a")
  }

  /// Tên tiếng còn thiếu trong gói app.
  static func auditAssets(_ names: [String] = expectedAssets, bundle: Bundle = .main) -> [String] {
    names.filter { url($0, bundle: bundle) == nil }
  }

  static func play(_ cue: Cue, gain: Float = 1) {
    guard !off else { return }
    whenReady {
      guard !off, let player = player(cue) else { return }
      player.volume = cue.volume * gain
      player.currentTime = 0
      player.play()
    }
  }

  private static func player(_ cue: Cue) -> AVAudioPlayer? {
    if let p = players[cue] { return p }
    guard let p = load(cue.rawValue) else { return nil }
    players[cue] = p
    return p
  }

  private static func load(_ name: String, rated: Bool = false) -> AVAudioPlayer? {
    guard let url = url(name) else {
      report(name, "missing file")
      return nil
    }
    guard let made = make(url, rated: rated) else {
      report(name, "unreadable file")
      return nil
    }
    return made.player
  }

  /// Một máy phát vừa dựng xong, chưa ai dùng: chuyển được từ luồng nền sang luồng chính.
  private struct Made: @unchecked Sendable { let player: AVAudioPlayer }

  /// `rated`: đổi được tốc độ phát (giọng Koa) — phải bật trước khi chuẩn bị.
  nonisolated private static func make(_ url: URL, rated: Bool) -> Made? {
    guard let p = try? AVAudioPlayer(contentsOf: url) else { return nil }
    p.enableRate = rated
    p.prepareToPlay()
    return Made(player: p)
  }

  /// Dựng máy phát ở luồng nền: đọc tệp và chuẩn bị phát không còn chặn luồng vẽ.
  private static func loadInBackground(_ name: String, rated: Bool = false, priority: TaskPriority = .userInitiated) async
    -> AVAudioPlayer?
  {
    guard let url = url(name) else {
      report(name, "missing file")
      return nil
    }
    guard let made = await Task.detached(priority: priority, operation: { make(url, rated: rated) }).value else {
      report(name, "unreadable file")
      return nil
    }
    return made.player
  }

  /// Các tiếng hay nghe trong phòng, dựng sẵn lần lượt sau khi phòng mở: chạm hay bước đầu tiên của Koa kêu ngay
  /// mà không khựng.
  private static var warmed = false
  private static func warmRoom() {
    guard !warmed else { return }
    warmed = true
    Task {
      for cue in [Cue.hop, .step1, .step2, .step3, .stepWood1, .stepWood2, .rustle, .land, .coin, .click, .liftGrip, .liftBar, .liftBell, .liftPlates, .liftDown, .liftBreath]
      where players[cue] == nil {
        if let p = await loadInBackground(cue.rawValue, priority: .utility), players[cue] == nil { players[cue] = p }
      }
      for name in ["hehe", "hm", "yay"].map({ "koa-v-\($0)" }) + KoaTalk.Syllable.allCases.map(\.rawValue)
      where voices[name] == nil {
        if let p = await loadInBackground(name, rated: true, priority: .utility), voices[name] == nil { voices[name] = p }
      }
    }
  }

  // MARK: - Cảnh phản ứng toàn màn hình (05/11)

  /// Tiếng của cảnh phản ứng (`koa-rx-*`, `tools/koa-sound/reaction.py`): tối giản, nhỏ, cùng một hợp âm.
  static let reactionVolume: Float = 0.32
  static func reaction(_ name: String, gain: Double) {
    voice(name, volume: reactionVolume * Float(gain))
  }

  // MARK: - Giọng Koa (Kiệt 04/11: tiếng koala nhân hoá thành lời, như mèo Tom)

  private static var voices: [String: AVAudioPlayer] = [:]
  private static var talking: Task<Void, Never>?

  /// Tiếng phản ứng khi bị chạm (`koa-v-<name>`: "no no no", "hì hì", "ưm~"…), sau `delay` giây
  /// (để cú giật mình đi trước).
  /// Tiếng của đoạn diễn (`KoaRepairScene.Cue`): tiếng phòng theo `Cue`, giọng Koa (`koa-v-*`, `koa-talk-*`) theo giọng.
  static func cue(_ name: String, volume: Double) {
    if let c = Cue(rawValue: name) {
      play(c, gain: Float(volume))
    } else if name.hasPrefix("koa-talk-") {
      // KOA-T28: độ to của cảnh được tôn trọng như `koa-v-*` (trước đây cố định 0,16).
      voice(name, volume: talkVolume * Float(min(1.4, volume / 0.7)))
    } else if name.hasPrefix("koa-v-") {
      voice(name, volume: Float(0.3 * min(1.4, volume / 0.7)))
    } else {
      report(name, "unmatched cue")
    }
  }

  static func react(_ name: String, delay: Double = 0) {
    Task {
      if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
      voice("koa-v-\(name)", volume: 0.3)
    }
  }

  /// Koa nói (kiểu Animalese): mỗi khẩu hình mở miệng là một âm tiết giọng koala, đúng nhịp miệng
  /// (`KoaTalk.mouthStart`, `mouthStep`). Câu có giai điệu (`KoaTalk.melody`, 21/12/2026): đi từng bậc,
  /// lên rồi lắng, câu hỏi lên giọng ở âm cuối, câu kể hạ giọng; giọng mệt / ngượng thì trầm và nhỏ hơn.
  /// Câu mới thay câu cũ.
  static let talkVolume: Float = 0.16
  /// Các tiếng "nói" của một câu: âm mở thứ hai mới nói một tiếng, tối đa sáu tiếng — sinh động mà không lách
  /// chách. Trả vị trí khẩu hình của từng tiếng.
  static func spokenBeats(_ mouth: [KoaFlags.Expression]) -> [Int] {
    var opens = 0
    var out: [Int] = []
    for (i, m) in mouth.enumerated() where m != .content {
      opens += 1
      if opens % 2 == 1, out.count < 6 { out.append(i) }
    }
    return out
  }

  static func talk(_ beat: KoaTalk.Beat) {
    talking?.cancel()
    guard !off, !beat.mouth.isEmpty else { return }
    let beats = spokenBeats(beat.mouth)
    let register = KoaTalk.register(beat.topic)
    var rng = SystemRandomNumberGenerator()
    let tune = KoaTalk.melody(count: beats.count, ending: beat.ending, register: register, using: &rng)
    let volume = talkVolume * (register == .low ? 0.8 : 1)
    talking = Task {
      try? await Task.sleep(for: .seconds(KoaTalk.mouthStart))
      var at = 0
      for (i, syllable) in zip(beats, tune) {
        try? await Task.sleep(for: .seconds(Double(i - at) * KoaTalk.mouthStep))
        guard !Task.isCancelled else { return }
        at = i
        voice(syllable.rawValue, volume: volume)
      }
    }
  }

  private static func voice(_ name: String, volume: Float, rate: Float = 1) {
    guard !off else { return }
    whenReady {
      guard !off, let p = voices[name] ?? load(name, rated: true) else { return }
      voices[name] = p
      p.volume = volume
      p.rate = rate
      p.currentTime = 0
      p.play()
    }
  }

  // MARK: - Nền của phòng

  /// Tiếng nền chỉ là không khí: rất nhỏ, vào / ra từ từ. Không có nhạc nền (Kiệt 04/11: nghe ảm
  /// đạm) — chỉ tiếng của căn phòng.
  static let ambienceVolume: Float = 0.22
  static let snoreVolume: Float = 0.2

  private static var roomOn = false
  private static var asleep = false
  private static var ambience: (day: Bool, player: AVAudioPlayer)?
  /// Tiếng nền đang muốn nghe; đặt trước khi tệp đọc xong, nên gọi lại nhiều lần không đọc hai lần.
  private static var ambienceWanted: Bool?
  private static var snore: AVAudioPlayer?
  private static var oddments: Task<Void, Never>?
  private static var neon: Task<Void, Never>?

  /// Mở phòng / bật loa / đổi ngày đêm: chạy nền (nếu loa đang bật). Gọi lại nhiều lần không sao.
  static func startRoom(day: Bool) {
    guard !off else { return stopRoom() }
    roomOn = true
    whenReady {
      guard roomOn, !off else { return }
      openRoom(day: day)
      warmRoom()
    }
  }

  private static func openRoom(day: Bool) {
    if asleep {
      startSnore()
      return
    }
    if ambienceWanted != day {
      fadeOut(ambience?.player, over: 1.5)
      ambience = nil
      ambienceWanted = day
      Task {
        let p = await loadInBackground(day ? "koa-amb-day" : "koa-amb-night")
        // trong lúc đọc: phòng đóng, loa tắt, Koa đi ngủ hay trời đổi sáng tối thì thôi
        guard let p, roomOn, !off, !asleep, ambienceWanted == day, ambience == nil else { return }
        loop(p, volume: ambienceVolume, fadeIn: 2)
        ambience = (day, p)
      }
    }
    if oddments == nil {
      oddments = Task {
        while !Task.isCancelled {
          // thưa: vài phút một tiếng, không con nào kêu đi kêu lại (Kiệt 04/11: dồn dập thì phiền; 24/12: "spam nhiều quá")
          try? await Task.sleep(for: .seconds(Double.random(in: 90...180)))
          guard !Task.isCancelled else { return }
          let night = !(ambience?.day ?? false)
          let pool: [Cue] = night ? [.car, .creak, .tick, .car] : [.bird, .creak, .tick]
          if let cue = pool.randomElement() { play(cue, gain: Float.random(in: 0.6...1)) }
        }
      }
    }
    // bảng neon (chỉ đêm) rè đúng lúc đèn sụt (`StudioNeon.dips`, cùng đồng hồ với hình)
    if neon == nil {
      neon = Task {
        var was = false
        // đèn sụt khá thường xuyên: chỉ rè ở một lần sụt mỗi 1–2 phút (Kiệt 04/11: lặp nhiều quá)
        var next = Date.timeIntervalSinceReferenceDate + Double.random(in: 20...40)
        while !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(40))
          let now = Date.timeIntervalSinceReferenceDate
          let dip = StudioNeon.dips(at: now)
          if dip, !was, now >= next, ambience?.day == false {
            play(.buzz, gain: Float.random(in: 0.6...0.85))
            next = now + Double.random(in: 60...120)
          }
          was = dip
        }
      }
    }
  }

  /// Koa sang phòng ngủ: tiếng nền nhỏ dần rồi tắt, ngáp một cái, rồi tiếng thở khò khò rất nhỏ.
  /// Thức dậy: tắt tiếng ngủ, tiếng nền vào lại.
  /// `settled`: mở phòng lúc Koa đã ngủ sẵn (21/12/2026) — không ngáp, nền tắt nhanh, tiếng thở vào ngay; trước
  /// đây mở phòng lúc đêm vẫn nghe ngáp dù Koa đang nằm ngủ.
  static func setAsleep(_ on: Bool, day: Bool, settled: Bool = false) {
    guard on != asleep else { return }
    asleep = on
    guard roomOn, !off else { return }
    if on, settled {
      stopAmbience(over: 0.4)
      startSnore()
    } else if on {
      stopAmbience(over: 3)
      Task {
        try? await Task.sleep(for: .seconds(2.2))
        guard asleep, roomOn else { return }
        play(.yawn, gain: 0.7)
        try? await Task.sleep(for: .seconds(2))
        guard asleep, roomOn else { return }
        startSnore()
      }
    } else {
      fadeOut(snore, over: 1)
      snore = nil
      startRoom(day: day)
    }
  }

  /// Rời phòng / tắt loa / app ra nền: tắt dần nền, dừng tiếng lẻ.
  static func stopRoom() {
    roomOn = false
    stopAmbience(over: 0.6)
    fadeOut(snore, over: 0.6)
    snore = nil
  }

  private static func stopAmbience(over seconds: Double) {
    oddments?.cancel()
    oddments = nil
    neon?.cancel()
    neon = nil
    fadeOut(ambience?.player, over: seconds)
    ambience = nil
    ambienceWanted = nil
  }

  private static func startSnore() {
    guard snore == nil else { return }
    Task {
      let p = await loadInBackground("koa-snore")
      guard let p, roomOn, !off, asleep, snore == nil else { return }
      loop(p, volume: snoreVolume, fadeIn: 2.5)
      snore = p
    }
  }

  private static func loop(_ p: AVAudioPlayer, volume: Float, fadeIn: Double) {
    p.numberOfLoops = -1
    p.volume = 0
    p.play()
    p.setVolume(volume, fadeDuration: fadeIn)
  }

  private static func fadeOut(_ p: AVAudioPlayer?, over seconds: Double) {
    guard let p else { return }
    p.setVolume(0, fadeDuration: seconds)
    Task {
      try? await Task.sleep(for: .seconds(seconds + 0.1))
      p.stop()
    }
  }
}
