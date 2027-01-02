#if DEBUG
  import ASCNDCore
  import Foundation

  /// Two buddies for the UI-test mode: Minh is training now, Linh finished yesterday. Switches and removal work.
  enum UITestBuddySeed {
    typealias Row = [String: Any]
    private static let lock = NSLock()
    nonisolated(unsafe) private static var mine: [String: Row] = [
      "e2e0d011-0000-4000-8000-000000000001": ["share_live": true, "share_weights": false, "notify": true],
      "e2e0d011-0000-4000-8000-000000000002": ["share_live": false, "share_weights": false, "notify": false],
    ]
    nonisolated(unsafe) private static var cheer = false

    private static func live(_ session: String, start: Date, marks: [Int], active: Bool, kg: Any) -> Row {
      [
        "session": session, "workout": "Ngực và tay sau", "exercise": "Bench Press", "set": 3, "sets": 4,
        "done": marks.count, "total": 12, "kg": kg, "reps": kg is NSNull ? NSNull() : "6" as Any, "marks": marks,
        "plan": [
          ["n": "Bench Press", "s": 4, "r": 6] as Row, ["n": "Incline Dumbbell Press", "s": 4, "r": 10] as Row,
          ["n": "Triceps Pushdown", "s": 4, "r": 12] as Row,
        ], "started_at": FakeSupabaseStore.iso(start), "updated_at": FakeSupabaseStore.iso(Date()), "active": active,
      ]
    }

    static func reply(_ name: String, _ p: JSONValue?) -> JSONValue {
      lock.withLock {
        let friend = p?["p_friend"]?.stringValue ?? ""
        switch name {
        case "buddy_list":
          if ProcessInfo.processInfo.arguments.contains("-uiTestNoBuddies") { return .array([]) }
          let people: [(String, String, Row)] = [
            ("e2e0d011-0000-4000-8000-000000000001", "Minh",
              live("minh", start: Date().addingTimeInterval(-9 * 60), marks: [0, 150, 320, 470], active: true, kg: 80.0)),
            ("e2e0d011-0000-4000-8000-000000000002", "Linh",
              live("linh", start: Date().addingTimeInterval(-26 * 3600), marks: [0, 120, 260, 420, 600, 790, 960, 1130], active: false, kg: NSNull())),
          ]
          return UITestSeed.json(people.compactMap { id, name, live -> Row? in
            guard let s = mine[id] else { return nil }
            return s.merging(["id": id, "name": name, "they_share": true, "week": 2, "live": live]) { a, _ in a }
          })
        case "buddy_invite": return .string("A1B2C3D4E5F6")
        case "buddy_peek":
          let code = p?["p_code"]?.stringValue
          return code == "000000000000" ? .null : UITestSeed.json(["name": "Minh", "mine": code == "A1B2C3D4E5F6"] as Row)
        case "buddy_set":
          mine[friend] = [
            "share_live": p?["p_share"]?.boolValue ?? false, "share_weights": p?["p_weights"]?.boolValue ?? false,
            "notify": p?["p_notify"]?.boolValue ?? false,
          ]
          return .null
        case "buddy_remove":
          mine[friend] = nil
          return .null
        case "buddy_publish":
          // Set đầu tiên gửi đi nhận một lời cổ vũ, để xem dòng cổ vũ trong màn tập.
          defer { cheer = true }
          return UITestSeed.json(["viewers": 1, "cheers": cheer ? [] : [["name": "Minh", "kind": "strong"] as Row]] as Row)
        case "buddy_cheer": return .bool(true)
        default: return .null
        }
      }
    }
  }
#endif
