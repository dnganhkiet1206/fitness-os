public import Foundation
public import Observation

/// My buddies, and the sharing of my own workout with them. One per signed-in account.
///
/// Sổ bạn tập. Không ai được xem thì không gửi gì lên máy chủ.
@MainActor @Observable
public final class BuddyBook {
  public enum Phase: Sendable, Hashable { case loading, ready, failed, unavailable }

  public let userId: String
  public private(set) var phase: Phase = .loading
  public private(set) var buddies: [Buddy] = []
  /// Lời cổ vũ vừa tới, chờ màn tập hiện.
  public var cheers: [ReceivedCheer] = []
  /// Bạn đã được cổ vũ ở set nào (`id|session|done`): bấm rồi thì đợi họ xong set sau.
  public private(set) var cheered: Set<String> = []
  /// Buổi đang tập riêng, không gửi cho ai.
  public private(set) var privateSession: String?
  /// Buổi của bạn mình mà mình đang tập theo (`id|session`), kể cả khi họ đã tập xong từ hôm trước.
  public private(set) var following: String?
  /// Bạn vừa bắt đầu tập, báo đúng một lần mỗi buổi.
  @ObservationIgnored public var onStarted: (@MainActor (Buddy) -> Void)?

  @ObservationIgnored private let remote: any BuddyRemote
  @ObservationIgnored private let store: any KeyValueStore
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private var closed = false
  @ObservationIgnored private var sent: BuddyStatus?
  @ObservationIgnored private var waiting: BuddyStatus?
  @ObservationIgnored private var sending = false
  @ObservationIgnored private var generation = 0
  /// Chưa xoá được buổi trên máy chủ (mất mạng lúc bấm "Tập riêng"): thử lại ở lượt đọc sau.
  @ObservationIgnored private var hiding = false

  public init(userId: String, remote: any BuddyRemote, store: any KeyValueStore, clock: any WallClock = SystemWallClock()) {
    self.userId = userId
    self.remote = remote
    self.store = store
    self.clock = clock
    privateSession = store.string(forKey: Self.key(userId, "private"))
    following = store.string(forKey: Self.key(userId, "following"))
  }

  /// Khoá trên máy; xoá tài khoản thì xoá hết (`forget`).
  static func key(_ userId: String, _ what: String) -> String { "ascnd.buddy.\(what).\(userId)" }

  public static func forget(userId: String, in store: any KeyValueStore) {
    for what in ["private", "seen", "marks", "following"] { store.remove(key(userId, what)) }
  }

  public func close() {
    closed = true
    onStarted = nil
  }

  public var training: [Buddy] { buddies.filter(\.isTraining) }
  /// Người để so nhịp trong buổi của mình: người mình tập theo, không thì người đang tập.
  public var companion: Buddy? {
    buddies.first { b in b.live.map { "\(b.id)|\($0.session)" == following } ?? false } ?? training.first
  }

  public func follow(_ b: Buddy) {
    guard let live = b.live else { return }
    following = "\(b.id)|\(live.session)"
    store.set("\(b.id)|\(live.session)", forKey: Self.key(userId, "following"))
  }

  public func unfollow() {
    following = nil
    store.remove(Self.key(userId, "following"))
  }

  public var sharesWithSomeone: Bool { buddies.contains(where: \.shareLive) }

  // MARK: - Đọc

  public func refresh() async {
    guard !closed else { return }
    generation += 1
    let gen = generation
    do {
      let rows = try await remote.list()
      // Vừa đổi công tắc hay có lượt đọc mới hơn: bỏ bản cũ, kẻo công tắc nhảy ngược.
      guard !closed, gen == generation else { return }
      buddies = rows.compactMap(Buddy.init(json:))
      phase = .ready
      announce()
    } catch {
      guard !closed, gen == generation else { return }
      let why = error as? BuddyFailure
      if why == .unavailable {
        phase = .unavailable
        buddies = []
      } else if phase != .ready {
        phase = .failed
      }
    }
    await flush()
  }

  private func announce() {
    let key = Self.key(userId, "seen")
    var seen = (store.string(forKey: key) ?? "").split(separator: "\n").map(String.init)
    for buddy in buddies {
      guard let live = buddy.live, live.active else { continue }
      let id = "\(buddy.id)|\(live.session)"
      guard !seen.contains(id) else { continue }
      seen.append(id)
      // Mở app sau khi bạn đã tập lâu rồi thì "vừa bắt đầu" là sai: thẻ trên trang đã nói đủ.
      if buddy.notify, clock.nowMillis().millis - live.startedAt.millis < 40 * 60_000 { onStarted?(buddy) }
    }
    store.set(seen.suffix(40).joined(separator: "\n"), forKey: key)
  }

  // MARK: - Kết bạn

  public func invite(share: Bool) async throws(BuddyFailure) -> String { try await run { try await $0.invite(share: share) } }

  /// Tên người mời (có thể rỗng). Ném `.gone` khi mã không dùng được, `.ownInvite` khi là mã của mình.
  public func peek(_ code: String) async throws(BuddyFailure) -> String {
    guard let v = try await run({ try await $0.peek(code: code) }) else { throw .gone }
    if v["mine"]?.boolValue == true { throw .ownInvite }
    return v["name"]?.stringValue ?? ""
  }

  public func accept(_ code: String, share: Bool) async throws(BuddyFailure) {
    try await run { try await $0.accept(code: code, share: share) }
    await refresh()
  }

  /// Đổi ngay trên màn, hỏng thì trả lại như cũ.
  public func set(_ id: String, _ change: (inout Buddy) -> Void) async throws(BuddyFailure) {
    guard let i = buddies.firstIndex(where: { $0.id == id }) else { throw .gone }
    let old = buddies[i]
    change(&buddies[i])
    if !buddies[i].shareLive { buddies[i].shareWeights = false }
    let new = buddies[i]
    generation += 1
    do {
      try await run { try await $0.set(friend: id, share: new.shareLive, weights: new.shareWeights, notify: new.notify) }
    } catch {
      if let i = buddies.firstIndex(where: { $0.id == id }), buddies[i] == new { buddies[i] = old }
      throw error
    }
    // Vừa bật chia sẻ giữa buổi: gửi luôn, không đợi set sau.
    if new.shareLive, !old.shareLive, let last = waiting ?? sent {
      sent = nil
      waiting = last
      await flush()
    }
  }

  public func remove(_ id: String) async throws(BuddyFailure) {
    try await run { try await $0.remove(friend: id) }
    generation += 1
    buddies.removeAll { $0.id == id }
  }

  private func run<T: Sendable>(_ work: (any BuddyRemote) async throws -> T) async throws(BuddyFailure) -> T {
    do { return try await work(remote) } catch { throw error as? BuddyFailure ?? .server }
  }

  // MARK: - Buổi của mình

  /// Gọi mỗi khi tiến độ buổi tập đổi. Gửi lại khi có mạng ở lượt đọc sau.
  public func publish(_ status: BuddyStatus?) async {
    guard let status, status.session != privateSession, clock.nowMillis().millis - status.startedAt.millis < 12 * 3_600_000 else { return }
    noteMark(status)
    guard status != sent else { return }
    // Mở lại app ở một buổi đã xong từ trước: không báo lại.
    if sent == nil, waiting == nil, status.ended { return }
    if status.ended { unfollow() }
    waiting = status
    await flush()
  }

  private func flush() async {
    if hiding, !closed, (try? await remote.hide()) != nil { hiding = false }
    guard !closed, !sending, phase == .ready, sharesWithSomeone else { return }
    sending = true
    defer { sending = false }
    while var status = waiting, !closed {
      let full = status
      waiting = nil
      // Không ai được xem mức tạ thì mức tạ không rời máy.
      if !buddies.contains(where: \.shareWeights) { (status.kg, status.reps) = (nil, nil) }
      do {
        let reply = try await remote.publish(status, marks: marks(status.session))
        guard !closed else { return }
        sent = full
        cheers += (reply["cheers"]?.arrayItems ?? []).compactMap { v in
          v["kind"]?.stringValue.flatMap(BuddyCheer.init(rawValue:)).map { ReceivedCheer(name: v["name"]?.stringValue ?? "", kind: $0) }
        }
      } catch {
        if waiting == nil, full.session != privateSession { waiting = full }
        return
      }
    }
  }

  /// Giây của từng set đã xong. Nhớ trên máy: app bị đóng giữa buổi thì nhịp không mất.
  private func noteMark(_ s: BuddyStatus) {
    var marks = marks(s.session)
    guard marks.count != s.done else { return }
    let now = max(0, Int((clock.nowMillis().millis - s.startedAt.millis) / 1000))
    if marks.count > s.done { marks.removeLast(marks.count - s.done) }
    while marks.count < s.done { marks.append(now) }
    store.set("\(s.session)\n" + marks.map(String.init).joined(separator: ","), forKey: Self.key(userId, "marks"))
  }

  private func marks(_ session: String) -> [Int] {
    let parts = (store.string(forKey: Self.key(userId, "marks")) ?? "").split(separator: "\n")
    guard parts.count == 2, parts[0] == session else { return [] }
    return parts[1].split(separator: ",").compactMap { Int($0) }
  }

  /// "Tập riêng buổi này": bật là máy chủ xoá ngay buổi đang hiện cho bạn mình.
  public func setPrivate(_ on: Bool, _ status: BuddyStatus?, session: String) async throws(BuddyFailure) {
    if on {
      privateSession = session
      store.set(session, forKey: Self.key(userId, "private"))
      waiting = nil
      sent = nil
      hiding = true
      try await run { try await $0.hide() }
      hiding = false
    } else {
      hiding = false
      privateSession = nil
      store.remove(Self.key(userId, "private"))
      await publish(status)
    }
  }

  // MARK: - Cổ vũ

  private static func cheerKey(_ b: Buddy) -> String { "\(b.id)|\(b.live?.session ?? "")|\(b.live?.done ?? 0)" }
  public func hasCheered(_ b: Buddy) -> Bool { cheered.contains(Self.cheerKey(b)) }

  public func cheer(_ b: Buddy, _ kind: BuddyCheer) async throws(BuddyFailure) {
    let key = Self.cheerKey(b)
    guard cheered.insert(key).inserted else { return }
    do {
      try await run { try await $0.cheer(friend: b.id, kind) }
    } catch {
      cheered.remove(key)
      throw error
    }
  }
}
