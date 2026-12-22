public import ASCNDCore
import Foundation
import Supabase

/// Real `RemoteWriter`: sends ONE outbox record to Supabase and maps errors to `WriteFailure`.
///
/// `RemoteWriter` thật: gửi MỘT bản ghi outbox lên Supabase.
///
/// Theo `applyOfflineWrite` của baseline (`offline-write.ts` @ fac9ac2):
/// - kiểm phiên TRƯỚC khi gửi: bản ghi của tài khoản khác không bao giờ đi
///   (`WrongAccountError`). RLS cũng sẽ chặn, nhưng ném sớm ở đây rõ hơn và
///   không tốn một chuyến mạng;
/// - upsert theo `id`, `ignoreDuplicates` (`IDEMPOTENT`): phát lại cùng bản ghi
///   — mất phản hồi, app chết giữa lượt — không thành hàng thứ hai. Đây là hợp
///   đồng mà `SyncWorker` dựa vào để giao "ít nhất một lần";
/// - lỗi được dịch về `WriteFailure` (`classify`) — MỘT hệ lỗi; quyết định gửi
///   lại hay thôi vẫn là của `RetryPolicy`, không phải của adapter.
public struct SupabaseRemoteWriter: RemoteWriter {
  /// `kind` của outbox → bảng. Chỉ những gì app native đã sinh ra; `kind` lạ
  /// là bản ghi bản build này không phát lại được (`UnusableWriteError`).
  static let tables: [String: String] = [
    WorkoutSessionRecord.outboxKind: "workout_sessions",
    WorkoutSessionRecord.revisionKind: "workout_sessions",
    WorkoutSessionRecord.deleteKind: "workout_sessions",
    PlanEdit.templateKind: "workout_templates",
    // Sửa buổi đã lưu (22/12): `update` theo `id` + `user_id`, không `upsert` — mẫu đã xoá ở máy khác không sống lại.
    PlanEdit.templateUpdateKind: "workout_templates",
    PlanEdit.templateDeleteKind: "workout_templates",
    PlanEdit.routineDayKind: "routine_days",
    // Đổi lịch của riêng một ngày (GĐ1): upsert theo `(user_id, date)`, ghi đè.
    PlanEdit.dayOverrideKind: "plan_day_overrides",
    ExerciseEdit.createKind: "exercises",
    ExerciseEdit.deleteKind: "exercises",
    // Một lần uống (#527 Phase 3): upsert theo `id`, bỏ trùng — như
    // `applyOfflineWrite` `case 'water'`.
    Water.addKind: "water_logs",
    // Một lần cân (#527 Phase 4): upsert theo `(user_id, date)`, GHI ĐÈ — như
    // `applyOfflineWrite` `case 'weight'` — rồi `syncProfileWeight`.
    WeightLog.kind: "weight_logs",
    // Một bữa ăn (#527 Phase 3 · 3.2): upsert bữa rồi các món, cả hai theo
    // `id` và bỏ trùng — như `applyOfflineWrite` `case 'meal'`.
    MealLog.kind: "meal_entries",
    // Đổi loại bữa sau khi lưu (Kiệt 22/10): `update meal_type` theo `id` + `user_id`
    // — gửi lại là cùng một giá trị, vô hại.
    MealLog.retypeKind: "meal_entries",
    // Huỷ bữa vừa ghi (Kiệt 04/12): xoá bữa theo `id` + `user_id`; món đi theo
    // (`ON DELETE CASCADE`). Bữa đã mất thì xoá không chạm hàng nào — vô hại.
    MealLog.undoKind: "meal_entries",
    // Một lần đo (#527 `log-measurement`): upsert theo `(user_id, date)`, GHI
    // ĐÈ — như `applyOfflineWrite` `case 'measurement'`.
    MeasurementLog.kind: "body_measurements",
    // Một giấc ngủ (#527 `log-sleep`): luật "ghi lại là sửa" rồi upsert theo
    // `id` — như `case 'sleep'`, nhưng GHI ĐÈ (xem `sendSleep`).
    SleepLog.kind: "sleep_logs",
    // Một bộ số sinh trắc (#527 `log-biometrics`): hàng `manual` mới nhất của
    // ngày ấy được sửa — như `case 'biometrics'`, nhưng GHI ĐÈ.
    BiometricLog.kind: "biometric_samples",
    // Góp ý trong app (Kiệt 13/12): upsert theo `id`, bỏ trùng — gửi lại không thành dòng thứ hai.
    Feedback.outboxKind: "app_feedback",
  ]

  /// Bản ghi lại (#296) GHI ĐÈ hàng có sẵn; bản ghi mới thì bỏ trùng
  /// (`IDEMPOTENT`). Cả hai đều idempotent: phát lại cùng nội dung ra cùng hàng.
  static func overwrites(_ kind: String) -> Bool { kind == WorkoutSessionRecord.revisionKind }

  /// Bản ghi nói về một hàng ĐÃ có (ghi lại / xoá): id hàng outbox là
  /// `"<buổi>@…"`, không phải chính id buổi.
  static func revises(_ kind: String) -> Bool {
    overwrites(kind) || deletes(kind) || kind == PlanEdit.templateUpdateKind
  }

  /// Xoá theo `id` + `user_id` (`use-library.ts:335`, `use-fitness-data.ts:746`).
  static func deletes(_ kind: String) -> Bool {
    kind == WorkoutSessionRecord.deleteKind || kind == PlanEdit.templateDeleteKind || kind == ExerciseEdit.deleteKind
      || kind == MealLog.undoKind
  }

  /// Hàng mang `user_id` phải là của chủ bản ghi — không thì một bản ghi hỏng
  /// chèn bài / template vào tài khoản khác (RLS cũng chặn, đây chặn sớm).
  static let ownedRows: Set<String> = [
    PlanEdit.templateKind, PlanEdit.templateUpdateKind, ExerciseEdit.createKind, Water.addKind, Feedback.outboxKind,
  ]

  /// Entry đã gửi thành trong MỘT lượt, chờ việc cuối lượt (AUD-50,
  /// R2-SYNC-04). Hộp tham chiếu: writer là struct, mọi bản sao của cùng một
  /// writer cùng gom vào một lượt; `take()` lấy rồi xoá, lượt sau gom lại
  /// từ đầu.
  private final class DrainBatch: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [OutboxEntry] = []

    func record(_ entry: OutboxEntry) {
      lock.withLock { entries.append(entry) }
    }

    func take() -> [OutboxEntry] {
      lock.withLock {
        defer { entries = [] }
        return entries
      }
    }
  }

  private let client: SupabaseClient
  private let shared: SharedWorkoutSessions
  private let batch = DrainBatch()
  private let afterDrain: @Sendable ([OutboxEntry]) async -> Void

  /// - Parameter afterDrain: chạy MỘT lần khi lượt gửi kết thúc tự nhiên, với
  ///   mọi entry lượt ấy đã gửi thành — chỗ cho việc dựng lại ngày và làm mới
  ///   widget (AUD-50, R2-SYNC-04). Không ném: ghi đã thành rồi, để lỗi dựng
  ///   lại làm hỏng lượt gửi thì lượt sau phát lại và nhân đôi bản ghi — tệ
  ///   hơn một ngày tạm lệch (baseline giải thích ở `rebuildAfterReplay`).
  ///   Lượt trống thì không gọi.
  public init(backend: Backend, afterDrain: @escaping @Sendable ([OutboxEntry]) async -> Void = { _ in }) {
    self.client = backend.client
    self.shared = backend.sharedSessions
    self.afterDrain = afterDrain
  }

  /// Lượt gửi xong (`RemoteWriter.drainCompleted`): việc cuối lượt chạy MỘT
  /// lần với mọi entry đã gửi thành. Chỉ entry của người ĐANG đăng nhập mới
  /// được xả: lượt bị huỷ (đăng xuất) để lại entry trong hộp, lượt sau của
  /// người khác không được dựng lại ngày của người trước (RLS cũng chặn, đây
  /// chặn sớm và tránh báo lỗi dựng lại giả). Lượt trống thì không gọi gì.
  public func drainCompleted() async {
    let entries = batch.take()
    let signedIn = client.auth.currentSession?.user.id.uuidString.lowercased()
    let mine = entries.filter { $0.userId.lowercased() == signedIn }
    guard !mine.isEmpty else { return }
    await afterDrain(mine)
  }

  public func send(_ entry: OutboxEntry) async throws(WriteFailure) {
    let signedIn = client.auth.currentSession?.user.id.uuidString.lowercased()
    guard signedIn == entry.userId.lowercased() else { throw .wrongAccount }
    guard let table = Self.tables[entry.kind], Self.isRow(entry) else { throw .unusable }
    do {
      if entry.kind == WorkoutSessionRecord.revisionKind || entry.kind == WorkoutSessionRecord.deleteKind,
        let base = entry.base
      {
        // Ghi lại / gỡ set trên buổi đã chốt: gộp lên hàng server (#523 P1).
        try await sendMerged(entry, base: base, table: table)
      } else if Self.deletes(entry.kind) {
        // Gỡ set cuối cùng (#398) / xoá buổi (#400) / xoá template (#401) /
        // xoá bài (#421): xoá
        // hàng — idempotent, xoá hàng đã mất không phải lỗi. Lọc cả `user_id`
        // như baseline, RLS cũng chặn.
        try await client.table(table)
          .delete()
          .eq("id", value: entry.payload["id"]?.stringValue ?? "")
          .eq("user_id", value: entry.userId)
          .execute()
      } else if entry.kind == MealLog.kind {
        // Bữa trước (món mang khoá ngoại tới nó), rồi món. Phát lại sau khi
        // server đã nhận bữa mà mất phản hồi: bỏ trùng nên lệnh món VẪN chạy —
        // không bao giờ một bữa 520 kcal không có món nào.
        try await client.table(table)
          .upsert(MealLog.entryRow(entry.payload), onConflict: "id", ignoreDuplicates: true)
          .execute()
        try await client.table("meal_entry_items")
          .upsert(MealLog.itemRows(entry.payload), onConflict: "id", ignoreDuplicates: true)
          .execute()
      } else if entry.kind == MealLog.retypeKind {
        try await client.table(table)
          .update(["meal_type": entry.payload["meal_type"]?.stringValue ?? ""])
          .eq("id", value: entry.payload["id"]?.stringValue ?? "")
          .eq("user_id", value: entry.userId)
          .execute()
      } else if entry.kind == PlanEdit.templateUpdateKind {
        try await client.table(table)
          .update(Self.templateChanges(entry.payload))
          .eq("id", value: entry.payload["id"]?.stringValue ?? "")
          .eq("user_id", value: entry.userId)
          .execute()
      } else if entry.kind == WeightLog.kind {
        try await SupabaseWeightLog.write(client, row: entry.payload, userId: entry.userId)
      } else if entry.kind == MeasurementLog.kind {
        try await SupabaseMeasurementLog.write(client, row: entry.payload)
      } else if entry.kind == SleepLog.kind {
        try await sendSleep(entry)
      } else if entry.kind == BiometricLog.kind {
        try await sendBiometrics(entry)
      } else if entry.kind == PlanEdit.dayOverrideKind {
        // Một hàng mỗi (người, ngày): gửi lại là ghi đè cùng nội dung.
        try await client.table(table)
          .upsert(entry.payload, onConflict: "user_id,date")
          .execute()
      } else if entry.kind == PlanEdit.routineDayKind {
        // Gán ngày (#401): `upsert … onConflict: 'user_id,day_of_week'` như
        // baseline (`use-library.ts:461`) — một hàng mỗi ngày, gửi lại là ghi
        // đè cùng nội dung.
        try await client.table(table)
          .upsert(entry.payload, onConflict: "user_id,day_of_week")
          .execute()
      } else {
        let ignore = !Self.overwrites(entry.kind)
        try await Self.withColumnFallback(table: table, entry.payload) { row in
          try await client.table(table).upsert(row, onConflict: "id", ignoreDuplicates: ignore).execute()
        }
      }
    } catch {
      throw Self.classify(error)
    }
    // Ghi đã thành: gom entry vào lượt — việc cuối lượt (dựng lại ngày, làm
    // mới widget) chạy MỘT lần ở `drainCompleted`, không phải mỗi entry một lần.
    batch.record(entry)
    if table == "workout_sessions" { await shared.invalidate(userId: entry.userId) }
  }

  /// `case 'sleep'`: hàng của ngày thức dậy CHỒNG LẤN giấc này thì upsert vào
  /// đúng id ấy (sửa), không thì vào id cố định của lần chạm.
  ///
  /// RN behavior: `upsert(…, { onConflict: 'id', ignoreDuplicates: true })` — với
  ///   id của hàng cần sửa, hàng ấy ĐÃ có nên bị bỏ qua: lần sửa lúc mất mạng mất.
  /// Native behavior: ghi đè. Vẫn idempotent — phát lại là cùng nội dung vào
  ///   cùng id. Đọc hỏng thì ném, bản ghi ở lại hàng đợi gửi lại sau (22/12): trước đây ghi như hàng
  ///   mới (như RN) nên mạng chập chờn đẻ ra hai hàng cho một đêm.
  private func sendSleep(_ entry: OutboxEntry) async throws {
    guard case .object(var row) = entry.payload,
      let wake = row["waketime"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
    else { return }
    let r = DailyLog.dayRange(LocalDate(wake, in: .current), in: .current)
    let found: [JSONValue] = try await client.table("sleep_logs")
      .select("id, bedtime, waketime")
      .eq("user_id", value: entry.userId)
      .gte("waketime", value: r.start)
      .lt("waketime", value: r.end)
      .execute()
      .value
    if let id = SleepLog.replaceId(
      bed: row["bedtime"]?.stringValue ?? "", wake: row["waketime"]?.stringValue ?? "", rows: found)
    {
      row["id"] = .string(id)
    }
    try await client.table("sleep_logs").upsert(JSONValue.object(row), onConflict: "id").execute()
  }

  /// `case 'biometrics'`: hàng `manual` mới nhất trong ngày địa phương của bộ
  /// số thì upsert vào id ấy, không thì vào id cố định của lần chạm. GHI ĐÈ
  /// (RN `ignoreDuplicates: true` làm lần nhập lại trong ngày không đổi gì). Đọc hỏng thì ném để gửi
  /// lại sau: ghi hàng mới lúc ấy là một hàng thiếu ô che mất hàng đủ ô ghi trước đó.
  private func sendBiometrics(_ entry: OutboxEntry) async throws {
    guard case .object(var row) = entry.payload,
      let at = row["date_time"]?.stringValue.flatMap({ EpochMillis(iso8601: $0) })
    else { return }
    let r = DailyLog.dayRange(LocalDate(at, in: .current), in: .current)
    let found: [JSONValue] = try await client.table("biometric_samples")
      .select("id")
      .eq("user_id", value: entry.userId)
      .eq("source", value: "manual")
      .gte("date_time", value: r.start)
      .lt("date_time", value: r.end)
      .order("date_time", ascending: false)
      .limit(1)
      .execute()
      .value
    if let id = found.first?["id"]?.stringValue {
      // Bản ghi lúc mất mạng chỉ mang thứ vừa gõ: ô trống không được xoá số đã có.
      row = BiometricLog.omittingBlanks(row)
      row["id"] = .string(id)
    }
    try await client.table("biometric_samples").upsert(JSONValue.object(row), onConflict: "id").execute()
  }

  /// Bản ghi lại / gỡ set có `base`: đọc hàng NGAY lúc gửi, áp phần máy này
  /// đã đổi lên đó (`SessionRevisionMerge`) — không đè set máy khác đã ghi vào
  /// cùng buổi (#523 P1). Như baseline (`useAppendToSession`, gỡ set): đọc rồi
  /// `update` theo `id` + `user_id`; hết set thì `delete`. Còn một khe nhỏ giữa
  /// đọc và ghi, đúng bằng của baseline; khe "đọc trong máy, ghi sau vài giờ
  /// offline" thì đã đóng.
  private func sendMerged(_ entry: OutboxEntry, base: JSONValue, table: String) async throws {
    let rowId = entry.payload["id"]?.stringValue ?? ""
    let found: [JSONValue] = try await client.table(table)
      .select("sets,session_rpe,session_rpe_source,pr_detected")
      .eq("id", value: rowId)
      .eq("user_id", value: entry.userId)
      .limit(1)
      .execute()
      .value
    let local = entry.kind == WorkoutSessionRecord.revisionKind ? entry.payload : nil
    switch SessionRevisionMerge.merge(server: found.first, base: base, local: local) {
    case .skip:
      return
    case .delete:
      try await client.table(table)
        .delete()
        .eq("id", value: rowId)
        .eq("user_id", value: entry.userId)
        .execute()
    case .update(let fields):
      try await Self.withColumnFallback(table: table, fields) { row in
        try await client.table(table)
          .update(row)
          .eq("id", value: rowId)
          .eq("user_id", value: entry.userId)
          .execute()
      }
    case .upsert(let row):
      try await Self.withColumnFallback(table: table, row) { row in
        try await client.table(table).upsert(row, onConflict: "id").execute()
      }
    }
  }

  /// Columns added by a migration that production may not have yet. The app writes them, but a
  /// server without the column answers "column not found" (`PGRST204` / `42703`); the write is then
  /// sent once more without them instead of being rejected for good. Remove an entry once its
  /// migration is on production.
  ///
  /// Cột của migration có thể CHƯA lên production (Kiệt 11/12: buổi tập trên iPhone bị server từ
  /// chối vì `20261209120000_workout_rpe_provenance` chưa áp). Server báo thiếu cột thì gửi lại một
  /// lần không có các cột ấy — buổi vẫn lên, chỉ mất nhãn nguồn RPE (đọc coi là `unknown`).
  /// 14/12: `session_rpe_source` và `duration_sec` đã lên production (đọc lại
  /// information_schema), nên danh sách rỗng; cơ chế giữ cho migration sau.
  /// 18/12: `started_at`, `skipped_exercises` (migration `20261218120000`, D12) đã áp production
  /// cùng ngày (information_schema xác nhận) — danh sách lại rỗng.
  static let undeployedColumns: [String: Set<String>] = [:]

  /// Lỗi "không có cột" nhắc tới một trong `columns`.
  static func isMissingColumn(_ error: any Error, _ columns: Set<String>) -> Bool {
    guard let e = error as? PostgrestError, e.code == "PGRST204" || e.code == "42703" else { return false }
    return columns.contains { e.message.contains($0) }
  }

  /// Bỏ `columns` khỏi một hàng (hay mảng hàng).
  static func removing(_ columns: Set<String>, from row: JSONValue) -> JSONValue {
    switch row {
    case .object(var o):
      for c in columns { o.removeValue(forKey: c) }
      return .object(o)
    case .array(let rows):
      return .array(rows.map { removing(columns, from: $0) })
    default:
      return row
    }
  }

  /// The columns an edited template changes; never its id or owner.
  ///
  /// Các cột đổi khi sửa buổi đã lưu.
  static func templateChanges(_ payload: JSONValue) -> JSONValue {
    guard case .object(let o) = payload else { return .object([:]) }
    return .object(o.filter { ["name", "type", "exercises"].contains($0.key) })
  }

  static func withColumnFallback(
    table: String, _ row: JSONValue,
    undeployed: [String: Set<String>] = undeployedColumns,
    _ write: (JSONValue) async throws -> Void
  ) async throws {
    do {
      try await write(row)
    } catch {
      guard let columns = undeployed[table], isMissingColumn(error, columns) else { throw error }
      try await write(removing(columns, from: row))
    }
  }

  /// Payload phải là một hàng có `id` khớp bản ghi — không thì upsert theo
  /// `id` không còn idempotent, và phát lại thành hàng mới. Bản ghi lại mang
  /// id `"<buổi>@<số hàng>"`, hàng của nó là `<buổi>`.
  static func isRow(_ entry: OutboxEntry) -> Bool {
    // Không có `id` hàng: hàng xác định bởi (người, ngày) — `WeightLog.isRow`.
    if entry.kind == WeightLog.kind { return WeightLog.isRow(entry) }
    if entry.kind == MeasurementLog.kind { return MeasurementLog.isRow(entry) }
    if entry.kind == SleepLog.kind { return SleepLog.isRow(entry) }
    if entry.kind == BiometricLog.kind { return BiometricLog.isRow(entry) }
    if entry.kind == MealLog.kind { return MealLog.isRow(entry) }
    if entry.kind == MealLog.retypeKind { return MealLog.isRetypeRow(entry) }
    if entry.kind == PlanEdit.dayOverrideKind {
      // Hàng xác định bởi (người, ngày); người phải là chủ bản ghi.
      guard DayOverride(row: entry.payload) != nil,
        entry.payload["user_id"]?.stringValue?.lowercased() == entry.userId.lowercased()
      else { return false }
      return true
    }
    if entry.kind == PlanEdit.routineDayKind {
      // Không có `id`: hàng xác định bởi (người, ngày). Người phải là chủ bản
      // ghi — không thì upsert ghi vào kế hoạch của ai khác (RLS cũng chặn).
      guard let day = entry.payload["day_of_week"]?.intValue, PlanEdit.days.contains(day),
        entry.payload["user_id"]?.stringValue?.lowercased() == entry.userId.lowercased()
      else { return false }
      return true
    }
    guard let rowId = entry.payload["id"]?.stringValue, !rowId.isEmpty else { return false }
    if ownedRows.contains(entry.kind),
      entry.payload["user_id"]?.stringValue?.lowercased() != entry.userId.lowercased()
    {
      return false
    }
    return revises(entry.kind) ? entry.id.hasPrefix(rowId + "@") : rowId == entry.id
  }

  /// Dịch lỗi của supabase-swift / URLSession về `WriteFailure`.
  ///
  /// - Không tới được server (mất mạng, timeout, DNS, TLS, bị huỷ) → `offline`:
  ///   không tính vào ngân sách thử lại (ADR-0003).
  /// - PostgREST trả mã → `server(code:)`; `RetryPolicy` quyết mã nào vĩnh viễn.
  /// - JWT hết hạn / không hợp lệ (`PGRST301`, `PGRST302`) → `server(code: nil)`,
  ///   tức lỗi TẠM. Đây là chỗ native lệch baseline có chủ đích: baseline coi
  ///   mọi `PGRST…` là vĩnh viễn, nên một token hết hạn đúng lúc phát lại là
  ///   buổi tập vào thẳng `dead`. supabase-swift tự làm mới token; lần thử sau
  ///   có token mới. Token hỏng thật thì hết ngân sách → `exhausted`, vẫn có
  ///   điểm dừng.
  /// - Còn lại (5xx không có thân lỗi, lỗi lạ) → `server(code: nil)`: thời tiết.
  static func classify(_ error: any Error) -> WriteFailure {
    if let e = error as? WriteFailure { return e }
    // Danh sách mã "không tới được server" dùng chung với các màn đọc (Core).
    if NetworkFailure.isOffline(error) { return .offline }
    if let e = error as? PostgrestError {
      guard let code = e.code else { return .server(code: nil) }
      return authCodes.contains(code) ? .server(code: nil) : .server(code: code)
    }
    return .server(code: nil)
  }

  static let authCodes: Set<String> = ["PGRST301", "PGRST302"]
}
