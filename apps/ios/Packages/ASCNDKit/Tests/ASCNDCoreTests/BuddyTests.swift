@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Training buddies: what leaves the phone, what is announced, and the QR handoff as untrusted input.
@MainActor
struct BuddyTests {
  actor Remote: BuddyRemote {
    var rows: [JSONValue] = []
    var failure: BuddyFailure?
    var published: [(status: BuddyStatus, marks: [Int])] = []
    var calls: [String] = []
    var reply: JSONValue = .object(["viewers": .number(1), "cheers": .array([])])
    func setRows(_ r: [JSONValue]) { rows = r }
    func fail(_ f: BuddyFailure?) { failure = f }
    func setReply(_ r: JSONValue) { reply = r }
    private func note(_ s: String) throws {
      if let failure { throw failure }
      calls.append(s)
    }
    func list() async throws -> [JSONValue] { if let failure { throw failure }; return rows }
    func invite(share: Bool) async throws -> String { try note("invite:\(share)"); return "ABCDEF123456" }
    func peek(code: String) async throws -> JSONValue? {
      if let failure { throw failure }
      return code == "ABCDEF123456" ? .object(["name": .string("Minh"), "mine": .bool(false)]) : nil
    }
    func accept(code: String, share: Bool) async throws { try note("accept:\(code):\(share)") }
    func set(friend: String, share: Bool, weights: Bool, notify: Bool) async throws { try note("set:\(share):\(weights):\(notify)") }
    func remove(friend: String) async throws { try note("remove") }
    func publish(_ status: BuddyStatus, marks: [Int]) async throws -> JSONValue {
      if let failure { throw failure }
      published.append((status, marks))
      return reply
    }
    func hide() async throws { try note("hide") }
    func cheer(friend: String, _ kind: BuddyCheer) async throws { try note("cheer:\(kind.rawValue)") }
  }

  final class Memory: KeyValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    func string(forKey key: String) -> String? { lock.withLock { values[key] } }
    func set(_ value: String, forKey key: String) { lock.withLock { values[key] = value } }
    func remove(_ key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
    var isEmpty: Bool { lock.withLock { values.isEmpty } }
  }

  static let start = EpochMillis(1_791_183_600_000)
  let clock = ManualClock(BuddyTests.start)
  let remote = Remote()
  let memory = Memory()

  func book() -> BuddyBook { BuddyBook(userId: "me", remote: remote, store: memory, clock: clock) }

  func row(
    _ id: String = "m", share: Bool = true, weights: Bool = false, notify: Bool = true, live: Bool = false,
    session: String = "s1", done: Int = 2
  ) -> JSONValue {
    .object([
      "id": .string(id), "name": .string("Minh"), "share_live": .bool(share), "share_weights": .bool(weights),
      "notify": .bool(notify), "they_share": .bool(live), "week": .number(2),
      "live": live
        ? .object([
          "session": .string(session), "workout": .string("Push"), "exercise": .string("Bench"), "set": .number(3),
          "sets": .number(4), "done": .number(Double(done)), "total": .number(12), "kg": .null, "reps": .null,
          "marks": .array([.number(0), .number(150)]), "active": .bool(true),
          "plan": .array([.object(["n": .string("Bench"), "s": .number(4), "r": .number(6)]), .object(["s": .number(1)])]),
          "started_at": .string(WorkoutSessionRecord.iso8601(Self.start)),
        ]) : .null,
    ])
  }

  func status(done: Int, ended: Bool = false, session: String = "mine") -> BuddyStatus {
    BuddyStatus(
      session: session, startedAt: Self.start, workout: "Push", exercise: "Bench", set: 1, sets: 4, done: done, total: 12,
      kg: 80, reps: "6", plan: [.init(name: "Bench", sets: 4, reps: 6)], ended: ended)
  }

  @Test func rowsParseAndBadPlanItemsAreDropped() throws {
    let b = try #require(Buddy(json: row(live: true)))
    let live = try #require(b.live)
    #expect(b.isTraining && live.plan == [.init(name: "Bench", sets: 4, reps: 6)] && live.kg == nil)
    #expect(live.done(at: 149) == 1 && live.done(at: 150) == 2)
    #expect(Buddy(json: .object([:])) == nil)
  }

  @Test func aMissingServerHidesTheFeatureAndOfflineKeepsTheList() async {
    let b = book()
    await remote.fail(.unavailable)
    await b.refresh()
    #expect(b.phase == .unavailable)
    await remote.fail(nil)
    await remote.setRows([row()])
    await b.refresh()
    await remote.fail(.offline)
    await b.refresh()
    #expect(b.phase == .ready && b.buddies.count == 1)
  }

  @Test func nothingLeavesThePhoneWithoutAViewer() async {
    let b = book()
    await remote.setRows([row(share: false)])
    await b.refresh()
    await b.publish(status(done: 1))
    #expect(await remote.published.isEmpty)
  }

  @Test func weightsStayHomeUntilSomeoneMaySeeThem() async {
    let b = book()
    await remote.setRows([row()])
    await b.refresh()
    await b.publish(status(done: 1))
    #expect(await remote.published.last?.status.kg == nil)
    await remote.setRows([row(weights: true)])
    await b.refresh()
    await b.publish(status(done: 2))
    #expect(await remote.published.last?.status.kg == 80)
  }

  @Test func marksFollowSetsAndUndo() async {
    let b = book()
    await remote.setRows([row()])
    await b.refresh()
    await b.publish(status(done: 1))
    clock.advance(90_000)
    await b.publish(status(done: 2))
    #expect(await remote.published.last?.marks == [0, 90])
    await b.publish(status(done: 1))
    #expect(await remote.published.last?.marks == [0])
    // App bị đóng rồi mở lại: nhịp vẫn còn.
    let again = book()
    await again.refresh()
    clock.advance(30_000)
    await again.publish(status(done: 2))
    #expect(await remote.published.last?.marks == [0, 120])
  }

  @Test func aFailedSendGoesOutWithTheNextRefresh() async {
    let b = book()
    await remote.setRows([row()])
    await b.refresh()
    await remote.fail(.offline)
    await b.publish(status(done: 1))
    await remote.fail(nil)
    #expect(await remote.published.isEmpty)
    await b.refresh()
    #expect(await remote.published.count == 1)
    await b.refresh()
    #expect(await remote.published.count == 1, "không gửi lại thứ đã gửi")
  }

  @Test func aPrivateWorkoutIsWithdrawnEvenIfTheFirstTryFails() async {
    let b = book()
    await remote.setRows([row()])
    await b.refresh()
    await b.publish(status(done: 1))
    await remote.fail(.offline)
    await #expect(throws: BuddyFailure.offline) { try await b.setPrivate(true, status(done: 1), session: "mine") }
    await remote.fail(nil)
    await b.refresh()
    #expect(await remote.calls == ["hide"])
    await b.publish(status(done: 2))
    #expect(await remote.published.count == 1)
    await b.publish(status(done: 1, session: "next"))
    #expect(await remote.published.count == 2, "buổi sau lại chia sẻ như thường")
  }

  @Test func startIsAnnouncedOncePerWorkout() async {
    let b = book()
    var heard: [String] = []
    b.onStarted = { heard.append($0.live?.session ?? "") }
    await remote.setRows([row(live: true), row("q", notify: false, live: true)])
    await b.refresh()
    await b.refresh()
    let reopened = book()
    reopened.onStarted = { heard.append($0.live?.session ?? "") }
    await reopened.refresh()
    #expect(heard == ["s1"])
    clock.advance(60 * 60_000)
    await remote.setRows([row(live: true, session: "s2")])
    await reopened.refresh()
    #expect(heard == ["s1"], "đã tập một tiếng thì không còn là vừa bắt đầu")
  }

  @Test func cheersArriveWithASetAndAreSentOncePerSet() async throws {
    let b = book()
    await remote.setRows([row(live: true)])
    await b.refresh()
    await remote.setReply(.object(["cheers": .array([
      .object(["name": .string("Minh"), "kind": .string("strong")]), .object(["kind": .string("lạ")]),
    ])]))
    await b.publish(status(done: 1))
    #expect(b.cheers.map(\.kind) == [.strong])
    try await b.cheer(b.buddies[0], .go)
    try await b.cheer(b.buddies[0], .go)
    #expect(await remote.calls == ["cheer:go"])
    await remote.setRows([row(live: true, done: 3)])
    await b.refresh()
    #expect(!b.hasCheered(b.buddies[0]))
  }

  @Test func aFailedSwitchGoesBack() async {
    let b = book()
    await remote.setRows([row(weights: true)])
    await b.refresh()
    await remote.fail(.offline)
    await #expect(throws: BuddyFailure.offline) { try await b.set("m") { $0.shareLive = false } }
    #expect(b.buddies[0].shareLive && b.buddies[0].shareWeights)
  }

  @Test func invitesAndCodes() async throws {
    let b = book()
    #expect(try await b.peek("ABCDEF123456") == "Minh")
    await #expect(throws: BuddyFailure.gone) { try await b.peek("000000000000") }
    #expect(BuddyLink.code(from: " abcd ef12-3456 ") == "ABCDEF123456")
    #expect(BuddyLink.code(from: "ascnd://buddy?i=ABCDEF123456") == "ABCDEF123456")
    #expect(BuddyLink.code(from: "xyz") == nil && BuddyLink.shown("ABCDEF123456") == "ABCD EF12 3456")
    await b.refresh()
    #expect(!memory.isEmpty)
    BuddyBook.forget(userId: "me", in: memory)
    #expect(memory.isEmpty)
  }

  @Test func theHandoffSurvivesTheQRCodeAndRefusesJunk() throws {
    let rows = [
      PlannedSet(key: "a1", exerciseName: "Ép ngực tạ đơn", ordinal: 1, of: 2, weightKg: 20, reps: 8, plannedRest: 90),
      PlannedSet(key: "a2", exerciseName: "Ép ngực tạ đơn", ordinal: 2, of: 2, weightKg: 20, reps: 8, plannedRest: 90),
    ]
    var duo = DuoWorkout()
    duo.start("w", rows: rows, progress: DayProgress())
    let key = WorkoutFocus.exerciseKey(rows[0])
    duo.finish(key, .init(kg: 10, reps: "12"), memory: "x|w")
    duo.finish(key, .init(kg: 22.5, reps: "8"), memory: "x")
    duo.skip(key)
    duo.finish(key, .init(kg: 0, reps: "45s"), memory: "x")
    let h = try #require(BuddyHandoff(duo, rows: rows, workout: "Ngực", at: Self.start))
    let text = try #require(h.text)
    #expect(BuddyHandoff(text: text) == h)
    #expect(h.sets.map(\.warmup) == [true, false, false] && h.sets[1].kg == 22.5 && h.sets[2].reps.durationSec == 45)
    let url = try #require(BuddyLink.url(code: "ABCDEF123456", handoff: h))
    // 02/01/2027, thử thật: tham số từng tên `code`, app tưởng là link đăng nhập và nuốt mất.
    #expect(AuthLink(url) == nil)
    #expect(DeepLink.target(url) == .screen(.buddy(code: "ABCDEF123456", sets: text)))
    #expect(DeepLink.target(URL(string: "ascnd://buddy?i=zz")!) == .tab(.workouts))

    func junk(_ json: String) -> BuddyHandoff? { BuddyHandoff(text: Data(json.utf8).base64EncodedString()) }
    // Dài nhất mà còn cho ra mã thì cả link vẫn vừa một QR mức M (2 331 byte).
    #expect(h.text == text)
    func long(_ n: Int) -> BuddyHandoff? {
      let sets = Array(repeating: "\"122.5x12\"", count: 3).joined(separator: ",")
      let e = (0..<n).map { #"{"n":"Bài số \#($0) tên khá dài","s":[\#(sets)]}"# }.joined(separator: ",")
      return junk(#"{"id":"\#(UUID().uuidString)","at":1798873727,"w":"x","e":[\#(e)]}"#)
    }
    let fits = (1...40).compactMap(long).filter { $0.text != nil }
    #expect(fits.count > 10 && fits.count < 40)
    #expect(fits.allSatisfy { BuddyLink.url(code: "ABCDEF123456", handoff: $0)!.absoluteString.utf8.count <= 2_331 })

    let id = UUID().uuidString
    #expect(junk(#"{"id":"\#(id)","at":1,"w":"x","e":[{"n":"Bench","s":["60x8"]}]}"#) != nil)
    #expect(junk(#"{"id":"\#(id)","at":1,"w":"x","e":[{"n":"Bench","s":["60x8","9999x8"]}]}"#) == nil)
    #expect(junk(#"{"id":"nope","at":1,"w":"x","e":[{"n":"Bench","s":["60x8"]}]}"#) == nil)
    #expect(junk(#"{"id":"\#(id)","at":1,"w":"x","e":[]}"#) == nil && BuddyHandoff(text: "%%%") == nil)
  }
}
