import ASCNDCore
import ASCNDTestSupport
import Foundation
import Synchronization
import Testing

private let bench1 = PlannedSet(key: "b1", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 1, of: 2, weightKg: 60, reps: 8, plannedRest: 90, plannedRpe: 7)
private let bench2 = PlannedSet(key: "b2", exerciseId: "ex-bench", exerciseName: "Bench Press", ordinal: 2, of: 2, weightKg: 60, reps: 8, plannedRest: 90, plannedRpe: 8)
private let plank = PlannedSet(key: "p1", exerciseName: "Plank", ordinal: 1, of: 1, weightKg: 0, reps: 0, plannedRest: 0, plannedRpe: 6)
private let blank = PlannedSet(key: "x1", exerciseName: "  ", ordinal: 1, of: 1, weightKg: 0, reps: 5, plannedRest: 0)

private let saigon = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
/// 14:00 giờ Sài Gòn ngày 05/10/2026.
private let clock = FixedWallClock(iso8601: "2026-10-05T14:00:00+07:00")
private let today = LocalDate("2026-10-05")!

/// Đếm số id đã sinh — id buổi chỉ được sinh MỘT lần dù chốt bao nhiêu lần.
private final class IdMint: Sendable {
  private let n = Mutex(0)
  private let prefix: String
  init(_ prefix: String = "sess") { self.prefix = prefix }
  var minted: Int { n.withLock { $0 } }
  func next() -> String { n.withLock { $0 += 1; return "\(prefix)-\($0)" } }
}

@MainActor
private func controller(
  _ store: InMemoryWorkoutStore, date: LocalDate = today, rows: [PlannedSet] = [bench1, bench2, plank],
  mint: IdMint = IdMint(), onRest: @escaping @MainActor (RestEvent, PlannedSet?) -> Void = { _, _ in },
  onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in }
) async -> WorkoutSessionController {
  let c = WorkoutSessionController(
    plan: .init(date: date, templateId: "tpl-push", templateName: "Push A", rows: rows),
    userId: "u1", store: store, clock: clock, timeZone: saigon, makeId: { mint.next() },
    onRest: onRest, onEnqueued: onEnqueued)
  await c.load()
  return c
}

@MainActor
struct WorkoutSessionControllerTests {
  // MARK: đọc / khôi phục

  @Test func freshDayIsIdle() async {
    let c = await controller(InMemoryWorkoutStore())
    #expect(c.phase == .idle)
    #expect(!c.canFinish)
  }

  /// Sửa set vừa tập (22/12): vẫn là set đã xong, không đụng giờ nghỉ, set kế theo số đúng.
  @Test func correctingATickedSetKeepsItAndMovesTheNextSet() async {
    let rests = Mutex(0)
    let store = InMemoryWorkoutStore()
    let c = await controller(store, onRest: { _, _ in rests.withLock { $0 += 1 } })
    await c.setWeightText("600", for: "b1")
    await c.setRepsText("8", for: "b1")
    await c.toggle("b1")
    #expect(c.progress.weightText["b2"] == "600", "số gõ nhầm đã mang sang set kế")
    let before = rests.withLock { $0 }

    #expect(await c.correctSet("b1", weightText: "60", repsText: "7", rpe: 9))
    #expect(c.progress.done["b1"] == true)
    #expect(rests.withLock { $0 } == before, "giờ nghỉ không bị huỷ hay mở lại")
    #expect(c.performed(bench1).weightKg == 60)
    #expect(c.performed(bench1).reps == 7)
    #expect(c.progress.rpe["b1"] == 9)
    #expect(c.progress.weightText["b2"] == "60", "set kế theo số đã sửa")
    #expect(c.progress.repsText["b2"] == "7")

    let reopened = await controller(store)
    #expect(reopened.progress.done["b1"] == true)
    #expect(reopened.performed(bench1).weightKg == 60)
  }

  @Test func correctingAMistypedWeightTakesTheFalseRecordBack() async {
    let bests = PersonalRecords.bests(from: [
      RecordSet(exerciseName: "Bench Press", weightKg: 100, reps: 8, warmup: false, durationSec: nil)
    ])
    let c = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: InMemoryWorkoutStore(), clock: clock, timeZone: saigon, bests: { bests })
    await c.load()
    await c.setWeightText("600", for: "b1")
    await c.toggle("b1")
    #expect(c.liveRecord != nil)
    await c.correctSet("b1", weightText: "60")
    #expect(c.liveRecord == nil)
    await c.correctSet("b1", weightText: "105")
    #expect(c.liveRecord?.value == 105)
  }

  @Test func correctingLeavesNumbersTheUserTypedOnTheNextSet() async {
    let c = await controller(InMemoryWorkoutStore())
    await c.setWeightText("60", for: "b1")
    await c.toggle("b1")
    await c.setWeightText("65", for: "b2")
    #expect(await c.correctSet("b1", weightText: "62.5"))
    #expect(c.progress.weightText["b2"] == "65")
    #expect(!(await c.correctSet("b2", weightText: "1")), "set chưa xong thì sửa ở thẻ set")
  }

  @Test func adoptedRemotePlannedRpeStaysPlannedAcrossAppendAndReload() async throws {
    let remote = JSONValue.object([
      "id": .string("remote-planned"),
      "date_time": .string("2026-10-05T07:00:00.000Z"),
      "session_rpe": .number(8),
      "session_rpe_source": .string("planned"),
      "sets": .array([.object([
        "exerciseName": .string("Bench Press"), "weight": .number(60), "reps": .number(8),
        "rpe": .number(8), "rpe_actual": .bool(false)
      ])])
    ])
    let store = InMemoryWorkoutStore()
    let first = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon,
      loggedElsewhere: true, remoteSessions: [remote])
    await first.load()
    #expect(first.progress.rpe["b1"] == nil, "planned RPE must not enter the user override map")
    #expect(first.progress.remotePlannedRpe["b1"] == 8)
    let adopted = WorkoutDay.sessionSets([bench1], first.progress)
    #expect(adopted.first?.rpe == 8, "keep the exact RPE stored on the remote session")
    #expect(adopted.first?.rpeIsActual == false)

    let reopened = await controller(store, rows: [bench1, bench2])
    #expect(reopened.progress.rpe["b1"] == nil)
    #expect(reopened.progress.remotePlannedRpe["b1"] == 8)
    await reopened.setRepsText("8", for: "b2")
    #expect(await reopened.toggle("b2"))
    _ = try await reopened.append()
    let revised = try #require(await store.outbox.last)
    #expect(revised.payload["session_rpe_source"] == .string("planned"))
    guard case .array(let sets)? = revised.payload["sets"] else {
      Issue.record("revised sets missing")
      return
    }
    #expect(sets.first?["rpe"] == .number(8))
    #expect(sets.first?["rpe_actual"] == .bool(false))
  }

  @Test func adoptedRemoteActualSetRpeRemainsActualAcrossRevision() async throws {
    let remote = JSONValue.object([
      "id": .string("remote-actual"),
      "date_time": .string("2026-10-05T07:00:00.000Z"),
      "session_rpe": .number(9),
      "session_rpe_source": .string("actual"),
      "sets": .array([.object([
        "exerciseName": .string("Bench Press"), "weight": .number(60), "reps": .number(8),
        "rpe": .number(9), "rpe_actual": .bool(true)
      ])])
    ])
    let store = InMemoryWorkoutStore()
    let first = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon,
      loggedElsewhere: true, remoteSessions: [remote])
    await first.load()
    #expect(first.progress.rpe["b1"] == 9)
    #expect(first.progress.remotePlannedRpe["b1"] == nil)
    #expect(first.progress.remoteUnknownRpe["b1"] == nil)
    let reopened = await controller(store, rows: [bench1, bench2])
    await reopened.setRepsText("8", for: "b2")
    #expect(await reopened.toggle("b2"))
    _ = try await reopened.append()
    let revised = try #require(await store.outbox.last)
    #expect(revised.payload["session_rpe_source"] == .string("actual"))
    guard case .array(let sets)? = revised.payload["sets"] else {
      Issue.record("revised sets missing")
      return
    }
    #expect(sets.first?["rpe_actual"] == .bool(true))
  }

  @Test func adoptedLegacySetRpeRemainsUnknownAcrossRevision() async throws {
    let remote = JSONValue.object([
      "id": .string("remote-legacy"),
      "date_time": .string("2026-10-05T07:00:00.000Z"),
      "session_rpe": .number(8),
      "sets": .array([.object([
        "exerciseName": .string("Bench Press"), "weight": .number(60), "reps": .number(8),
        "rpe": .number(8)
      ])])
    ])
    let store = InMemoryWorkoutStore()
    let first = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon,
      loggedElsewhere: true, remoteSessions: [remote])
    await first.load()
    #expect(first.progress.rpe["b1"] == nil)
    #expect(first.progress.remotePlannedRpe["b1"] == nil)
    #expect(first.progress.remoteUnknownRpe["b1"] == 8)
    let reopened = await controller(store, rows: [bench1, bench2])
    await reopened.setRepsText("8", for: "b2")
    #expect(await reopened.toggle("b2"))
    _ = try await reopened.append()
    let revised = try #require(await store.outbox.last)
    #expect(revised.payload["session_rpe_source"] == .null)
    guard case .array(let sets)? = revised.payload["sets"] else {
      Issue.record("revised sets missing")
      return
    }
    #expect(sets.first?["rpe"] == .number(8))
    #expect(sets.first?["rpe_actual"] == nil)
  }

  @Test func adoptedSelfReportedSessionRpeSurvivesRevisionAndReload() async throws {
    let remote = JSONValue.object([
      "id": .string("remote-self-reported"),
      "date_time": .string("2026-10-05T07:00:00.000Z"),
      "session_rpe": .number(9),
      "session_rpe_source": .string("self_reported"),
      "sets": .array([.object([
        "exerciseName": .string("Bench Press"), "weight": .number(60), "reps": .number(8),
        "rpe": .number(7), "rpe_actual": .bool(false)
      ])])
    ])
    let store = InMemoryWorkoutStore()
    let first = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon,
      loggedElsewhere: true, remoteSessions: [remote])
    await first.load()
    #expect(first.progress.rpe["b1"] == nil)
    let reopened = await controller(store, rows: [bench1, bench2])
    await reopened.setRepsText("8", for: "b2")
    #expect(await reopened.toggle("b2"))
    _ = try await reopened.append()
    let revised = try #require(await store.outbox.last)
    #expect(revised.payload["session_rpe"] == .number(9))
    #expect(revised.payload["session_rpe_source"] == .string("self_reported"))
  }

  /// Kill app giữa buổi: controller mới trên cùng store mở lại đúng chỗ.
  @Test func restoresAfterKill() async {
    let store = InMemoryWorkoutStore()
    do {
      let c = await controller(store)
      await c.toggle("b1")
      await c.setWeightText("62.5", for: "b1")
      await c.setRepsText("45s", for: "p1")
      await c.setRpe(9, for: "b1")
    }
    let c = await controller(store)
    #expect(c.phase == .active)
    #expect(c.progress.done["b1"] == true)
    #expect(c.performed(bench1).weightKg == 62.5)
    #expect(c.performed(plank).durationSec == 45)
    #expect(c.progress.rpe["b1"] == 9)
    #expect(c.canFinish)
  }

  // MARK: ghi

  /// RN BUG FOUND (bản native trước đây, cùng lỗi `log-workout`): ô tạ lưu
  /// nguyên chữ, máy tiếng Việt gõ `71,5` → `Double` nil → 0 kg im lặng. RN lọc
  /// bằng `decText` lúc gõ (`day-plan.tsx:1979`); setter giờ lọc như vậy.
  @Test func decimalCommaWeightIsKept() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    #expect(await c.setWeightText("71,5", for: "b1"))
    #expect(c.progress.weightText["b1"] == "71.5")
    #expect(c.performed(bench1).weightKg == 71.5)
    #expect(await store.days[c.key]?.progress.weightText["b1"] == "71.5")
  }

  /// Kiệt 27/10: tích set 1 thì set 2 cùng bài mang tạ và reps vừa làm, và
  /// điều ấy bền (mở lại app vẫn thấy) — set 2 chỉ còn một chạm.
  @Test func tickCarriesWeightAndRepsToTheNextSet() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.setWeightText("62,5", for: "b1")
    await c.setRepsText("6", for: "b1")
    #expect(await c.toggle("b1"))
    #expect(c.performed(bench2) == PerformedSet(weightKg: 62.5, reps: 6, durationSec: nil))
    #expect(await store.days[c.key]?.progress.weightText["b2"] == "62.5")
    #expect(c.progress.weightText["p1"] == nil, "bài khác không nhận")
  }

  /// Hàm trả về thì thay đổi đã nằm trong store — không phải "sẽ ghi".
  @Test func editIsDurableWhenItReturns() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    #expect(await c.toggle("b1"))
    let saved = await store.days[c.key]
    #expect(saved?.progress.done["b1"] == true)
    #expect(saved?.loggedSessionId == nil)
    #expect(await store.savedFor == ["u1"], "ghi cho đúng người của controller (#454)")
  }

  /// Hàng không tên không tick được (`rowReady`); bỏ tick thì luôn được.
  @Test func cannotTickARowThatIsNotReady() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, rows: [blank, bench1])
    #expect(await c.toggle("x1") == false)
    #expect(c.progress.done["x1"] == nil)
    #expect(await store.writes == 0)
  }

  /// #523 P2 (ô nhập cũ): `canEdit` nói ĐÚNG điều `setWeightText` sẽ làm —
  /// View khoá ô theo nó. Chưa tải / hàng lạ / hàng đã nằm trong buổi đã chốt
  /// → khoá; hàng chưa chốt của buổi đã chốt (sẽ nối thêm) → mở.
  @Test func canEditMatchesWhatTheSettersAccept() async throws {
    let store = InMemoryWorkoutStore()
    let fresh = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon)
    #expect(!fresh.canEdit("b1"), "chưa tải xong: khoá")
    #expect(await fresh.setWeightText("62.5", for: "b1") == false)

    let c = await controller(store, rows: [bench1, bench2])
    #expect(c.canEdit("b1"))
    #expect(!c.canEdit("nope"))
    #expect(await c.setWeightText("62.5", for: "b1"))
    #expect(c.progress.weightText["b1"] == "62.5", "ô đọc lại đúng số lẻ từ progress")
    #expect(await c.toggle("b1"))
    _ = try await c.finish()
    #expect(!c.canEdit("b1"), "đã nằm trong buổi đã chốt")
    #expect(await c.setWeightText("70", for: "b1") == false)
    #expect(c.canEdit("b2"), "hàng chưa chốt vẫn sửa được để nối thêm")
    #expect(await c.setWeightText("65", for: "b2"))
  }

  @Test func unknownRowIsRefused() async {
    let c = await controller(InMemoryWorkoutStore())
    #expect(await c.toggle("nope") == false)
    #expect(await c.setRpe(8, for: "nope") == false)
  }

  /// Tick có nghỉ → bắt đầu nghỉ, kèm set KẾ TIẾP (RT-12); bỏ tick → huỷ.
  @Test func tickDrivesRest() async {
    var events: [(RestEvent, String?)] = []
    let c = await controller(InMemoryWorkoutStore(), onRest: { events.append(($0, $1?.key)) })
    await c.toggle("b1")
    await c.toggle("b1")
    await c.setRepsText("45s", for: "p1")
    await c.toggle("p1")
    #expect(events.map(\.0) == [.start(seconds: 90), .cancel, .cancel])
    #expect(events.map(\.1) == ["b2", "b2", nil])
  }

  /// Ending the workout ends its rest: no bell for a set that will never come (22/12).
  @Test func finishingStopsTheRest() async throws {
    var events: [RestEvent] = []
    let c = await controller(InMemoryWorkoutStore(), onRest: { event, _ in events.append(event) })
    await c.toggle("b1")
    _ = try await c.finish()
    #expect(events == [.start(seconds: 90), .cancel])
  }

  @Test func perSetRpeRequiresACompletedSet() async {
    let c = await controller(InMemoryWorkoutStore())
    #expect(await c.setRpe(8, for: "b1") == false)
    #expect(c.progress.rpe["b1"] == nil)
    #expect(await c.toggle("b1"))
    #expect(await c.setRpe(8, for: "b1"))
    #expect(c.progress.rpe["b1"] == 8)
  }

  @Test func legacyDraftRpeOnAnIncompleteSetIsNotRestoredAsActual() async {
    var progress = DayProgress()
    progress.rpe["b1"] = 9
    let key = DayProgressStore.key(date: today, templateId: "tpl-push")
    let store = InMemoryWorkoutStore(days: [key: DayState(progress: progress)])
    let c = await controller(store, rows: [bench1])
    #expect(c.progress.rpe["b1"] == nil)
  }

  @Test func legacyCompletedDraftRpeIsRetainedAsUnknownNotActual() async {
    var progress = DayProgress()
    progress.done["b1"] = true
    progress.rpe["b1"] = 9
    let key = DayProgressStore.key(date: today, templateId: "tpl-push")
    let store = InMemoryWorkoutStore(days: [key: DayState(progress: progress)])
    let c = await controller(store, rows: [bench1])
    #expect(c.progress.rpe["b1"] == nil)
    #expect(c.progress.remoteUnknownRpe["b1"] == 9)
    let set = WorkoutDay.sessionSets([bench1], c.progress).first
    #expect(set?.rpe == 9)
    #expect(set?.rpeIsActual == false)
    #expect(set?.rpeIsKnown == false)
  }

  @Test func restIsClampedAndRpeValidated() async {
    let c = await controller(InMemoryWorkoutStore())
    await c.setRest(900, for: "b1")
    #expect(c.progress.rest["b1"] == 600)
    #expect(await c.setRpe(0, for: "b1") == false)
    #expect(await c.setRpe(11, for: "b1") == false)
    #expect(c.progress.rpe["b1"] == nil)
  }

  /// Ghi máy hỏng: màn nói thật (`unsaved`), lần ghi sau thành thì hết.
  @Test func failedLocalWriteIsReportedThenHealed() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await store.failNext()
    #expect(await c.toggle("b1") == false)
    #expect(c.unsaved != nil)
    #expect(await c.toggle("b2"))
    #expect(c.unsaved == nil)
    // Bản chụp sau chứa cả thay đổi mà lần hỏng đã không ghi được.
    #expect(await store.days[c.key]?.progress.done == ["b1": true, "b2": true])
  }

  /// Bấm nhanh hai lần trong khi lần ghi đầu còn treo: hai bản chụp hạ cánh
  /// đúng thứ tự, bản sau không bị bản trước đè.
  @Test func writesLandInOrder() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await store.hold()
    let first = Task { await c.toggle("b1") }
    while await store.parked < 1 { await Task.yield() }
    let second = Task { await c.toggle("b2") }
    for _ in 0..<50 { await Task.yield() }
    #expect(await store.parked == 1, "lần ghi thứ hai phải đợi lần đầu, không chen vào store")
    await store.release()
    #expect(await first.value)
    #expect(await second.value)
    #expect(await store.days[c.key]?.progress.done == ["b1": true, "b2": true])
  }

  // MARK: chốt buổi

  @Test func finishWritesOneOutboxEntryAndLocksTheDay() async throws {
    let store = InMemoryWorkoutStore()
    var enqueued: [String] = []
    let c = await controller(store, onEnqueued: { enqueued.append($0.id) })
    await c.toggle("b1")
    await c.toggle("b2")
    await c.setRepsText("45s", for: "p1")
    await c.toggle("p1")
    let s = try await c.finish()

    let outbox = await store.outbox
    #expect(outbox.count == 1)
    let e = try #require(outbox.first)
    #expect(e.id == s.sessionId)
    #expect(e.kind == "workout")
    #expect(e.userId == "u1")
    #expect(e.payload["id"] == .string(s.sessionId), "id hàng outbox = id hàng server: upsert ignoreDuplicates")
    #expect(e.payload["template_id"] == .string("tpl-push"))
    #expect(e.payload["volume_load"] == .number(960))
    #expect(e.payload["date_time"] == .string("2026-10-05T07:00:00.000Z"), "hôm nay → đúng lúc này")
    #expect(enqueued == [s.sessionId])

    #expect(c.phase == .finished(sessionId: s.sessionId))
    #expect(!c.canFinish)
    let day = await store.days[c.key]
    #expect(day?.loggedSessionId == s.sessionId)
    #expect(day?.progress.done["b1"] == true, "điểm quay lại giữ lại làm read model của ngày")
  }

  /// Số liệu cho màn Tổng kết (C): khớp với hàng đã gửi.
  @Test func summaryCountsWhatWasDone() async throws {
    let c = await controller(InMemoryWorkoutStore())
    await c.toggle("b1")
    await c.toggle("b2")
    await c.setRepsText("45s", for: "p1")
    await c.toggle("p1")
    await c.setRpe(9, for: "b2")
    let s = try await c.finish()
    #expect(s.completedSets == 3)
    #expect(s.holdSets == 1)
    #expect(s.warmupSets == 0)
    #expect(s.exerciseCount == 2)
    #expect(s.volumeKg == 960)
    #expect(s.sessionRpe == 9)
    #expect(s.templateName == "Push A")
    #expect(!s.prDetected)
  }

  /// Đổi một set thành khởi động trong buổi (18/10): ghi lại có cờ, khối
  /// lượng và số set làm việc bỏ nó; điểm quay lại giữ lựa chọn ấy.
  @Test func warmupToggleReachesTheSavedSession() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    #expect(await c.toggleWarmup("b1"))
    #expect(c.isWarmup("b1") && !c.isWarmup("b2"))
    await c.toggle("b1")
    await c.toggle("b2")
    let s = try await c.finish()
    #expect(s.warmupSets == 1)
    #expect(s.completedSets == 1)
    #expect(s.volumeKg == 480, "chỉ set làm việc 60 × 8")
    #expect(await store.days[c.key]?.progress.warmup["b1"] == true)
    #expect(!(await c.toggleWarmup("b2")), "buổi đã chốt: không đổi được")
  }

  /// Kéo thả thứ tự bài trong buổi (19/10): hàng và "set kế tiếp" theo thứ tự
  /// mới, giữ qua lần mở lại; buổi đã chốt thì không đổi.
  @Test func reorderingExercisesMovesTheNextSet() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    #expect(await c.reorderExercises(["Plank", "ex-bench"]))
    #expect(c.rows.map(\.key) == ["p1", "b1", "b2"])
    #expect(WorkoutFocus.next(c.rows, c.progress)?.key == "p1")
    let again = await controller(store)
    #expect(again.rows.map(\.key) == ["p1", "b1", "b2"], "giữ qua lần mở lại")
    await c.toggle("b1")
    _ = try await c.finish()
    #expect(!c.canReorder)
    #expect(!(await c.reorderExercises(["ex-bench", "Plank"])))
  }

  @Test func nothingDoneCannotFinish() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await #expect(throws: WorkoutSessionController.FinishRefusal.nothingDone) { try await c.finish() }
    #expect(await store.outbox.isEmpty)
  }

  /// Ngày mai: tick được, chốt thì không (baseline `future`).
  @Test func futureDayTicksButDoesNotFinish() async {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, date: today.adding(days: 1))
    #expect(await c.toggle("b1"))
    #expect(!c.canFinish)
    await #expect(throws: WorkoutSessionController.FinishRefusal.futureDay) { try await c.finish() }
    #expect(await store.outbox.isEmpty)
  }

  /// Chốt bù hôm qua: đóng dấu 12:00 trưa giờ địa phương của hôm qua.
  @Test func pastDayIsStampedAtLocalNoon() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, date: today.adding(days: -1))
    await c.toggle("b1")
    _ = try await c.finish()
    #expect(await store.outbox.first?.payload["date_time"] == .string("2026-10-04T05:00:00.000Z"))
  }

  /// Bấm Chốt hai lần thật nhanh: một buổi, lần thứ hai bị từ chối.
  @Test func doubleTapFinishesOnce() async throws {
    let store = InMemoryWorkoutStore()
    let mint = IdMint()
    let c = await controller(store, mint: mint)
    await c.toggle("b1")
    await store.hold()
    let first = Task { try await c.finish() }
    while await store.parked < 1 { await Task.yield() }
    // Lần thứ hai chạy ở task riêng: nếu luật chặn hỏng, nó kẹt ở cổng cùng
    // lần đầu — test phải ĐỎ, không được treo.
    let second = Task { () -> WorkoutSessionController.FinishRefusal? in
      do throws(WorkoutSessionController.FinishRefusal) { _ = try await c.finish(); return nil } catch { return error }
    }
    for _ in 0..<50 { await Task.yield() }
    #expect(await c.toggle("b2") == false, "đang chốt thì không sửa — bản ghi đã chụp")
    await store.release()
    _ = try await first.value
    #expect(await second.value == .inProgress)
    #expect(await store.outbox.count == 1)
    #expect(mint.minted == 1)
  }

  /// Chốt xong rồi gọi lại: trả lại đúng tổng kết, không ghi gì thêm.
  @Test func repeatedFinishReturnsTheSameSummary() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let a = try await c.finish()
    let writes = await store.writes
    let b = try await c.finish()
    #expect(a == b)
    #expect(await store.writes == writes)
    #expect(await store.outbox.count == 1)
  }

  /// Giao dịch hỏng: không có gì được ghi, ngày chưa chốt, bấm lại dùng
  /// ĐÚNG id cũ — nên dù lần hỏng thật ra đã chèn, lần sau cũng không thành hai.
  @Test func failedFinishRetriesWithTheSameId() async throws {
    let store = InMemoryWorkoutStore()
    let mint = IdMint()
    let c = await controller(store, mint: mint)
    await c.toggle("b1")
    await store.failNext()
    await #expect(throws: WorkoutSessionController.FinishRefusal.self) { try await c.finish() }
    #expect(await store.outbox.isEmpty)
    #expect(await store.days[c.key]?.loggedSessionId == nil)
    #expect(c.phase == .active)
    #expect(c.canFinish)
    let s = try await c.finish()
    #expect(s.sessionId == "sess-1")
    #expect(mint.minted == 1)
    #expect(await store.outbox.map(\.id) == ["sess-1"])
  }

  /// Store đã có hàng với id ấy (lần trước chèn rồi mới báo lỗi): INSERT OR
  /// IGNORE — vẫn một hàng.
  @Test func commitIsIdempotentById() async throws {
    let store = InMemoryWorkoutStore()
    let e = OutboxEntry(id: "s", userId: "u1", kind: "workout", payload: .null, createdAt: EpochMillis(0))
    #expect(try await store.commitFinish("k", DayState(loggedSessionId: "s"), e))
    #expect(try await store.commitFinish("k", DayState(loggedSessionId: "s"), e) == false)
    #expect(await store.outbox.count == 1)
  }

  /// Kill app sau khi chốt, mở lại OFFLINE: ngày vẫn đã chốt, không chốt lại
  /// được, không sửa được — luật chặn ghi trùng không cần server.
  @Test func finishedDaySurvivesKill() async throws {
    let store = InMemoryWorkoutStore()
    let id: String
    do {
      let c = await controller(store)
      await c.toggle("b1")
      id = try await c.finish().sessionId
    }
    let c = await controller(store)
    #expect(c.phase == .finished(sessionId: id))
    #expect(!c.canFinish)
    #expect(await c.toggle("b1") == false, "hàng đã nằm trong buổi bị khoá")
    #expect(await c.setWeightText("999", for: "b1") == false)
    await #expect(throws: WorkoutSessionController.FinishRefusal.alreadyLogged(sessionId: id)) { try await c.finish() }
    #expect(await store.outbox.count == 1)
  }

  /// Kill app NGAY sau giao dịch chốt (trước khi controller kịp cập nhật gì):
  /// giao dịch là một khối, nên mở lại thấy đủ cả hai — có buổi trong outbox
  /// VÀ ngày đã chốt — không bao giờ một mà thiếu hai.
  @Test func killRightAfterCommitIsConsistent() async throws {
    let store = InMemoryWorkoutStore()
    let c1 = await controller(store)
    await c1.toggle("b1")
    _ = try await c1.finish()
    let c2 = await controller(store)
    let ids = await store.outbox.map(\.id)
    #expect(ids.count == 1)
    #expect(c2.loggedSessionId == ids.first)
  }

  /// Hai controller cùng mở một ngày (hai màn / khôi phục chồng): mỗi cái
  /// sinh một id, nên idempotent theo id không cứu được. Khoá ở tầng lưu thì
  /// cứu: một buổi, cái thứ hai chuyển sang "đã chốt" chứ không báo lỗi đĩa.
  @Test func twoControllersOnOneDayFinishOnce() async throws {
    let store = InMemoryWorkoutStore()
    let a = await controller(store, mint: IdMint("a"))
    let b = await controller(store, mint: IdMint("b"))
    await a.toggle("b1")
    await b.toggle("b2")
    let s = try await a.finish()
    await #expect(throws: WorkoutSessionController.FinishRefusal.alreadyLogged(sessionId: s.sessionId)) {
      try await b.finish()
    }
    #expect(await store.outbox.count == 1)
    #expect(b.phase == .finished(sessionId: s.sessionId))
    #expect(b.unsaved == nil)
  }

  /// Bản chụp của controller cũ không được "mở khoá" ngày đã chốt — không thì
  /// nút Chốt sáng lại và lần bấm sau là buổi thứ hai.
  @Test func staleControllerCannotUnlockALoggedDay() async throws {
    let store = InMemoryWorkoutStore()
    let stale = await controller(store, mint: IdMint("stale"))
    let a = await controller(store, mint: IdMint("a"))
    await a.toggle("b1")
    let s = try await a.finish()
    #expect(await stale.toggle("b2") == false)
    #expect(await store.days[a.key]?.loggedSessionId == s.sessionId)
    #expect(stale.phase == .finished(sessionId: s.sessionId))
    #expect(stale.unsaved == nil)
  }
}

/// Buổi không có template thật: `template_id` gửi đi là null — không bịa id,
/// vì đó là khoá ngoại và id bịa là lỗi vĩnh viễn.
@MainActor
struct AdHocPlanTests {
  @Test func noTemplateSendsNullTemplateId() async throws {
    let store = InMemoryWorkoutStore()
    let c = WorkoutSessionController(
      plan: .init(date: today, templateId: nil, templateName: "Lab", rows: [bench1]),
      userId: "u1", store: store, clock: clock, timeZone: saigon, makeId: { "s" })
    await c.load()
    await c.toggle("b1")
    _ = try await c.finish()
    #expect(c.key == "routine-day:2026-10-05:adhoc")
    #expect(await store.outbox.first?.payload["template_id"] == .null)
  }
}

struct WorkoutSummaryTests {
  /// Khởi động không vào volume, không vào số set; set giữ có tính.
  @Test func warmupsAreExcluded() throws {
    let r = try #require(WorkoutSessionRecord(
      id: "s", userId: "u", dateTime: EpochMillis(0), templateId: nil, templateName: "W",
      sets: [
        SessionSet(exerciseId: "sq", exerciseName: "Squat", weightKg: 60, reps: 5, rpe: 5, warmup: true),
        SessionSet(exerciseId: "sq", exerciseName: "Squat", weightKg: 100, reps: 5, rpe: 8),
        SessionSet(exerciseId: "", exerciseName: "Plank", weightKg: 0, reps: 0, rpe: 6, durationSec: 60),
        SessionSet(exerciseId: "", exerciseName: "Dips", weightKg: 0, reps: 10, rpe: 7),
      ]))
    let s = WorkoutSummary(r)
    #expect(s.completedSets == 3)
    #expect(s.warmupSets == 1)
    #expect(s.holdSets == 1)
    #expect(s.exerciseCount == 3, "bài không id phân biệt theo tên")
    #expect(s.volumeKg == 500)
  }
}

struct LocalDateInstantTests {
  /// 23:30 UTC ngày 4 là 06:30 ngày 5 ở Sài Gòn, vẫn ngày 4 ở New York.
  @Test func calendarDayDependsOnZone() {
    let t = EpochMillis(Date(timeIntervalSince1970: 1_791_156_600)) // 2026-10-04T23:30:00Z
    #expect(LocalDate(t, in: saigon).description == "2026-10-05")
    #expect(LocalDate(t, in: TimeZone(identifier: "America/New_York")!).description == "2026-10-04")
    #expect(LocalDate(t, in: TimeZone(identifier: "UTC")!).description == "2026-10-04")
  }

  @Test func beforeEpoch() {
    #expect(LocalDate(EpochMillis(-1), in: TimeZone(identifier: "UTC")!).description == "1969-12-31")
  }
}

/// Nối thêm set vào buổi đã chốt (#296).
@MainActor
struct AppendToSessionTests {
  /// Chốt b1 → tick b2 → nối: MỘT buổi (cùng id), hàng outbox thứ hai là bản
  /// ghi lại TOÀN BỘ hàng, cùng dấu thời gian; volume/số set tính từ đủ set.
  @Test func appendRewritesTheWholeSession() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    #expect(!c.canAppend)
    #expect(await c.toggle("b2"), "hàng chưa có trong buổi tick được")
    #expect(c.pendingRows.map(\.key) == ["b2"])
    #expect(c.canAppend)
    let s = try await c.append()
    #expect(s.sessionId == first.sessionId)
    #expect(s.completedSets == 2)
    #expect(s.volumeKg == 960)
    let outbox = await store.outbox
    #expect(outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1"])
    #expect(outbox[1].kind == "workout-revision")
    #expect(outbox[1].payload["id"] == .string(first.sessionId))
    #expect(outbox[1].payload["date_time"] == outbox[0].payload["date_time"], "giữ dấu thời gian của buổi")
    #expect(outbox[1].payload["volume_load"] == .number(960))
    #expect(c.pendingRows.isEmpty && !c.canAppend)
  }

  /// Kill sau khi nối: mở lại, mọi hàng đã nằm trong buổi, không còn gì để nối.
  @Test func appendSurvivesKill() async throws {
    let store = InMemoryWorkoutStore()
    do {
      let c = await controller(store)
      await c.toggle("b1")
      _ = try await c.finish()
      await c.toggle("b2")
      _ = try await c.append()
    }
    let c = await controller(store)
    #expect(c.loggedKeys == ["b1", "b2"])
    #expect(c.pendingRows.isEmpty)
    #expect(await c.toggle("b2") == false)
  }

  /// Nối hỏng ghi đĩa: không có gì được ghi; bấm lại dùng ĐÚNG id hàng outbox
  /// (xác định theo số hàng) — không bao giờ hai bản ghi lại cho cùng tập hàng.
  @Test func failedAppendRetriesIdempotently() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    await c.toggle("b2")
    await store.failNext()
    await #expect(throws: WorkoutSessionController.FinishRefusal.self) { try await c.append() }
    #expect(await store.outbox.count == 1)
    _ = try await c.append()
    #expect(await store.outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1"])
    await #expect(throws: WorkoutSessionController.FinishRefusal.nothingToAppend) { try await c.append() }
  }

  /// `pendingReady`: MỌI hàng mới phải đủ (có tên + reps/thời gian giữ).
  @Test func pendingMustAllBeReady() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    _ = try await c.finish()
    await c.setRepsText("45s", for: "p1")
    await c.toggle("p1")
    await c.setRepsText("", for: "p1")
    #expect(!c.canAppend)
    await #expect(throws: WorkoutSessionController.FinishRefusal.nothingToAppend) { try await c.append() }
  }

  /// #334: đọc ngày từ máy hỏng (SQLite bận, tệp đang khoá) KHÔNG phải "chưa
  /// có gì". Bản trước coi là ngày rỗng, và tick đầu tiên ghi đè các set đã lưu.
  @Test func failedLoadNeverClobbersSavedProgress() async {
    var p = DayProgress()
    p.done = ["b1": true]
    let key = DayProgressStore.key(date: today, templateId: "tpl-push")
    let store = InMemoryWorkoutStore(days: [key: DayState(progress: p)])
    await store.failNextLoad()
    let c = await controller(store)
    #expect(c.loadFailed)
    #expect(c.phase == .loading)
    #expect(await c.toggle("b2") == false, "không sửa khi chưa đọc được")
    await #expect(throws: WorkoutSessionController.FinishRefusal.loading) { try await c.finish() }
    #expect(await store.days[key]?.progress.done == ["b1": true], "điểm quay lại còn nguyên")
    #expect(await store.writes == 0)

    await c.load()
    #expect(!c.loadFailed)
    #expect(c.progress.done == ["b1": true])
    #expect(await c.toggle("b2"))
  }

  /// Blob trước #296 (không có `loggedKeys`): mọi hàng đã tick lúc ấy là hàng của buổi.
  @Test func legacyBlobTreatsTickedRowsAsLogged() async {
    var p = DayProgress()
    p.done = ["b1": true]
    let key = DayProgressStore.key(date: today, templateId: "tpl-push")
    let store = InMemoryWorkoutStore(days: [key: DayState(progress: p, loggedSessionId: "old")])
    let c = await controller(store)
    #expect(c.loggedKeys == ["b1"])
    #expect(await c.toggle("b1") == false)
    #expect(await c.toggle("b2"))
    #expect(c.canAppend)
  }
}


/// #398: bỏ tick set đã nằm trong buổi đã chốt → gỡ set khỏi buổi, hoàn tác 8 s
/// (`useRemoveSetFromSession` / `useRestoreSession`, `day-plan.tsx:1173-1247`).
@MainActor
struct RemoveLoggedSetTests {
  private func sets(_ e: OutboxEntry) -> Int? {
    if case .array(let a)? = e.payload["sets"] { return a.count }
    return nil
  }

  /// Gỡ ĐÚNG set của hàng bị bỏ tick; cả hàng được ghi lại (cùng id buổi, cùng
  /// dấu thời gian); volume tính lại; `session_rpe` KHÔNG giảm (RS-4a) dù set
  /// bị gỡ là set nặng nhất.
  @Test func removesThatRowsSetAndKeepsSessionRpe() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    await c.setRpe(9, for: "b1")
    await c.toggle("b2")
    let first = try await c.finish()
    #expect(c.canRemove("b1"))
    let removal = try await c.removeLoggedSet("b1")
    #expect(!removal.deletedSession)
    #expect(c.loggedKeys == ["b2"])
    #expect(c.progress.done["b1"] == false)
    let outbox = await store.outbox
    #expect(outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1"])
    #expect(outbox[1].kind == WorkoutSessionRecord.revisionKind)
    #expect(sets(outbox[1]) == 1)
    #expect(outbox[0].payload["session_rpe_source"] == .string("actual"))
    #expect(outbox[1].payload["session_rpe_source"] == .string("actual"))
    #expect(outbox[1].payload["session_rpe"] == .number(9), "gỡ set không đổi cảm nhận của buổi")
    #expect(outbox[1].payload["volume_load"] == .number(480))
    #expect(outbox[1].payload["date_time"] == outbox[0].payload["date_time"])
    // #523 P1: bản ghi lại mang các set ĐÃ ghi trước lần sửa (cả set vừa gỡ),
    // để writer chỉ áp phần thay đổi lên hàng server.
    #expect(outbox[1].base == outbox[0].payload["sets"])
    #expect(c.summary?.completedSets == 1)
  }

  /// Sửa set đã lưu (Kiệt 15/12): ghi lại cả buổi, mảng gốc là số CŨ để
  /// writer chỉ áp phần đổi; mở lại vẫn thấy số mới.
  @Test func editingALoggedSetRewritesTheSessionFromTheOldValues() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    await c.toggle("b2")
    let first = try await c.finish()
    #expect(!c.canEdit("b1"), "ô thường vẫn khoá")
    #expect(try await c.editLoggedSet("b1", weightText: "62,5", repsText: "6", rpe: 9))
    let outbox = await store.outbox
    #expect(outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1"])
    #expect(outbox[1].base == outbox[0].payload["sets"], "gốc là số đã gửi")
    guard case .array(let after)? = outbox[1].payload["sets"] else { Issue.record("no sets"); return }
    #expect(after.first?["weight"] == .number(62.5))
    #expect(after.first?["reps"] == .number(6))
    #expect(c.progress.rpeActual["b1"] == true && c.progress.rpe["b1"] == 9)
    #expect(c.loggedKeys == ["b1", "b2"])
    #expect(try await c.editLoggedSet("b1", weightText: "62.5") == false, "không đổi gì thì không ghi")
    #expect(await store.outbox.count == 2)
    await #expect(throws: WorkoutSessionController.RemoveRefusal.notLogged) {
      try await c.editLoggedSet("p1", repsText: "3")
    }
    let again = await controller(store)
    #expect(again.progress.weightText["b1"] == "62.5")
    #expect(again.performed(bench1).reps == 6)
  }

  /// Chấm cả buổi sau khi chốt (Kiệt duyệt mock 20/12): buổi theo kế hoạch không có RPE tự ghi thì
  /// hỏi; chấm xong hàng buổi ghi lại với nguồn `self_reported`, tải tính được.
  @Test func ratingAFinishedSessionMakesItsEffortCount() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    let source = await store.outbox[0].payload["session_rpe_source"]
    #expect(source != .string("actual") && source != .string("self_reported"), "\(String(describing: source))")
    #expect(c.needsEffortRating)
    #expect(try await c.rateSession(11) == false, "ngoài 1…10 thì bỏ qua")
    #expect(try await c.rateSession(7))
    let outbox = await store.outbox
    #expect(outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1"])
    #expect(outbox[1].payload["session_rpe_source"] == .string("self_reported"))
    #expect(outbox[1].payload["session_rpe"] == .number(7))
    #expect(SessionLoad.load(outbox[1].payload) != nil)
    #expect(!c.needsEffortRating)
  }

  /// Quên một set: thêm set chép tạ / rep set cuối, đã tick; sau khi lưu buổi
  /// thì nối thêm vào đúng bài.
  @Test func forgottenSetCopiesTheLastAndAppends() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.setWeightText("70", for: "b2")
    await c.toggle("b1")
    await c.toggle("b2")
    let first = try await c.finish()
    let key = try #require(await c.addSetCopying(to: "ex-bench"))
    #expect(c.progress.done[key] == true)
    #expect(c.performed(try #require(c.rows.first { $0.key == key })).weightKg == 70)
    #expect(c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-bench" }.count == 3)
    _ = try await c.append()
    let last = try #require(await store.outbox.last)
    #expect(last.id.hasPrefix(first.sessionId))
    #expect(sets(last) == 3)
    #expect(c.loggedKeys.contains(key))
  }

  /// RPE mục tiêu (Kiệt 15/12): chỉ set chưa tập; về kế hoạch thì bỏ khoá;
  /// buổi ghi đúng mục tiêu khi chưa chấm thực tế.
  @Test func targetRpeAppliesToOpenSetsOnly() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    #expect(await c.setTargetRpe(9, for: ["b1", "b2"]) == 1, "set đã tập bỏ qua")
    #expect(c.progress.targetRpe == ["b2": 9])
    #expect(WorkoutDay.targetRpe(bench2, c.progress) == 9)
    #expect(await c.setTargetRpe(8, for: ["b2"]) == 1)
    #expect(c.progress.targetRpe.isEmpty, "bằng kế hoạch thì bỏ khoá")
    #expect(await c.setTargetRpe(11, for: ["b2"]) == 0)
    await c.setTargetRpe(10, for: ["b2"])
    await c.toggle("b2")
    _ = try await c.finish()
    let row = try #require(await store.outbox.first)
    guard case .array(let sets)? = row.payload["sets"] else { Issue.record("no sets"); return }
    #expect(sets.last?["rpe"] == .number(10))
    let again = await controller(store)
    #expect(again.progress.targetRpe == ["b2": 10])
  }

  /// Gỡ set cuối cùng → xoá cả hàng (RS-3a).
  @Test func removingTheLastSetDeletesTheSession() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    let removal = try await c.removeLoggedSet("b1")
    #expect(removal.deletedSession)
    let last = try #require(await store.outbox.last)
    #expect(last.kind == WorkoutSessionRecord.deleteKind)
    // Xoá theo `id`; `date_time` là của chính buổi vừa chốt — để dựng lại
    // đúng ngày `daily_logs` sau khi server nhận (#266).
    let finished = try #require(await store.outbox.first { $0.kind == WorkoutSessionRecord.outboxKind })
    #expect(last.payload == .object(["id": .string(first.sessionId), "date_time": try #require(finished.payload["date_time"])]))
    #expect(c.loggedKeys.isEmpty)
    #expect(c.summary == nil)
  }

  /// 14/10 (chủ dự án): gỡ hết set → buổi không còn trong lịch sử, nên ngày
  /// KHÔNG còn là "đã ghi": tập lại được, "Hoàn thành" dựng lại buổi cùng id
  /// (ngày vẫn khoá vào id ấy), và từ đó lại là đã ghi như thường.
  @Test func emptiedSessionIsNotLoggedAndFinishRebuildsIt() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    _ = try await c.removeLoggedSet("b1")
    #expect(!c.isLogged)
    #expect(c.phase == .idle)
    #expect(c.pendingRows.isEmpty && !c.canAppend)
    #expect(!c.canFinish, "chưa tick gì thì chưa chốt")
    #expect(c.canEdit("b1"))
    await c.toggle("b1")
    await c.toggle("b2")
    #expect(c.phase == .active)
    #expect(c.canFinish)
    let rebuilt = try await c.finish()
    #expect(rebuilt.sessionId == first.sessionId)
    #expect(rebuilt.completedSets == 2)
    #expect(c.isLogged && c.loggedKeys == ["b1", "b2"])
    #expect(c.phase == .finished(sessionId: first.sessionId))
    let last = try #require(await store.outbox.last)
    #expect(last.kind == WorkoutSessionRecord.revisionKind)
    #expect(sets(last) == 2)
    // Bền qua lần mở lại.
    let again = await controller(store)
    #expect(again.isLogged && again.loggedKeys == ["b1", "b2"])
  }

  /// Mở lại ngày có buổi đã bị gỡ hết set: vẫn không phải "đã ghi".
  @Test func emptiedSessionStaysUnloggedAcrossReload() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    _ = try await c.finish()
    _ = try await c.removeLoggedSet("b1")
    let again = await controller(store)
    #expect(!again.isLogged)
    #expect(again.phase == .idle)
  }

  /// Hoàn tác trong cửa sổ: set trở lại buổi, hàng được ghi lại — dựng lại cả
  /// khi đã bị xoá (RS-5a).
  @Test func undoRestoresTheSetEvenAfterDelete() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    let first = try await c.finish()
    let removal = try await c.removeLoggedSet("b1")
    try await c.undo(removal)
    #expect(c.loggedKeys == ["b1"])
    #expect(c.progress.done["b1"] == true)
    let outbox = await store.outbox
    #expect(outbox.map(\.id) == [first.sessionId, "\(first.sessionId)@r1", "\(first.sessionId)@r2"])
    #expect(outbox[2].kind == WorkoutSessionRecord.revisionKind)
    #expect(sets(outbox[2]) == 1)
    #expect(outbox[1].base == outbox[0].payload["sets"], "bản ghi xoá biết set nào là của máy này")
    #expect(outbox[2].base == .array([]), "hoàn tác sau khi xoá: chưa có set nào → writer dựng lại hàng")
    await #expect(throws: WorkoutSessionController.RemoveRefusal.expired) { try await c.undo(removal) }
  }

  /// Quá 8 giây: hoàn tác bị từ chối, không ghi gì.
  @Test func undoExpiresAfterTheWindow() async throws {
    let store = InMemoryWorkoutStore()
    let clock = ManualClock(EpochMillis(1_791_183_600_000))
    let c = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-push", templateName: "Push A", rows: [bench1, bench2]),
      userId: "u1", store: store, clock: clock, timeZone: saigon)
    await c.load()
    await c.toggle("b1")
    await c.toggle("b2")
    _ = try await c.finish()
    let removal = try await c.removeLoggedSet("b2")
    clock.advance(WorkoutSessionController.undoWindowMillis)
    let before = await store.outbox.count
    await #expect(throws: WorkoutSessionController.RemoveRefusal.expired) { try await c.undo(removal) }
    #expect(await store.outbox.count == before)
    #expect(c.loggedKeys == ["b1"])
  }

  /// Chạm đúp: lần gỡ thứ hai trong lúc lần đầu đang ghi bị chặn ở cửa (RS-6a).
  @Test func secondRemovalWhileWritingIsRefused() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    await c.toggle("b2")
    _ = try await c.finish()
    await store.hold()
    async let first = try? c.removeLoggedSet("b1")
    while await store.parked == 0 { await Task.yield() }
    await #expect(throws: WorkoutSessionController.RemoveRefusal.inProgress) { try await c.removeLoggedSet("b2") }
    await store.release()
    #expect(await first != nil)
    #expect(c.loggedKeys == ["b2"])
  }

  /// Gỡ rồi nối lại cùng số set: hai bản ghi lại KHÁC id. Cách đặt id cũ
  /// (`"<buổi>@<số set>"`) cho trùng, và `INSERT OR IGNORE` bỏ bản mới.
  @Test func revisionIdsNeverCollide() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    await c.toggle("b2")
    let first = try await c.finish()
    _ = try await c.removeLoggedSet("b2")
    #expect(await c.toggle("b2"), "set vừa gỡ tick lại được — thành hàng nối thêm")
    _ = try await c.append()
    let ids = await store.outbox.map(\.id)
    #expect(ids == [first.sessionId, "\(first.sessionId)@r1", "\(first.sessionId)@r2"])
    #expect(Set(ids).count == ids.count)
  }

  /// Kill sau khi gỡ: mở lại đúng trạng thái, số đếm bản ghi lại tiếp tục.
  @Test func removalSurvivesReloadAndCounterContinues() async throws {
    let store = InMemoryWorkoutStore()
    let first: WorkoutSummary
    do {
      let c = await controller(store)
      await c.toggle("b1")
      await c.toggle("b2")
      first = try await c.finish()
      _ = try await c.removeLoggedSet("b2")
    }
    let c = await controller(store)
    #expect(c.loggedKeys == ["b1"])
    #expect(c.canRemove("b1") && !c.canRemove("b2"))
    _ = try await c.removeLoggedSet("b1")
    #expect(await store.outbox.last?.id == "\(first.sessionId)@r2")
    #expect(await store.outbox.last?.kind == WorkoutSessionRecord.deleteKind)
  }

  @Test func onlyLoggedRowsOfThisDeviceCanBeRemoved() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await #expect(throws: WorkoutSessionController.RemoveRefusal.notLogged) { try await c.removeLoggedSet("b1") }
    await c.toggle("b1")
    _ = try await c.finish()
    await c.toggle("b2")
    #expect(!c.canRemove("b2"), "hàng chờ nối thêm: bỏ tick thường, không phải gỡ")
    await #expect(throws: WorkoutSessionController.RemoveRefusal.notLogged) { try await c.removeLoggedSet("b2") }

    let elsewhere = WorkoutSessionController(
      plan: .init(date: today, templateId: "tpl-x", templateName: "X", rows: [bench1]),
      userId: "u1", store: InMemoryWorkoutStore(), clock: clock, timeZone: saigon, loggedElsewhere: true)
    await elsewhere.load()
    await #expect(throws: WorkoutSessionController.RemoveRefusal.loggedElsewhere) { try await elsewhere.removeLoggedSet("b1") }
  }

  /// Ghi máy hỏng: không có gì đổi — set vẫn trong buổi, vẫn tick.
  @Test func failedRemovalChangesNothing() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store)
    await c.toggle("b1")
    await c.toggle("b2")
    _ = try await c.finish()
    await store.failNext()
    await #expect(throws: WorkoutSessionController.RemoveRefusal.self) { try await c.removeLoggedSet("b1") }
    #expect(c.loggedKeys == ["b1", "b2"])
    #expect(c.progress.done["b1"] == true)
    #expect(await store.outbox.count == 1)
  }
}

/// #399: bài thêm ngoài kế hoạch (`extra: AdHoc[]`, `day-plan.tsx:486-1000`).
/// Vector AH-* của D-24 (#404).
@MainActor
struct AdHocExerciseTests {
  @Test func rowsFollowTheBaselineShape() {
    let rows = WorkoutPlanning.adHocRows([AdHocExercise(id: "x-1", name: "Curls", sets: 2)])
    #expect(rows.map(\.key) == ["xx-1-0", "xx-1-1"], "AH-5a")
    #expect(rows.map(\.heads) == [true, false], "AH-5c")
    #expect(rows.allSatisfy { $0.weightKg == 0 && $0.reps == 0 }, "AH-5d: ô mở trống")
    #expect(rows.allSatisfy { $0.adHoc == "x-1" && $0.plannedRest == WorkoutPlanning.defaultRest })
    #expect(WorkoutPlanning.adHocRows([AdHocExercise(id: "x-1", name: "Curls", sets: 4000)]).count == 20, "AH-5b")
  }

  @Test func restoreIsLenient() throws {
    let legacy = try JSONDecoder().decode(DayProgress.self, from: Data(#"{"done":{"b1":true}}"#.utf8))
    #expect(legacy.extra.isEmpty, "AH-4a")
    let messy = try JSONDecoder().decode(DayProgress.self, from: Data(#"""
      {"extra":[{"id":"x-1","name":"Curls","sets":2},{"id":"","name":"Broken","sets":1},null,{"name":"no id"},{"id":"x-2","sets":"oops"}]}
      """#.utf8))
    #expect(messy.extra == [AdHocExercise(id: "x-1", name: "Curls", sets: 2), AdHocExercise(id: "x-2", name: "", sets: 1)], "AH-4b; sets hỏng → 1")
    let round = try JSONDecoder().decode(DayProgress.self, from: JSONEncoder().encode(messy))
    #expect(round == messy)
  }

  @Test func addRenameExtendRemove() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, rows: [bench1])
    let id = try #require(await c.addExercise())
    #expect(c.progress.extra == [AdHocExercise(id: id)], "AH-1a")
    #expect(c.rows.map(\.key) == ["b1", "x\(id)-0"])
    #expect(await c.renameExercise(id, to: "Curls"))
    #expect(c.progress.extra.first?.name == "Curls", "AH-1b")
    #expect(await c.addSet(to: id))
    #expect(c.rows.count == 3, "AH-2b")
    for _ in 0..<30 { await c.addSet(to: id) }
    #expect(c.progress.extra.first?.sets == 20, "AH-2a: trần 20")
    await c.setRepsText("12", for: "x\(id)-0")
    await c.toggle("x\(id)-0")
    #expect(await c.removeExercise(id))
    #expect(c.progress.extra.isEmpty, "AH-3a")
    #expect(c.progress.done.isEmpty && c.progress.repsText.isEmpty, "không để lại dấu tích mồ côi")
    #expect(c.phase == .idle)
  }

  /// Thêm bài có tên từ sheet "Thêm bài" (Kiệt 15/12): số set, RPE, nghỉ đi
  /// vào hàng; gõ trùng bài đã có thì gộp set vào bài ấy.
  @Test func namedAddCarriesTargetsAndJoinsExistingExercise() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, rows: [bench1, bench2, plank])
    let key = try #require(await c.addExercise(name: " Curl ", exerciseId: "ex-curl", sets: 3, targetRpe: 9, rest: 120))
    let curl = c.rows.filter { WorkoutFocus.exerciseKey($0) == key }
    #expect(curl.count == 3)
    #expect(curl.allSatisfy { $0.exerciseName == "Curl" && $0.exerciseId == "ex-curl" })
    #expect(curl.allSatisfy { $0.plannedRpe == 9 && $0.plannedRest == 120 })

    // Bench Press đã có trong buổi: thêm 2 set vào nó, không thành bài thứ hai.
    #expect(await c.addExercise(name: "Bench Press", sets: 2, joining: "ex-bench") == "ex-bench")
    let groups = WorkoutFocus.exercises(c.rows, c.progress)
    #expect(groups.count == 3)
    let bench = c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-bench" }
    #expect(bench.count == 4)
    #expect(Array(c.rows.prefix(4)).map(\.exerciseName) == Array(repeating: "Bench Press", count: 4), "set gộp đứng liền bài gốc")
    #expect(bench.last?.plannedRpe == 8 && bench.last?.plannedRest == 90, "theo set cuối của bài gốc")

    // Gộp vào bài thêm: tăng số set của chính nó.
    #expect(await c.addExercise(name: "curls", sets: 2, joining: key) == key)
    #expect(c.rows.filter { WorkoutFocus.exerciseKey($0) == key }.count == 5)
    #expect(c.progress.extra.count == 2)

    // Trần 20 cho cả nhóm.
    _ = await c.addExercise(name: "Bench Press", sets: 50, joining: "ex-bench")
    #expect(c.rows.filter { WorkoutFocus.exerciseKey($0) == "ex-bench" }.count == 20)
    #expect(await c.addExercise(name: "Bench Press", sets: 1, joining: "ex-bench") == nil)
    #expect(await c.addExercise(name: "   ", sets: 1) == nil, "không còn bài trống")

    // Chốt: set gộp ghi dưới đúng tên bài gốc.
    let extra = try #require(c.rows.first { $0.group == "ex-bench" })
    await c.setRepsText("8", for: extra.key)
    await c.toggle(extra.key)
    await c.toggle("b1")
    _ = try await c.finish()
    let row = try #require(await store.outbox.first)
    guard case .array(let sets)? = row.payload["sets"] else { Issue.record("no sets"); return }
    #expect(sets.count == 2)
    #expect(sets.allSatisfy { $0["exerciseName"] == .string("Bench Press") })

    // Mở lại: bài thêm giữ đủ trường.
    let again = await controller(store, rows: [bench1, bench2, plank])
    #expect(again.progress.extra == c.progress.extra)
    #expect(again.rows.map(\.key) == c.rows.map(\.key))
  }

  /// Bài thêm chưa tên / chưa rep thì không tick được (`rowReady`, `:1196`).
  @Test func blankAddedRowCannotBeTicked() async throws {
    let c = await controller(InMemoryWorkoutStore(), rows: [bench1])
    let id = try #require(await c.addExercise())
    let key = "x\(id)-0"
    #expect(await c.toggle(key) == false)
    await c.renameExercise(id, to: "Curls")
    #expect(await c.toggle(key) == false, "có tên mà chưa có rep")
    await c.setRepsText("12", for: key)
    #expect(await c.toggle(key))
  }

  /// Chốt có bài thêm: set của nó vào buổi dưới tên đã gõ; kill rồi mở lại
  /// vẫn còn bài.
  @Test func finishCarriesAddedSetsAndSurvivesKill() async throws {
    let store = InMemoryWorkoutStore()
    let id: String
    do {
      let c = await controller(store, rows: [bench1])
      id = try #require(await c.addExercise())
      await c.renameExercise(id, to: "  Curls ")
      await c.setWeightText("12.5", for: "x\(id)-0")
      await c.setRepsText("10", for: "x\(id)-0")
      await c.toggle("x\(id)-0")
      await c.toggle("b1")
      _ = try await c.finish()
    }
    let row = try #require(await store.outbox.first)
    guard case .array(let sets)? = row.payload["sets"] else { Issue.record("no sets"); return }
    #expect(sets.count == 2)
    #expect(sets.last?["exerciseName"] == .string("Curls"))
    #expect(sets.last?["weight"] == .number(12.5))
    #expect(row.payload["template_id"] == .string("tpl-push"), "bài thêm không biến buổi theo kế hoạch thành buổi tự do")

    let c = await controller(store, rows: [bench1])
    #expect(c.progress.extra.map(\.id) == [id])
    #expect(c.loggedKeys == ["b1", "x\(id)-0"])
  }

  /// Sau khi chốt: thêm hiệp được (thành hàng nối thêm); đổi tên / bỏ bài thì
  /// bị khoá cho tới khi gỡ hết set đã chốt của nó (#398).
  @Test func loggedAddedExerciseIsLockedUntilItsSetsAreRemoved() async throws {
    let store = InMemoryWorkoutStore()
    let c = await controller(store, rows: [bench1])
    let id = try #require(await c.addExercise())
    await c.renameExercise(id, to: "Curls")
    await c.setRepsText("10", for: "x\(id)-0")
    await c.toggle("x\(id)-0")
    await c.toggle("b1")
    _ = try await c.finish()

    #expect(c.adHocLocked(id))
    #expect(await c.renameExercise(id, to: "Hammer curls") == false)
    #expect(await c.removeExercise(id) == false)

    #expect(await c.addSet(to: id))
    await c.setRepsText("8", for: "x\(id)-1")
    #expect(await c.toggle("x\(id)-1"))
    #expect(c.pendingRows.map(\.key) == ["x\(id)-1"])
    let s = try await c.append()
    #expect(s.completedSets == 3)

    _ = try await c.removeLoggedSet("x\(id)-0")
    _ = try await c.removeLoggedSet("x\(id)-1")
    #expect(!c.adHocLocked(id))
    #expect(await c.removeExercise(id))
    #expect(c.rows.map(\.key) == ["b1"])
  }
}
