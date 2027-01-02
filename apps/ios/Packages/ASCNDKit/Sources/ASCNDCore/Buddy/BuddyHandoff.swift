public import Foundation

/// The partner's sets of a shared-phone workout, carried inside a link (shown as a QR code) so the partner can keep them on
/// their own phone. Nothing goes through a server; the reader is untrusted input and every value is bounded.
///
/// Phần của bạn tập sau buổi dùng chung một máy: nằm gọn trong mã QR, không qua máy chủ.
public struct BuddyHandoff: Sendable, Hashable, Codable {
  public struct Exercise: Sendable, Hashable, Codable {
    public let n: String
    /// "80x6", "0x45s"; "40x10w" là set khởi động.
    public let s: [String]
  }

  /// Mã của phần này: quét lại lần nữa không ghi hai lần.
  public let id: String
  /// Giây Unix.
  public let at: Int
  public let w: String
  public let e: [Exercise]

  public static let maxSets = 120

  public var sets: [(name: String, kg: Double, reps: RepEntry, warmup: Bool)] {
    e.flatMap { ex in
      ex.s.compactMap { text in
        let p = text.split(separator: "x", maxSplits: 1).map(String.init)
        guard p.count == 2, let kg = Double(p[0]), ManualLogController.liftKg.contains(kg) else { return nil }
        let warmup = p[1].hasSuffix("w")
        let reps = RepEntry.parse(warmup ? String(p[1].dropLast()) : p[1])
        guard reps.isEntered, reps.durationSec != nil || ManualLogController.setReps.contains(reps.reps) else { return nil }
        return (ex.n, kg, reps, warmup)
      }
    }
  }

  public init?(_ duo: DuoWorkout, rows: [PlannedSet], workout: String, at: EpochMillis) {
    guard let id = duo.ticket else { return nil }
    var order: [String] = [], sets: [String: [String]] = [:]
    for turn in duo.turns {
      guard let load = turn.load else { continue }
      let name = rows.first { WorkoutFocus.exerciseKey($0) == turn.exercise }?.exerciseName ?? turn.exercise
      if sets[name] == nil { order.append(name) }
      let kg = (load.kg * 100).rounded() / 100
      sets[name, default: []].append("\(kg == kg.rounded() ? String(Int(kg)) : String(kg))x\(load.reps)\(turn.warmup == true ? "w" : "")")
    }
    guard !order.isEmpty else { return nil }
    self.id = id
    self.at = Int(at.millis / 1000)
    w = String(workout.prefix(80))
    e = order.map { Exercise(n: String($0.prefix(80)), s: sets[$0] ?? []) }
    guard !self.sets.isEmpty else { return nil }
  }

  /// Chữ đặt trong link: JSON dạng base64 dùng được trong URL. `nil`: dài quá một mã QR (mức sửa lỗi M, có logo ở giữa, chứa
  /// 2 331 byte kể cả phần đầu link và mã mời).
  public var text: String? {
    let encoder = JSONEncoder()
    // Khoá xếp cố định: mỗi lần vẽ lại phải ra đúng một mã, không thì QR nhấp nháy.
    encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
    guard let json = try? encoder.encode(self), json.count <= 1_700 else { return nil }
    return json.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
  }

  public init?(text: String) {
    // Mã QR lớn nhất chứa chưa tới 3 000 chữ; dài hơn không phải của app.
    guard text.count <= 4_000 else { return nil }
    var b64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
    guard let json = Data(base64Encoded: b64), let v = try? JSONDecoder().decode(BuddyHandoff.self, from: json),
      UUID(uuidString: v.id) != nil, v.at > 0, v.w.count <= 80, v.e.count <= 40, v.e.allSatisfy({ !$0.n.isEmpty && $0.n.count <= 80 })
    else { return nil }
    let all = v.sets
    guard !all.isEmpty, all.count <= Self.maxSets, all.count == v.e.reduce(0, { $0 + $1.s.count }) else { return nil }
    self = v
  }
}

/// Links that carry an invite code, a handoff, or both: `ascnd://buddy?i=…&w=…`.
///
/// Tên tham số là `i`, không phải `code`: link có `code` là link đăng nhập (`AuthLink`), app sẽ thử mở phiên bằng nó.
public enum BuddyLink {
  public static func url(code: String?, handoff: BuddyHandoff? = nil) -> URL? {
    var c = URLComponents()
    c.scheme = "ascnd"
    c.host = "buddy"
    c.queryItems = [code.map { URLQueryItem(name: "i", value: $0) }, handoff?.text.map { URLQueryItem(name: "w", value: $0) }]
      .compactMap { $0 }
    return c.queryItems?.isEmpty == false ? c.url : nil
  }

  /// Mã người dùng gõ hay dán cả link: chỉ giữ 12 chữ số hệ 16.
  public static func code(from text: String) -> String? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let raw = URLComponents(string: t)?.queryItems?.first { $0.name == "i" }?.value ?? t
    let code = raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    return code.count == 12 && code.allSatisfy(\.isHexDigit) ? code : nil
  }

  /// "A1B2 C3D4 E5F6".
  public static func shown(_ code: String) -> String {
    stride(from: 0, to: code.count, by: 4).map { String(code.dropFirst($0).prefix(4)) }.joined(separator: " ")
  }
}

extension WorkoutFlow {
  public enum KeepRefusal: Error, Sendable, Hashable { case already, storage }

  /// Saves a handed-over workout as my own session. The handoff id is the session id, so a second scan is refused.
  ///
  /// Ghi phần vừa quét vào lịch sử của mình, đúng đường của buổi ghi tay (kỷ lục, lịch sử, "đã tập").
  public func keep(_ h: BuddyHandoff) async throws(KeepRefusal) -> Int {
    let now = clock.nowMillis()
    // Đồng hồ máy kia chạy nhanh, hay mã cũ quá một tuần: ghi là bây giờ / vẫn đúng ngày ấy.
    let at = min(EpochMillis(Int64(h.at) * 1000), now)
    let day = LocalDate(at, in: timeZone)
    let id = h.id.lowercased()
    let known = Dictionary((library?.exercises ?? []).map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
    let sets = h.sets.map { s in
      let mine = known[s.name.lowercased()]
      return SessionSet(
        exerciseId: mine?.id ?? "", exerciseName: mine?.name ?? s.name, weightKg: s.kg, reps: s.reps.reps, rpe: 0,
        warmup: s.warmup, durationSec: s.reps.durationSec)
    }
    func make(_ pr: Bool) -> WorkoutSessionRecord? {
      WorkoutSessionRecord(
        id: id, userId: today.userId, dateTime: at, templateId: nil, templateName: h.w, sets: sets, prDetected: pr,
        sessionRpeFloor: ManualLogController.defaultRpe)
    }
    guard let draft = make(false) else { throw .storage }
    let found = records.bests.map { PersonalRecords.findRecords(draft.recordSets, bests: $0) } ?? []
    guard let record = make(!found.isEmpty) else { throw .storage }
    let entry = OutboxEntry(id: id, userId: today.userId, kind: WorkoutSessionRecord.outboxKind, payload: record.row, createdAt: now)
    let key = DayProgressStore.key(date: day, templateId: "handoff-\(id)")
    do {
      // Hỏi sổ ngày trước: hàng chờ gửi biến mất sau khi gửi xong, nên `commitFinish` không nhớ được lần quét cũ.
      if try await store.loadDay(key)?.loggedSessionId == id { throw KeepRefusal.already }
      let isNew = try await store.commitFinish(
        key,
        DayState(loggedSessionId: id, loggedAt: at, loggedPR: record.prDetected, loggedRevision: 0, loggedRpe: record.sessionRpe), entry)
      guard isNew else { throw KeepRefusal.already }
    } catch {
      throw error is DayAlreadyLogged ? .already : (error as? KeepRefusal ?? .storage)
    }
    enqueued(for: day)(entry)
    onManualLogged?(entry)
    return sets.count
  }

  /// Makes a buddy's workout today's workout: saved as a template of mine, chosen for this date only.
  ///
  /// Tập theo buổi của bạn mình: lưu thành một mẫu của mình rồi chọn cho riêng hôm nay, lịch tuần giữ nguyên.
  public func follow(_ live: Buddy.Live, name: String) async throws(PlanEditor.Refusal) {
    guard let plan else { throw .notSupported }
    let known = Dictionary((library?.exercises ?? []).map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { a, _ in a })
    let items = live.plan.map { item in
      let mine = known[item.name.lowercased()]
      return TemplateExercise(
        exerciseId: mine?.id, exerciseName: mine?.name ?? item.name, sets: item.sets,
        reps: item.reps > 0 ? item.reps : TemplateDraft.defaultReps, weightKg: 0, rpe: TemplateDraft.defaultRpe,
        restSeconds: TemplateDraft.defaultRest)
    }
    // Đã lưu buổi này rồi (tập theo lần nữa): dùng lại mẫu cũ.
    let same = today.library?.templates.first {
      $0.name.hasPrefix(name) && $0.exercises.map(\.exerciseName) == items.map(\.exerciseName) && $0.exercises.map(\.sets) == items.map(\.sets)
    }
    let template: WorkoutTemplate
    if let same { template = same } else {
      template = try await plan.create(id: plan.newTemplateId(), name: name, exercises: items)
    }
    try await plan.pick(date: today.today, templateId: template.id)
  }

  /// Đổi buổi hôm nay được không: buổi đang tập dở hay đã ghi thì không.
  public var canFollow: Bool { plan != nil && (session.map(Self.untouched) ?? true) }
}
