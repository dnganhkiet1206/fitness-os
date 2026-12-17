@testable import ASCNDCore
import Foundation
import Testing

/// AI Coach (#527 Phase 6) — `use-coach-chat.tsx` @ fac9ac2.
struct CoachRulesTests {
  @Test func sseLinesLikeTheHook() {
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{"content":"Chào"}}]}"#) == .delta("Chào"))
    #expect(Coach.parse(line: "data: {\"choices\":[{\"delta\":{\"content\":\" bạn\"}}]}\r") == .delta(" bạn"))
    #expect(Coach.parse(line: "data: [DONE]") == .done)
    #expect(Coach.parse(line: ": keep-alive") == .skip)
    #expect(Coach.parse(line: "") == .skip)
    #expect(Coach.parse(line: "event: ping") == .skip)
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{}}]}"#) == .skip)  // vai trò, không chữ
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{"content":""}}]}"#) == .skip)
    #expect(Coach.parse(line: "data: {broken") == .skip)
  }

  @Test func titleIsFiftyUTF16UnitsWithoutHalfAnEmoji() {
    #expect(Coach.title("Ngắn") == "Ngắn")
    let long = String(repeating: "a", count: 60)
    #expect(Coach.title(long).count == 50)
    // 49 chữ + một emoji (2 đơn vị UTF-16): JS cắt đôi emoji; ở đây bỏ hẳn nửa ấy.
    let edge = String(repeating: "a", count: 49) + "💪" + "b"
    #expect(Coach.title(edge) == String(repeating: "a", count: 49))
  }

  @Test func tzOffsetIsMinutesBehindUTC() {
    let vn = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    // 2026-10-09 (UTC+7). Mốc 1970 thì sai: khi ấy Sài Gòn dùng UTC+8 (−480).
    #expect(Coach.tzOffset(vn, at: Date(timeIntervalSince1970: 1_791_500_000)) == -420)
    #expect(Coach.tzOffset(vn, at: Date(timeIntervalSince1970: 0)) == -480)
    #expect(Coach.tzOffset(TimeZone(identifier: "UTC")!, at: Date()) == 0)
  }

  @Test func learnOnlyFromAConversationWithTwoQuestionsAndSomethingNew() {
    let one = [Coach.Message(id: "1", role: .user, content: "a"), Coach.Message(id: "2", role: .assistant, content: "b")]
    #expect(!Coach.shouldLearn(one, learnedAt: 0))
    let two = one + [Coach.Message(id: "3", role: .user, content: "c")]
    #expect(Coach.shouldLearn(two, learnedAt: 0))
    #expect(!Coach.shouldLearn(two, learnedAt: 3))
  }

  @Test func wireSendsTheLastTwenty() {
    let msgs = (0..<25).map { Coach.Message(id: "\($0)", role: $0 % 2 == 0 ? .user : .assistant, content: "m\($0)") }
    guard case .array(let a) = Coach.wire(msgs) else { Issue.record("not array"); return }
    #expect(a.count == 20)
    #expect(a.first?["id"]?.stringValue == "5")
    #expect(a.last?["role"]?.stringValue == "user")
  }
}

@MainActor
struct CoachChatTests {
  final class Stream: CoachStream, @unchecked Sendable {
    let lock = NSLock()
    var chunks: [String] = ["Xin ", "chào"]
    var failure: EdgeFunction.Failure?
    private var log: [(Int, String, String, Int, UUID)] = []
    var calls: [(Int, String, String, Int, UUID)] { lock.withLock { log } }
    func stream(
      messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
      waterUnit: Water.Unit, operationID: UUID
    ) -> AsyncThrowingStream<String, any Error>
    {
      lock.withLock { log.append((messages.count, lang, date.description, tzOffset, operationID)) }
      let (chunks, failure) = lock.withLock { (self.chunks, self.failure) }
      return AsyncThrowingStream { c in
        for ch in chunks { c.yield(ch) }
        c.finish(throwing: failure)
      }
    }
  }

  final class Store: CoachStore, @unchecked Sendable {
    let lock = NSLock()
    var failCreate = false
    var failDelete = false
    var saved: [(String, Coach.Role, String)] = []
    var touched: [String] = []
    var deleted: [String] = []
    var stored: [String: [Coach.Message]] = [:]
    var list: [Coach.Conversation] = []
    var delayFor: [String: UInt64] = [:]
    func createConversation(userId: String, title: String) async throws -> String {
      if lock.withLock({ failCreate }) { throw RowStoreError(code: nil, message: "down") }
      return "c-\(title.prefix(3))"
    }
    /// Hỏng N lần lưu đầu (mất mạng lúc gửi).
    var failSaves = 0
    func saveMessage(conversationId: String, role: Coach.Role, content: String) async throws {
      // Như URLSession: việc gọi đã bị huỷ thì lệnh lưu cũng bị huỷ (Devin #961).
      if Task.isCancelled { throw CancellationError() }
      if lock.withLock({ () -> Bool in
        guard failSaves > 0 else { return false }
        failSaves -= 1
        return true
      }) { throw RowStoreError(code: nil, message: "offline") }
      lock.withLock { saved.append((conversationId, role, content)) }
    }
    func touch(conversationId: String, userId: String) async throws { lock.withLock { touched.append(conversationId) } }
    func messages(conversationId: String) async throws -> [Coach.Message] {
      if let d = lock.withLock({ delayFor[conversationId] }) { try await Task.sleep(nanoseconds: d) }
      return lock.withLock { stored[conversationId] ?? [] }
    }
    func conversations(userId: String) async throws -> [Coach.Conversation] { lock.withLock { list } }
    func deleteConversation(id: String, userId: String) async throws {
      if lock.withLock({ failDelete }) { throw RowStoreError(code: nil, message: "down") }
      lock.withLock { deleted.append(id) }
    }
  }

  final class Edgy: EdgeCaller, @unchecked Sendable {
    let lock = NSLock()
    private var log: [(EdgeFunction.Name, [String: JSONValue], UUID)] = []
    var calls: [(EdgeFunction.Name, [String: JSONValue], UUID)] { lock.withLock { log } }
    func call(_ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID) async throws(EdgeFunction.Failure) -> JSONValue? {
      lock.withLock { log.append((fn, body, operationID)) }
      return nil
    }
  }

  static let today = LocalDate("2026-10-09")!

  /// 27/10: `ai-coach` nhận đơn vị nước của người dùng để viết nước bằng oz / ml.
  final class UnitStream: CoachStream, @unchecked Sendable {
    let lock = NSLock()
    private var units: [Water.Unit] = []
    var seen: [Water.Unit] { lock.withLock { units } }
    func stream(
      messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
      waterUnit: Water.Unit, operationID: UUID
    ) -> AsyncThrowingStream<String, any Error> {
      lock.withLock { units.append(waterUnit) }
      return AsyncThrowingStream { c in
        c.yield("ok")
        c.finish()
      }
    }
  }

  @Test func sendsTheUsersWaterUnit() async {
    let stream = UnitStream()
    let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
    chat.waterUnit = .oz
    await chat.send("Hôm nay uống đủ nước chưa?", lang: "vi", today: Self.today, tzOffset: -420)
    #expect(stream.seen == [.oz])
    let body = Coach.requestBody(
      messages: [], lang: "vi", date: Self.today, tzOffset: -420, checks: [], waterUnit: .oz)
    #expect(body["waterUnit"] == .string("oz"))
    #expect(body["tzOffset"] == .number(-420))
    #expect(Coach.requestBody(messages: [], lang: "en", date: Self.today, tzOffset: 0, checks: [], waterUnit: .ml)["waterUnit"]
      == .string("ml"))
  }

  @Test func streamsAnAnswerAndSavesBothSides() async {
    let stream = Stream()
    let store = Store()
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    await chat.send("  Hôm nay tập gì?  ", lang: "vi", today: Self.today, tzOffset: -420)
    #expect(chat.messages.map(\.content) == ["Hôm nay tập gì?", "Xin chào"])
    #expect(chat.messages.map(\.role) == [.user, .assistant])
    #expect(chat.conversationId == "c-Hôm")
    #expect(!chat.isLoading)
    #expect(stream.calls.first?.0 == 1)
    #expect(stream.calls.first?.1 == "vi")
    #expect(stream.calls.first?.2 == "2026-10-09")
    #expect(stream.calls.first?.3 == -420)
    #expect(store.saved.map(\.1) == [.user, .assistant])
    #expect(store.saved.last?.2 == "Xin chào")
    #expect(store.touched == ["c-Hôm"])
    // Lượt hai dùng lại cuộc trò chuyện, gửi cả lịch sử.
    await chat.send("Còn ngày mai?", lang: "vi", today: Self.today, tzOffset: -420)
    #expect(stream.calls.last?.0 == 3)
    #expect(chat.conversationId == "c-Hôm")
  }

  @Test func blankOrBusyDoesNothing() async {
    let stream = Stream()
    let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
    await chat.send("   ", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.messages.isEmpty)
    #expect(stream.calls.isEmpty)
  }

  @Test func failureIsNamedAndPartialAnswerStays() async {
    let stream = Stream()
    stream.chunks = ["Một nửa"]
    stream.failure = .rateLimited
    let store = Store()
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    await chat.send("Hỏi", lang: "en", today: Self.today, tzOffset: 0)
    #expect(chat.failure == .rateLimited)
    // KOA-T06: phần dở giữ lại, đánh dấu "…", và LƯU — mở lại thấy đúng điều đã thấy.
    #expect(chat.messages.last?.content == "Một nửa" + Coach.cutOffMark)
    #expect(!chat.isLoading)
    #expect(store.saved.map(\.1) == [.user, .assistant])
    #expect(store.saved.last?.2 == "Một nửa" + Coach.cutOffMark)
    #expect(chat.canRetry)
  }

  /// KOA-T06: luồng "xong" mà không có chữ nào không được im lặng.
  @Test func anEmptyAnswerIsAFailureNotSilence() async {
    let stream = Stream()
    stream.chunks = []
    let store = Store()
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == .incomplete)
    #expect(chat.messages.map(\.role) == [.user])
    #expect(store.saved.map(\.1) == [.user])
    #expect(chat.canRetry)
  }

  /// KOA-T06: "Thử lại" gửi lại đúng câu, không thêm/lưu câu hỏi lần hai, thay phần dở.
  @Test func retryReplacesTheTruncatedAnswer() async {
    let stream = Stream()
    stream.chunks = ["Một nửa"]
    stream.failure = .incomplete
    let store = Store()
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == .incomplete)
    stream.chunks = ["Trọn ", "câu"]
    stream.failure = nil
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == nil)
    #expect(chat.messages.map(\.content) == ["Hỏi", "Trọn câu"])
    #expect(stream.calls.last?.0 == 1, "gửi lại câu hỏi, không gửi phần dở")
    #expect(store.saved.filter { $0.1 == .user }.count == 1, "câu hỏi chỉ lưu một lần")
    #expect(store.saved.last?.2 == "Trọn câu")
    #expect(!chat.canRetry)
    // Không có lượt hỏng thì thử lại không làm gì.
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(stream.calls.count == 2)
  }

  /// AI-01: lượt đầu đã qua gate rồi hỏng (server trả 409 `duplicate_operation` cho mã cũ, client
  /// xếp `.unknown`) — "Thử lại" phải dùng mã MỚI và thành công, không lặp 409 vĩnh viễn. Stream
  /// giả đóng vai server: mã đã thấy rồi thì 409, mã mới thì trả lời.
  @Test func retryAfterDuplicate409MintsANewOperationID() async {
    final class GateStream: CoachStream, @unchecked Sendable {
      let lock = NSLock()
      private var seen: Set<UUID> = []
      private var log: [UUID] = []
      var calls: [UUID] { lock.withLock { log } }
      var failFirst = true
      func stream(
        messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
        waterUnit: Water.Unit, operationID: UUID
      ) -> AsyncThrowingStream<String, any Error> {
        let duplicate = lock.withLock { () -> Bool in
          log.append(operationID)
          return !seen.insert(operationID).inserted
        }
        let fail = lock.withLock { () -> Bool in
          defer { failFirst = false }
          return failFirst
        }
        return AsyncThrowingStream { c in
          if duplicate {
            // 409 duplicate_operation → classify → .unknown (không có operation_in_progress).
            c.finish(throwing: EdgeFunction.Failure.unknown)
          } else if fail {
            c.yield("Một nửa")
            c.finish(throwing: EdgeFunction.Failure.incomplete)
          } else {
            c.yield("Trọn câu")
            c.finish()
          }
        }
      }
    }
    let stream = GateStream()
    let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == .incomplete)
    #expect(chat.canRetry)
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == nil, "thử lại sau gián đoạn phải qua được gate")
    #expect(chat.messages.map(\.content) == ["Hỏi", "Trọn câu"])
    #expect(stream.calls.count == 2 && stream.calls[0] != stream.calls[1], "mã mới, không phát lại mã cũ")
  }

  /// AI-01: hỏng liên tiếp — mỗi lần thử lại một mã mới khác hẳn, không mã nào bị dùng hai lần
  /// (dùng lại là 409), và cuối cùng user vẫn recover được.
  @Test func repeatedRetriesEachMintADistinctOperationID() async {
    let stream = Stream()
    stream.chunks = []
    stream.failure = .unknown  // như 409 duplicate_operation của lượt trước
    let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == .unknown)
    #expect(chat.canRetry)
    stream.chunks = ["Được rồi"]
    stream.failure = nil
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.failure == nil)
    #expect(chat.messages.map(\.content) == ["Hỏi", "Được rồi"])
    let ids = stream.calls.map(\.4)
    #expect(ids.count == 3 && Set(ids).count == 3, "ba lượt, ba mã khác nhau")
  }

  /// AI-01: chạm Thử lại hai lần / gửi chồng trong cùng một lượt không nhân đôi lời gọi (không
  /// duplicate charge trong cùng một lần gửi): lượt đang chạy thì retry/send đều là no-op.
  @Test func doubleRetryTapDoesNotSendTwice() async {
    final class GatedStream: CoachStream, @unchecked Sendable {
      let lock = NSLock()
      private var log: [UUID] = []
      var calls: [UUID] { lock.withLock { log } }
      var gate: AsyncStream<Void>.Continuation?
      var failFirst = true
      func stream(
        messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
        waterUnit: Water.Unit, operationID: UUID
      ) -> AsyncThrowingStream<String, any Error> {
        lock.withLock { log.append(operationID) }
        let fail = lock.withLock { () -> Bool in
          defer { failFirst = false }
          return failFirst
        }
        if fail {
          return AsyncThrowingStream { $0.finish(throwing: EdgeFunction.Failure.offline) }
        }
        let (signal, continuation) = AsyncStream<Void>.makeStream()
        lock.withLock { gate = continuation }
        return AsyncThrowingStream { c in
          Task {
            for await _ in signal { break }
            c.yield("Xong")
            c.finish()
          }
        }
      }
      func release() { lock.withLock { gate }?.yield() }
    }
    let stream = GatedStream()
    let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.canRetry)
    let first = Task { await chat.retry(lang: "vi", today: Self.today, tzOffset: 0) }
    for _ in 0..<200 where stream.calls.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(chat.isLoading)
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)  // chạm lần hai: no-op
    await chat.send("Câu khác", lang: "vi", today: Self.today, tzOffset: 0)  // gửi chồng: no-op
    #expect(stream.calls.count == 2, "một lần thử lại = đúng một lời gọi")
    stream.release()
    await first.value
    #expect(chat.failure == nil)
    #expect(chat.messages.map(\.content) == ["Hỏi", "Xong"])
    #expect(stream.calls[0] != stream.calls[1])
  }

  /// Hết lượt / phiên hết hạn / chưa triển khai: thử lại không giúp gì → không có nút.
  @Test func noRetryWhereRetryingCannotHelp() async {
    for f in [EdgeFunction.Failure.quotaExceeded, .unauthorised, .notDeployed] {
      let stream = Stream()
      stream.chunks = []
      stream.failure = f
      let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
      await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
      #expect(chat.failure == f)
      #expect(!chat.canRetry, "\(f)")
    }
    for f in [EdgeFunction.Failure.timedOut, .incomplete, .overloaded, .offline, .rateLimited] {
      let stream = Stream()
      stream.failure = f
      let chat = CoachChat(userId: "u", stream: stream, store: Store(), edge: nil)
      await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
      #expect(chat.canRetry, "\(f)")
    }
  }

  /// Một luồng chảy một mẩu rồi treo — để thử nút Dừng.
  final class HangingStream: CoachStream, @unchecked Sendable {
    func stream(
      messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
      waterUnit: Water.Unit, operationID: UUID
    ) -> AsyncThrowingStream<String, any Error>
    {
      AsyncThrowingStream { c in c.yield("Đang nói dở") }
    }
  }

  /// Devin #961: câu hỏi lưu hỏng lúc gửi (mất mạng) → "Thử lại" lưu bù, lịch sử đủ hai phía.
  @Test func retrySavesAQuestionThatNeverReachedHistory() async {
    let stream = Stream()
    stream.failure = .offline
    stream.chunks = []
    let store = Store()
    store.failSaves = 1
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    await chat.send("Hôm nay tập gì?", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(store.saved.isEmpty)
    stream.failure = nil
    stream.chunks = ["Tập chân"]
    await chat.retry(lang: "vi", today: Self.today, tzOffset: 0)
    #expect(store.saved.map(\.1) == [.user, .assistant])
    #expect(store.saved.first?.2 == "Hôm nay tập gì?")
    #expect(stream.calls.count == 2 && stream.calls[0].4 != stream.calls[1].4, "retry coach dùng operation ID mới (AI-01)")
  }

  /// Devin #961: phần dở lưu qua bước đối chiếu số liệu như câu hoàn chỉnh.
  @Test func aPartialIsSanitizedBeforeSaving() async {
    let stream = Stream()
    stream.chunks = ["Số SAI"]
    stream.failure = .incomplete
    let store = Store()
    let chat = CoachChat(userId: "u", stream: stream, store: store, edge: nil)
    chat.sanitize = { $0.replacingOccurrences(of: "SAI", with: "đúng") }
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(store.saved.last?.2 == "Số đúng" + Coach.cutOffMark)
    #expect(chat.messages.last?.content == "Số đúng" + Coach.cutOffMark)
  }

  /// Devin #961: `stop()` dừng cả lượt gửi bắt đầu từ ngoài màn chat, và phần dở VẪN được
  /// lưu dù lượt gửi đã bị huỷ.
  @Test func stopFromAnywhereKeepsAndSavesThePartial() async {
    let store = Store()
    let chat = CoachChat(userId: "u", stream: HangingStream(), store: store, edge: nil)
    let task = Task { await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0) }
    for _ in 0..<200 where chat.messages.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
    chat.stop()
    await task.value
    #expect(chat.failure == nil)
    #expect(!chat.isLoading)
    #expect(store.saved.last?.2 == "Đang nói dở" + Coach.cutOffMark)
  }

  /// KOA-T06: Dừng giữ phần đã nhận (đánh dấu "…"), không báo lỗi, không đề nghị thử lại.
  @Test func stoppingKeepsThePartialWithoutAFailure() async {
    let store = Store()
    let chat = CoachChat(userId: "u", stream: HangingStream(), store: store, edge: nil)
    let task = Task { await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0) }
    for _ in 0..<200 where chat.messages.count < 2 { try? await Task.sleep(for: .milliseconds(5)) }
    task.cancel()
    await task.value
    #expect(chat.failure == nil)
    #expect(!chat.isLoading)
    #expect(chat.messages.last?.content == "Đang nói dở" + Coach.cutOffMark)
    #expect(store.saved.last?.2 == "Đang nói dở" + Coach.cutOffMark)
    #expect(!chat.canRetry)
  }

  @Test func savingIsBestEffort() async {
    let store = Store()
    store.failCreate = true
    let chat = CoachChat(userId: "u", stream: Stream(), store: store, edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.messages.count == 2)
    #expect(chat.conversationId == nil)
    #expect(store.saved.isEmpty)
  }

  @Test func newChatLearnsOnceFromARealConversation() async {
    let edge = Edgy()
    let chat = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: edge)
    await chat.send("Một", lang: "vi", today: Self.today, tzOffset: 0)
    chat.appBackgrounded()  // một câu hỏi: chưa đáng học
    await chat.send("Hai", lang: "vi", today: Self.today, tzOffset: 0)
    chat.appBackgrounded()
    chat.appBackgrounded()  // không có gì mới: không học lại
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(edge.calls.count == 1)
    #expect(edge.calls.first?.0 == .coachMemory)
    chat.newChat()
    #expect(chat.messages.isEmpty)
    #expect(chat.conversationId == nil)
  }

  final class FlakyEdge: EdgeCaller, @unchecked Sendable {
    let lock = NSLock()
    var failures: [EdgeFunction.Failure] = []
    private var n = 0
    private var ids: [UUID] = []
    var calls: Int { lock.withLock { n } }
    var operationIDs: [UUID] { lock.withLock { ids } }
    func call(_ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID) async throws(EdgeFunction.Failure) -> JSONValue? {
      let f: EdgeFunction.Failure? = lock.withLock {
        n += 1
        ids.append(operationID)
        return failures.isEmpty ? nil : failures.removeFirst()
      }
      if let f { throw f }
      return nil
    }
  }

  /// KOA-T31: học hỏng vì lỗi tạm thì giữ lại, gửi lại ở lần có câu trả lời kế tiếp — không mất điều vừa kể.
  @Test func failedLearningIsRetriedOnTheNextGoodAnswer() async {
    let edge = FlakyEdge()
    edge.failures = [.offline]
    let chat = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: edge)
    await chat.send("Mình bị đau gối trái", lang: "vi", today: Self.today, tzOffset: 0)
    await chat.send("Nên tập gì", lang: "vi", today: Self.today, tzOffset: 0)
    chat.appBackgrounded()
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(edge.calls == 1)
    #expect(chat.pendingLearnCount == 1, "hỏng: còn trong hàng đợi")
    await chat.send("Còn gì nữa", lang: "vi", today: Self.today, tzOffset: 0)
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(edge.calls == 2)
    #expect(edge.operationIDs.count == 2 && edge.operationIDs[0] == edge.operationIDs[1], "retry học giữ logical operation ID")
    #expect(chat.pendingLearnCount == 0, "gửi lại thành công")
  }

  /// Devin #978: đổi tài khoản (chat đóng) thì lượt học chờ của người trước không được gửi bằng token người mới.
  @Test func closedChatDropsPendingLearning() async {
    let edge = FlakyEdge()
    edge.failures = [.offline]
    let chat = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: edge)
    await chat.send("Một", lang: "vi", today: Self.today, tzOffset: 0)
    await chat.send("Hai", lang: "vi", today: Self.today, tzOffset: 0)
    chat.appBackgrounded()
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(chat.pendingLearnCount == 1)
    chat.close()
    #expect(chat.pendingLearnCount == 0)
    chat.appBackgrounded()
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(edge.calls == 1, "không gửi gì sau khi đóng")
  }

  /// Hết lượt AI: thử lại không giúp gì → bỏ. Lỗi tạm: tối đa `maxLearnAttempts` lần.
  @Test func learningGivesUpWhenRetryingCannotHelp() async {
    let edge = FlakyEdge()
    edge.failures = [.quotaExceeded]
    let chat = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: edge)
    await chat.send("Một", lang: "vi", today: Self.today, tzOffset: 0)
    await chat.send("Hai", lang: "vi", today: Self.today, tzOffset: 0)
    chat.appBackgrounded()
    try? await Task.sleep(nanoseconds: 50_000_000)
    #expect(chat.pendingLearnCount == 0)

    let edge2 = FlakyEdge()
    edge2.failures = Array(repeating: .timedOut, count: 10)
    let chat2 = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: edge2)
    await chat2.send("Một", lang: "vi", today: Self.today, tzOffset: 0)
    await chat2.send("Hai", lang: "vi", today: Self.today, tzOffset: 0)
    for _ in 0..<5 {
      chat2.appBackgrounded()
      try? await Task.sleep(nanoseconds: 30_000_000)
    }
    #expect(edge2.calls == CoachChat.maxLearnAttempts)
    #expect(chat2.pendingLearnCount == 0)
  }

  /// KOA-T38: mở hỏng thì báo (không im lặng); tải lại lịch sử hỏng thì báo danh sách cũ.
  @Test func historyFailuresAreSurfaced() async {
    final class FailingStore: CoachStore, @unchecked Sendable {
      var failMessages = true
      var failList = false
      func createConversation(userId: String, title: String) async throws -> String { "c" }
      func saveMessage(conversationId: String, role: Coach.Role, content: String) async throws {}
      func touch(conversationId: String, userId: String) async throws {}
      func messages(conversationId: String) async throws -> [Coach.Message] {
        if failMessages { throw RowStoreError(code: nil, message: "down") }
        return [Coach.Message(id: "m1", role: .user, content: "Hỏi")]
      }
      func conversations(userId: String) async throws -> [Coach.Conversation] {
        if failList { throw RowStoreError(code: nil, message: "down") }
        return [Coach.Conversation(id: "c1", title: "Hỏi", updatedAt: nil)]
      }
      func deleteConversation(id: String, userId: String) async throws {}
    }
    let store = FailingStore()
    let chat = CoachChat(userId: "u", stream: Stream(), store: store, edge: nil)
    #expect(await chat.open("c1") == false)
    #expect(chat.openFailed == "c1")
    store.failMessages = false
    #expect(await chat.open("c1") == true)
    #expect(chat.openFailed == nil)
    await chat.loadHistory()
    #expect(!chat.historyStale)
    store.failList = true
    await chat.loadHistory()
    #expect(chat.historyStale, "danh sách cũ được báo là cũ")
    store.failList = false
    await chat.loadHistory()
    #expect(!chat.historyStale)
  }

  @Test func openingOldConversationsLateLoadLoses() async {
    let store = Store()
    store.stored = [
      "a": [Coach.Message(id: "1", role: .user, content: "A")],
      "b": [Coach.Message(id: "2", role: .user, content: "B")],
    ]
    store.delayFor = ["a": 80_000_000]
    let chat = CoachChat(userId: "u", stream: Stream(), store: store, edge: nil)
    async let first: Bool = chat.open("a")
    try? await Task.sleep(nanoseconds: 10_000_000)
    await chat.open("b")
    await first
    #expect(chat.conversationId == "b")
    #expect(chat.messages.map(\.content) == ["B"])
  }

  @Test func deletingTheOpenConversationStartsFresh() async {
    let store = Store()
    store.list = [Coach.Conversation(id: "c-Hỏi", title: "Hỏi", updatedAt: nil)]
    let chat = CoachChat(userId: "u", stream: Stream(), store: store, edge: nil)
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    await chat.loadHistory()
    await chat.delete("c-Hỏi")
    #expect(store.deleted == ["c-Hỏi"])
    #expect(chat.messages.isEmpty)
    #expect(chat.history == .ready([]))
    store.failDelete = true
    await chat.delete("x")
    #expect(chat.deleteFailed)
  }

  @Test func closedChatIgnoresLateWork() async {
    let chat = CoachChat(userId: "u", stream: Stream(), store: Store(), edge: nil)
    chat.close()
    await chat.send("Hỏi", lang: "vi", today: Self.today, tzOffset: 0)
    #expect(chat.messages.isEmpty)
  }
}

/// `markdown-lite.tsx` @ fac9ac2.
struct MarkdownLiteTests {
  typealias R = MarkdownLite.Run

  @Test func blocksLikeTheRNRenderer() {
    let text = "# Kế hoạch\n## Tuần này\n### Chi tiết\n\n- Ngủ **8 giờ**\n* Uống nước\n1. Squat\n2) Deadlift  \nĐoạn thường"
    #expect(
      MarkdownLite.blocks(text) == [
        .heading(level: 1, [R("Kế hoạch")]),
        .heading(level: 2, [R("Tuần này")]),
        .heading(level: 2, [R("Chi tiết")]),
        .gap,
        .bullet([R("Ngủ "), R("8 giờ", bold: true)]),
        .bullet([R("Uống nước")]),
        .numbered("1", [R("Squat")]),
        .numbered("2", [R("Deadlift")]),
        .paragraph([R("Đoạn thường")]),
      ])
  }

  @Test func notQuiteMarkdownStaysText() {
    // `#chữ` không có khoảng trắng, `-chữ`, `1.chữ`: đoạn thường như regex của RN.
    #expect(MarkdownLite.blocks("#tag") == [.paragraph([R("#tag")])])
    #expect(MarkdownLite.blocks("-5 kg") == [.paragraph([R("-5 kg")])])
    #expect(MarkdownLite.blocks("1.5 lít") == [.paragraph([R("1.5 lít")])])
    #expect(MarkdownLite.blocks("   ") == [.gap])
  }

  @Test func boldPairsOnlyLikeTheSplit() {
    #expect(MarkdownLite.inline("a **b** c **d**") == [R("a "), R("b", bold: true), R(" c "), R("d", bold: true)])
    // `**` lẻ (đang stream giữa chừng, hay câu bị cắt) bị bỏ — khác RN, lỗi 21/10
    // "còn sót dấu `**` thô".
    #expect(MarkdownLite.inline("**đang") == [R("đang")])
    #expect(MarkdownLite.inline("Ăn **đủ đạm") == [R("Ăn đủ đạm")])
    #expect(MarkdownLite.inline("a **b** c **d") == [R("a "), R("b", bold: true), R(" c d")])
    #expect(MarkdownLite.inline("****") == [R("")])
    #expect(MarkdownLite.inline("") == [R("")])
  }

  /// Lỗi 21/10 "Coach bị cắt giữa câu": hết hạn mức token → `cutOff`, kể cả khi
  /// mẩu cuối rỗng; dừng bình thường (`stop`) vẫn là chữ / bỏ qua như cũ.
  @Test func lengthFinishIsACutOff() {
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{"content":"ngủ đủ"},"finish_reason":"length"}]}"#) == .cutOff("ngủ đủ"))
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{},"finish_reason":"length"}]}"#) == .cutOff(""))
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{"content":"xong."},"finish_reason":"stop"}]}"#) == .delta("xong."))
    #expect(Coach.parse(line: #"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#) == .skip)
  }
}
