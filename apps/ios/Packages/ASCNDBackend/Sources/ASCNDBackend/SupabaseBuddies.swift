public import ASCNDCore
import Foundation
import Supabase

/// Training buddies, through the `buddy_*` RPCs (`20270102150000_training_buddies.sql`). The server decides who sees what.
public struct SupabaseBuddies: BuddyRemote {
  private let client: SupabaseClient

  public init(backend: Backend) { client = backend.client }

  public func list() async throws -> [JSONValue] {
    if case .array(let rows) = try await call("buddy_list") { rows } else { [] }
  }

  public func invite(share: Bool) async throws -> String {
    guard let code = try await call("buddy_invite", ["p_share": .bool(share)]).stringValue else { throw BuddyFailure.server }
    return code
  }

  public func peek(code: String) async throws -> JSONValue? {
    let v = try await call("buddy_peek", ["p_code": .string(code)])
    return v == .null ? nil : v
  }

  public func accept(code: String, share: Bool) async throws {
    _ = try await call("buddy_accept", ["p_code": .string(code), "p_share": .bool(share)])
  }

  public func set(friend: String, share: Bool, weights: Bool, notify: Bool) async throws {
    try await run("buddy_set", [
      "p_friend": .string(friend), "p_share": .bool(share), "p_weights": .bool(weights), "p_notify": .bool(notify),
    ])
  }

  public func remove(friend: String) async throws { try await run("buddy_remove", ["p_friend": .string(friend)]) }

  public func publish(_ s: BuddyStatus, marks: [Int]) async throws -> JSONValue {
    // Mọi tham số đều gửi, kể cả null: PostgREST tìm hàm theo đúng bộ tên tham số.
    try await call("buddy_publish", [
      "p_session": .string(String(s.session.prefix(100))), "p_started": .string(WorkoutSessionRecord.iso8601(s.startedAt)),
      "p_workout": .string(s.workout), "p_exercise": .string(s.exercise),
      "p_exercise_id": s.exerciseId.flatMap(UUID.init(uuidString:)).map { .string($0.uuidString.lowercased()) } ?? .null,
      "p_set": .number(Double(s.set)), "p_sets": .number(Double(s.sets)),
      "p_done": .number(Double(s.done)), "p_total": .number(Double(s.total)),
      "p_kg": s.kg.map(JSONValue.number) ?? .null, "p_reps": s.reps.map(JSONValue.string) ?? .null,
      "p_marks": .array(marks.map { .number(Double($0)) }),
      "p_plan": .array(s.plan.map { .object(["n": .string($0.name), "s": .number(Double($0.sets)), "r": .number(Double($0.reps))]) }),
      "p_ended": .bool(s.ended),
    ])
  }

  public func hide() async throws { try await run("buddy_hide", [:]) }

  public func cheer(friend: String, _ kind: BuddyCheer) async throws {
    _ = try await call("buddy_cheer", ["p_friend": .string(friend), "p_kind": .string(kind.rawValue)])
  }

  private func call(_ name: String, _ params: [String: JSONValue] = [:]) async throws -> JSONValue {
    do { return try await client.rpc(name, params: params).execute().value } catch { throw Self.failure(error) }
  }

  /// Hàm trả `void`: thân rỗng, không đọc.
  private func run(_ name: String, _ params: [String: JSONValue]) async throws {
    do { try await client.rpc(name, params: params).execute() } catch { throw Self.failure(error) }
  }

  static func failure(_ error: any Error) -> BuddyFailure {
    if NetworkFailure.isOffline(error) { return .offline }
    switch (error as? PostgrestError)?.code {
    // Máy chủ chưa có hàm / bảng này.
    case "PGRST202", "42883", "42P01": return .unavailable
    case "P0002": return .gone
    case "22023": return .ownInvite
    case "54000": return .full
    default: return .server
    }
  }
}
