public import Foundation

/// Writing the training plan: create / delete templates, assign templates to weekdays.
///
/// Ghi kế hoạch tập (#401): tạo / xoá template, gán template vào ngày trong tuần.
///
/// Nguồn baseline (`fac9ac2`, `use-library.ts`):
/// - tạo: `useAddWorkoutTemplate` (`:289`) — `insert {user_id, name,
///   type || 'custom', exercises}` rồi trả id hàng mới;
/// - xoá: `useDeleteWorkoutTemplate` (`:328`) — `delete` theo `id` + `user_id`;
/// - gán ngày: `useUpsertRoutineDay` (`:448`) — `upsert {user_id, day_of_week,
///   template_id, is_rest, is_deload}`, `onConflict: 'user_id,day_of_week'`.
///   Hai chỗ gọi luôn gửi đủ bốn trường (`week-plan.tsx:343`, `:363`;
///   `workout-builder.tsx:463`).
///
/// RN behavior: chỉ chạy online; builder chờ insert trả id rồi mới gán ngày
///   (hai lượt mạng, lượt hai hỏng thì template có mà ngày không có).
/// Native behavior: cả hai đi qua outbox trong MỘT giao dịch, theo thứ tự
///   (làn tuần tự: tạo luôn tới server trước gán — D-26 TW-5b); id template do
///   máy sinh nên không phải chờ server; kế hoạch hiện ngay (TW-6b).
public enum PlanEdit {
  /// Tạo template: `insert` theo `id`, bỏ trùng — phát lại là một hàng (TW-5a).
  public static let templateKind = "template"
  /// Xoá template: id hàng outbox `"<template>@del-<op>"`.
  public static let templateDeleteKind = "template-delete"
  /// Changes an existing template in place (same id, so the weekdays keep pointing at it). Outbox row id:
  /// `"<template>@edit-<op>"`.
  ///
  /// Sửa template có sẵn: giữ nguyên id nên lịch các ngày không đổi.
  public static let templateUpdateKind = "template-update"
  /// Gán / đổi / xoá ngày: upsert theo `(user_id, day_of_week)`.
  public static let routineDayKind = "routine-day"
  /// Đổi lịch của riêng một ngày (GĐ1): upsert theo `(user_id, date)`.
  public static let dayOverrideKind = "day-override"
  public static let kinds: Set<String> = [
    templateKind, templateUpdateKind, templateDeleteKind, routineDayKind, dayOverrideKind,
  ]

  /// `type || 'custom'` (D-26 TW-1a).
  public static let defaultType = "custom"
  public static let days = 0...6
}

/// Durable storage of plan commands, and reading the ones not yet on the server.
///
/// Ghi bền các lệnh kế hoạch, và đọc lại những lệnh chưa tới server
/// (`ASCNDStore.OutboxStore`).
public protocol PlanWriteStore: PendingWrites {
  /// Ghi các hàng outbox trong MỘT giao dịch, đúng thứ tự. Id đã có thì bỏ qua
  /// hàng ấy (idempotent).
  func enqueue(_ entries: [OutboxEntry]) async throws
}

extension TemplateSnapshot {
  /// Kế hoạch sau khi các lệnh chưa tới server được áp lên, theo thứ tự hàng
  /// đợi — làm đúng việc server sẽ làm, nên áp lại một lệnh server đã nhận
  /// không đổi gì (idempotent):
  /// - tạo: thêm template; id đã có thì giữ bản của server (`ignoreDuplicates`);
  /// - sửa: thay tên, loại, các bài; giờ tạo giữ nguyên. Template đã mất thì bỏ qua (server `update` cũng vậy);
  /// - xoá: bỏ template VÀ các ngày trỏ vào nó — `routine_days.template_id`
  ///   là `ON DELETE CASCADE`, ngày ấy thành "chưa lên lịch";
  /// - gán ngày: thay hàng của ngày ấy.
  public func applying(_ entries: [OutboxEntry]) -> TemplateSnapshot {
    var routine = self.routine
    var templates = self.templates
    var overrides = self.overrides
    for e in entries {
      switch e.kind {
      case PlanEdit.templateKind:
        guard let id = e.payload["id"]?.stringValue?.lowercased(), !templates.contains(where: { $0.id == id })
        else { continue }
        templates.append(WorkoutTemplate(
          id: id, name: e.payload["name"]?.stringValue ?? "", exercisesJSON: e.payload["exercises"],
          type: e.payload["type"]?.stringValue, createdAt: e.createdAt))
      case PlanEdit.templateUpdateKind:
        guard let id = e.payload["id"]?.stringValue?.lowercased(), let i = templates.firstIndex(where: { $0.id == id })
        else { continue }
        templates[i] = WorkoutTemplate(
          id: id, name: e.payload["name"]?.stringValue ?? templates[i].name, exercisesJSON: e.payload["exercises"],
          type: e.payload["type"]?.stringValue ?? templates[i].type, createdAt: templates[i].createdAt)
      case PlanEdit.templateDeleteKind:
        guard let id = e.payload["id"]?.stringValue?.lowercased() else { continue }
        templates.removeAll { $0.id == id }
        routine.removeAll { $0.templateId == id }
        overrides.removeAll { $0.templateId == id }
      case PlanEdit.routineDayKind:
        guard let day = e.payload["day_of_week"]?.intValue, PlanEdit.days.contains(day) else { continue }
        // Upsert chỉ ghi cột có trong lệnh: lệnh không mang `start_time` giữ giờ đã đặt.
        let start = e.payload["start_time"].map { DayTileOrder.minutes($0.stringValue) }
          ?? routine.first { $0.dayOfWeek == day }?.startMinute
        routine.removeAll { $0.dayOfWeek == day }
        routine.append(RoutineDay(
          dayOfWeek: day, isRest: e.payload["is_rest"]?.boolValue ?? false,
          isDeload: e.payload["is_deload"]?.boolValue ?? false,
          templateId: e.payload["template_id"]?.stringValue?.lowercased(), startMinute: start))
        routine.sort { $0.dayOfWeek < $1.dayOfWeek }
      case PlanEdit.dayOverrideKind:
        guard let o = DayOverride(row: e.payload) else { continue }
        overrides.removeAll { $0.date == o.date }
        overrides.append(o)
        overrides.sort { $0.date < $1.date }
      default:
        continue
      }
    }
    return TemplateSnapshot(
      routine: routine, templates: templates, overrides: overrides, overridesSupported: overridesSupported,
      startTimeSupported: startTimeSupported, fetchedAt: fetchedAt)
  }

  /// Nothing planned yet: no saved session, no weekday assigned, no rest day chosen. Only then may the app offer to
  /// build a whole week, because there is nothing of the user's to overwrite.
  ///
  /// Chưa có gì trong kế hoạch. Chỉ khi ấy app mới được dựng sẵn cả tuần: không có gì của người dùng để đè.
  public var isBlank: Bool {
    templates.isEmpty && routine.allSatisfy { $0.templateId == nil && !$0.isRest }
  }

  /// Hàng của một ngày (0 = Thứ Hai), `nil` khi ngày chưa có hàng.
  public func day(_ dayOfWeek: Int) -> RoutineDay? {
    routine.first { $0.dayOfWeek == dayOfWeek }
  }
}

extension WorkoutTemplate {
  /// Thứ tự của danh sách template (`newestFirst`, `template-list.tsx:155`):
  /// mới tạo trước. Template vừa tạo trên máy chưa có giờ của server — nó là
  /// cái mới nhất. Cùng giờ thì theo id, để thứ tự không đổi giữa hai lần đọc.
  public static func newestFirst(_ a: WorkoutTemplate, _ b: WorkoutTemplate) -> Bool {
    switch (a.createdAt, b.createdAt) {
    case (nil, nil): a.id < b.id
    case (nil, _): true
    case (_, nil): false
    case let (x?, y?): x != y ? x > y : a.id < b.id
    }
  }
}

/// Writes the training plan — the one entry point for builder, template list and plan screens: validate
/// → durable outbox write → notify.
///
/// Ghi kế hoạch tập: chỗ duy nhất builder, danh sách template và màn Plan gọi.
///
/// Mỗi lệnh: kiểm → ghi bền xuống outbox (một giao dịch) → báo `onEnqueued`
/// (Today áp lên kế hoạch ngay, vòng sync gửi). Trả về khi đã BỀN trên máy.
@MainActor
public final class PlanEditor {
  public enum Refusal: Error, Sendable, Hashable {
    /// Tên rỗng sau khi cắt khoảng trắng. Builder đưa tên gợi ý khi người
    /// dùng để trống (`shownName.trim() || suggestedName`) — tới đây phải có tên.
    case emptyName
    /// Chưa có bài nào: nút Lưu của builder tắt (`workout-builder.tsx:818`).
    case noExercises
    /// Ngày ngoài 0…6 (`CHECK (day_of_week BETWEEN 0 AND 6)`).
    case invalidDay
    /// Không có template này trong kế hoạch của mình (đã xoá, hoặc không phải
    /// của mình). Gán vào nó thì server từ chối (FK / RLS) và lệnh vào `dead`.
    case unknownTemplate
    /// `id` đã là của một template KHÁC nội dung (#430). Server bỏ trùng theo
    /// `id` (`ignoreDuplicates`) nên hàng mới không bao giờ tới nơi, còn người
    /// gọi tưởng đã có template mới — và gán ngày sẽ trỏ vào template cũ. Bản
    /// sao phải mang id mới; gửi lại ĐÚNG nội dung cũ thì vẫn idempotent.
    case idInUse
    /// Id này đã bị xoá khi hàng tạo của nó còn chờ gửi. Ghi lại cùng id thì
    /// hàng tạo mới bị bỏ (id hàng outbox trùng, idempotent) và server nhận
    /// "tạo bản cũ → xoá": template biến mất, bản mới mất im lặng (C42, #435).
    /// Template mới phải lấy id mới (`newTemplateId()`). Sửa template có sẵn là `update`.
    case deleted
    /// Dời / đổi một ngày không có buổi nào (GĐ1).
    case nothingToMove
    /// Ngày đích đã có buổi: dời vào đó là hai buổi chồng nhau (điều kiện 03).
    case conflict
    /// Giờ ngoài 0:00…23:59.
    case invalidTime
    /// Server chưa có cột / bảng cho lệnh này (migration chưa deploy).
    case notSupported
    case storage(LocalWriteError)
  }

  public let userId: String
  private let store: any PlanWriteStore
  private let current: @MainActor () -> TemplateSnapshot?
  private let clock: any WallClock
  private let makeId: @Sendable () -> String
  private let onEnqueued: @MainActor ([OutboxEntry]) async -> Void

  /// - Parameters:
  ///   - current: kế hoạch đang hiện (server ⊕ lệnh chưa gửi) — `TodayController.library`.
  ///   - onEnqueued: các hàng vừa bền, theo thứ tự.
  public init(
    userId: String, store: any PlanWriteStore, current: @escaping @MainActor () -> TemplateSnapshot?,
    clock: any WallClock = SystemWallClock(),
    makeId: @escaping @Sendable () -> String = { UUID().uuidString.lowercased() },
    onEnqueued: @escaping @MainActor ([OutboxEntry]) async -> Void = { _ in }
  ) {
    self.userId = userId
    self.store = store
    self.current = current
    self.clock = clock
    self.makeId = makeId
    self.onEnqueued = onEnqueued
  }

  /// Id cho một template sắp tạo. Builder giữ nó từ lúc mở tới lúc lưu: bấm
  /// Lưu lại (mạng chậm, chạm hai lần) với cùng id là MỘT template (TW-5a).
  public func newTemplateId() -> String { makeId() }

  /// Lưu template mới; mở từ Plan thì gán luôn vào `day` — cùng một giao dịch,
  /// tạo đứng trước gán trong hàng đợi. Gán từ builder đặt lại deload như
  /// baseline (`is_rest: false, is_deload: false`).
  @discardableResult
  public func create(
    id: String, name: String, type: String = PlanEdit.defaultType, exercises: [TemplateExercise],
    scheduleOn day: Int? = nil, date: LocalDate? = nil
  ) async throws(Refusal) -> WorkoutTemplate {
    let id = id.lowercased()
    let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !wanted.isEmpty else { throw .emptyName }
    guard !exercises.isEmpty else { throw .noExercises }
    if let day, !PlanEdit.days.contains(day) { throw .invalidDay }
    let saved = current()?.templates.first { $0.id == id }
    let trimmed = saved?.name == wanted ? wanted : freeName(wanted, besides: id)
    let kind = type.trimmingCharacters(in: .whitespacesAndNewlines)
    let template = WorkoutTemplate(
      id: id, name: trimmed, exercises: exercises, type: kind.isEmpty ? PlanEdit.defaultType : kind)
    if let existing = saved,
      // So qua đúng đường đọc lại (`init(json:)`): template trên server / trong
      // lớp phủ được dựng từ JSON, gửi lại cùng nội dung phải ra bằng nhau.
      existing.name != template.name || existing.exercises != exercises.map({ TemplateExercise(json: $0.json) })
        || (existing.type ?? PlanEdit.defaultType) != template.type
    {
      throw .idInUse
    }
    try await refuseIfDeletedWhilePending(id)
    let now = clock.nowMillis()
    var entries = [OutboxEntry(
      id: id, userId: userId, kind: PlanEdit.templateKind, payload: .object([
        "id": .string(id),
        "user_id": .string(userId),
        "name": .string(trimmed),
        "type": .string(template.type ?? PlanEdit.defaultType),
        "exercises": .array(exercises.map(\.json)),
      ]), createdAt: now)]
    if let day {
      // Id cố định theo template: lưu lại cùng template không gán thêm lần nữa.
      entries.append(routineDay(
        id: "\(id)@day\(day)", day: day, templateId: id, isRest: false, isDeload: false, at: now))
      entries += overrideFollowing(day: day, templateId: id, on: date, at: now)
    }
    try await commit(entries)
    return current()?.templates.first { $0.id == id } ?? template
  }

  /// Changes a saved template: name, type, exercises. The id stays, so every weekday, start time and deload flag that
  /// points at it is untouched. A workout already started today keeps the plan it was started with (`DayState.planned`);
  /// the change shows from the next one. Nothing changed → nothing is written.
  ///
  /// Sửa template đã lưu. Giữ id nên lịch, giờ tập, deload của các ngày còn nguyên. Buổi đang tập dở giữ kế hoạch lúc
  /// bắt đầu; bản sửa dùng từ lần sau.
  @discardableResult
  public func update(
    templateId: String, name: String, type: String? = nil, exercises: [TemplateExercise]
  ) async throws(Refusal) -> WorkoutTemplate {
    let id = templateId.lowercased()
    guard let old = current()?.templates.first(where: { $0.id == id }) else { throw .unknownTemplate }
    let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !wanted.isEmpty else { throw .emptyName }
    // Không đổi tên thì giữ nguyên, kể cả khi dữ liệu cũ đã trùng.
    let trimmed = wanted == old.name ? wanted : freeName(wanted, besides: id)
    guard !exercises.isEmpty else { throw .noExercises }
    let kind = type?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let next = WorkoutTemplate(
      id: id, name: trimmed, exercises: exercises.map { TemplateExercise(json: $0.json) },
      type: kind.isEmpty ? (old.type ?? PlanEdit.defaultType) : kind, createdAt: old.createdAt)
    if next.name == old.name, next.exercises == old.exercises, next.type == (old.type ?? PlanEdit.defaultType) { return old }
    try await commit([OutboxEntry(
      id: "\(id)@edit-\(makeId())", userId: userId, kind: PlanEdit.templateUpdateKind, payload: .object([
        "id": .string(id),
        "user_id": .string(userId),
        "name": .string(trimmed),
        "type": .string(next.type ?? PlanEdit.defaultType),
        "exercises": .array(exercises.map(\.json)),
      ]), createdAt: clock.nowMillis())])
    return next
  }

  /// Two templates never share a name: a taken name gets the next free number (Kiệt 01/01/2027). Every way of saving
  /// (form, duplicate, ready-made week, shared workout) goes through here.
  ///
  /// Hai mẫu không trùng tên: tên đã có thì thêm số. Mọi đường lưu đều đi qua đây.
  private func freeName(_ name: String, besides id: String) -> String {
    TemplateDraft.freeName(name, in: (current()?.templates ?? []).filter { $0.id != id })
  }

  /// Xoá template (màn hỏi lại TRƯỚC, `templates.tsx:64`). Các ngày đang dùng
  /// nó thành "chưa lên lịch" (cascade). Buổi đang tập dở bằng nó vẫn tập
  /// tiếp — `WorkoutFlow` tách buổi ấy khỏi template (xem `templateDeleted`).
  public func delete(templateId: String) async throws(Refusal) {
    let id = templateId.lowercased()
    guard current()?.templates.contains(where: { $0.id == id }) == true else { throw .unknownTemplate }
    try await commit([OutboxEntry(
      id: "\(id)@del-\(makeId())", userId: userId, kind: PlanEdit.templateDeleteKind,
      payload: .object(["id": .string(id)]), createdAt: clock.nowMillis())])
  }

  /// Gán template cho ngày; `nil` = ngày nghỉ (`saveDay`, `week-plan.tsx:338`).
  /// Deload của ngày giữ nguyên.
  ///
  /// - Parameter date: ngày người dùng đang nhìn; ngày ấy có đổi riêng thì đổi theo (`overrideFollowing`).
  public func assign(day: Int, templateId: String?, on date: LocalDate? = nil) async throws(Refusal) {
    guard PlanEdit.days.contains(day) else { throw .invalidDay }
    let id = templateId?.lowercased()
    let snapshot = current()
    if let id, snapshot?.templates.contains(where: { $0.id == id }) != true { throw .unknownTemplate }
    let now = clock.nowMillis()
    try await commit([routineDay(
      id: "day\(day)@\(makeId())", day: day, templateId: id, isRest: id == nil,
      isDeload: snapshot?.day(day)?.isDeload ?? false, at: now)] + overrideFollowing(day: day, templateId: id, on: date, at: now))
  }

  /// A date the user already changed by hand (rest today, moved session) has its own row, and that row wins over the
  /// weekly plan. Choosing a workout for that weekday must therefore update the row too, or the choice shows nothing
  /// (22/12: after "Change to rest day" no screen could bring today's workout back).
  ///
  /// Ngày đã đổi riêng (nghỉ hôm nay, dời buổi) thắng lịch tuần: chọn buổi cho ngày ấy thì ngày ấy phải theo. Chỉ
  /// đúng ngày đang chọn; ngày nghỉ người dùng đặt cho tuần sau thì giữ nguyên.
  private func overrideFollowing(day: Int, templateId: String?, on date: LocalDate?, at now: EpochMillis) -> [OutboxEntry] {
    guard let date, WorkoutPlanning.routineIndex(date) == day, current()?.override(on: date) != nil else { return [] }
    return [dayOverride(DayOverride(date: date, templateId: templateId, isRest: templateId == nil), id: "\(date)@pick-\(makeId())", at: now)]
  }

  /// Bật / tắt deload (`toggleDeload`, `week-plan.tsx:361`): template và nghỉ
  /// giữ nguyên; ngày chưa có hàng thì là ngày nghỉ, như baseline.
  public func setDeload(day: Int, _ on: Bool) async throws(Refusal) {
    guard PlanEdit.days.contains(day) else { throw .invalidDay }
    let row = current()?.day(day)
    try await commit([routineDay(
      id: "day\(day)@\(makeId())", day: day, templateId: row?.templateId, isRest: row?.isRest ?? true,
      isDeload: on, at: clock.nowMillis())])
  }

  /// Sets (or clears, `minute: nil`) the planned workout time of a weekday. Only the time changes;
  /// the session, rest and deload of that day are kept. Refused while the server lacks the column.
  ///
  /// Đặt / bỏ giờ tập của một thứ trong tuần; buổi, nghỉ, deload giữ nguyên.
  public func setStartTime(day: Int, minute: Int?) async throws(Refusal) {
    guard PlanEdit.days.contains(day) else { throw .invalidDay }
    if let minute, !(0..<(24 * 60)).contains(minute) { throw .invalidTime }
    let snapshot = current()
    guard snapshot?.startTimeSupported == true else { throw .notSupported }
    let row = snapshot?.day(day)
    var entry = routineDay(
      id: "day\(day)@time-\(makeId())", day: day, templateId: row?.templateId, isRest: row?.isRest ?? true,
      isDeload: row?.isDeload ?? false, at: clock.nowMillis())
    if case .object(var o) = entry.payload {
      o["start_time"] = minute.map { .string(String(format: "%02d:%02d:00", $0 / 60, $0 % 60)) } ?? .null
      entry = OutboxEntry(id: entry.id, userId: entry.userId, kind: entry.kind, payload: .object(o), createdAt: entry.createdAt)
    }
    try await commit([entry])
  }

  /// Dời buổi của `date` sang `to` (GĐ1, điều kiện 03): `date` thành nghỉ và ghi
  /// lại nơi buổi đi tới; `to` nhận ĐÚNG buổi ấy. Hai hàng, một giao dịch — không
  /// bao giờ chỉ một nửa. Ngày đích đã có buổi thì từ chối (không chồng buổi);
  /// lịch mẫu theo thứ và mẫu buổi không đổi.
  public func postpone(date: LocalDate, to target: LocalDate) async throws(Refusal) {
    guard target != date, let snapshot = current() else { throw .nothingToMove }
    guard let template = snapshot.plan(for: date, today: date).template else { throw .nothingToMove }
    guard snapshot.plan(for: target, today: date).template == nil else { throw .conflict }
    let now = clock.nowMillis()
    let op = makeId()
    try await commit([
      dayOverride(DayOverride(date: date, templateId: nil, isRest: true, movedTo: target), id: "\(date)@move-\(op)", at: now),
      dayOverride(
        DayOverride(date: target, templateId: template.id, isRest: false, movedFrom: date),
        id: "\(target)@move-\(op)", at: now),
    ])
  }

  /// Đổi `date` thành ngày nghỉ (GĐ1): ghi lại quyết định nghỉ cho riêng ngày ấy,
  /// không xoá buổi khỏi lịch mẫu.
  public func makeRest(date: LocalDate) async throws(Refusal) {
    guard let snapshot = current(), snapshot.plan(for: date, today: date).template != nil else { throw .nothingToMove }
    try await commit([
      dayOverride(DayOverride(date: date, templateId: nil, isRest: true), id: "\(date)@rest-\(makeId())", at: clock.nowMillis())
    ])
  }

  /// Chooses the workout of one date and leaves the weekly plan alone.
  public func pick(date: LocalDate, templateId: String) async throws(Refusal) {
    let id = templateId.lowercased()
    guard current()?.templates.contains(where: { $0.id == id }) == true else { throw .unknownTemplate }
    try await commit([
      dayOverride(DayOverride(date: date, templateId: id, isRest: false), id: "\(date)@pick-\(makeId())", at: clock.nowMillis())
    ])
  }

  private func dayOverride(_ o: DayOverride, id: String, at: EpochMillis) -> OutboxEntry {
    OutboxEntry(id: id, userId: userId, kind: PlanEdit.dayOverrideKind, payload: o.row(userId: userId), createdAt: at)
  }

  private func routineDay(
    id: String, day: Int, templateId: String?, isRest: Bool, isDeload: Bool, at: EpochMillis
  ) -> OutboxEntry {
    OutboxEntry(
      id: id, userId: userId, kind: PlanEdit.routineDayKind, payload: .object([
        "user_id": .string(userId),
        "day_of_week": .number(Double(day)),
        "template_id": templateId.map(JSONValue.string) ?? .null,
        "is_rest": .bool(isRest),
        "is_deload": .bool(isDeload),
      ]), createdAt: at)
  }

  /// Hàng tạo `id` còn chờ VÀ một lệnh xoá `id` cũng đang chờ. Chỉ khi cả
  /// hai — bấm Lưu lại khi hàng tạo còn chờ (chưa xoá) vẫn là một template
  /// (TW-5a); tạo lại sau khi lệnh tạo cũ đã tới server thì hàng mới ghi được.
  private func refuseIfDeletedWhilePending(_ id: String) async throws(Refusal) {
    let pending: [OutboxEntry]
    do {
      pending = try await store.pending(userId: userId)
    } catch {
      throw .storage(LocalWriteError("\(error)"))
    }
    guard pending.contains(where: { $0.id == id }) else { return }
    let deleted = pending.contains {
      $0.kind == PlanEdit.templateDeleteKind && $0.payload["id"]?.stringValue?.lowercased() == id
    }
    if deleted { throw .deleted }
  }

  private func commit(_ entries: [OutboxEntry]) async throws(Refusal) {
    do {
      try await store.enqueue(entries)
    } catch {
      throw .storage(LocalWriteError("\(error)"))
    }
    await onEnqueued(entries)
  }
}
