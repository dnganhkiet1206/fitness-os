/// Fixing the numbers of a session that is already in the history: a weight or reps typed wrong. Works on the stored
/// `sets` JSON itself, so every field the app does not edit (rest, technique, note, provenance) is carried over
/// untouched and the server merge (`SessionRevisionMerge`) sees exactly one changed set.
///
/// Sửa số của một buổi đã nằm trong lịch sử (22/12): trước đây chỉ có xoá cả buổi, nên gõ nhầm 100 kg thay vì 10 là
/// kỷ lục sai mãi. Sửa ngay trên JSON đã lưu: trường nào không sửa thì giữ nguyên.
public enum SessionCorrection {
  /// New numbers of one set. `nil` = keep.
  public struct Change: Sendable, Hashable {
    public let weightKg: Double?
    public let entry: RepEntry?

    public init(weightKg: Double? = nil, entry: RepEntry? = nil) {
      self.weightKg = weightKg
      self.entry = entry
    }
  }

  /// `sets` with `changes` applied; the key is the position shown on screen (`SessionDetail.SetLine.position`, from 1).
  /// `nil` when nothing changes. A weight that is not a finite number ≥ 0 or an empty reps entry is ignored.
  public static func apply(_ changes: [Int: Change], to sets: JSONValue?) -> [JSONValue]? {
    guard case .array(let rows)? = sets else { return nil }
    // Cùng phép đánh số với `SessionDetail.rawSets`: chỉ phần tử là object mới được tính.
    var position = 0
    let out = rows.map { row -> JSONValue in
      guard case .object(var o) = row else { return row }
      position += 1
      guard let c = changes[position] else { return row }
      if let kg = c.weightKg, kg.isFinite, kg >= 0 { o["weight"] = .number(WorkoutMath.round2(kg)) }
      if let e = c.entry, e.isEntered {
        o["reps"] = .number(Double(e.reps))
        if let s = e.durationSec, s > 0 { o["durationSec"] = .number(Double(s)) } else { o["durationSec"] = nil }
      }
      return .object(o)
    }
    return out == rows ? nil : out
  }
}

extension HistoryBook {
  public enum CorrectRefusal: Error, Sendable, Hashable {
    /// Không có buổi này, hay bản cache quá cũ chưa có set.
    case notFound
    case storage(LocalWriteError)
  }

  /// Rewrites one logged session with corrected numbers. Durable on the device before it returns, works offline, and is
  /// merged into the server row at send time so sets added on another device stay. Returns `false` when nothing changed.
  ///
  /// Sửa số của một buổi đã ghi. Bền trên máy rồi mới trả về; mất mạng vẫn sửa được.
  @discardableResult
  public func correct(_ id: String, _ changes: [Int: SessionCorrection.Change]) async throws(CorrectRefusal) -> Bool {
    guard let outbox, let old = entries.first(where: { $0.id == id.lowercased() }), let before = old.sets else {
      throw .notFound
    }
    guard let sets = SessionCorrection.apply(changes, to: before) else { return false }
    // Cúp của buổi: chỉ gỡ khi trước lúc sửa CHỈ RA được kỷ lục nào làm nên nó và sau khi sửa không còn cái nào.
    // Không chỉ ra được (buổi để so đã quá 90 ngày) thì giữ cờ.
    let bests = PersonalRecords.bests(
      from: entries.filter { $0.id != old.id && $0.at < old.at }.flatMap { PersonalRecords.sets(fromJSON: $0.sets) })
    func isRecord(_ sets: JSONValue) -> Bool {
      !PersonalRecords.findRecords(PersonalRecords.sets(fromJSON: sets), bests: bests).isEmpty
    }
    let withdrawn = old.prDetected && isRecord(before) && !isRecord(.array(sets))
    var row: [String: JSONValue] = [
      "id": .string(old.id),
      "user_id": .string(userId),
      "date_time": .string(WorkoutSessionRecord.iso8601(old.at)),
      "template_name": .string(old.templateName),
      "session_rpe": .number(Double(old.sessionRpe)),
      "session_rpe_source": old.sessionRpeSource.map(JSONValue.string) ?? .null,
      "volume_load": .number(Double(SessionRevisionMerge.volumeLoad(sets))),
      "pr_detected": .bool(old.prDetected && !withdrawn),
      "sets": .array(sets),
    ]
    if withdrawn { row[SessionRevisionMerge.withdrawnRecord] = .bool(true) }
    let entry = OutboxEntry(
      id: "\(old.id)@h-\(newOperationId())", userId: userId, kind: WorkoutSessionRecord.revisionKind,
      payload: .object(row), createdAt: now(), base: before)
    do {
      try await outbox.enqueue([entry])
    } catch {
      throw .storage(LocalWriteError("\(error)"))
    }
    await absorb(entry)
    await corrected(entry)
    return true
  }
}
