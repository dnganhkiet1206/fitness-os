@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Test thuộc tính lô 3 (Kiệt giao 29/11, #527): `StateWriter` (lớp Trạng thái #161, AUD-29) kiểm theo
/// mô hình. Server giả GIỮ từng lệnh gửi lại; test chọn lệnh nào trả về, theo thứ tự nào, với kết quả
/// nào (ok / gone / mất mạng / lỗi khác). Seed cố định (`SplitMix64`), nên tất định.
///
/// - **S1 — mỗi khoá một lượt bay:** không bao giờ có hai lệnh gửi cùng khoá đang chờ.
/// - **S2 — không gửi thừa, giá trị tuyệt đối:** giá trị gửi luôn khác giá trị server lúc gửi.
/// - **S3 — ý cuối thắng:** khoá không còn ý chờ, không lượt bay, không bị báo gone / lỗi / bỏ, thì
///   giá trị server bằng lần `set` cuối cùng.
/// - **S4 — đĩa khớp bộ nhớ (AUD-29):** ảnh đã lưu luôn đúng các ý đang chờ.
/// - **S6 — mất mạng giữ ý:** lỗi mất mạng không bao giờ thành lỗi bỏ ý.
/// - **S7 — `set` báo đúng:** đang bay → `.queued`; trùng server → `.unchanged`; có mạng → `.sending`.
/// - **S5 — hội tụ:** có mạng, `flush`, mọi lượt trả ok → không còn ý nào, server bằng ý cuối.
@MainActor
@Suite struct StateWriterPropertyTests {
  struct Offline: Error {}
  struct Boom: Error {}

  enum Reply { case ok, gone, offline, boom }

  /// Server giả: giữ lệnh, ghi lại giá trị thật.
  @MainActor
  final class Server {
    var truth: [String: Bool] = [:]
    var held: [(key: String, value: Bool, resume: CheckedContinuation<Reply, Never>)] = []
    var violations: [String] = []
    /// Kết quả trả về gần nhất của mỗi khoá (S6).
    var lastReply: [String: Reply] = [:]

    func send(_ key: String) -> StateWriter.Send {
      { [unowned self] value in
        // ↳ S1: khoá này chưa có lệnh nào đang chờ.
        if self.held.contains(where: { $0.key == key }) { self.violations.append("S1: hai lượt bay cho \(key)") }
        // ↳ S2: không gửi lại đúng giá trị server đang có.
        if (self.truth[key] ?? false) == value { self.violations.append("S2: gửi thừa \(key)=\(value)") }
        let reply = await withCheckedContinuation { c in self.held.append((key, value, c)) }
        self.lastReply[key] = reply
        switch reply {
        case .ok:
          self.truth[key] = value
          return .ok
        case .gone: return .gone
        case .offline: throw Offline()
        case .boom: throw Boom()
        }
      }
    }
  }

  final class Disk: StateIntentPersistence, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [StateIntent] = []
    var snapshot: [StateIntent] { lock.withLock { stored } }
    func load() throws -> [StateIntent] { lock.withLock { stored } }
    func save(_ intents: [StateIntent]) throws { lock.withLock { stored = intents } }
  }

  @MainActor
  final class Run {
    let server: Server
    let disk = Disk()
    var online = true
    var writer: StateWriter!
    /// Lần `set` cuối mỗi khoá.
    var last: [String: Bool] = [:]
    /// Khoá mà ý cuối đã bị bỏ có chủ đích (gone / lỗi / `remove` / `clear`).
    var dropped: Set<String> = []
    var rng: SplitMix64

    init(seed: UInt64) {
      server = Server()
      rng = SplitMix64(seed: seed)
      writer = makeWriter()
    }

    func makeWriter() -> StateWriter {
      let w = StateWriter(environment: .init(
        online: { [unowned self] in self.online },
        isOffline: { $0 is Offline },
        onGone: { [unowned self] in self.dropped.insert($0) },
        onError: { [unowned self] k, _ in
          // ↳ S6: mất mạng giữ ý tới lần có mạng, không bao giờ thành lỗi bỏ ý.
          if self.server.lastReply[k] == .offline { self.server.violations.append("S6: mất mạng làm bỏ ý \(k)") }
          self.dropped.insert(k)
        }))
      w.attachPersistence(disk)
      return w
    }

    func pick(_ n: Int) -> Int { Int(rng.next(below: UInt64(n))) }
  }

  static let keys = ["s:1", "s:2", "g:a", "g:b"]

  static func drain() async {
    for _ in 0..<20 { await Task.yield() }
  }

  static func step(_ r: Run) async {
    let roll = r.pick(100)
    switch roll {
    case 0..<40:
      let key = keys[r.pick(keys.count)]
      let value = r.pick(2) == 0
      let truth = r.server.truth[key] ?? false
      // Sau `drain`, khoá đang bay đúng bằng khoá có lệnh đang bị giữ ở server giả.
      let flying = r.server.held.contains { $0.key == key }
      let outcome = r.writer.set(key: key, value: value, server: truth, send: r.server.send(key))
      // ↳ S7: điều `set` báo khớp điều đã xảy ra.
      let expected: StateWriter.Outcome =
        flying ? .queued : value == truth ? .unchanged : r.online ? .sending : .queued
      if outcome != expected { r.server.violations.append("S7: set \(key)=\(value) báo \(outcome), chờ \(expected)") }
      r.last[key] = value
      r.dropped.remove(key)
    case 40..<50:
      r.online.toggle()
      if r.online { r.writer.flush() }
    case 50..<80:
      guard !r.server.held.isEmpty else { return }
      let h = r.server.held.remove(at: r.pick(r.server.held.count))
      let p = r.pick(100)
      h.resume.resume(returning: p < 70 ? .ok : p < 78 ? .gone : p < 90 ? .offline : .boom)
    case 80..<86:
      // Cả khoá đang bay (phản ví dụ 29/11, đã sửa: lượt cũ vẫn chạy, ý mới xếp sau nó).
      let key = keys[r.pick(keys.count)]
      if r.writer.remove(key: key) { r.dropped.insert(key) }
    case 86..<88:
      r.writer.clear()
      r.dropped.formUnion(keys)
    default:
      // Tắt app, mở lại: chỉ khi không lượt nào đang bay (lượt bay của app cũ chết cùng app).
      guard r.server.held.isEmpty else { return }
      r.writer = r.makeWriter()
      for key in r.writer.pendingKeys {
        r.writer.adopt(key: key, server: r.server.truth[key] ?? false, send: r.server.send(key))
      }
    }
    await drain()
  }

  static func check(_ r: Run, _ at: String) {
    for v in r.server.violations { Issue.record("\(v) (\(at))") }
    r.server.violations.removeAll()
    // ↳ S4: đĩa khớp bộ nhớ.
    let disk = Dictionary(uniqueKeysWithValues: r.disk.snapshot.map { ($0.key, $0.desired) })
    let memory = Dictionary(uniqueKeysWithValues: r.writer.pendingKeys.map { ($0, r.writer.pending($0)!) })
    #expect(disk == memory, "S4: đĩa \(disk) ≠ bộ nhớ \(memory) (\(at))")
    // ↳ S3: ý cuối thắng.
    for key in keys where r.writer.pending(key) == nil && !r.server.held.contains(where: { $0.key == key }) {
      guard let want = r.last[key], !r.dropped.contains(key) else { continue }
      #expect((r.server.truth[key] ?? false) == want, "S3: \(key) server \(r.server.truth[key] ?? false) ≠ ý cuối \(want) (\(at))")
    }
  }

  @Test(arguments: Array(UInt64(1)...12))
  func randomRunsKeepTheStateRules(seed: UInt64) async {
    let r = Run(seed: seed)
    for i in 0..<400 {
      await Self.step(r)
      Self.check(r, "seed \(seed) bước \(i)")
    }
    // ↳ S5: hội tụ.
    r.online = true
    r.writer.flush()
    await Self.drain()
    var rounds = 0
    while !r.server.held.isEmpty, rounds < 50 {
      for h in r.server.held { h.resume.resume(returning: .ok) }
      r.server.held.removeAll()
      await Self.drain()
      rounds += 1
    }
    Self.check(r, "seed \(seed) hội tụ")
    #expect(r.writer.size == 0, "S5: còn \(r.writer.pendingKeys) sau khi có mạng và mọi lượt ok")
    for (key, want) in r.last where !r.dropped.contains(key) {
      #expect((r.server.truth[key] ?? false) == want, "S5: \(key)")
    }
  }

  // MARK: KoaMomentFeed

  static func moments(_ rng: inout SplitMix64, today: LocalDate) -> [KoaJourney.Moment] {
    let kinds = KoaJourney.Kind.allCases
    return (0..<Int(rng.next(below: 12))).map { i in
      let kind = kinds[Int(rng.next(below: UInt64(kinds.count)))]
      let value = [3, 7, 30, 5, 2][Int(rng.next(below: 5))]
      return KoaJourney.Moment(id: "m\(i)", kind: kind, date: today.adding(days: -Int(rng.next(below: 6)) + 1), value: value)
    }
  }

  /// F1: không trả mốc đã thấy / quá hạn / tương lai. F2: có mốc lớn còn mở thì trả mốc lớn (đầu
  /// tiên theo thứ tự). F3: `nil` chỉ khi không còn mốc mở. F4: đánh dấu đã thấy rồi hỏi lại thì
  /// tiến lên, dừng sau tối đa n bước, và mỗi mốc mở được nhắc đúng một lần.
  @Test(arguments: Array(UInt64(1)...200))
  func momentFeedNeverRepeatsAndPrefersMajor(seed: UInt64) {
    var rng = SplitMix64(seed: seed)
    let today = LocalDate("2026-11-29")!
    let all = Self.moments(&rng, today: today)
    func open(_ m: KoaJourney.Moment, _ seen: Set<String>) -> Bool {
      let age = today.daysSinceEpoch - m.date.daysSinceEpoch
      return !seen.contains(m.id) && age >= 0
        && age <= (m.major ? KoaMomentFeed.majorFreshDays : KoaMomentFeed.minorFreshDays)
    }
    var seen: Set<String> = Set(all.filter { _ in rng.next(below: 4) == 0 }.map(\.id))
    var shown: [String] = []
    for _ in 0...all.count {
      let next = KoaMomentFeed.next(all, seen: seen, today: today)
      let openNow = all.filter { open($0, seen) }
      guard let m = next else {
        #expect(openNow.isEmpty, "F3: nil mà còn \(openNow.map(\.id))")
        break
      }
      #expect(open(m, seen), "F1: trả \(m.id) đã thấy / quá hạn")
      #expect(m == (openNow.first { $0.major } ?? openNow.first), "F2: \(m.id) không phải mốc ưu tiên")
      shown.append(m.id)
      seen.insert(m.id)
    }
    #expect(Set(shown).count == shown.count, "F4: nhắc lại \(shown)")
    #expect(KoaMomentFeed.next(all, seen: seen, today: today) == nil, "F4: không dừng")
  }
}

/// Phản ví dụ S1 (test thuộc tính 29/11, #1033), đã sửa theo quyết định của Kiệt (29/11, "Sửa").
///
/// `remove(key:)` / `clear()` lúc khoá đang bay: lượt cũ vẫn chạy tới khi về, ý mới cùng khoá xếp SAU
/// nó (không mở lượt thứ hai), và phản hồi của lượt cũ không quyết định ý mới: `.ok` chỉ cập nhật giá
/// trị server; `.gone` / lỗi không bỏ ý mới và không báo gì.
@MainActor
@Suite struct StateWriterRemoveInFlightTests {
  static func make() -> (StateWriterPropertyTests.Server, StateWriter, Box) {
    let box = Box()
    let server = StateWriterPropertyTests.Server()
    let w = StateWriter(environment: .init(
      online: { true }, isOffline: { _ in false },
      onGone: { box.gone.append($0) }, onError: { k, _ in box.errors.append(k) }))
    return (server, w, box)
  }

  @MainActor final class Box {
    var gone: [String] = []
    var errors: [String] = []
  }

  @Test func removeWhileInFlightThenSetQueuesBehindTheOldFlight() async {
    let (server, w, _) = Self.make()
    w.set(key: "k", value: true, server: false, send: server.send("k"))
    await StateWriterPropertyTests.drain()
    #expect(server.held.count == 1)
    w.remove(key: "k")
    #expect(w.set(key: "k", value: true, server: false, send: server.send("k")) == .queued)
    await StateWriterPropertyTests.drain()
    // Một lượt bay duy nhất.
    #expect(server.held.count == 1 && server.violations.isEmpty)
    // Lượt cũ ghi được true: ý mới (true) đã trùng server, không gửi lại.
    server.held.removeFirst().resume.resume(returning: .ok)
    await StateWriterPropertyTests.drain()
    #expect(server.held.isEmpty && w.pending("k") == nil && server.truth["k"] == true)
  }

  @Test func oldFlightGoneDoesNotDropTheNewIntent() async {
    let (server, w, box) = Self.make()
    w.set(key: "k", value: true, server: false, send: server.send("k"))
    await StateWriterPropertyTests.drain()
    w.remove(key: "k")
    w.set(key: "k", value: true, server: false, send: server.send("k"))
    server.held.removeFirst().resume.resume(returning: .gone)
    await StateWriterPropertyTests.drain()
    // Không báo gone cho ý đã bỏ; ý mới được gửi bằng lượt của chính nó.
    #expect(box.gone.isEmpty && w.notice == nil)
    #expect(server.held.map(\.value) == [true] && w.pending("k") == true)
    server.held.removeFirst().resume.resume(returning: .ok)
    await StateWriterPropertyTests.drain()
    #expect(w.pending("k") == nil && server.truth["k"] == true && server.violations.isEmpty)
  }

  @Test func clearWhileInFlightThenOldFlightFailsQuietly() async {
    let (server, w, box) = Self.make()
    w.set(key: "k", value: true, server: false, send: server.send("k"))
    await StateWriterPropertyTests.drain()
    w.clear()
    server.held.removeFirst().resume.resume(returning: .boom)
    await StateWriterPropertyTests.drain()
    #expect(box.errors.isEmpty && w.notice == nil && w.size == 0)
  }
}
