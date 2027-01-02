#if DEBUG
  import ASCNDCore
  import Foundation

  /// Sample answers of the `admin_*` RPCs for the UI-test mode, where the signed-in person is an admin.
  enum UITestAdminSeed {
    typealias Row = [String: Any]

    private static let people: [(id: String, name: String, email: String, role: String)] = [
      ("e2e0d010-0000-4000-8000-000000000001", "Mike Tran", "mike@example.com", "user"),
      ("e2e0d010-0000-4000-8000-000000000002", "Anna Nguyen", "anna@example.com", "user"),
    ]

    private static func row(_ id: Int, _ action: String, _ reason: String, days: Double) -> Row {
      [
        "id": id, "action": action, "reason": reason, "actor_role": "admin",
        "created_at": FakeSupabaseStore.iso(Date().addingTimeInterval(-days * 86_400)),
        "actor": ["user_id": "e2e0d012-0000-4000-8000-000000000001", "handle": "", "display_name": "ASCND"] as Row,
      ]
    }

    private static var log: [Row] {
      [
        row(102, "FEEDBACK_UPDATE", "Done", days: 0.1), row(101, "ROLE_CHANGE", "New admin", days: 1),
        row(100, "AI_REFUND", "Failed photo", days: 3),
      ]
    }

    static func users(query: String?) -> JSONValue {
      let q = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      return UITestSeed.json(
        people.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.email.contains(q) }
          .map { ["user_id": $0.id, "email": $0.email, "display_name": $0.name, "role": $0.role] as Row })
    }

    static func userDetail(id: String?) -> JSONValue {
      let p = people.first { $0.id == id } ?? people[0]
      return UITestSeed.json([
        "user_id": p.id, "email": p.email, "role": p.role, "profile": ["display_name": p.name] as Row,
        "history": [row(101, "ROLE_CHANGE", "New admin", days: 1)],
      ] as Row)
    }

    static func audit(action: String?) -> JSONValue {
      UITestSeed.json(log.filter { action == nil || ($0["action"] as? String) == action })
    }
  }
#endif
