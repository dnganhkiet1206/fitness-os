public import Foundation
public import Observation

/// Supplements checklist (secondary area).
///
/// Thực phẩm bổ sung (#527 Phase 3 · 3.9) — `app/supplements.tsx` +
/// `useSupplementChecklist` / `useAddSupplement` / `useDeleteSupplement`
/// (`hooks/use-library.ts`). Server là chủ: `supplements` và
/// `supplement_intake_logs`, RLS `auth.uid() = user_id`.
public enum Supplements {
  /// `TIMINGS` của màn, đúng thứ tự hiện; giá trị là chữ lưu ở cột `timing`.
  public static let timings = ["morning", "pre-workout", "post-workout", "with meals", "before bed"]

  /// Ô chọn thời điểm bắt đầu ở "morning" (`useState('morning')`).
  public static let defaultTiming = "morning"

  /// `localDayRangeISO(dateStr)`: nửa đêm ĐỊA PHƯƠNG của ngày ấy tới nửa đêm
  /// địa phương ngày sau, ra ISO UTC. Ngày đổi giờ dài 23 / 25 giờ — tính bằng
  /// lịch, không cộng 24 giờ.
  /// Khoá gộp của lớp Trạng thái (#161): (mục, ngày). Tick và bỏ tick của
  /// cùng một nút phải nói cùng một ngày, nên ngày nằm trong khoá.
  public static func takenKey(_ id: String, _ date: LocalDate) -> String {
    "supplement:taken:\(id.lowercased()):\(date)"
  }

  /// Hàng chèn khi tick: `diaryStamp` — hôm nay để `now()` của cột đứng, ngày
  /// đã qua đóng dấu 12:00 địa phương, nên đường xoá theo khoảng ngày tìm thấy nó.
  public static func intakeRow(userId: String, id: String, date: LocalDate, now: EpochMillis, in tz: TimeZone) -> JSONValue {
    var row: [String: JSONValue] = [
      "user_id": .string(userId), "supplement_id": .string(id.lowercased()), "taken": .bool(true),
    ]
    if date != LocalDate(now, in: tz) { row["date_time"] = .string(MealLog.stamp(date, now: now, in: tz)) }
    return .object(row)
  }

  public static func dayRange(_ date: LocalDate, in timeZone: TimeZone) -> (start: String, end: String) {
    (WorkoutSessionRecord.iso8601(midnight(date, timeZone)), WorkoutSessionRecord.iso8601(midnight(date.adding(days: 1), timeZone)))
  }

  static func midnight(_ d: LocalDate, _ tz: TimeZone) -> EpochMillis {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = tz
    let date = cal.date(from: DateComponents(year: d.year, month: d.month, day: d.day)) ?? Date(timeIntervalSince1970: 0)
    return EpochMillis(date)
  }

  /// Hàng `insert` của `useAddSupplement`: tên / liều đã cắt khoảng trắng,
  /// `category: 'other'`, `notes: ''`. `nil` khi tên rỗng (`if (!name.trim()) return`).
  public static func newRow(userId: String, name: String, dose: String, timing: String) -> JSONValue? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return nil }
    return .object([
      "user_id": .string(userId), "name": .string(name), "category": .string("other"),
      "dose_text": .string(dose.trimmingCharacters(in: .whitespacesAndNewlines)), "timing": .string(timing),
      "notes": .string(""),
    ])
  }

  /// The columns an edit writes; `nil` when the name is blank. Owner, category and notes stay as they are.
  ///
  /// Cột của một lần sửa (22/12); tên rỗng thì `nil`.
  public static func patch(name: String, dose: String, timing: String) -> JSONValue? {
    guard case .object(let row)? = newRow(userId: "", name: name, dose: dose, timing: timing) else { return nil }
    return .object(row.filter { ["name", "dose_text", "timing"].contains($0.key) })
  }

  /// Dòng phụ của một mục: `[dose_text, timingLabel(timing)].filter(Boolean).join(' · ')`.
  public static func detail(dose: String?, timingLabel: String?) -> String {
    [dose, timingLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

/// One supplement checklist item.
///
/// Một mục của danh sách — hình dạng `useSupplementChecklist` trả về.
public struct Supplement: Sendable, Hashable, Codable, Identifiable {
  public let id: String
  public let name: String
  public let doseText: String?
  public let timing: String?
  public let category: String?
  /// Đã uống trong ngày đang xem (có dòng intake `taken = true`).
  public let taken: Bool

  public init(id: String, name: String, doseText: String?, timing: String?, category: String?, taken: Bool) {
    self.id = id.lowercased()
    self.name = name
    self.doseText = doseText
    self.timing = timing
    self.category = category
    self.taken = taken
  }
}

/// Reads/writes `supplements`.
///
/// Đọc / ghi `supplements` (`ASCNDBackend.SupabaseSupplementSource`).
public protocol SupplementSource: Sendable {
  /// `select id, name, dose_text, timing, category … order('timing')`. Thứ tự
  /// của server giữ nguyên. Cột `taken` ở đây luôn `false` — chỗ ghép là `SupplementBook`.
  func supplements(userId: String) async throws -> [Supplement]
  /// `select supplement_id, taken` của intake trong `[start, end)`: id những mục
  /// có dòng `taken = true`.
  func takenIds(userId: String, start: String, end: String) async throws -> Set<String>
  func insert(_ row: JSONValue) async throws
  /// Updates one item of its owner and returns the number of rows written (0 = deleted elsewhere).
  func update(id: String, userId: String, _ patch: JSONValue) async throws -> Int
  /// `delete().eq(id).eq(user_id)` + `confirmWrite`: số hàng đã xoá.
  func delete(id: String, userId: String) async throws -> Int
  /// "Đã uống" (#161): số dòng `taken = true` của mục trong `[start, end)`.
  func intakeCount(userId: String, supplementId: String, start: String, end: String) async throws -> Int
  /// "Chưa uống" (#161): xoá mọi dòng của mục trong `[start, end)`.
  func deleteIntakes(userId: String, supplementId: String, start: String, end: String) async throws
  /// Chèn một dòng uống. `false` khi khoá ngoại hỏng (23503) — mục đã bị xoá
  /// ở máy khác.
  func insertIntake(_ row: JSONValue) async throws -> Bool
}

public protocol SupplementCache: Sendable {
  func load(userId: String) async throws -> SupplementSnapshot?
  func save(userId: String, _ snapshot: SupplementSnapshot) async throws
}

public struct SupplementSnapshot: Sendable, Hashable, Codable {
  public let date: LocalDate
  public let items: [Supplement]

  public init(date: LocalDate, items: [Supplement]) {
    self.date = date
    self.items = items
  }
}

/// Supplement list of ONE user for today (a failed read is an error, never "not taken").
///
/// Danh sách thực phẩm bổ sung của MỘT người, ngày hôm nay.
///
/// RN behavior:
/// - đọc hai bảng; lỗi ở BẤT KỲ lượt nào là lỗi — không bao giờ hiện "chưa
///   uống" thay cho "không đọc được" (người ta sẽ uống liều thứ hai);
/// - thêm / xoá: CHỈ online (`useOnlineMutation`, `now(6)` / `now(3)`); mất
///   mạng thì từ chối, không gửi, không giữ; xong thì đọc lại;
/// - xoá ra 0 hàng là lỗi (`nCxNothingWrittenSupplement`).
///
/// Native behavior: theo `userId`; kết quả về sau `close()` hay sau lượt đọc
/// mới hơn bị bỏ; bản lưu trên máy hiện khi mở lúc mất mạng (RN giữ cache
/// React Query trên đĩa). Tick "đã uống" chưa port — xem #527 (lớp Trạng thái #161).
@MainActor @Observable
public final class SupplementBook {
  public enum Phase: Sendable, Hashable {
    case loading
    case failed(TodayController.RefreshFailure)
    /// Đọc được; rỗng là "chưa có".
    case ready([Supplement])
  }

  public enum AddOutcome: Sendable, Hashable {
    case added
    case emptyName
    /// Mất mạng: không gửi, không giữ lại (`errOnlineOnly`).
    case onlineOnly
    /// Sửa mà không hàng nào được ghi: mục đã xoá ở máy khác.
    case gone
    case failed
  }

  public enum DeleteOutcome: Sendable, Hashable {
    case deleted
    case onlineOnly
    /// Không hàng nào bị xoá — có lẽ đã xoá ở máy khác.
    case nothingWritten
    case failed
  }

  public let userId: String
  public private(set) var phase: Phase = .loading
  /// Lần đọc gần nhất hỏng nhưng còn bản cũ đang hiện.
  public private(set) var staleFailure: TodayController.RefreshFailure?
  public private(set) var adding = false
  public private(set) var deleting = false
  public private(set) var date: LocalDate

  public var items: [Supplement] {
    if case .ready(let s) = phase { return s }
    return []
  }

  public var takenCount: Int { items.filter(\.taken).count }

  @ObservationIgnored private let source: any SupplementSource
  @ObservationIgnored private let cache: any SupplementCache
  @ObservationIgnored private let clock: any WallClock
  @ObservationIgnored private let timeZone: TimeZone
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var closed = false

  public init(
    userId: String, source: any SupplementSource, cache: any SupplementCache,
    clock: any WallClock = SystemWallClock(), timeZone: TimeZone = .autoupdatingCurrent
  ) {
    self.userId = userId
    self.source = source
    self.cache = cache
    self.clock = clock
    self.timeZone = timeZone
    date = LocalDate(clock.nowMillis(), in: timeZone)
  }

  /// Đăng xuất / đổi tài khoản: từ đây không lượt nào của sổ này đổi màn nữa.
  public func close() {
    closed = true
    generation += 1
  }

  private func today() -> LocalDate { LocalDate(clock.nowMillis(), in: timeZone) }

  /// Bản lưu trên máy trước (chỉ khi chưa có gì và cùng ngày), rồi hỏi server.
  public func load() async {
    guard !closed else { return }
    if case .loading = phase {
      let gen = generation
      if let cached = try? await cache.load(userId: userId), !closed, gen == generation, case .loading = phase {
        // "Đã uống" của hôm qua không phải của hôm nay: bản lưu khác ngày thì
        // giữ danh sách, bỏ dấu tick.
        let day = today()
        phase = .ready(cached.date == day ? cached.items : cached.items.map(Self.untaken))
      }
    }
    await refresh()
  }

  /// Đọc lại. Lỗi khi đã có số thì giữ số (và ghi `staleFailure`); lỗi khi
  /// chưa có thì báo lỗi.
  public func refresh() async {
    guard !closed else { return }
    generation += 1
    let gen = generation
    let day = today()
    // A new day starts with nothing taken: yesterday's ticks go before the read, so they are gone offline too.
    // Sang ngày mới: bỏ dấu của hôm qua trước khi đọc; mất mạng thì chúng vẫn không nằm lại (22/12).
    if day != date, case .ready(let shown) = phase {
      date = day
      phase = .ready(shown.map(Self.untaken))
    }
    let range = Supplements.dayRange(day, in: timeZone)
    let source = self.source, userId = self.userId
    do {
      async let list = source.supplements(userId: userId)
      async let taken = source.takenIds(userId: userId, start: range.start, end: range.end)
      let (rows, ids) = try await (list, taken)
      guard !closed, gen == generation else { return }
      let items = rows.map {
        Supplement(id: $0.id, name: $0.name, doseText: $0.doseText, timing: $0.timing, category: $0.category,
                   taken: ids.contains($0.id))
      }
      date = day
      phase = .ready(items)
      staleFailure = nil
      try? await cache.save(userId: userId, SupplementSnapshot(date: day, items: items))
    } catch {
      guard !closed, gen == generation else { return }
      let failure = TodayController.failure([error]) ?? .unavailable
      if case .ready = phase {
        staleFailure = failure
      } else {
        phase = .failed(failure)
      }
    }
  }

  /// `useAddSupplement` — chỉ online.
  public func add(name: String, dose: String, timing: String, online: Bool) async -> AddOutcome {
    guard !closed, !adding else { return .failed }
    guard let row = Supplements.newRow(userId: userId, name: name, dose: dose, timing: timing) else {
      return .emptyName
    }
    guard online else { return .onlineOnly }
    adding = true
    defer { if !closed { adding = false } }
    do {
      try await source.insert(row)
    } catch {
      return NetworkFailure.isOffline(error) ? .onlineOnly : .failed
    }
    guard !closed else { return .added }
    await refresh()
    return .added
  }

  /// Edits an item in place, so its intake history survives a corrected name or dose. Online only, like `add`.
  ///
  /// Sửa tại chỗ (22/12): trước đây gõ sai thì chỉ có cách xoá, mất luôn lịch sử đã uống.
  public func edit(id: String, name: String, dose: String, timing: String, online: Bool) async -> AddOutcome {
    guard !closed, !adding else { return .failed }
    guard let patch = Supplements.patch(name: name, dose: dose, timing: timing) else { return .emptyName }
    guard online else { return .onlineOnly }
    adding = true
    defer { if !closed { adding = false } }
    let written: Int
    do {
      written = try await source.update(id: id.lowercased(), userId: userId, patch)
    } catch {
      return NetworkFailure.isOffline(error) ? .onlineOnly : .failed
    }
    guard !closed else { return .added }
    await refresh()
    return written > 0 ? .added : .gone
  }

  /// `useDeleteSupplement` — chỉ online; intake của mục đi theo (`ON DELETE CASCADE`).
  public func delete(id: String, online: Bool) async -> DeleteOutcome {
    guard !closed, !deleting else { return .failed }
    guard online else { return .onlineOnly }
    deleting = true
    defer { if !closed { deleting = false } }
    let outcome: DeleteOutcome
    do {
      outcome = try await source.delete(id: id.lowercased(), userId: userId) > 0 ? .deleted : .nothingWritten
    } catch {
      return NetworkFailure.isOffline(error) ? .onlineOnly : .failed
    }
    guard !closed else { return outcome }
    await refresh()
    return outcome
  }

  // MARK: - Đã uống (#161)

  /// `useToggleSupplement().set`: đặt giá trị TUYỆT ĐỐI "đã uống hôm nay" qua
  /// lớp Trạng thái. `true` = có một dòng trong ngày (chèn chỉ khi chưa có —
  /// gửi lại bao nhiêu lần cũng là một dòng); `false` = không dòng nào (xoá theo
  /// khoảng ngày). Mục đã bị xoá ở máy khác → `.gone`.
  @discardableResult
  public func setTaken(_ item: Supplement, taken: Bool, writer: StateWriter) -> StateWriter.Outcome {
    let day = today()
    // Bản đang hiện là của hôm khác (app mở qua nửa đêm) → server của hôm nay chưa uống.
    let server = day == date ? item.taken : false
    let id = item.id.lowercased()
    return writer.set(key: Supplements.takenKey(id, day), value: taken, server: server, send: takenSender(id: id, day: day))
  }

  /// `send` của một ý "đã uống": `true` = có một dòng trong ngày (chèn chỉ
  /// khi chưa có — gửi lại bao nhiêu lần cũng là một dòng); `false` = không
  /// dòng nào (xoá theo khoảng ngày). Mục đã bị xoá ở máy khác → `.gone`.
  /// Dùng chung cho `setTaken` và `reattach`, để ý khôi phục từ đĩa gửi đúng
  /// như ý vừa chạm.
  private func takenSender(id: String, day: LocalDate) -> StateWriter.Send {
    let range = Supplements.dayRange(day, in: timeZone)
    let source = self.source, userId = self.userId, clock = self.clock, tz = self.timeZone
    return { value in
      if !value {
        try await source.deleteIntakes(userId: userId, supplementId: id, start: range.start, end: range.end)
        return .ok
      }
      if try await source.intakeCount(userId: userId, supplementId: id, start: range.start, end: range.end) > 0 {
        return .ok
      }
      let row = Supplements.intakeRow(userId: userId, id: id, date: day, now: clock.nowMillis(), in: tz)
      return try await source.insertIntake(row) ? .ok : .gone
    }
  }

  /// Nhận lại các ý "đã uống" đã khôi phục từ đĩa (AUD-29): gắn `send` cho ý
  /// của hôm nay, dọn ý của ngày đã qua (khoá mang ngày, ngày ấy qua rồi thì
  /// không còn ai nhận). Màn gọi sau `refresh()`, khi danh sách đã đọc.
  public func reattach(writer: StateWriter) {
    guard !closed else { return }
    let day = today()
    for key in writer.pendingKeys where key.hasPrefix("supplement:taken:") {
      let tail = key.split(separator: ":").last.map(String.init) ?? ""
      if let keyDay = LocalDate(tail), keyDay < day { writer.remove(key: key) }
    }
    for item in items {
      // Như `setTaken`: bản đang hiện là của hôm khác thì server của hôm nay chưa uống.
      let server = day == date ? item.taken : false
      let id = item.id.lowercased()
      writer.adopt(key: Supplements.takenKey(id, day), server: server, send: takenSender(id: id, day: day))
    }
  }

  /// "Đã uống" để HIỆN: ý đang chờ gửi thắng bản của server.
  public func shownTaken(_ item: Supplement, writer: StateWriter?) -> Bool {
    writer?.pending(Supplements.takenKey(item.id, today())) ?? item.taken
  }

  public func shownTakenCount(writer: StateWriter?) -> Int {
    items.filter { shownTaken($0, writer: writer) }.count
  }

  static func untaken(_ s: Supplement) -> Supplement {
    Supplement(id: s.id, name: s.name, doseText: s.doseText, timing: s.timing, category: s.category, taken: false)
  }
}
