/// Koa talks in the room: each expression comes with a line tied to the user's real activity.
///
/// Koa trò chuyện trong phòng (01/11, Kiệt: "mỗi biểu cảm phải đi với một câu thoại, đúng với
/// hoạt động thật của người dùng"). Một `Topic` là một việc thật, luôn kèm đúng một nét mặt,
/// nên mặt và câu không lệch nhau. Câu chữ nằm ở bảng dịch, khoá theo `Topic`.
public enum KoaTalk {
  /// Tên tệp âm tiết giọng nói cho số 1…10 của các kịch bản (KOA-T50): chỉ còn 6 tệp (`koa-talk-1…6`); số 7…10
  /// trước là bản trùng từng byte của 5, 4, 3, 2 nên ánh xạ về đúng tệp ấy — tiếng phát ra không đổi.
  public static func syllable(_ n: Int) -> String {
    let k = ((n - 1) % 10 + 10) % 10 + 1
    return "koa-talk-\(k <= 6 ? k : 12 - k)"
  }

  public enum Topic: String, Sendable, Hashable, CaseIterable, Codable {
    /// `overate` and `emptyLate` are retired (04/12/2026, never picked); kept only so stored logs still decode.
    case greet, trained, record, comeback, restDay, allDone, rested, shortSleep, overate
    case emptyLate, fed, nudge, birthday, calm, poke
    /// Chạm vào một chỗ trên người Koa (Kiệt 04/11, `KoaTap`): mỗi chỗ một cảm xúc, một câu.
    case pokeHead, pokeEar, pokeNose, pokeBelly, pokeFeet, pokeFace, pokeArm
    /// Phòng có bụi: Koa ngượng ngùng nhờ người dùng giúp dọn (Kiệt 04/11), không trách.
    case dusty
    /// Mốc mới của hành trình (`KoaMomentFeed`): câu do app lấy từ mốc, không theo bảng dịch.
    case milestone
    /// Người xem chạm cúp / khung mốc trong phòng (#792): Koa kể lại kỷ lục hay mốc ấy. Câu do app
    /// dựng từ số thật; không bao giờ tự chọn theo lịch nói.
    case shelf
    /// Something was just bought; the room supplies the line, said once, never chosen by the schedule.
    ///
    /// Vừa mua món mới (22/12, đề xuất 4.4). Câu do phòng đưa, nói một lần.
    case newItem

    /// Câu của chủ đề này do phòng dựng, không lấy từ bảng câu.
    public var toldByRoom: Bool { self == .shelf || self == .newItem }

    /// Tới giờ tập quen, Koa cầm tạ đợi (21/12: trước Koa cầm tạ mà im).
    case waiting
    /// Giờ cuối trước giờ ngủ, Koa buồn ngủ.
    case windDown
    /// 22/12: ba kiểu nghỉ, ba chuyện khác nhau (`restDay` = nghỉ theo lịch). Người ốm không nghe "cơ bắp lớn lúc nghỉ".
    case ill, paused
    /// Hôm nay mới đi bộ: khen, không gọi là buổi tập.
    case walked
    /// Buổi hôm nay còn dở.
    case midSession
    /// Vắng app từ ba ngày (`KoaVisits`). `comeback` là chuyện khác: vẫn vào app, chỉ lâu chưa tập.
    case missedYou
  }

  /// The line that explains the face Koa is wearing now, or `nil` for the everyday smile. The rule (Kiệt
  /// 21/12/2026): Koa never shows an unusual face without saying why, so this topic opens every visit, even if it
  /// was already said earlier today.
  ///
  /// Câu giải thích nét mặt đang hiện; `nil` = mặt thường ngày, không cần giải thích.
  public static func explains(_ facts: KoaCompanion.Facts) -> Topic? {
    switch facts.mood {
    case .birthday: .birthday
    case .allDone: .allDone
    case .shortSleep: .shortSleep
    case .rested: .rested
    case .recovery: .restDay
    case .welcomeBack: .comeback
    case .waiting: .waiting
    case .pump: facts.recordToday ? .record : .trained
    case .windDown: .windDown
    case .ill: .ill
    case .paused: .paused
    case .midSession: .midSession
    case .unread, .night, .trained, .walked, .fed, .calm, .doneEarlier: nil
    }
  }

  /// Koa is low on energy or resting: no "ready when you are" lines and no dares.
  ///
  /// Koa mệt, đang nghỉ hoặc buồn ngủ: không nói "sẵn sàng", không thách.
  public static let quietMoods: Set<KoaMood.Reason> = [
    .shortSleep, .recovery, .windDown, .ill, .paused, .midSession,
  ]

  /// Part of the user's day, from their own sleep hours.
  ///
  /// Buổi trong ngày của người này, để lời chào hợp giờ: "Chào buổi sáng" chỉ khi vừa dậy và đúng là buổi sáng.
  public enum DayPart: String, Sendable, Hashable, CaseIterable { case morning, day, evening }

  public static func part(hour: Int, minute: Int = 0, sleep: KoaMood.SleepWindow = .standard) -> DayPart {
    // Sau nửa đêm trời còn tối: vẫn là buổi tối, dù người này vừa dậy hay chưa ngủ (Kiệt 22/12).
    if hour < 4 || hour >= 18 { return .evening }
    return hour < 12 && sleep.minutesAwake(hour: hour, minute: minute) < 3 * 60 ? .morning : .day
  }

  /// Nét mặt của một câu: lên đỉnh, lắng lại. `flaps`: có mấp máy miệng khi nói. Mặt mệt, mặt
  /// lo thì giữ yên, miệng cười mở sẽ làm câu nghe hời hợt.
  public struct Face: Sendable, Hashable {
    public let peak: KoaFlags.Expression
    public let settle: KoaFlags.Expression
    public let flaps: Bool
  }

  public static func face(_ t: Topic) -> Face {
    switch t {
    case .greet, .birthday: Face(peak: .grin, settle: .happy, flaps: true)
    case .trained: Face(peak: .grin, settle: .content, flaps: true)
    case .record, .allDone: Face(peak: .delighted, settle: .happy, flaps: true)
    case .missedYou: Face(peak: .surprised, settle: .happy, flaps: true)
    case .comeback: Face(peak: .warm, settle: .happy, flaps: true)
    // "Bạn đang ốm" mà cười híp mắt thì như đang vui vì chuyện ấy (22/12): mặt dịu, mắt mở, chỉ miệng nói.
    case .ill: Face(peak: .content, settle: .content, flaps: false)
    case .paused: Face(peak: .warm, settle: .content, flaps: true)
    case .walked, .midSession: Face(peak: .happy, settle: .content, flaps: true)
    case .restDay, .fed: Face(peak: .warm, settle: .content, flaps: true)
    case .rested: Face(peak: .happy, settle: .content, flaps: true)
    case .shortSleep: Face(peak: .sleepy, settle: .sleepy, flaps: false)
    case .overate, .nudge: Face(peak: .sheepish, settle: .content, flaps: false)
    case .emptyLate: Face(peak: .plead, settle: .sheepish, flaps: false)
    case .calm: Face(peak: .happy, settle: .thinking, flaps: true)
    case .poke: Face(peak: .surprised, settle: .grin, flaps: false)
    // chạm theo chỗ (04/11): gần gũi, không thái quá (Kiệt: không tức giận ngay từ lần chạm đầu) —
    // xoa đầu lim dim, tai và chân ngượng ngùng, bụng cười khúc khích, má vui; "no no no" phụng phịu
    // chỉ khi bị bấm mũi nhiều lần (`KoaTap.topic`)
    case .pokeHead: Face(peak: .warm, settle: .content, flaps: true)
    case .pokeEar: Face(peak: .happy, settle: .content, flaps: true)
    case .pokeNose: Face(peak: .nope, settle: .sheepish, flaps: true)
    case .pokeBelly: Face(peak: .grin, settle: .happy, flaps: true)
    case .pokeFeet: Face(peak: .sheepish, settle: .content, flaps: true)
    case .pokeFace: Face(peak: .happy, settle: .content, flaps: true)
    case .pokeArm: Face(peak: .delighted, settle: .happy, flaps: true)
    case .dusty: Face(peak: .sheepish, settle: .content, flaps: true)
    case .milestone: Face(peak: .grin, settle: .happy, flaps: true)
    case .shelf: Face(peak: .delighted, settle: .happy, flaps: true)
    case .newItem: Face(peak: .grin, settle: .happy, flaps: true)
    case .waiting: Face(peak: .grin, settle: .content, flaps: true)
    case .windDown: Face(peak: .sleepy, settle: .sleepy, flaps: false)
    }
  }

  /// Số câu khác nhau của mỗi chủ đề trong bảng dịch.
  public static func variants(_ t: Topic) -> Int {
    switch t {
    case .poke: 4
    case .overate, .birthday, .nudge, .milestone, .shelf, .newItem: 1
    case .trained, .calm: 6
    case .restDay: 5
    case .record, .waiting: 3
    default: 2
    }
  }

  /// From this variant on, the line carries a real number or name of this user (their lift, their plan).
  ///
  /// Từ câu này trở đi là câu có số hay tên thật của người dùng; các câu trước là câu chung.
  static func firstFact(_ t: Topic) -> Int {
    switch t {
    case .restDay, .trained, .calm: 3
    case .record, .waiting: 2
    default: variants(t)
    }
  }

  /// Which lines to try, in order: the ones with this user's facts first, then the general ones, and the line said
  /// last time only when nothing else can be built.
  ///
  /// Thứ tự thử câu: câu có sự thật của người dùng trước, câu chung sau; câu vừa nói lần trước để cuối.
  public static func order<G: RandomNumberGenerator>(_ t: Topic, last: Int?, using g: inout G) -> [Int] {
    let all = 0..<variants(t), split = firstFact(t)
    let mixed = all.filter { $0 >= split }.shuffled(using: &g) + all.filter { $0 < split }.shuffled(using: &g)
    return mixed.filter { $0 != last } + mixed.filter { $0 == last }
  }

  public struct Beat: Sendable, Hashable {
    public let topic: Topic
    public let variant: Int
    /// Giây bóng thoại ở lại.
    public let seconds: Double
    /// Khẩu hình theo đúng câu nói (`visemes`), mỗi hình một nhịp `mouthStep`.
    public let mouth: [KoaFlags.Expression]
    /// How the line ends (question, exclamation, statement), so the voice can rise or fall on the last syllable.
    public let ending: Ending

    public init(topic: Topic, variant: Int, line: String = "") {
      self.topic = topic
      self.variant = variant
      // có bóng thoại là miệng cử động (Kiệt 04/11) — cả mặt mệt, mặt lo: chỉ miệng đổi, mắt giữ
      mouth = line.isEmpty ? [] : KoaTalk.visemes(line)
      ending = KoaTalk.ending(of: line)
      // đủ lâu để đọc: phần miệng nói xong rồi còn nán lại một nhịp
      seconds = max(topic == .poke ? 1.8 : 2.8, KoaTalk.mouthStart + Double(mouth.count) * KoaTalk.mouthStep + 1.2)
    }

    /// Nét mặt (mắt, lông mày) ở giây `t`: đỉnh suốt lúc nói, rồi lắng.
    public func face(at t: Double) -> KoaFlags.Expression {
      let f = KoaTalk.face(topic)
      return t < KoaTalk.mouthStart + Double(mouth.count) * KoaTalk.mouthStep ? f.peak : f.settle
    }

    /// Khẩu hình ở giây `t` (chỉ miệng, `KoaRender.Options.mouth`); `nil` = không nói.
    public func mouth(at t: Double) -> KoaFlags.Expression? {
      guard t >= KoaTalk.mouthStart else { return nil }
      let i = Int((t - KoaTalk.mouthStart) / KoaTalk.mouthStep)
      return i < mouth.count ? mouth[i] : nil
    }

    /// Nét mặt ở giây `t` của câu: đỉnh, mấp máy theo nhịp không đều, rồi lắng.
    public func expression(at t: Double) -> KoaFlags.Expression {
      let f = KoaTalk.face(topic)
      if t < KoaTalk.mouthStart { return f.peak }
      let i = Int((t - KoaTalk.mouthStart) / KoaTalk.mouthStep)
      return i < mouth.count ? mouth[i] : f.settle
    }
  }

  // MARK: - Voice melody

  /// How a line ends, read from its final punctuation.
  public enum Ending: Sendable, Hashable { case statement, question, exclaim }

  /// Which notes a topic speaks in: tired, sheepish or pleading lines sit low; big, bright moments sit high.
  public enum Register: Sendable, Hashable { case low, warm, bright }

  /// One voice syllable file (`koa-talk-*`, made by `tools/koa-sound/koala.py`). Steps are ordered by pitch.
  ///
  /// Âm tiết giọng Koa (21/12/2026): sáu nốt ngũ cung C5…C6, hai nốt trầm G4, A4, và hai âm tiết lướt
  /// (lên giọng cuối câu hỏi, hạ giọng cuối câu kể).
  public enum Syllable: String, Sendable, Hashable, CaseIterable {
    case low1 = "koa-talk-low-1", low2 = "koa-talk-low-2"
    case c5 = "koa-talk-1", d5 = "koa-talk-2", e5 = "koa-talk-3", g5 = "koa-talk-4", a5 = "koa-talk-5", c6 = "koa-talk-6"
    case rise = "koa-talk-rise", fall = "koa-talk-fall"
  }

  /// The ending of a line: the last `?` or `!` before any trailing quotes, emoji or spaces; else a statement.
  public static func ending(of line: String) -> Ending {
    for c in line.reversed() {
      if c == "?" || c == "？" { return .question }
      if c == "!" || c == "！" { return .exclaim }
      if c.isLetter || c.isNumber || c == "." || c == "…" { return .statement }
    }
    return .statement
  }

  /// The register of a topic, from the face it peaks with.
  public static func register(_ t: Topic) -> Register {
    switch face(t).peak {
    case .sleepy, .sheepish, .plead, .nope, .tired, .sad: .low
    case .delighted, .surprised, .grin: .bright
    default: .warm
    }
  }

  /// Notes a register walks over, low to high.
  public static func scale(_ r: Register) -> [Syllable] {
    switch r {
    case .low: [.low1, .low2, .c5, .d5, .e5]
    case .warm: [.c5, .d5, .e5, .g5, .a5]
    case .bright: [.e5, .g5, .a5, .c6]
    }
  }

  /// The melody of `count` spoken syllables, like Animalese: a stepwise walk on the register's scale (rising in
  /// the first half, settling in the second), never the same note twice in a row, and an ending that follows the
  /// punctuation — a question glides up, an exclamation lands on the top note, a statement of three or more
  /// syllables glides down (low voices settle on the lowest note instead).
  ///
  /// Giai điệu câu nói (21/12/2026): trước đây mỗi âm tiết là một nốt ngẫu nhiên, câu hỏi không lên giọng —
  /// nghe như tiếng píp rời rạc. Giờ câu có hình (lên rồi lắng) và kết theo dấu câu.
  public static func melody(
    count: Int, ending: Ending, register: Register, using rng: inout some RandomNumberGenerator
  ) -> [Syllable] {
    guard count > 0 else { return [] }
    let notes = scale(register)
    var i = notes.count / 2
    var out: [Syllable] = []
    for k in 0..<count {
      let last = k == count - 1
      if last, ending == .question {
        out.append(.rise)
        break
      }
      if last, k > 0, ending == .exclaim {
        let top = notes.count - 1
        out.append(notes[out.last == notes[top] ? top - 1 : top])
        break
      }
      if last, count >= 3, ending == .statement {
        out.append(register == .low ? (out.last == notes[0] ? notes[1] : notes[0]) : .fall)
        break
      }
      if k > 0 {
        // lên ở nửa đầu, lắng ở nửa sau; thỉnh thoảng nhảy hai bậc cho sinh động
        let up = Double(k) < Double(count) / 2 ? 0.65 : 0.35
        var step = Double.random(in: 0..<1, using: &rng) < up ? 1 : -1
        if Double.random(in: 0..<1, using: &rng) < 0.2 { step *= 2 }
        var next = i + step
        if next < 0 || next >= notes.count { next = i - step.signum() }
        i = min(max(next, 0), notes.count - 1)
      }
      out.append(notes[i])
    }
    return out
  }

  /// Miệng bắt đầu nói sau khi mặt lên đỉnh, mỗi khẩu hình giữ một nhịp.
  public static let mouthStart = 0.7
  public static let mouthStep = 0.12

  /// Khẩu hình theo chữ, như cách Duolingo cho nhân vật nói (viseme): "a" há to, "o", "u" tròn môi,
  /// "e", "i" kéo ngang, "m", "b", "p" khép lại, dấu câu ngừng hơi. Ký tự dấu tiếng Việt quy về chữ
  /// gốc. Phụ âm khác giữ nguyên hình trước để miệng không giật theo từng chữ.
  public static func visemes(_ text: String) -> [KoaFlags.Expression] {
    let plain = text.folding(options: .diacriticInsensitive, locale: .init(identifier: "vi")).lowercased()
    var out: [KoaFlags.Expression] = []
    var last = KoaFlags.Expression.content
    for ch in plain {
      switch ch {
      case "a": last = .say2
      case "o", "u", "w": last = .say1
      case "e", "i", "y": last = .say3
      case "m", "b", "p", "f", "v": last = .content
      case " ": continue
      case ",", ".", "!", "?", ":", ";":
        out += [.content, .content]
        last = .content
        continue
      default:
        if !ch.isLetter && !ch.isNumber { continue }
      }
      if out.last != last || out.count % 3 == 0 { out.append(last) }
    }
    out.append(.content)
    return out
  }

  /// Sổ các chủ đề đã nói hôm nay, theo tài khoản: một chuyện chỉ kể một lần mỗi ngày.
  public struct Log: Sendable, Hashable, Codable {
    public var day: String
    public var said: [Topic]
    public var userId = ""
    /// The line last used for each topic; survives midnight, so tomorrow's rest day does not open with today's words.
    ///
    /// Câu dùng lần gần nhất của mỗi chủ đề, giữ qua ngày mới. `nil` = sổ của bản cũ.
    public var lines: [String: Int]?

    public init(day: String, said: [Topic] = [], userId: String = "") {
      self.day = day
      self.said = said
      self.userId = userId
    }

    public func today(_ day: String) -> Log {
      guard self.day != day else { return self }
      var next = Log(day: day, userId: userId)
      next.lines = lines
      return next
    }

    public func last(_ topic: Topic) -> Int? { lines?[topic.rawValue] }
    public mutating func used(_ topic: Topic, variant: Int) { lines = (lines ?? [:]).merging([topic.rawValue: variant]) { $1 } }

    /// Remember what was just told. Today's record and the record milestone are one story under two names: telling
    /// either closes both, also after the milestone has left the feed.
    ///
    /// Kể kỷ lục dưới tên nào thì cũng là đã kể cả hai.
    public mutating func note(_ topic: Topic, milestoneIsRecord: Bool) {
      let pair: Set<Topic> = [.milestone, .record]
      for t in Topic.allCases where t == topic || (milestoneIsRecord && pair.contains(topic) && pair.contains(t)) {
        if !said.contains(t) { said.append(t) }
      }
    }
  }

  /// Chuyện đáng nói nhất lúc này, CHỈ từ sự thật của ngày. `nil` = im lặng cũng được.
  /// `greeting`: người xem vừa quay lại sau một lúc vắng — mở lời bằng câu giải thích nét mặt (nếu mặt khác
  /// thường), không thì chào. `skip`: chủ đề vừa thử mà thiếu số liệu, bỏ qua lượt này.
  /// `opening`: câu đầu của lần ghé này, dù vừa đi 1 phút hay cả ngày — mặt khác thường thì luôn nói vì sao.
  public static func pick(
    _ facts: KoaCompanion.Facts, log: Log, greeting: Bool, opening: Bool = false, skip: Set<Topic> = []
  ) -> Topic? {
    var skip = skip
    // kỷ lục và mốc kỷ lục là một chuyện: đã kể dưới tên này thì thôi kể dưới tên kia
    if facts.milestoneIsRecord {
      if log.said.contains(.milestone) { skip.insert(.record) }
      if log.said.contains(.record) { skip.insert(.milestone) }
    }
    var why = explains(facts)
    if why == .record, skip.contains(.record) { why = .trained }
    if let w = why, skip.contains(w) { why = nil }
    let away = facts.awayDays >= KoaVisits.awayDays && !log.said.contains(.missedYou) && !skip.contains(.missedYou)
    // Vừa trở lại sau mấy ngày vắng: chào trước, trừ khi mặt đang mang một chuyện phải giải thích.
    if greeting || opening {
      if away, why == nil || why == .comeback { return .missedYou }
      if let why { return why }
    }
    var order: [Topic] = []
    // mặt vừa đổi trong lúc đang ở phòng: nói lý do trước
    if let why { order.append(why) }
    let unwell = facts.unwell || KoaMood.unwell.contains(facts.mood)
    // Đang mừng (sinh nhật, xong hết việc) thì mốc kể sau chuyện ấy. Đêm, ốm, nghỉ, ngủ ít, buổi dở: để dành (1.3).
    if facts.milestone, [.birthday, .allDone].contains(facts.mood), !unwell { order.append(.milestone) }
    if away { order.append(.missedYou) }
    if facts.mood == .birthday { order.append(.birthday) }
    if facts.recordToday { order.append(.record) }
    // chỉ khi hôm nay còn định tập: ngày nghỉ, ốm, tạm nghỉ hay đã tập rồi thì không nói chuyện "làm lại"
    if facts.comebackKey != nil, !facts.trainedToday, !unwell, !facts.planRests, facts.mood != .recovery {
      order.append(.comeback)
    }
    if [.allDone, .doneEarlier].contains(facts.mood) { order.append(.allDone) }
    if facts.trainedToday { order.append(.trained) }
    if facts.walkedToday { order.append(.walked) }
    switch facts.mood {
    case .shortSleep: order.append(.shortSleep)
    case .recovery: order.append(.restDay)
    case .rested: order.append(.rested)
    case .fed: order.append(.fed)
    default: break
    }
    if facts.restDay, !facts.trainedToday, !unwell { order.append(.restDay) }
    // phòng bụi: nhờ dọn sau chuyện tập / ăn ngủ của ngày, trước câu nói vu vơ
    if facts.dust > 0, !unwell { order.append(.dusty) }
    // mốc mới đi trước mọi chuyện thường của ngày; lời chào vẫn mở đầu
    if facts.milestone, KoaMood.milestoneMayLead(facts.mood), !unwell { order.insert(.milestone, at: 0) }
    if greeting { order.insert(.greet, at: 0) }
    // xong hết việc rồi thì không hỏi "hôm nay mình làm gì đây?"
    if !quietMoods.contains(facts.mood), facts.mood != .doneEarlier, facts.mood != .allDone { order.append(.calm) }
    return order.first { !log.said.contains($0) && !skip.contains($0) }
  }

  /// Lịch nói trong một lượt ở phòng: câu đầu sau khi Koa kịp nhìn người xem, tối đa ba câu,
  /// nói ít thì mỗi câu mới có giá trị.
  public struct Schedule: Sendable, Hashable {
    public static let first = 2.0
    public static let gap = 26.0
    public static let maxPerVisit = 3

    public var nextAt: Double
    public var spoken = 0

    public init(openedAt: Double) { nextAt = openedAt + Self.first }

    public func due(at t: Double) -> Bool { spoken < Self.maxPerVisit && t >= nextAt }

    /// Koa's face just changed for a reason worth saying: speak soon, even if this visit's lines are used up.
    ///
    /// Mặt Koa vừa đổi (tới giờ tập, buồn ngủ, xong hết việc…): nói sớm, không đợi hết khoảng nghỉ.
    public mutating func hurry(at t: Double) {
      nextAt = t + Self.first
      spoken = min(spoken, Self.maxPerVisit - 1)
    }

    public mutating func spoke(at t: Double, seconds: Double) {
      spoken += 1
      nextAt = t + seconds + Self.gap
    }
  }

  /// Koa's face while not talking. A big smile is a peak: it rises for a reason (a behaviour, a touch, a line) and
  /// settles back to the resting face. Nothing here smiles on a timer: a closed-eye smile every 14–24 s with no cause
  /// read as a tic (Kiệt 21/12), so between events Koa stays on the resting face and lives through gaze, blinks and
  /// breathing.
  ///
  /// Nét mặt lúc không nói: cười lớn có cớ thì lên đỉnh rồi lắng về mặt nghỉ, không tự mỉm theo giờ. Đổi giữa hai mặt
  /// mở mắt thì kèm chớp mắt (`blinkDue`) để giấu bước nhảy, vì bản vẽ không có khung trung gian.
  public struct Rest: Sendable, Hashable {
    public static let peakHold = 2.6
    public static let softHold = 5.6
    /// Mặt vừa đổi ở lại ít nhất ngần này giây: đổi dồn dập thì người xem chưa đọc kịp mặt cũ.
    public static let minHold = 1.8

    private var held: KoaFlags.Expression?
    private var heldFor = 0.0
    private var clock = 0.0
    private var shown: KoaFlags.Expression?
    private var shownAt = 0.0
    private var started = false
    /// Khung này mặt vừa đổi.
    public private(set) var blinkDue = false

    public init() {}

    /// `raw`: mặt của hành vi (`nil` = không có), `day`: mặt của ngày. `nil` = giữ nguyên mặt ngày.
    public mutating func step(
      _ dt: Double, raw: KoaFlags.Expression?, day: KoaFlags.Expression
    ) -> KoaFlags.Expression? {
      advance(dt, raw: raw)
      var out = resolve(raw, day: day)
      if started, out != shown {
        if clock - shownAt < Self.minHold { out = shown } else { shownAt = clock }
      }
      // mắt đang nhắm hay sắp nhắm thì không chớp: chớp chỉ để giấu bước đổi giữa hai mặt mở mắt
      blinkDue = started && out != shown && !KoaFlags.eyesClosed(out) && !KoaFlags.eyesClosed(shown)
      started = true
      shown = out
      return out
    }

    /// Koa đang nói, mặt do câu nói quyết: đồng hồ vẫn chạy, nếu không thì nói xong mặt cũ quay lại.
    public mutating func speaking(_ dt: Double, raw: KoaFlags.Expression?, face: KoaFlags.Expression) {
      advance(dt, raw: raw)
      blinkDue = false
      started = true
      if face != shown { shownAt = clock }
      shown = face
    }

    private mutating func advance(_ dt: Double, raw: KoaFlags.Expression?) {
      clock += dt
      if raw != held {
        held = raw
        heldFor = 0
      } else {
        heldFor += dt
      }
    }

    private func resolve(_ raw: KoaFlags.Expression?, day: KoaFlags.Expression) -> KoaFlags.Expression? {
      if let raw {
        guard raw == .grin || raw == .delighted else { return raw }
        if heldFor < Self.peakHold { return raw }
        return heldFor < Self.softHold ? .happy : .content
      }
      // tròn mắt suốt ngày cũng thành sticker; lo thì để câu nói lo, mặt vẫn thư thái
      guard [.happy, .grin, .delighted, .surprised].contains(day) else { return nil }
      return .content
    }
  }
}

/// Cartoon squash and stretch, roughly preserving volume.
///
/// Co giãn kiểu hoạt hình: thân vươn dài khi nhảy lên, bẹp xuống lúc tiếp đất rồi nảy về, giữ thể
/// tích gần như cũ (rộng ra khi lùn đi). Đây là nguyên tắc số một của Disney, squash and stretch.
public struct KoaSquash: Sendable, Hashable {
  static let stretch = 0.012
  static let maxStretch = 0.1
  static let landing = 0.13

  private var amount = 0.0
  private var velocity = 0.0
  private var lastHop = 0.0

  public init() {}

  public var y: Double { 1 + amount }
  public var x: Double { 1 - amount * 0.7 }

  /// `hop`: Koa đang cao hơn mặt đứng bao nhiêu.
  public mutating func step(_ dt: Double, hop: Double) {
    guard dt > 0 else { return }
    let airborne = hop > 0.5
    if lastHop > 0.5, !airborne { amount = -Self.landing }
    lastHop = hop
    let target = airborne ? min(Self.maxStretch, hop * Self.stretch) : 0
    // lò xo hơi non: nảy qua một nhịp nhỏ rồi lắng
    let w = 22.0, damping = 0.45
    velocity += (-2 * damping * w * velocity - w * w * (amount - target)) * min(dt, 1.0 / 30)
    amount += velocity * min(dt, 1.0 / 30)
  }
}
