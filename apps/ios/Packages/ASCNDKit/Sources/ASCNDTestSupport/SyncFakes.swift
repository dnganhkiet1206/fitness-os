public import ASCNDCore
public import Foundation
import Synchronization

/// Đồng hồ chạy bằng tay: `advance` là cách duy nhất thời gian trôi. Dùng làm
/// `sleep` của `SyncWorker` — ngủ 4 giây là đồng hồ nhảy 4 giây, ngay lập tức.
public final class ManualClock: WallClock {
  private let millis: Mutex<Int64>
  public init(_ start: EpochMillis = EpochMillis(0)) { millis = Mutex(start.millis) }
  public func now() -> Date { EpochMillis(millis.withLock { $0 }).date }
  public func advance(_ ms: Int64) { millis.withLock { $0 += ms } }
  /// Tổng thời gian đã ngủ qua `sleeper`.
  public var slept: [Int64] { sleeps.withLock { $0 } }
  private let sleeps = Mutex<[Int64]>([])
  public var sleeper: @Sendable (Int64) async -> Void {
    { [self] ms in
      sleeps.withLock { $0.append(ms) }
      advance(ms)
    }
  }
}

/// Server giả: nhận theo id như upsert `ignoreDuplicates` của baseline — gửi
/// lại cùng id không thành hàng thứ hai. Mỗi lần gửi lấy một kết quả từ kịch
/// bản; hết kịch bản thì thành công.
public actor FakeServer: RemoteWriter {
  public enum Reply: Sendable {
    case ok
    case fail(WriteFailure)
    /// Server ĐÃ ghi, nhưng phản hồi mất trên đường về (timeout).
    case lostResponse
  }

  public private(set) var rows: [String: OutboxEntry] = [:]
  /// Bảng `workout_sessions` như server thấy, theo `payload.id`: bản ghi mới
  /// là upsert bỏ trùng (`ignoreDuplicates`), bản ghi lại (#296) có `base` thì
  /// gộp lên hàng hiện có, không có (bản cũ) thì ghi đè cả hàng — đúng như
  /// `SupabaseRemoteWriter`.
  public private(set) var table: [String: JSONValue] = [:]
  /// `workout_templates` / `routine_days` (#401), theo id / `day_of_week`.
  /// Khoá ngoại như Postgres: gán ngày vào template không có là 23503; xoá
  /// template xoá các ngày trỏ vào nó (`ON DELETE CASCADE`) và gỡ nó khỏi các
  /// buổi (`ON DELETE SET NULL`); buổi MỚI trỏ vào template đã xoá là 23503.
  public private(set) var templates: [String: JSONValue] = [:]
  public private(set) var routine: [Int: JSONValue] = [:]
  private var deletedTemplates: Set<String> = []
  /// `exercises` (#421): bài mẫu (`user_id` null) gieo bằng `seedExercise`;
  /// xoá chỉ xoá bài của chính người gửi (`.eq('user_id', …)` + RLS).
  public private(set) var exercises: [String: JSONValue] = [:]
  public func seedExercise(_ row: JSONValue) {
    if let id = row["id"]?.stringValue { exercises[id] = row }
  }
  /// Mọi lần gửi, theo thứ tự — kể cả gửi lại.
  public private(set) var attempts: [String] = []
  private var script: [String: [Reply]] = [:]

  public init() {}

  public func script(_ id: String, _ replies: Reply...) { script[id, default: []] += replies }

  public func send(_ entry: OutboxEntry) async throws(WriteFailure) {
    attempts.append(entry.id)
    let reply = script[entry.id]?.isEmpty == false ? script[entry.id]!.removeFirst() : .ok
    switch reply {
    case .ok:
      try check(entry)
      apply(entry)
    case .fail(let f):
      throw f
    case .lostResponse:
      try check(entry)
      apply(entry)
      throw .offline
    }
  }

  /// Một máy KHÁC ghi thẳng vào bảng (`nil` = xoá hàng) — dựng cảnh nhiều máy.
  public func externalWrite(_ rowId: String, _ row: JSONValue?) { table[rowId] = row }

  private func check(_ entry: OutboxEntry) throws(WriteFailure) {
    let target = entry.payload["template_id"]?.stringValue
    switch entry.kind {
    case PlanEdit.routineDayKind:
      if let target, templates[target] == nil { throw .server(code: "23503") }
    case WorkoutSessionRecord.revisionKind
    where entry.base != nil && entry.payload["id"]?.stringValue.flatMap({ table[$0] }) != nil:
      // Bản ghi lại có `base` chỉ `update` các cột set của hàng có sẵn
      // (`sendMerged`), không ghi `template_id` — khoá ngoại không xét.
      break
    case WorkoutSessionRecord.outboxKind, WorkoutSessionRecord.revisionKind:
      if let target, deletedTemplates.contains(target) { throw .server(code: "23503") }
    default:
      break
    }
  }

  private func apply(_ entry: OutboxEntry) {
    if rows[entry.id] == nil { rows[entry.id] = entry }
    switch entry.kind {
    case PlanEdit.templateKind:
      if let id = entry.payload["id"]?.stringValue, templates[id] == nil { templates[id] = entry.payload }
      return
    case PlanEdit.templateUpdateKind:
      // `update … eq(id)`: hàng đã mất thì không dựng lại.
      if let id = entry.payload["id"]?.stringValue, templates[id] != nil { templates[id] = entry.payload }
      return
    case PlanEdit.templateDeleteKind:
      guard let id = entry.payload["id"]?.stringValue, templates.removeValue(forKey: id) != nil else { return }
      deletedTemplates.insert(id)
      routine = routine.filter { $0.value["template_id"]?.stringValue != id }
      for (k, row) in table where row["template_id"]?.stringValue == id {
        guard case .object(var o) = row else { continue }
        o["template_id"] = .null
        table[k] = .object(o)
      }
      return
    case PlanEdit.routineDayKind:
      if let day = entry.payload["day_of_week"]?.intValue { routine[day] = entry.payload }
      return
    case ExerciseEdit.createKind:
      if let id = entry.payload["id"]?.stringValue, exercises[id] == nil { exercises[id] = entry.payload }
      return
    case ExerciseEdit.deleteKind:
      if let id = entry.payload["id"]?.stringValue, exercises[id]?["user_id"]?.stringValue == entry.userId {
        exercises[id] = nil
      }
      return
    default:
      break
    }
    guard let rowId = entry.payload["id"]?.stringValue else { return }
    let revises = entry.kind == WorkoutSessionRecord.revisionKind || entry.kind == WorkoutSessionRecord.deleteKind
    if revises, let base = entry.base {
      // Như `SupabaseRemoteWriter.sendMerged`: đọc hàng lúc gửi rồi gộp.
      let local = entry.kind == WorkoutSessionRecord.revisionKind ? entry.payload : nil
      switch SessionRevisionMerge.merge(server: table[rowId], base: base, local: local) {
      case .skip: break
      case .delete: table[rowId] = nil
      case .update(let fields):
        if case .object(var row)? = table[rowId], case .object(let f) = fields {
          for (k, v) in f { row[k] = v }
          table[rowId] = .object(row)
        }
      case .upsert(let row): table[rowId] = row
      }
    } else if entry.kind == WorkoutSessionRecord.deleteKind {
      table[rowId] = nil
    } else if entry.kind == WorkoutSessionRecord.revisionKind || table[rowId] == nil {
      table[rowId] = entry.payload
    }
  }
}

/// `OutboxPersistence` trong bộ nhớ với đúng ngữ nghĩa của `OutboxStore`:
/// `append` song song với worker, `persist` chỉ xoá hàng `settled` / `dead`.
public actor InMemoryOutboxStore: OutboxPersistence {
  public private(set) var pending: [OutboxEntry] = []
  public private(set) var dead: [DeadEntry] = []
  /// Hàng "không giải mã được" mà `undecodableCount()` báo — test đặt để thử
  /// đường báo sự cố của worker (R2-SYNC-02); chúng không có trong `load()`.
  private var undecodable = 0
  /// Số lần worker gọi `pruneDead` — lần nạp đầu gọi một lần (R2-SYNC-03).
  public private(set) var pruneCalls = 0
  private var failures = 0
  private var holding = false
  private var parkedLoads: [CheckedContinuation<Void, Never>] = []

  public init(_ entries: [OutboxEntry] = []) { pending = entries }

  public func setUndecodable(_ n: Int) { undecodable = n }

  public func undecodableCount() -> Int { undecodable }

  public func pruneDead(now: EpochMillis) -> Int {
    pruneCalls += 1
    return 0
  }

  public func failNext(_ n: Int = 1) { failures = n }
  /// Giữ `load` lại SAU khi đã chụp đĩa — dựng đúng cảnh worker đọc xong rồi
  /// mới có hàng mới.
  public func holdLoads() { holding = true }
  public func release() {
    holding = false
    let parked = parkedLoads
    parkedLoads = []
    for c in parked { c.resume() }
  }
  public var parked: Int { parkedLoads.count }

  /// Màn tập chốt buổi: chèn, bỏ trùng theo id.
  public func append(_ e: OutboxEntry) {
    guard !pending.contains(where: { $0.id == e.id }) else { return }
    pending.append(e)
  }

  public func load() async throws -> Outbox {
    let snapshot = Outbox(pending: pending, dead: dead)
    if holding { await withCheckedContinuation { parkedLoads.append($0) } }
    return snapshot
  }

  public func persist(_ outbox: Outbox, settled: Set<String>) async throws {
    if failures > 0 {
      failures -= 1
      throw InMemoryWorkoutStore.Failure()
    }
    let finished = settled.union(outbox.dead.map(\.entry.id)).subtracting(outbox.pending.map(\.id))
    pending.removeAll { finished.contains($0.id) }
    for e in outbox.pending {
      if let i = pending.firstIndex(where: { $0.id == e.id }) { pending[i] = e } else { pending.append(e) }
    }
    // Gửi lại (AUD-62): bản ghi đã về hàng chờ thì rời khỏi `dead` — như
    // `OutboxStore.persist` xoá hàng `outbox_dead` của nó.
    let queued = Set(outbox.pending.map(\.id))
    dead.removeAll { queued.contains($0.entry.id) }
    if outbox.dead.count > dead.count { dead += outbox.dead.dropFirst(dead.count) }
  }

  public func purge(userId: String) async throws -> Int {
    let n = pending.filter { $0.userId == userId }.count
    pending.removeAll { $0.userId == userId }
    dead.removeAll { $0.entry.userId == userId }
    return n
  }
}
