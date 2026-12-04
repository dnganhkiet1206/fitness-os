@testable import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Planned workout time of each weekday (`routine_days.start_time`, Kiệt 03/12/2026).
/// Giờ tập đặt cho từng thứ trong lịch tuần.
@MainActor
struct RoutineStartTimeTests {
  /// 2026-12-01 là thứ Ba (routineIndex 1).
  static let tue = LocalDate("2026-12-01")!
  static let chest = WorkoutTemplate(id: "t-chest", name: "Chest day", exercises: [
    TemplateExercise(exerciseName: "Bench Press", sets: 3, reps: 8, weightKg: 60)
  ])

  static func snapshot(supported: Bool = true, tueMinute: Int? = nil) -> TemplateSnapshot {
    TemplateSnapshot(
      routine: [
        RoutineDay(dayOfWeek: 1, isRest: false, isDeload: true, templateId: "t-chest", startMinute: tueMinute),
        RoutineDay(dayOfWeek: 5, isRest: true, templateId: nil, startMinute: 600),
      ],
      templates: [chest], startTimeSupported: supported, fetchedAt: EpochMillis(1))
  }

  static func editor(_ snap: TemplateSnapshot) -> (PlanEditor, InMemoryWorkoutStore, () -> TemplateSnapshot) {
    let store = InMemoryWorkoutStore()
    var current = snap
    let editor = PlanEditor(
      userId: "u", store: store, current: { current },
      onEnqueued: { entries in current = current.applying(entries) })
    return (editor, store, { current })
  }

  @Test func setTimeKeepsSessionAndDeload() async throws {
    let (editor, store, current) = Self.editor(Self.snapshot())
    try await editor.setStartTime(day: 1, minute: 6 * 60 + 30)
    let row = try #require(current().day(1))
    #expect(row.startMinute == 390 && row.templateId == "t-chest" && row.isDeload && !row.isRest)
    let sent = try #require(try await store.pending(userId: "u").first)
    #expect(sent.kind == PlanEdit.routineDayKind)
    #expect(sent.payload["start_time"]?.stringValue == "06:30:00")
    #expect(sent.payload["template_id"]?.stringValue == "t-chest")
    #expect(DayTileOrder.plannedWorkoutHour(current(), on: Self.tue) == 6.5)
  }

  @Test func clearSendsNull() async throws {
    let (editor, store, current) = Self.editor(Self.snapshot(tueMinute: 1080))
    try await editor.setStartTime(day: 1, minute: nil)
    #expect(current().day(1)?.startMinute == nil)
    let sent = try #require(try await store.pending(userId: "u").first)
    #expect(sent.payload["start_time"] == .null)
  }

  /// Gán buổi / deload không gửi `start_time` — upsert của server giữ giờ, lớp phủ trên máy cũng vậy.
  @Test func otherEditsKeepTheTime() async throws {
    let (editor, store, current) = Self.editor(Self.snapshot(tueMinute: 1080))
    try await editor.setDeload(day: 1, false)
    try await editor.assign(day: 1, templateId: nil)
    #expect(current().day(1)?.startMinute == 1080)
    #expect(try await store.pending(userId: "u").allSatisfy { $0.payload["start_time"] == nil })
  }

  @Test func refusedWithoutServerColumnOrBadInput() async throws {
    let (editor, store, _) = Self.editor(Self.snapshot(supported: false))
    await #expect(throws: PlanEditor.Refusal.notSupported) { try await editor.setStartTime(day: 1, minute: 600) }
    let (e2, _, _) = Self.editor(Self.snapshot())
    await #expect(throws: PlanEditor.Refusal.invalidTime) { try await e2.setStartTime(day: 1, minute: 24 * 60) }
    await #expect(throws: PlanEditor.Refusal.invalidDay) { try await e2.setStartTime(day: 7, minute: 600) }
    #expect(try await store.pending(userId: "u").isEmpty)
  }

  @Test func plannedHourIgnoresRestDayAndUnset() {
    let s = Self.snapshot()
    #expect(DayTileOrder.plannedWorkoutHour(s, on: Self.tue) == nil, "chưa đặt")
    #expect(DayTileOrder.plannedWorkoutHour(s, on: Self.tue.adding(days: 4)) == nil, "thứ Bảy nghỉ")
    #expect(DayTileOrder.plannedWorkoutHour(nil, on: Self.tue) == nil)
  }

  /// Cache cũ (trước cột giờ) vẫn đọc được: không có giờ, chưa hỗ trợ.
  @Test func oldCacheDecodes() throws {
    let old = #"{"routine":[{"dayOfWeek":1,"isRest":false,"isDeload":false,"templateId":"t"}],"templates":[],"fetchedAt":1}"#
    let s = try JSONDecoder().decode(TemplateSnapshot.self, from: Data(old.utf8))
    #expect(s.day(1)?.startMinute == nil && !s.startTimeSupported)
    let round = try JSONDecoder().decode(TemplateSnapshot.self, from: JSONEncoder().encode(Self.snapshot(tueMinute: 390)))
    #expect(round.day(1)?.startMinute == 390 && round.startTimeSupported)
  }
}
