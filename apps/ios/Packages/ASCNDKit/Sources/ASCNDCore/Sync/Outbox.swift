/// A Record-layer write waiting to be sent.
///
/// Một bản ghi lớp Ghi nhận đang chờ gửi.
public struct OutboxEntry: Sendable, Hashable, Codable, Identifiable {
  /// Idempotency key: sinh MỘT lần lúc tạo bản ghi, đi theo mọi lần gửi lại.
  /// Server bỏ trùng bằng nó (`onConflict: 'id', ignoreDuplicates`) — ADR-0003.
  public let id: String
  /// Chủ bản ghi. Không bao giờ được gửi dưới phiên của người khác.
  public let userId: String
  /// Loại bản ghi: `water`, `workout`, `weight`, `meal`, `sleep`,
  /// `measurement`, `biometrics` (baseline `KNOWN_KINDS`).
  public let kind: String
  public let payload: JSONValue
  public let createdAt: EpochMillis
  /// Bản ghi lại / xoá một buổi đã chốt: mảng set ĐÃ ghi trước lần sửa này.
  /// Lúc gửi, writer gộp phần thay đổi (`base` → `payload`) lên hàng đọc từ
  /// server thay vì đè cả hàng (`SessionRevisionMerge`). `nil` = bản ghi cũ
  /// (xếp hàng trước khi có trường này) hoặc loại không cần gộp — giữ cách ghi
  /// cũ. Optional nên hàng outbox đã lưu vẫn giải mã được.
  public let base: JSONValue?

  public internal(set) var history = FailureHistory()
  /// Sớm nhất được gửi lại lúc nào; `nil` = gửi ngay.
  public internal(set) var notBefore: EpochMillis?
  /// Lần lỗi trước là mất mạng: chờ có mạng rồi mới gửi.
  public internal(set) var needsNetwork = false

  public init(
    id: String, userId: String, kind: String, payload: JSONValue, createdAt: EpochMillis,
    base: JSONValue? = nil
  ) {
    self.id = id
    self.userId = userId
    self.kind = kind
    self.payload = payload
    self.createdAt = createdAt
    self.base = base
  }
}

/// A record that left the queue without reaching the server — kept on device for diagnosis and manual
/// retry (ADR-0003 §7).
///
/// Bản ghi đã rời hàng đợi mà không tới được server. Chỉ trên máy, để chẩn
/// đoán (ADR-0003 §7; baseline vứt đi) — và để gửi lại bằng tay qua
/// `Outbox.retryDead` (AUD-62): lỗi từng làm nó bỏ cuộc có thể đã hết (server
/// sửa, dữ liệu sửa), và bản ghi vẫn còn nguyên trên đĩa.
public struct DeadEntry: Sendable, Hashable, Codable {
  public enum Reason: String, Sendable, Hashable, Codable {
    /// Server hoặc dữ liệu từ chối; hỏi lại không đổi được gì.
    case refused
    /// Hết ngân sách thử lại cho lỗi tạm thời.
    case exhausted
    /// Thuộc tài khoản khác phiên hiện tại.
    case wrongAccount
  }

  public let entry: OutboxEntry
  public let reason: Reason
  public let failure: WriteFailure?
  public let at: EpochMillis
}

extension WriteFailure: Codable {
  private enum CodingKeys: String, CodingKey { case type, code }

  public init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    switch try c.decode(String.self, forKey: .type) {
    case "offline": self = .offline
    case "server": self = .server(code: try c.decodeIfPresent(String.self, forKey: .code))
    case "wrongAccount": self = .wrongAccount
    default: self = .unusable
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .offline: try c.encode("offline", forKey: .type)
    case .server(let code):
      try c.encode("server", forKey: .type)
      try c.encodeIfPresent(code, forKey: .code)
    case .wrongAccount: try c.encode("wrongAccount", forKey: .type)
    case .unusable: try c.encode("unusable", forKey: .type)
    }
  }
}

/// The Record queue: one sequential lane in creation order (ADR-0003). Pure rules; persistence is
/// elsewhere.
///
/// Hàng đợi lớp Ghi nhận: MỘT làn tuần tự, đúng thứ tự tạo (baseline
/// `scope: offline-write`). Hai lần ghi cùng `(user_id, date)` phải tới server
/// theo thứ tự, nếu không giá trị sai thắng.
///
/// Giá trị thuần: không I/O, không giờ hệ thống. `ASCNDStore` lưu nó, worker
/// gửi hỏi nó `next(...)` rồi báo lại `succeeded` / `failed`.
public struct Outbox: Sendable, Hashable, Codable {
  /// Trần số bản ghi `dead` giữ trong bộ nhớ — và trên đĩa sau lượt cắt lúc
  /// nạp (`OutboxStore.pruneDead`, R2-SYNC-03). `dead` chỉ là chẩn đoán: giữ
  /// mãi là bộ nhớ và tệp SQLite phình không giới hạn theo số lần gửi hỏng.
  /// Quá trần thì bản ghi cũ nhất rời đi trong lặng lẽ lúc có bản ghi mới bỏ
  /// cuộc; hàng chờ gửi không bao giờ bị cắt. Giá trị ghi ở
  /// `docs/CONSTRAINTS_AND_DEFERRED.md` §5 (17/11/2026).
  public static let maxDeadEntries = 100
  /// Tuổi tối đa của một bản ghi `dead` trên đĩa (30 ngày, R2-SYNC-03) —
  /// `OutboxStore.pruneDead` bỏ bản ghi cũ hơn lúc nạp hàng đợi.
  public static let deadMaxAgeMillis: Int64 = 30 * 24 * 3_600_000

  public private(set) var pending: [OutboxEntry] = []
  public private(set) var dead: [DeadEntry] = []
  /// Bản ghi đang được gửi. Không lưu xuống đĩa: app chết giữa chừng thì lần
  /// mở sau gửi lại — vô hại, server bỏ trùng theo `id`.
  public private(set) var inFlight: String?

  public init() {}

  /// Dựng lại từ nơi lưu (`ASCNDStore`), theo đúng thứ tự đã ghi.
  public init(pending: [OutboxEntry], dead: [DeadEntry]) {
    self.pending = pending
    self.dead = dead
  }

  private enum CodingKeys: String, CodingKey { case pending, dead }

  public enum Next: Sendable, Hashable {
    /// Gửi bản ghi này (đã đánh dấu đang gửi).
    case send(OutboxEntry)
    /// Đầu hàng chưa tới lúc gửi lại.
    case wait(until: EpochMillis)
    /// Đầu hàng chờ có mạng.
    case waitForNetwork
    /// Đang có một lượt gửi chưa xong.
    case busy
    /// Không có gì để gửi (hàng rỗng, hoặc chưa đăng nhập).
    case idle
  }

  public mutating func enqueue(_ entry: OutboxEntry) {
    guard !pending.contains(where: { $0.id == entry.id }) else { return }
    // Sửa hay xoá một hàng mà lệnh ghi hàng ấy còn nằm chờ: lệnh ghi phải đi trước, không thì server chưa có hàng,
    // lần sửa bị bỏ qua (hay buổi đã xoá sống lại khi lệnh ghi đi sau).
    if dead.contains(where: { $0.reason == .exhausted && Self.sameRow($0.entry, entry) }) {
      retryExhausted(for: entry.userId)
    }
    pending.append(entry)
  }

  /// Việc kế tiếp. Chỉ nhìn ĐẦU làn của người đang đăng nhập — mỗi tài khoản
  /// một làn tuần tự, đúng thứ tự tạo.
  ///
  /// Bản ghi của tài khoản khác KHÔNG bao giờ được gửi dưới phiên này, và cũng
  /// không bị vứt: chúng nằm yên (đỗ lại) tới khi chính chủ đăng nhập lại
  /// (round 3, AUD-06; #241 phương án (b)). Trước đây chúng bị chuyển sang
  /// `dead` rồi bị xoá ở lần đăng xuất sau — bản ghi offline của người dùng mất
  /// vĩnh viễn chỉ vì phiên hết hạn hay đổi tài khoản trên cùng máy.
  public mutating func next(now: EpochMillis, online: Bool, signedInUser: String?) -> Next {
    if inFlight != nil { return .busy }
    guard let user = signedInUser else { return .idle }
    guard let head = pending.first(where: { $0.userId == user }) else { return .idle }
    if head.needsNetwork && !online { return .waitForNetwork }
    if let t = head.notBefore, now < t { return .wait(until: t) }
    if !online { return .waitForNetwork }
    inFlight = head.id
    return .send(head)
  }

  /// Hai bản ghi nói về cùng một hàng trên server (ghi buổi, chấm điểm, sửa, xoá).
  private static func sameRow(_ a: OutboxEntry, _ b: OutboxEntry) -> Bool {
    guard a.userId == b.userId, let row = a.payload["id"]?.stringValue else { return false }
    return row == b.payload["id"]?.stringValue
  }

  public mutating func succeeded(id: String) {
    guard inFlight == id else { return }
    inFlight = nil
    pending.removeAll { $0.id == id }
  }

  public enum FailureOutcome: Sendable, Hashable {
    case willRetry(notBefore: EpochMillis, needsNetwork: Bool)
    case dead(DeadEntry.Reason)
  }

  /// Báo lượt gửi `id` thất bại. Bản ghi giữ vị trí đầu hàng nếu còn gửi lại.
  @discardableResult
  public mutating func failed(id: String, _ failure: WriteFailure, now: EpochMillis) -> FailureOutcome? {
    guard inFlight == id, let i = pending.firstIndex(where: { $0.id == id }) else { return nil }
    inFlight = nil
    var entry = pending[i]
    switch entry.history.record(failure) {
    case .retry(let delay, let needsNetwork):
      entry.notBefore = now + delay
      entry.needsNetwork = needsNetwork
      pending[i] = entry
      return .willRetry(notBefore: now + delay, needsNetwork: needsNetwork)
    case .giveUp(let permanent):
      pending.remove(at: i)
      let reason: DeadEntry.Reason = failure == .wrongAccount ? .wrongAccount : (permanent ? .refused : .exhausted)
      dead.append(DeadEntry(entry: entry, reason: reason, failure: failure, at: now))
      if reason == .exhausted {
        // Các lần sửa của cùng hàng ấy chờ cùng nó, giữ thứ tự.
        for later in pending where Self.sameRow(entry, later) {
          dead.append(DeadEntry(entry: later, reason: reason, failure: failure, at: now))
        }
        pending.removeAll { Self.sameRow(entry, $0) }
      }
      // Trần chẩn đoán (R2-SYNC-03): quá `maxDeadEntries` thì bản ghi cũ nhất
      // rời đi — `dead` là chẩn đoán, không phải dữ liệu người dùng.
      // Bản ghi chỉ hết lượt thử là dữ liệu còn phải gửi: bỏ bản ghi bị từ chối trước.
      while dead.count > Self.maxDeadEntries {
        dead.remove(at: dead.firstIndex { $0.reason != .exhausted } ?? 0)
      }
      return .dead(reason)
    }
  }

  /// Gửi lại một bản ghi đã bỏ cuộc (AUD-62): về lại hàng chờ với ngân sách
  /// thử lại MỚI (`FailureHistory` trắng, không hạn chờ, không chờ mạng) và
  /// GIỮ NGUYÊN `id` — idempotency key, server bỏ trùng nên gửi lại vô hại
  /// (`RemoteWriter`). Không cần nhập lại bằng tay: bản ghi vẫn còn nguyên.
  ///
  /// Về ĐẦU làn của chủ nó: bản ghi này rời làn trước mọi hàng đang chờ của
  /// cùng người, nên gửi trước chúng — giữ thứ tự của làn tuần tự (`next`,
  /// bất biến B4 của `OutboxPropertyTests`). Đưa nhiều bản ghi về liên tiếp
  /// thì bên gọi đi NGƯỢC danh sách `dead` để thứ tự gốc không đảo (hồi sinh
  /// lúc mở app). Trả về `false` khi không có bản ghi `dead` nào mang `id`.
  @discardableResult
  public mutating func retryDead(id: String) -> Bool {
    guard let i = dead.firstIndex(where: { $0.entry.id == id }) else { return false }
    var entry = dead.remove(at: i).entry
    // Đã có trong hàng chờ (đĩa lệch): chỉ cần bỏ bản sao `dead`, không xếp
    // trùng — `enqueue` cũng bỏ trùng theo id.
    guard !pending.contains(where: { $0.id == id }) else { return true }
    entry.history = FailureHistory()
    entry.notBefore = nil
    entry.needsNetwork = false
    if let j = pending.firstIndex(where: { $0.userId == entry.userId }) {
      pending.insert(entry, at: j)
    } else {
      pending.append(entry)
    }
    return true
  }

  /// Puts every entry that only ran out of retries back in its owner's lane, in the original order. The server never
  /// refused them, so they are still the user's data waiting to be sent, not diagnostics.
  ///
  /// Đưa mọi bản ghi HẾT LƯỢT THỬ của một người về hàng chờ, giữ thứ tự. Trả về số bản ghi.
  @discardableResult
  public mutating func retryExhausted(for user: String) -> Int {
    let ids = dead.filter { $0.entry.userId == user && $0.reason == .exhausted }.map(\.entry.id)
    // `retryDead` đặt lên đầu làn nên đi ngược để giữ thứ tự
    for id in ids.reversed() { retryDead(id: id) }
    return ids.count
  }

  /// What this account still has to send: the queue, plus entries that ran out of retries and will be sent again.
  ///
  /// Mọi thứ của người này còn phải gửi, kể cả bản ghi hết lượt thử (sẽ gửi lại), theo thứ tự gốc.
  public func unsent(for user: String?) -> [OutboxEntry] {
    let waiting = pending(for: user)
    let ids = Set(waiting.map(\.id))
    return dead(for: user).filter { $0.reason == .exhausted && !ids.contains($0.entry.id) }.map(\.entry) + waiting
  }

  /// Bản ghi chờ gửi của MỘT tài khoản (màn hình chỉ được thấy của người đang
  /// đăng nhập — #335).
  public func pending(for user: String?) -> [OutboxEntry] {
    guard let user else { return [] }
    return pending.filter { $0.userId == user }
  }

  /// Bản ghi đã bỏ cuộc của MỘT tài khoản.
  public func dead(for user: String?) -> [DeadEntry] {
    guard let user else { return [] }
    return dead.filter { $0.entry.userId == user }
  }

  /// Phiên kết thúc (đăng xuất, token hết hạn / bị thu hồi, đổi tài khoản):
  /// ĐỖ hàng đợi lại thay vì xoá (round 3, AUD-06; #241 (b)). Bản ghi vẫn mang
  /// `userId` của chủ, `next` chỉ gửi chúng dưới phiên của đúng chủ ấy, màn hình
  /// chỉ đếm / liệt kê của người đang đăng nhập. Trả về số bản ghi chờ gửi đang
  /// đỗ.
  ///
  /// Trước đây hàm này xoá sạch `pending` và `dead` (baseline
  /// `clearPersistedCache`): buổi tập ghi lúc mất mạng mất vĩnh viễn nếu người
  /// dùng đăng xuất — hay nếu Supabase báo SIGNED_OUT vì refresh token hết hạn —
  /// trước khi có mạng.
  @discardableResult
  public mutating func park() -> Int {
    inFlight = nil
    return pending.count
  }

  /// Xoá hẳn mọi bản ghi của MỘT tài khoản — chỉ khi tài khoản ấy đã bị xoá
  /// trên server (gửi tiếp chỉ còn bị từ chối). Trả về số bản ghi chờ gửi bị bỏ.
  @discardableResult
  public mutating func purge(userId: String) -> Int {
    let n = pending.filter { $0.userId == userId }.count
    if let f = inFlight, pending.contains(where: { $0.id == f && $0.userId == userId }) { inFlight = nil }
    pending.removeAll { $0.userId == userId }
    dead.removeAll { $0.entry.userId == userId }
    return n
  }
}
