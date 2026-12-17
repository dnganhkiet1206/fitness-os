public import Foundation
public import Observation

/// AI coach chat: what is sent (last 20 messages, language, local date, time-zone offset) and how
/// replies are handled.
///
/// AI Coach (#527 Phase 6) — `hooks/use-coach-chat.tsx` @ fac9ac2.
///
/// Như RN:
/// - gửi 20 tin cuối + `lang` + ngày địa phương + `tzOffset` (phút SAU UTC,
///   `getTimezoneOffset`) cho `ai-coach`, đọc câu trả lời dạng **stream SSE**
///   (`data: {choices:[{delta:{content}}]}`, kết thúc `[DONE]`);
/// - tin đầu của một cuộc trò chuyện tạo hàng `ai_conversations` (tiêu đề = 50
///   ký tự đầu), mỗi tin lưu vào `ai_messages`; trả lời xong thì chạm
///   `updated_at` để cuộc trò chuyện nổi lên đầu lịch sử;
/// - không gửi chồng (bấm hai gợi ý cùng lúc chỉ gửi một);
/// - mở lại một cuộc trò chuyện: 60 tin gần nhất, lượt mở cũ về muộn không đè lượt mới;
/// - "học" từ cuộc trò chuyện (`ai-coach-memory`, 20 tin cuối) khi bắt đầu chat
///   mới HOẶC khi app vào nền — chỉ khi có ≥ 2 tin của người dùng và có tin mới
///   kể từ lần học trước; không chờ, lỗi thì bỏ qua.
///
/// Lưu cuộc trò chuyện là việc phụ như RN: tạo / lưu hỏng thì vẫn chat được.
public enum Coach {
  public enum Role: String, Sendable, Hashable { case user, assistant }

  public struct Message: Sendable, Hashable, Identifiable {
    public let id: String
    public let role: Role
    public var content: String

    public init(id: String, role: Role, content: String) {
      self.id = id
      self.role = role
      self.content = content
    }
  }

  /// Một dòng của lịch sử (`ai_conversations`).
  public struct Conversation: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let updatedAt: String?

    public init(id: String, title: String, updatedAt: String?) {
      self.id = id
      self.title = title
      self.updatedAt = updatedAt
    }
  }

  /// `SEND_WINDOW`: số tin gửi lên mỗi lượt (server cũng cắt ở 20).
  public static let sendWindow = 20
  /// `HISTORY_LIMIT`: số tin nạp lại khi mở một cuộc trò chuyện.
  public static let historyLimit = 60
  /// Số cuộc trò chuyện trong bảng lịch sử.
  public static let conversationLimit = 20

  /// `text.slice(0, 50)` — tính theo đơn vị UTF-16 như JS, nhưng không cắt đôi
  /// một cặp surrogate (JS để lại nửa ký tự hỏng ở cuối tiêu đề).
  public static func title(_ text: String) -> String {
    var units = Array(text.utf16.prefix(50))
    if let last = units.last, UTF16.isLeadSurrogate(last) { units.removeLast() }
    return String(decoding: units, as: UTF16.self)
  }

  /// `new Date().getTimezoneOffset()`: số phút múi giờ đứng SAU UTC (Việt Nam: −420).
  public static func tzOffset(_ tz: TimeZone, at date: Date) -> Int { -tz.secondsFromGMT(for: date) / 60 }

  // MARK: - SSE

  public enum StreamEvent: Sendable, Hashable {
    case delta(String)
    /// `finish_reason: "length"` — hết hạn mức token giữa câu (lỗi 21/10: Coach bị
    /// cắt giữa câu). Mang mẩu chữ cuối (có thể rỗng); app nối `cutOffMark` để người
    /// đọc biết câu chưa xong, thay vì một câu cụt không lời giải thích.
    case cutOff(String)
    case done
    case skip
  }

  /// Dấu nối vào câu trả lời bị cắt vì hết hạn mức.
  public static let cutOffMark = "…"

  /// Một dòng của luồng SSE: chú thích (`:`), dòng trống, dòng không phải
  /// `data: ` → bỏ qua; `[DONE]` → hết; JSON có `choices[0].delta.content`
  /// không rỗng → một mẩu chữ. JSON hỏng → bỏ qua (dòng đã trọn vẹn).
  public static func parse(line raw: String) -> StreamEvent {
    let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
    if line.hasPrefix(":") || line.trimmingCharacters(in: .whitespaces).isEmpty { return .skip }
    guard line.hasPrefix("data: ") else { return .skip }
    let payload = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
    if payload == "[DONE]" { return .done }
    guard let data = payload.data(using: .utf8),
      let json = try? JSONDecoder().decode(JSONValue.self, from: data),
      case .array(let choices)? = json["choices"], let first = choices.first
    else { return .skip }
    let content = first["delta"]?["content"]?.stringValue ?? ""
    if first["finish_reason"]?.stringValue == "length" { return .cutOff(content) }
    guard !content.isEmpty else { return .skip }
    return .delta(content)
  }

  /// `learnFrom`: có đáng gửi đi học không — ≥ 2 tin của người dùng và dài hơn
  /// lần học trước.
  public static func shouldLearn(_ convo: [Message], learnedAt: Int) -> Bool {
    convo.count > learnedAt && convo.filter { $0.role == .user }.count >= 2
  }

  /// Thân POST của `ai-coach`. `waterUnit` (27/10): server viết nước theo nó; server
  /// cũ bỏ qua trường lạ, server mới thiếu trường thì coi là "ml".
  public static func requestBody(
    messages: [Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
    waterUnit: Water.Unit
  ) -> JSONValue {
    .object([
      "messages": wire(messages), "lang": .string(lang), "date": .string(date.description),
      "tzOffset": .number(Double(tzOffset)),
      // Số đã ghi vs số vừa nói — server bảo AI hỏi lại cái nào đúng.
      "checks": .array(checks.map {
        .object(["kind": .string($0.kind.rawValue), "logged": .number($0.logged), "stated": .number($0.stated)])
      }),
      "waterUnit": .string(waterUnit.rawValue),
    ])
  }

  /// Thân gửi lên (`{id, role, content}` như `Msg` của RN).
  public static func wire(_ messages: [Message]) -> JSONValue {
    .array(
      messages.suffix(sendWindow).map {
        .object(["id": .string($0.id), "role": .string($0.role.rawValue), "content": .string($0.content)])
      })
  }
}

/// Streamed reply from `ai-coach`: each element is a text chunk; errors are `EdgeFunction.Failure`.
/// `operationID` is minted fresh for every send AND every retry: the stream has no server
/// result-store replay, so a reused ID only earns `409 duplicate_operation` (AI-01).
///
/// Luồng trả lời của `ai-coach`: mỗi phần tử là một mẩu chữ. Lỗi là
/// `EdgeFunction.Failure` (cùng bảng chữ với các màn AI khác).
///
/// KOA-T37: MỘT hàm bắt buộc mang đủ `checks` / `waterUnit` — trước đây bản mặc định của
/// protocol lặng lẽ bỏ hai thứ này, bên triển khai quên thì AI không biết chỗ lệch số.
public protocol CoachStream: Sendable {
  /// Kèm các chỗ lời người dùng khác số đã ghi (`CoachLogPrompt.Conflict`) để AI
  /// hỏi lại số nào đúng (16/10), và đơn vị nước của người dùng (27/10: `ai-coach`
  /// viết nước bằng oz / ml theo nó; số trong `checks` vẫn là ml).
  func stream(
    messages: [Coach.Message], lang: String, date: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
    waterUnit: Water.Unit, operationID: UUID
  ) -> AsyncThrowingStream<String, any Error>
}

/// Conversation store (`ai_conversations`, `ai_messages`), per-user RLS.
///
/// Kho cuộc trò chuyện (`ai_conversations`, `ai_messages`) — RLS theo người dùng.
public protocol CoachStore: Sendable {
  /// Tạo cuộc trò chuyện, trả id.
  func createConversation(userId: String, title: String) async throws -> String
  func saveMessage(conversationId: String, role: Coach.Role, content: String) async throws
  /// Chạm `updated_at` (cuộc trò chuyện vừa có trả lời).
  func touch(conversationId: String, userId: String) async throws
  /// `historyLimit` tin gần nhất, cũ → mới, chỉ `user` / `assistant`.
  func messages(conversationId: String) async throws -> [Coach.Message]
  /// `conversationLimit` cuộc gần nhất theo `updated_at`.
  func conversations(userId: String) async throws -> [Coach.Conversation]
  func deleteConversation(id: String, userId: String) async throws
}

/// Coach chat of ONE account. Closed when the session changes.
///
/// Chat coach của MỘT tài khoản. Đóng khi phiên đổi.
@MainActor @Observable
public final class CoachChat {
  public enum History: Sendable, Hashable {
    case idle
    case loading
    case failed
    case ready([Coach.Conversation])
  }

  public let userId: String
  /// Làm sạch câu trả lời trước khi lưu (16/10: đối chiếu khối tổng quan với số
  /// thật — `CoachOverview.sanitize`). App gán; `nil` = lưu nguyên văn.
  @ObservationIgnored public var sanitize: ((String) -> String)?
  /// Đơn vị nước của người dùng cho câu hỏi lại dựng sẵn ("16 oz" thay "473 ml"). App gán.
  @ObservationIgnored public var waterUnit: Water.Unit = .ml
  /// Đơn vị cân của tài khoản — câu hỏi lại dựng sẵn viết cân theo nó (KOA-T34).
  @ObservationIgnored public var weightUnit: WeightUnit = .kg
  public private(set) var messages: [Coach.Message] = []
  /// Chỗ lệch giữa lời kể và số đã ghi, theo id tin của người dùng — màn chat hiện
  /// nút chọn số đúng dưới câu trả lời ngay sau tin đó.
  public private(set) var conflicts: [String: [CoachLogPrompt.Conflict]] = [:]
  public private(set) var isLoading = false
  public private(set) var conversationId: String?
  /// Lỗi của lượt gửi gần nhất (RN: `Alert`); xoá khi gửi lượt mới.
  public private(set) var failure: EdgeFunction.Failure?
  public private(set) var history: History = .idle
  /// Xoá một cuộc trò chuyện hỏng (RN: toast).
  public private(set) var deleteFailed = false

  @ObservationIgnored private let stream: any CoachStream
  @ObservationIgnored private let store: any CoachStore
  @ObservationIgnored private let edge: (any EdgeCaller)?
  @ObservationIgnored private var closed = false
  @ObservationIgnored private var learnedAt = 0
  @ObservationIgnored private var loadGeneration = 0
  @ObservationIgnored private var seq = 0

  public init(userId: String, stream: any CoachStream, store: any CoachStore, edge: (any EdgeCaller)?) {
    self.userId = userId
    self.stream = stream
    self.store = store
    self.edge = edge
  }

  public func close() {
    closed = true
    // Devin #978: lượt học chờ là chuyện của người vừa rời phiên — lời gọi lấy token của phiên ĐANG mở, gửi
    // sau khi đổi tài khoản là ghi ký ức của người này vào người kia.
    pendingLearns = []
  }

  private func nextId() -> String {
    seq += 1
    return "local-\(seq)"
  }

  /// The failed ask, so "Retry" resends the same question (KOA-T06). It deliberately carries no
  /// operation ID: a coach retry is a NEW operation (see `retry`), never a replay of the old one.
  ///
  /// Câu hỏi của lượt hỏng gần nhất — để "Thử lại" gửi lại đúng câu ấy (KOA-T06). Không kèm mã
  /// thao tác: thử lại coach là thao tác MỚI (xem `retry`), không phát lại lượt cũ.
  @ObservationIgnored private var lastAsk: (text: String, checks: [CoachLogPrompt.Conflict])?
  /// Tin trả lời dở của lượt hỏng (đã đánh dấu "…") — "Thử lại" thay nó bằng câu mới.
  @ObservationIgnored private var truncatedId: String?
  /// Câu hỏi của `lastAsk` đã vào lịch sử chưa (Devin #961: gửi lúc mất mạng thì chưa —
  /// "Thử lại" phải lưu bù, không thì lịch sử chỉ còn câu trả lời).
  @ObservationIgnored private var askSaved = false
  /// Việc đọc luồng đang chạy — `stop()` huỷ nó (nút Dừng, mọi đường gửi).
  @ObservationIgnored private var streamTask: Task<(any Error)?, Never>?
  @ObservationIgnored private var stopRequested = false
  /// Câu trả lời đang chảy của lượt hiện tại (chữ + id tin trên màn).
  @ObservationIgnored private var live: (text: String, id: String?) = ("", nil)

  /// Nút Dừng (KOA-T06): cắt luồng đang chảy, giữ phần đã nhận. Dùng được cho mọi lượt
  /// gửi, kể cả lượt bắt đầu từ ngoài màn chat (bảng Xu hướng — Devin #961).
  public func stop() {
    guard isLoading else { return }
    stopRequested = true
    streamTask?.cancel()
  }

  /// Gửi một câu (đã cắt khoảng trắng); không làm gì khi rỗng hoặc đang gửi.
  public func send(
    _ raw: String, lang: String, today: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict] = []
  ) async {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !isLoading, !closed else { return }
    await run(text, lang: lang, today: today, tzOffset: tzOffset, checks: checks, operationID: UUID(), isRetry: false)
  }

  /// Resend the question of the failed turn (KOA-T06): no second question bubble, no second save of
  /// the question; the partial answer (if any) is replaced by the new one.
  ///
  /// The retry mints a NEW operation ID (AI-01, ADR-2, 16/12/2026). Unlike the one-shot AI calls,
  /// the streamed coach reply has no server result-store to replay, so reusing the old ID could only
  /// ever return `409 duplicate_operation` once the first turn had passed the gate — the retry
  /// button could never succeed. A fresh ID goes through quota/credits gating as a normal turn; the
  /// old turn's uncertain hold stays in the ledger untouched. One-shot retries (pending learn,
  /// smart nudges, …) keep their logical ID and result replay — this rule is coach-only.
  ///
  /// Gửi lại câu của lượt vừa hỏng (KOA-T06): không thêm bong bóng câu hỏi lần hai,
  /// không lưu câu hỏi lần hai; tin trả lời dở (nếu có) được thay bằng câu mới.
  ///
  /// Thử lại dùng mã thao tác MỚI (AI-01, ADR-2, 16/12/2026). Khác các lượt AI một-lượt, câu trả lời
  /// coach dạng stream không có result-store phía server để phát lại, nên giữ mã cũ chỉ nhận
  /// `409 duplicate_operation` một khi lượt đầu đã qua gate — nút Thử lại không bao giờ thành công.
  /// Mã mới qua gate quota/credits như một lượt thường; hold uncertain của lượt cũ giữ nguyên trong
  /// ledger. Các đường thử lại một-lượt (học chờ, smart nudges, …) vẫn giữ mã logic + phát lại kết
  /// quả — luật này chỉ cho coach.
  public func retry(lang: String, today: LocalDate, tzOffset: Int) async {
    guard let ask = lastAsk, failure != nil, !isLoading, !closed else { return }
    if let id = truncatedId, let i = messages.lastIndex(where: { $0.id == id }) { messages.remove(at: i) }
    truncatedId = nil
    await run(ask.text, lang: lang, today: today, tzOffset: tzOffset, checks: ask.checks, operationID: UUID(), isRetry: true)
  }

  /// Có thể thử lại lượt vừa hỏng không. Hết lượt trong ngày, phiên hết hạn, hàm chưa
  /// triển khai: thử lại không giúp gì — không đưa nút.
  public var canRetry: Bool {
    guard let failure, lastAsk != nil, !isLoading else { return false }
    return ![.quotaExceeded, .unauthorised, .notDeployed].contains(failure)
  }

  private func run(
    _ text: String, lang: String, today: LocalDate, tzOffset: Int, checks: [CoachLogPrompt.Conflict],
    operationID: UUID, isRetry: Bool
  ) async {
    isLoading = true
    failure = nil
    stopRequested = false
    lastAsk = (text, checks)
    if !isRetry {
      askSaved = false
      let askedId = nextId()
      messages.append(Coach.Message(id: askedId, role: .user, content: text))
      if !checks.isEmpty { conflicts[askedId] = checks }
    }
    let outgoing = messages
    defer { if !closed { isLoading = false } }

    // Lưu là việc phụ: hỏng thì vẫn hỏi coach. Câu hỏi lưu NGAY khi gửi (KOA-T06) —
    // thử lại không lưu lần hai.
    if conversationId == nil, let id = try? await store.createConversation(userId: userId, title: Coach.title(text)) {
      guard !closed else { return }
      conversationId = id
    }
    let convo = conversationId
    // Câu hỏi chưa vào lịch sử (lần đầu, hoặc lần trước lưu hỏng) thì lưu — kể cả khi thử lại.
    if let convo, !askSaved {
      do {
        try await store.saveMessage(conversationId: convo, role: .user, content: text)
        askSaved = true
      } catch {}
    }

    live = ("", nil)
    let source = stream.stream(
      messages: Array(outgoing.suffix(Coach.sendWindow)), lang: lang, date: today, tzOffset: tzOffset,
      checks: checks, waterUnit: waterUnit, operationID: operationID)
    // Đọc luồng trong một việc riêng để `stop()` huỷ được từ bất kỳ đâu.
    let reader = Task<(any Error)?, Never> { [weak self] in
      do {
        for try await chunk in source {
          guard let self, !self.closed else { return nil }
          self.append(chunk)
        }
        return nil
      } catch {
        return error
      }
    }
    streamTask = reader
    let streamError = await withTaskCancellationHandler { await reader.value } onCancel: { reader.cancel() }
    streamTask = nil
    guard !closed else { return }
    var answer = live.text
    let answerId = live.id

    // Người dùng bấm Dừng (huỷ việc gửi): giữ phần đã nhận, đánh dấu chưa xong, không báo lỗi.
    if stopRequested || Task.isCancelled || reader.isCancelled || streamError is CancellationError {
      await keepPartial(answer, id: answerId, convo: convo)
      lastAsk = nil
      return
    }
    if let streamError {
      // KOA-T06: lượt hỏng giữ phần trả lời dở (đánh dấu "…") cả trên màn lẫn trong lịch
      // sử, để mở lại thấy đúng điều đã thấy; "Thử lại" thay nó.
      failure = (streamError as? EdgeFunction.Failure) ?? .unknown
      truncatedId = await keepPartial(answer, id: answerId, convo: convo)
      return
    }
    // Luồng "xong" mà không có chữ nào: không im lặng — báo để thử lại.
    guard !answer.isEmpty else {
      failure = .incomplete
      return
    }
    lastAsk = nil
    // Hỏi lại khi lệch: AI chép chỉ dẫn ra thay vì hỏi → câu hỏi dựng sẵn.
    // KOA-T34: chỉ bỏ những câu lộ chỉ dẫn; còn lại quá ít mới thay cả câu trả lời.
    if let c = checks.first, CoachLogPrompt.leaksInstructions(answer) {
      answer = CoachLogPrompt.strippingLeaks(answer) ?? CoachLogPrompt.question(c, lang: lang, unit: waterUnit, weight: weightUnit)
    }
    let final = sanitize?(answer) ?? answer
    if final != answer, let id = answerId, let i = messages.lastIndex(where: { $0.id == id }) {
      messages[i].content = final
    }
    // Vừa có câu trả lời = mạng đang tốt: gửi lại các lượt học còn chờ (KOA-T31).
    flushLearns()
    guard let convo else { return }
    try? await store.saveMessage(conversationId: convo, role: .assistant, content: final)
    try? await store.touch(conversationId: convo, userId: userId)
  }

  /// Một mẩu chữ của luồng: nối vào tin trả lời đang hiện (tạo tin ở mẩu đầu).
  private func append(_ chunk: String) {
    live.text += chunk
    if let id = live.id, let i = messages.lastIndex(where: { $0.id == id }) {
      messages[i].content = live.text
    } else {
      let id = nextId()
      live.id = id
      messages.append(Coach.Message(id: id, role: .assistant, content: live.text))
    }
  }

  /// Phần trả lời dở: đối chiếu số liệu như câu hoàn chỉnh (Devin #961: lịch sử không
  /// được hiện số sai đã bị ẩn), thêm dấu `cutOffMark`, lưu vào lịch sử. Lệnh lưu chạy
  /// trong một việc MỚI: bấm Dừng huỷ lượt gửi, và lệnh lưu trong việc đã huỷ cũng bị huỷ
  /// theo (Devin #961). Trả id tin.
  @discardableResult
  private func keepPartial(_ answer: String, id: String?, convo: String?) async -> String? {
    guard !answer.isEmpty, let id, let i = messages.lastIndex(where: { $0.id == id }) else { return nil }
    let checked = sanitize?(answer) ?? answer
    let marked = checked.hasSuffix(Coach.cutOffMark) ? checked : checked + Coach.cutOffMark
    messages[i].content = marked
    if let convo {
      let store = self.store, userId = self.userId
      await Task {
        try? await store.saveMessage(conversationId: convo, role: .assistant, content: marked)
        try? await store.touch(conversationId: convo, userId: userId)
      }.value
    }
    return id
  }

  /// Trả lời không qua AI (`CoachQuickReply`, 16/10): câu hỏi và câu trả lời dựng
  /// sẵn vào cuộc trò chuyện như một lượt thường — lưu vào lịch sử, có "đang gõ"
  /// một nhịp ngắn cho tự nhiên, nhưng không gọi edge function.
  public func answerLocally(_ raw: String, reply: String) async {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !isLoading, !closed else { return }
    isLoading = true
    failure = nil
    messages.append(Coach.Message(id: nextId(), role: .user, content: text))
    defer { if !closed { isLoading = false } }
    if conversationId == nil, let id = try? await store.createConversation(userId: userId, title: Coach.title(text)) {
      guard !closed else { return }
      conversationId = id
    }
    if let convo = conversationId { try? await store.saveMessage(conversationId: convo, role: .user, content: text) }
    try? await Task.sleep(for: .milliseconds(650))
    guard !closed else { return }
    messages.append(Coach.Message(id: nextId(), role: .assistant, content: reply))
    // Một nhịp để màn thấy tin mới lúc còn "đang về" — chữ nhả dần như câu AI.
    try? await Task.sleep(for: .milliseconds(60))
    if let convo = conversationId {
      try? await store.saveMessage(conversationId: convo, role: .assistant, content: reply)
      try? await store.touch(conversationId: convo, userId: userId)
    }
  }

  /// Chat mới: học từ cuộc vừa xong rồi xoá màn.
  public func newChat() {
    learn()
    conversationId = nil
    messages = []
    conflicts = [:]
    failure = nil
    lastAsk = nil
    truncatedId = nil
    learnedAt = 0
  }

  /// App vào nền — "xong rồi" thật sự trông như thế này (RN: `AppState`).
  public func appBackgrounded() {
    learn()
    flushLearns()
  }

  /// Một lượt học đang chờ: bản chụp cuộc trò chuyện + số lần đã thử.
  struct PendingLearn { let id = UUID(); let body: [String: JSONValue]; var attempts: Int }
  /// KOA-T31: trước đây `learnedAt` được đặt TRƯỚC khi biết kết quả và lỗi bị nuốt — học hỏng (mất mạng,
  /// máy chủ bận) là điều người dùng vừa kể (chấn thương, mục tiêu) mất hẳn. Nay giữ trong hàng đợi và thử
  /// lại ở lần gửi thành công kế tiếp / lần vào nền kế tiếp; tối đa `maxLearnAttempts` lần mỗi lượt.
  @ObservationIgnored private var pendingLearns: [PendingLearn] = []
  @ObservationIgnored private var flushingLearns = false
  public static let maxLearnAttempts = 3
  /// Giữ tối đa chừng này lượt chờ (mới nhất) — không phình mãi khi mất mạng lâu.
  public static let maxPendingLearns = 4
  /// Số lượt học đang chờ thử lại (test).
  public var pendingLearnCount: Int { pendingLearns.count }

  private func learn() {
    guard edge != nil, !closed, Coach.shouldLearn(messages, learnedAt: learnedAt) else { return }
    learnedAt = messages.count
    pendingLearns.append(PendingLearn(body: ["messages": Coach.wire(messages)], attempts: 0))
    if pendingLearns.count > Self.maxPendingLearns { pendingLearns.removeFirst(pendingLearns.count - Self.maxPendingLearns) }
    flushLearns()
  }

  /// Gửi các lượt học đang chờ, lần lượt. Thành công → bỏ khỏi hàng. Lỗi tạm (mất mạng, hết giờ, máy chủ
  /// bận) → giữ, lần sau thử lại. Hết lượt AI / chưa đăng nhập / chưa triển khai → bỏ (thử lại không giúp).
  private func flushLearns() {
    guard let edge, !closed, !flushingLearns, !pendingLearns.isEmpty else { return }
    flushingLearns = true
    Task { @MainActor [weak self] in
      defer { self?.flushingLearns = false }
      while let self, !self.closed, let item = self.pendingLearns.first {
        do {
          _ = try await edge.call(.coachMemory, body: item.body, operationID: item.id)
          // Trong lúc chờ mạng hàng có thể đổi (lượt mới đẩy lượt cũ ra, đóng phiên): chỉ chạm ĐÚNG lượt vừa gửi.
          self.pendingLearns.removeAll { $0.id == item.id }
        } catch {
          let f = error as? EdgeFunction.Failure
          let permanent = f == .quotaExceeded || f == .unauthorised || f == .notDeployed
          guard let i = self.pendingLearns.firstIndex(where: { $0.id == item.id }) else { continue }
          if permanent || item.attempts + 1 >= Self.maxLearnAttempts {
            self.pendingLearns.remove(at: i)
          } else {
            self.pendingLearns[i].attempts += 1
            return  // để lần sau (gửi thành công / vào nền)
          }
        }
      }
    }
  }

  /// Mở một cuộc trò chuyện cũ. Lượt mở về muộn không đè lượt mới hơn.
  /// Mở một cuộc trò chuyện cũ. `false` khi không đọc được (KOA-T38: trước đây im lặng —
  /// màn lịch sử đã đóng, người dùng không biết vì sao không có gì xảy ra).
  @discardableResult
  public func open(_ id: String) async -> Bool {
    loadGeneration += 1
    let mine = loadGeneration
    openFailed = nil
    guard let loaded = try? await store.messages(conversationId: id) else {
      if !closed, mine == loadGeneration { openFailed = id }
      return false
    }
    guard !closed, mine == loadGeneration else { return false }
    conversationId = id
    messages = loaded
    failure = nil
    lastAsk = nil
    truncatedId = nil
    // Đã học từ những tin này rồi (hoặc chúng đến từ máy khác) — không trả lại.
    learnedAt = loaded.count
    return true
  }

  /// Cuộc trò chuyện vừa mở không được (KOA-T38) — màn lịch sử báo + thử lại.
  public private(set) var openFailed: String?
  /// Danh sách lịch sử đang hiện là bản cũ: lần tải lại vừa hỏng (KOA-T38).
  public private(set) var historyStale = false

  /// Đọc bảng lịch sử.
  public func loadHistory() async {
    if case .ready = history {} else { history = .loading }
    do {
      let list = try await store.conversations(userId: userId)
      guard !closed else { return }
      history = .ready(list)
      historyStale = false
    } catch {
      guard !closed else { return }
      if case .ready = history {
        historyStale = true
        return
      }
      history = .failed
    }
  }

  /// Xoá một cuộc trò chuyện; đang mở đúng cuộc ấy thì về chat mới.
  public func delete(_ id: String) async {
    deleteFailed = false
    do {
      try await store.deleteConversation(id: id, userId: userId)
      guard !closed else { return }
      if case .ready(let list) = history { history = .ready(list.filter { $0.id != id }) }
      if conversationId == id {
        conversationId = nil
        messages = []
        learnedAt = 0
      }
    } catch {
      guard !closed else { return }
      deleteFailed = true
    }
  }
}
