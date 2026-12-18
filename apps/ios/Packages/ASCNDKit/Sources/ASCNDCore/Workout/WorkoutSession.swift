public import Foundation

/// One set as written to `workout_sessions.sets`.
///
/// Một set như được ghi vào `workout_sessions.sets`.
public struct SessionSet: Sendable, Hashable {
  public let exerciseId: String
  public let exerciseName: String
  public let weightKg: Double
  public let reps: Int
  public let rpe: Int
  /// True only when the user explicitly reported this set's RPE; planned RPE is not actual effort.
  public let rpeIsActual: Bool
  /// False only for legacy values whose provenance flag is absent.
  public let rpeIsKnown: Bool
  public let warmup: Bool
  public let durationSec: Int?
  /// Ghi chú của set (`SetTechniques`); `nil` = không có.
  public let note: String?
  /// Drop set / FST-7; `nil` = set thường.
  public let technique: SetTechnique?
  /// Lần hạ tạ thứ mấy sau set chính (chỉ với `.drop`).
  public let dropStep: Int?
  /// Khoá superset (bài đầu của nhóm); `nil` = không thuộc superset.
  public let superset: String?

  public init(
    exerciseId: String, exerciseName: String, weightKg: Double, reps: Int, rpe: Int,
    rpeIsActual: Bool = false, rpeIsKnown: Bool = true, warmup: Bool = false, durationSec: Int? = nil,
    note: String? = nil, technique: SetTechnique? = nil, dropStep: Int? = nil, superset: String? = nil
  ) {
    self.note = note
    self.technique = technique
    self.dropStep = dropStep
    self.superset = superset
    self.exerciseId = exerciseId
    self.exerciseName = exerciseName
    self.weightKg = weightKg
    self.reps = reps
    self.rpe = rpe
    self.rpeIsActual = rpeIsActual
    self.rpeIsKnown = rpeIsKnown
    self.warmup = warmup
    self.durationSec = durationSec
  }
}

/// A finished session — exactly one `workout_sessions` row, written through the outbox (ADR-0003).
///
/// Một buổi tập đã chốt — đúng một hàng `workout_sessions`.
///
/// Bản native ghi MỌI buổi qua outbox (ADR-0003), nên hình dạng là của đường
/// hàng đợi baseline (`day-plan.tsx` nhánh offline + `offline-write.ts`
/// `case 'workout'`): `id` do client sinh (idempotency key, server bỏ trùng)
/// và `date_time` luôn có mặt. Các luật làm sạch là của `useLogWorkoutSession`
/// (`use-fitness-data.ts:308`) — "một đường ghi duy nhất" (WS-9).
public struct WorkoutSessionRecord: Sendable, Hashable {
  public let id: String
  public let userId: String
  public let dateTime: EpochMillis
  public let templateId: String?
  public let templateName: String
  public let sessionRpe: Int
  /// "actual" / "self_reported" are eligible for internal training-load calculations;
  /// "planned" is retained for display but must not be treated as perceived effort.
  /// nil means legacy / unknown; only the three database-allowed values are written.
  public let sessionRpeSource: String?
  public let sets: [SessionSet]
  /// Kỷ lục là phép so với lịch sử. Không có lịch sử trong tay (mất mạng) thì
  /// KHÔNG nhận kỷ lục — app không ăn mừng điều nó không biết (WS-10).
  public let prDetected: Bool
  /// Wall-clock length of the live session in seconds — from the first ticked set to finishing,
  /// rests included. `nil` for manual logs and revisions (the server keeps the first value).
  ///
  /// Thời gian buổi tập thật (Kiệt 11/12): từ set đầu tiên được tick tới lúc chốt, gồm cả nghỉ.
  /// Thẻ Hoạt động dùng nó cho phút tập / kcal ước lượng. `nil`: ghi tay, bản ghi lại.
  public var durationSec: Int? = nil
  /// When the live session started (the first ticked set). `nil` for manual logs and revisions;
  /// written to `workout_sessions.started_at` (migration 18/12), the server keeps the first value.
  ///
  /// Lúc bắt đầu buổi (tick set đầu tiên). `nil`: ghi tay, bản ghi lại.
  public var startedAt: EpochMillis? = nil
  /// Planned exercises removed or not done (`workout_sessions.skipped_exercises`, migration 18/12).
  /// Empty for manual logs and revisions — the key is then left out and the server keeps the first value.
  ///
  /// Bài theo kế hoạch bị bỏ / không tập. Rỗng: không gửi khoá (bản ghi lại giữ giá trị lần chốt đầu).
  public var skippedExercises: [SkippedExercise] = []

  /// `nil` khi không có set nào — baseline từ chối ("No sets").
  /// - Parameter sessionRpeFloor: `session_rpe` đã ghi của buổi. Bản ghi lại
  ///   sau khi gỡ set giữ nguyên nó — gỡ một set không đổi cảm nhận của cả buổi
  ///   (`use-fitness-data.ts:756`).
  public init?(
    id: String, userId: String, dateTime: EpochMillis, templateId: String?, templateName: String,
    sets: [SessionSet], prDetected: Bool = false, sessionRpeFloor: Int? = nil,
    sessionRpeFloorIsActual: Bool = false, sessionRpeFloorSource: String = "self_reported"
  ) {
    guard !sets.isEmpty else { return nil }
    let computed = sets.filter { !$0.warmup }.map(\.rpe).filter { (1...10).contains($0) }.max() ?? 0
    let validFloor = sessionRpeFloor.flatMap { (1...10).contains($0) ? $0 : nil }
    let actualSetRpe = sets.filter { !$0.warmup && $0.rpeIsActual }.map(\.rpe).filter { (1...10).contains($0) }.max()
    let rpe: Int
    let rpeSource: String?
    if sessionRpeFloorIsActual, let floor = validFloor {
      rpe = max(actualSetRpe ?? floor, floor)
      rpeSource = sessionRpeFloorSource
    } else if let actualSetRpe {
      rpe = actualSetRpe
      rpeSource = "actual"
    } else if sessionRpeFloorSource == "unknown" {
      // Legacy server rows without provenance stay unknown; never upgrade them to measured effort.
      rpe = max(computed, validFloor ?? computed)
      rpeSource = nil
    } else if validFloor == nil && sets.contains(where: { !$0.warmup && !$0.rpeIsKnown }) {
      // A missing per-set flag is not evidence that the value came from a plan.
      rpe = computed
      rpeSource = nil
    } else if computed == 0 && validFloor == nil {
      // No valid RPE exists; store the sentinel but do not claim a provenance.
      rpe = 0
      rpeSource = nil
    } else {
      rpe = max(computed, validFloor ?? computed)
      rpeSource = "planned"
    }
    self.id = id
    self.userId = userId
    self.dateTime = dateTime
    self.templateId = templateId
    self.templateName = templateName
    // Reported RPE wins when present; otherwise keep the planned value for display only.
    self.sessionRpe = rpe
    self.sessionRpeSource = rpeSource
    self.sets = sets
    self.prDetected = prDetected
  }

  /// Σ kg × reps, BỎ set khởi động (WS-5), làm tròn số nguyên như `Math.round`.
  public var volumeLoad: Int {
    let total = sets.reduce(0.0) { $1.warmup ? $0 : $0 + $1.weightKg * Double($1.reps) }
    return Int((total + 0.5).rounded(.down))
  }

  /// Hàng gửi lên `workout_sessions` (upsert theo `id`, bỏ trùng).
  public var row: JSONValue {
    let trimmedTemplate = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
    var o: [String: JSONValue] = [
      "id": .string(id),
      "user_id": .string(userId),
      "date_time": .string(Self.iso8601(dateTime)),
      "template_name": .string(trimmedTemplate.isEmpty ? "Workout" : trimmedTemplate),
      "session_rpe": .number(Double(sessionRpe)),
      "session_rpe_source": sessionRpeSource.map(JSONValue.string) ?? .null,
      "volume_load": .number(Double(volumeLoad)),
      "pr_detected": .bool(prDetected),
      "sets": .array(sets.enumerated().map { i, s in Self.setRow(s, index: i + 1) }),
    ]
    o["template_id"] = templateId.map(JSONValue.string) ?? .null
    if let durationSec, durationSec > 0 { o["duration_sec"] = .number(Double(durationSec)) }
    // Same bounds as the server CHECK (not after the logged time, at most a day before): a value
    // outside them is left out rather than having the whole row refused.
    if let startedAt, startedAt.millis <= dateTime.millis, dateTime.millis - startedAt.millis <= 86_400_000 {
      o["started_at"] = .string(Self.iso8601(startedAt))
    }
    if !skippedExercises.isEmpty { o["skipped_exercises"] = .array(skippedExercises.map(\.json)) }
    return .object(o)
  }

  static func setRow(_ s: SessionSet, index: Int) -> JSONValue {
    let name = s.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
    var o: [String: JSONValue] = [
      "exerciseId": .string(s.exerciseId),
      "exerciseName": .string(name.isEmpty ? "Exercise" : name),
      "setIndex": .number(Double(index)),
      // Hai chữ số, để bước 2,5 không tới nơi thành 82.50000000000001.
      "weight": .number(WorkoutMath.round2(s.weightKg)),
      "reps": .number(Double(s.reps)),
      "rpe": (1...10).contains(s.rpe) ? .number(Double(s.rpe)) : .null,
    ]
    if s.rpeIsKnown { o["rpe_actual"] = .bool(s.rpeIsActual) }
    if s.warmup { o["warmup"] = .bool(true) }
    if let d = s.durationSec, d > 0 { o["durationSec"] = .number(Double(d)) }
    if let n = s.note { o["note"] = .string(n) }
    if let t = s.technique { o["technique"] = .string(t.rawValue) }
    if let step = s.dropStep { o["dropStep"] = .number(Double(step)) }
    if let g = s.superset { o["superset"] = .string(g) }
    return .object(o)
  }

  /// Hàng outbox xoá buổi: server chỉ dùng `id` (+ `user_id` của hàng). Thời
  /// điểm đi kèm để màn Today mở lại app (lệnh xoá chưa gửi) biết ngày nào
  /// thôi "đã tập" (#429) — server bỏ qua trường thừa.
  public static func deletePayload(id: String, at: EpochMillis) -> JSONValue {
    .object(["id": .string(id), "date_time": .string(iso8601(at))])
  }

  /// `Date.prototype.toISOString`: UTC, mili giây, hậu tố `Z` — không qua
  /// formatter phụ thuộc locale.
  public static func iso8601(_ t: EpochMillis) -> String {
    let dayMs: Int64 = 86_400_000
    var days = t.millis / dayMs
    var rem = t.millis % dayMs
    if rem < 0 {
      rem += dayMs
      days -= 1
    }
    let d = LocalDate(daysSinceEpoch: Int(days))
    func pad(_ n: Int64, _ w: Int) -> String {
      let s = String(n)
      return String(repeating: "0", count: max(0, w - s.count)) + s
    }
    let h = rem / 3_600_000, m = rem / 60_000 % 60, s = rem / 1000 % 60, ms = rem % 1000
    return "\(d)T\(pad(h, 2)):\(pad(m, 2)):\(pad(s, 2)).\(pad(ms, 3))Z"
  }

  /// Thời điểm đóng dấu cho buổi tập của ngày `date`:
  /// - hôm nay → đúng lúc này;
  /// - ngày khác (chốt bù hôm qua) → 12:00 TRƯA giờ địa phương của ngày ấy.
  ///   Nửa đêm là ranh giới app đã vấp hai lần; trưa xa nó nhất về cả hai phía,
  ///   nên không lệch múi / giờ DST nào đẩy được buổi sang ngày bên cạnh.
  public static func stamp(for date: LocalDate, today: LocalDate, now: EpochMillis, timeZone: TimeZone) -> EpochMillis {
    guard date != today else { return now }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = timeZone
    let comps = DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)
    guard let noon = cal.date(from: comps) else { return now }
    return EpochMillis(noon)
  }
}

extension WorkoutDay {
  /// Các set của buổi khi chốt từ màn ngày tập: CHỈ hàng đã tick, đúng thứ tự
  /// màn hình; RPE là ghi đè trong ngày, không thì RPE kế hoạch
  /// (`day-plan.tsx` `finish`). Baseline không có khởi động ở màn này; native
  /// (18/10) mang cờ của hàng (kế hoạch hoặc người dùng đổi trong buổi) để
  /// khối lượng / kỷ lục bỏ đúng các set ấy.
  public static func sessionSets(_ rows: [PlannedSet], _ progress: DayProgress, toKg: (Double) -> Double = { $0 }) -> [SessionSet] {
    rows.filter { progress.done[$0.key] == true }.flatMap { r -> [SessionSet] in
      let p = performed(r, progress, toKg: toKg)
      let group = WorkoutFocus.exerciseKey(r)
      let warm = isWarmup(r, progress)
      let superset = SetTechniques.supersetId(of: group, in: progress)
      let main = SessionSet(
        exerciseId: r.exerciseId ?? "", exerciseName: r.exerciseName, weightKg: p.weightKg,
        reps: p.reps,
        rpe: progress.rpe[r.key] ?? progress.remotePlannedRpe[r.key] ?? progress.remoteUnknownRpe[r.key]
          ?? WorkoutDay.targetRpe(r, progress),
        rpeIsActual: progress.rpeActual[r.key] == true,
        rpeIsKnown: progress.remoteUnknownRpe[r.key] == nil
          && (progress.rpe[r.key] == nil || progress.rpeActual[r.key] == true),
        warmup: warm,
        durationSec: p.durationSec,
        note: progress.note[r.key].flatMap(SetTechniques.cleanNote),
        technique: !warm && progress.fst7.contains(group) ? .fst7 : nil,
        superset: superset)
      // Lần hạ tạ đứng ngay sau set chính, cùng RPE (thường là cố hết sức).
      let drops = warm ? [] : SetTechniques.performedDrops(r, progress, toKg: toKg).enumerated().map { i, d in
        SessionSet(
          exerciseId: main.exerciseId, exerciseName: main.exerciseName, weightKg: d.weightKg, reps: d.reps,
          rpe: main.rpe, rpeIsActual: main.rpeIsActual, rpeIsKnown: main.rpeIsKnown, durationSec: d.durationSec,
          technique: .drop, dropStep: i + 1, superset: superset)
      }
      return [main] + drops
    }
  }
}
