import Foundation

/// Koa remembers and has a mood, connecting the behaviour director to the user's real life.
///
/// Koa nhớ và có khí sắc (30/10): nối đạo diễn hành vi với đời thật của người dùng.
///
/// `KoaMood` trả lời "hôm nay mặt Koa thế nào", `KoaDirector` trả lời "giờ Koa làm gì". Tệp
/// này là phần giữa: những gì Koa còn mang theo khi người dùng rời phòng rồi quay lại.
///
/// - `Facts`: sự thật app đã biết (Gains, lịch tuần, `KoaMood`). Không có sự kiện nào tự sinh.
/// - `Memory`: lưu trên máy theo tài khoản. Mỗi khoảnh khắc chỉ một lần theo khoá của nó.
/// - `Affect`: khí sắc liên tục, TÍNH RA từ ký ức theo giờ thật, nên không reset khi đổi màn
///   và tự phai. Không có giá trị nào giảm vì người dùng không tập: nghỉ không bị phạt.
public enum KoaCompanion {
  /// Khoảnh khắc thật đáng phản ứng, ưu tiên từ trên xuống.
  public enum Moment: String, Sendable, Hashable, Codable, CaseIterable {
    /// Quay lại sau ≥ 3 ngày không tập (`KoaGains.returning`): mừng, không trách.
    case comeback
    /// Lên hạng Gains.
    case rankUp
    /// Buổi hôm nay có kỷ lục cá nhân.
    case record
    /// Buổi tập đã ghi hôm nay.
    case workout
  }

  public struct Facts: Sendable, Hashable {
    /// Ngày địa phương, làm khoá một lần mỗi ngày.
    public var day: String
    public var trainedToday: Bool
    public var recordToday: Bool
    public var restDay: Bool
    /// `KoaSchedule.comebackKey`: một đợt quay lại, `nil` = không phải đang quay lại.
    public var comebackKey: String?
    public var rank: Int
    /// Vì sao Koa có nét mặt hôm nay.
    public var mood: KoaMood.Reason
    /// Có mốc hành trình chưa nhắc (`KoaMomentFeed`).
    public var milestone = false
    /// The new milestone IS the record of today's session: one story, told once (as either topic).
    ///
    /// Mốc mới chính là kỷ lục hôm nay: một chuyện, chỉ kể một lần (22/12: trước kể hai lần trong 30 giây).
    public var milestoneIsRecord = false
    /// Mức bụi của phòng (0 = sạch): Koa nhờ người dùng giúp dọn (Kiệt 04/11).
    public var dust = 0
    /// What the plan says, whatever face Koa wears now (at bedtime or on a birthday the face no longer tells):
    /// recover today, and because of illness or a pause.
    ///
    /// Kế hoạch bảo nghỉ hôm nay; nghỉ vì ốm hay tạm nghỉ.
    public var planRests = false
    public var unwell = false
    /// Only a walk today, no session. Hôm nay mới đi bộ.
    public var walkedToday = false
    /// Full days the user had not opened the app before today (`KoaVisits`); 0 = was here recently.
    public var awayDays = 0

    public init(
      day: String, trainedToday: Bool = false, recordToday: Bool = false, restDay: Bool = false,
      comebackKey: String? = nil, rank: Int = 0, mood: KoaMood.Reason = .calm
    ) {
      self.day = day
      self.trainedToday = trainedToday
      self.recordToday = recordToday
      self.restDay = restDay
      self.comebackKey = comebackKey
      self.rank = rank
      self.mood = mood
    }

    /// Đọc từ Gains, cùng nguồn với thẻ hạng và trạng thái "pump".
    public init(gains: KoaGains.State, today: LocalDate, mood: KoaMood.Reason) {
      // State dựng tay / cũ không tách được đi bộ (`strengthHistoryKnown` tắt) thì dùng `lastSession` như trước.
      let trained = (gains.strengthHistoryKnown ? gains.lastActiveSession : gains.lastSession) == today
      self.init(
        day: today.description, trainedToday: trained, recordToday: trained && gains.lastRecord,
        restDay: gains.restToday, comebackKey: KoaSchedule.comebackKey(gains), rank: gains.rank, mood: mood)
      walkedToday = !trained && gains.lastSession == today
    }
  }

  /// Khí sắc, mỗi trục 0…1. Quyết định Koa HAY làm gì, không phải cho điểm người dùng.
  public struct Affect: Sendable, Hashable {
    /// Năng lượng: thấp thì nghỉ nhiều, đi chậm, tai hơi cụp.
    public var energy: Double
    /// Tự hào sau việc thật: đứng thẳng hơn, hay ngắm bảng số và kệ tạ.
    public var pride: Double
    /// Gần gũi sau khi được chạm: hay nhìn người xem, đứng gần hơn.
    public var warmth: Double
    /// Ngày nghỉ đã đặt: thư thả (khác với mệt).
    public var calm: Bool

    public init(energy: Double = 0.6, pride: Double = 0, warmth: Double = 0, calm: Bool = false) {
      self.energy = energy
      self.pride = pride
      self.warmth = warmth
      self.calm = calm
    }
  }

  /// Tự hào giảm một nửa sau 3 giờ, gần gũi sau 20 phút (giây).
  public static let prideHalfLife = 3 * 3600.0
  public static let warmthHalfLife = 20 * 60.0
  /// Rời phòng trong chừng này giây thì quay lại Koa còn ở chỗ cũ.
  public static let spotMemory = 30 * 60.0

  public struct Memory: Sendable, Hashable, Codable {
    /// Hạng đã biết; `nil` = lần đầu (lấy làm mốc, không ăn mừng hạng có sẵn).
    public var rank: Int?
    public var workoutDay: String?
    public var recordDay: String?
    public var comebackKey: String?
    public var pride = 0.0
    public var prideAt = 0.0
    public var warmth = 0.0
    public var warmthAt = 0.0
    /// Chỗ đứng lần cuối: `true` = trên bục.
    public var onStage = true
    public var x: Double?
    public var d: Double?
    public var spotAt = 0.0
    /// Đồ vật vừa ghé (mới nhất cuối), để lần sau không ghé lại đúng món đó.
    public var visited: [String] = []

    public init() {}

    static func decayed(_ v: Double, from t: Double, to now: Double, halfLife: Double) -> Double {
      v * pow(0.5, max(0, now - t) / halfLife)
    }

    /// Ghi nhận sự thật. Hạng lần đầu thấy chỉ là mốc.
    public mutating func observe(_ f: Facts) {
      if rank == nil { rank = f.rank }
    }

    /// Khoảnh khắc chưa phản ứng, nếu có.
    public func moment(_ f: Facts) -> Moment? {
      if let k = f.comebackKey, k != comebackKey { return .comeback }
      if let r = rank, f.rank > r { return .rankUp }
      if f.recordToday, recordDay != f.day { return .record }
      if f.trainedToday, workoutDay != f.day { return .workout }
      return nil
    }

    /// Đã phản ứng. Việc của cùng một buổi gộp một lần: lên hạng thì không ăn mừng kỷ lục rồi
    /// lại ăn mừng buổi tập.
    public mutating func react(_ m: Moment, _ f: Facts, at now: Double) {
      if m == .comeback {
        comebackKey = f.comebackKey
        warmth = min(1, affect(f, at: now).warmth + 0.6)
        warmthAt = now
        return
      }
      rank = max(rank ?? 0, f.rank)
      if f.recordToday { recordDay = f.day }
      if f.trainedToday { workoutDay = f.day }
      pride = m == .workout ? 0.7 : 1
      prideAt = now
    }

    /// Người dùng chạm Koa.
    public mutating func touched(_ f: Facts, at now: Double) {
      warmth = min(1, Self.decayed(warmth, from: warmthAt, to: now, halfLife: warmthHalfLife) + 0.25)
      warmthAt = now
    }

    public mutating func remember(_ s: KoaRoomMap.Spot, visited v: [String], at now: Double) {
      onStage = s.plane == .stage
      x = s.x
      d = s.d
      spotAt = now
      visited = Array(v.suffix(3))
    }

    /// Where Koa resumes if the room was left a moment ago. Only spots on the podium: opening the room on a Koa tucked
    /// behind the shelf looked lonely (Kiệt 23/12/2026).
    ///
    /// Chỗ đứng để tiếp tục, nếu mới rời đi chưa lâu. Chỉ trên bục: mở phòng ra mà Koa đứng nép sau kệ thì lủi thủi.
    public func resumeSpot(at now: Double) -> KoaRoomMap.Spot? {
      guard onStage, let x, let d, now >= spotAt, now - spotAt < spotMemory else { return nil }
      let s = KoaRoomMap.Spot(onStage ? .stage : .floor, x, d)
      return KoaRoomMap.valid(s) ? s : nil
    }

    public func affect(_ f: Facts, at now: Double) -> Affect {
      Affect(
        energy: KoaCompanion.energy(f), pride: Self.decayed(pride, from: prideAt, to: now, halfLife: prideHalfLife),
        warmth: Self.decayed(warmth, from: warmthAt, to: now, halfLife: warmthHalfLife), calm: f.restDay)
    }
  }

  /// Năng lượng theo lý do của nét mặt hôm nay. Ngày nghỉ không phải mệt: chỉ chậm lại.
  public static func energy(_ f: Facts) -> Double {
    let e: Double
    switch f.mood {
    case .night: e = 0.25
    case .shortSleep: e = 0.35
    case .recovery, .ill, .paused: e = 0.4
    case .unread, .calm: e = 0.6
    case .welcomeBack, .doneEarlier, .midSession: e = 0.7
    case .fed, .walked: e = 0.65
    case .trained: e = 0.75
    case .windDown: e = 0.35
    case .waiting, .pump, .birthday: e = 0.8
    case .rested, .allDone: e = 0.9
    }
    return f.restDay ? min(e, 0.55) : e
  }
}

/// When the user last opened the app, to know a real absence.
///
/// "Bạn về rồi! Mình nhớ bạn" trước đây nói với cả người mở app hằng ngày mà chỉ chưa tập (22/12). Từ nay chỉ khi
/// thật sự vắng app từ `awayDays` ngày; tính theo ngày trên máy, từng tài khoản.
public struct KoaVisits: Sendable, Hashable, Codable {
  /// Days without opening the app before Koa says he missed the user.
  public static let awayDays = 3

  public var lastOpen: LocalDate?
  /// The day of the last return after an absence, and how long the absence was.
  public var returnedOn: LocalDate?
  public var gap = 0

  public init() {}

  /// The app came to the foreground on `day`. The first ever opening is not a return.
  public mutating func opened(on day: LocalDate) {
    if let last = lastOpen, day > last {
      let n = day.daysSinceEpoch - last.daysSinceEpoch
      if n >= Self.awayDays { (returnedOn, gap) = (day, n) }
    }
    lastOpen = max(lastOpen ?? day, day)
  }

  /// How many days the user was away, on the day they came back; 0 on any other day.
  public func away(on day: LocalDate) -> Int { returnedOn == day ? gap : 0 }
}
