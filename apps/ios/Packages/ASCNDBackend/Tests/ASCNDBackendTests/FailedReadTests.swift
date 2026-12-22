@testable import ASCNDBackend
import ASCNDCore
import Foundation
import Testing

/// 22/12: một lượt ĐỌC hỏng thoáng qua không được coi là "không có gì" — lịch đã dời không biến mất, giấc
/// ngủ không đẻ hàng thứ hai. Dùng chung máy chủ giả (tuần tự) của `MascotTransportTests`.
extension MascotTransportTests {
  private static let busy = #"{"code":"PGRST000","message":"busy","details":null,"hint":null}"#
  private static let noTable = #"{"code":"PGRST205","message":"Could not find the table","details":null,"hint":null}"#

  @Test func passingFailureOnMovedDaysFailsTheWholeRead() async throws {
    Stub.routes = [
      (Self.path("/plan_day_overrides"), 503, Self.busy),
      (Self.path("/routine_days"), 200, "[]"), (Self.path("/workout_templates"), 200, "[]"),
    ]
    await #expect(throws: (any Error).self) {
      _ = try await SupabaseTemplateSource(backend: try Self.backend()).fetch(userId: "u1")
    }
  }

  @Test func missingMovedDaysTableStillReadsThePlan() async throws {
    Stub.routes = [
      (Self.path("/plan_day_overrides"), 404, Self.noTable),
      (Self.path("/routine_days"), 200, #"[{"day_of_week":0,"is_rest":false,"is_deload":false,"template_id":"T1"}]"#),
      (Self.path("/workout_templates"), 200, "[]"),
    ]
    let s = try await SupabaseTemplateSource(backend: try Self.backend()).fetch(userId: "u1")
    #expect(s.routine.count == 1 && !s.overridesSupported && s.startTimeSupported)
  }

  @Test func sleepIsNotWrittenWhenTheNightCouldNotBeRead() async throws {
    let row: JSONValue = .object([
      "id": .string("s1"), "user_id": .string("u1"), "bedtime": .string("2026-12-21T23:00:00.000Z"),
      "waketime": .string("2026-12-22T07:00:00.000Z"),
    ])
    let entry = OutboxEntry(id: "s1", userId: "u1", kind: SleepLog.kind, payload: row, createdAt: EpochMillis(0))
    Stub.seen = []
    Stub.routes = [({ $0.url?.path.hasSuffix("/sleep_logs") == true && $0.httpMethod == "GET" }, 503, Self.busy),
                   (Self.path("/sleep_logs"), 201, "[]")]
    await #expect(throws: WriteFailure.self) {
      try await SupabaseRemoteWriter(backend: try Self.backend()).send(entry)
    }
    #expect(!Stub.seen.contains { $0.httpMethod == "POST" })
  }
}
