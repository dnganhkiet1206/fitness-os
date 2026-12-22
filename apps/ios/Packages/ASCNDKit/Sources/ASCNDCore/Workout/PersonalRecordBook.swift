import Foundation
public import Observation

/// Kỷ lục cá nhân — port `native/src/lib/personal-record.ts` @ fac9ac2 (#295).
///
/// Luật (giữ nguyên baseline): so theo TÊN bài (`exerciseKey`), không theo id;
/// set khởi động không bao giờ là kỷ lục; tạ phải vượt kỷ lục cũ quá 0,05 kg
/// (`WEIGHT_EPSILON_KG`, chống "kỷ lục ma" khi đổi kg ↔ lb); không có lịch sử
/// bài ấy thì không có gì để vượt; mỗi bài nhiều nhất một kỷ lục, tạ nặng hơn
/// thắng thêm reps, xếp theo mức tăng.

/// One set considered for personal records.
///
/// Một set đưa vào phép so kỷ lục (`RecordSet`).
public struct RecordSet: Sendable, Hashable {
  public let exerciseName: String
  public let weightKg: Double
  public let reps: Int
  public let warmup: Bool
  public let durationSec: Int?
  /// Drop set / FST-7 (`SetTechniques`); `nil` = set thường.
  public let technique: SetTechnique?

  public init(
    exerciseName: String, weightKg: Double, reps: Int, warmup: Bool = false, durationSec: Int? = nil,
    technique: SetTechnique? = nil
  ) {
    self.technique = technique
    self.exerciseName = exerciseName
    self.weightKg = weightKg
    self.reps = reps
    self.warmup = warmup
    self.durationSec = durationSec
  }
}

public struct PersonalRecord: Sendable, Hashable, Codable {
  public let exercise: String
  public let kind: PersonalRecords.Kind
  public let value: Double
  public let previous: Double
  /// Chỉ với kỷ lục reps: ở mức tạ nào.
  public let atWeight: Double?

  public init(exercise: String, kind: PersonalRecords.Kind, value: Double, previous: Double, atWeight: Double?) {
    self.exercise = exercise
    self.kind = kind
    self.value = value
    self.previous = previous
    self.atWeight = atWeight
  }
}


extension PersonalRecords {
  public typealias Bests = [String: Best]

  /// `PR_HISTORY`: "tốt nhất từ trước tới nay" = 400 buổi gần nhất.
  public static let historyLimit = 400

  /// `exerciseKey` (`exercise-key.ts`): trim, chữ thường, gộp khoảng trắng.
  public static func exerciseKey(_ name: String) -> String {
    name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// `counts`: không khởi động, reps ≥ 1, tạ hữu hạn ≥ 0. Lần hạ tạ của drop
  /// set không phải kỷ lục (16/12): làm khi đã kiệt ở mức tạ thấp hơn.
  static func counts(_ s: RecordSet) -> Bool {
    !s.warmup && s.technique != .drop && s.reps >= 1 && s.weightKg.isFinite && s.weightKg >= 0
  }

  /// `bestsFrom`: gộp mọi set vào bảng tốt-nhất-theo-bài; `into` để gộp thêm
  /// vào bảng đã có (buổi vừa chốt vào lịch sử).
  public static func bests(from sets: [RecordSet], into initial: Bests = [:]) -> Bests {
    var out = initial
    for s in sets where counts(s) {
      let key = exerciseKey(s.exerciseName)
      guard !key.isEmpty else { continue }
      let w = WorkoutMath.round2(s.weightKg)
      var best = out[key] ?? Best(topWeight: 0, repsAt: [:])
      if w > best.topWeight { best.topWeight = w }
      let wk = weightKey(w)
      if s.reps > (best.repsAt[wk] ?? 0) { best.repsAt[wk] = s.reps }
      out[key] = best
    }
    return out
  }

  /// `findRecords`: kỷ lục của một buổi, mỗi bài nhiều nhất một, mức tăng lớn
  /// nhất trước (sắp xếp ỔN ĐỊNH như `Array.prototype.sort` của JS).
  public static func findRecords(_ sets: [RecordSet], bests: Bests) -> [PersonalRecord] {
    var order: [String] = []
    var found: [String: PersonalRecord] = [:]
    for s in sets where counts(s) {
      let key = exerciseKey(s.exerciseName)
      guard !key.isEmpty, let best = bests[key] else { continue }
      let w = WorkoutMath.round2(s.weightKg)
      let name = s.exerciseName.trimmingCharacters(in: .whitespacesAndNewlines)
      let record: PersonalRecord?
      if w > 0 && w > best.topWeight + weightEpsilonKg {
        record = PersonalRecord(exercise: name, kind: .weight, value: w, previous: best.topWeight, atWeight: nil)
      } else if let prev = best.repsAt[weightKey(w)], s.reps > prev {
        record = PersonalRecord(exercise: name, kind: .reps, value: Double(s.reps), previous: Double(prev), atWeight: w)
      } else {
        record = nil
      }
      guard let record else { continue }
      if let held = found[key] {
        if better(record, than: held) { found[key] = record }
      } else {
        order.append(key)
        found[key] = record
      }
    }
    let list = order.compactMap { found[$0] }
    return list.enumerated()
      .sorted { a, b in
        let ga = gain(a.element), gb = gain(b.element)
        return ga != gb ? ga > gb : a.offset < b.offset
      }
      .map(\.element)
  }

  /// Kỷ lục của đúng set vừa xong (01/11, Koa trong buổi tập): so với lịch sử và các set trước đó
  /// của buổi này. Set sau cùng tạ, ít reps hơn thì không tính lại.
  public static func newRecord(_ set: RecordSet, earlier: [RecordSet], bests: Bests) -> PersonalRecord? {
    findRecords([set], bests: Self.bests(from: earlier, into: bests)).first
  }

  static func better(_ next: PersonalRecord, than held: PersonalRecord) -> Bool {
    if next.kind != held.kind { return next.kind == .weight }
    return next.value > held.value
  }

  static func gain(_ r: PersonalRecord) -> Double {
    r.previous <= 0 ? 0.1 : (r.value - r.previous) / r.previous
  }

  /// `setsFromJson`: cột `workout_sessions.sets` là JSONB tự do — ép kiểu cái
  /// ép được, bỏ cái không; không bao giờ ném (một set hỏng hai năm trước
  /// không được biến việc lưu buổi tập thành lỗi).
  public static func sets(fromJSON value: JSONValue?) -> [RecordSet] {
    guard case .array(let rows)? = value else { return [] }
    return rows.compactMap { r in
      guard case .object = r else { return nil }
      let name = r["exerciseName"]?.stringValue ?? ""
      guard let weight = jsNumber(r["weight"]), !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
      let reps = jsNumber(r["reps"])
      let duration = jsNumber(r["durationSec"]).flatMap { $0 > 0 ? $0 : nil }
      guard reps != nil || duration != nil else { return nil }
      return RecordSet(
        exerciseName: name, weightKg: weight, reps: reps.map { Int($0) } ?? 0,
        warmup: r["warmup"]?.boolValue == true, durationSec: duration.map { Int($0) },
        technique: r["technique"]?.stringValue.flatMap(SetTechnique.init(rawValue:)))
    }
  }

  /// `Number(x)` rồi `isFinite`: số, hoặc chuỗi số. `null` → 0 như `Number(null)`.
  static func jsNumber(_ v: JSONValue?) -> Double? {
    switch v {
    case .number(let n)?: return n.isFinite ? n : nil
    case .string(let s)?:
      let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
      if t.isEmpty { return 0 }
      return Double(t).flatMap { $0.isFinite ? $0 : nil }
    case .null?: return 0
    case .bool(let b)?: return b ? 1 : 0
    default: return nil
    }
  }
}

extension WorkoutSessionRecord {
  /// Các set của buổi dưới dạng so kỷ lục — GIỮ cờ khởi động.
  public var recordSets: [RecordSet] {
    sets.map {
      RecordSet(
        exerciseName: $0.exerciseName, weightKg: $0.weightKg, reps: $0.reps, warmup: $0.warmup,
        durationSec: $0.durationSec, technique: $0.technique)
    }
  }
}

/// History for record comparison: the `sets` column of recent sessions.
///
/// Lịch sử để so kỷ lục: cột `sets` của các buổi gần nhất
/// (`ASCNDBackend.SupabaseRecordHistory`).
/// Mỗi phần tử: `{id, sets}` (nguồn thật), hoặc chỉ cột `sets` (nguồn cũ /
/// giả) — cái sau không nhận được lớp phủ buổi đã xoá.
public protocol RecordHistory: Sendable {
  func recentSessionSets(userId: String, limit: Int) async throws -> [JSONValue]
}

/// On-device cache of the best-of table per user, so offline finishes still detect records.
///
/// Cache bảng tốt-nhất trên máy (theo người dùng) — chốt buổi offline vẫn so
/// được kỷ lục.
public protocol RecordBookCache: Sendable {
  func load(userId: String) async throws -> PersonalRecords.Bests?
  func save(userId: String, _ bests: PersonalRecords.Bests) async throws
}

/// One user's personal-best table, local-first.
///
/// Bảng tốt-nhất của một người dùng, local-first (#295).
///
/// RN behavior: hỏi server 400 buổi NGAY LÚC chốt (`use-fitness-data.ts:367`);
///   offline thì không hỏi được → `pr_detected: false` (`day-plan.tsx`).
/// Native behavior: bảng nạp từ cache rồi làm mới từ server khi mở màn; chốt
///   buổi (kể cả offline) so với bảng đang có; buổi vừa chốt được gộp ngay
///   vào bảng để buổi thứ hai không nổ lại cùng kỷ lục.
/// Reason: chốt buổi không đợi mạng (ADR-0003) mà kỷ lục vẫn đúng offline.
/// Rủi ro chấp nhận: bảng cũ hơn server (buổi ghi ở máy khác sau lần làm mới
///   cuối) có thể cho một kỷ lục mà server đã biết — như RN khi lịch sử lỗi.
@MainActor @Observable
public final class RecordBook {
  public let userId: String
  /// `nil` = chưa biết lịch sử (chưa có cache, server chưa trả lời): không so.
  public private(set) var bests: PersonalRecords.Bests?
  @ObservationIgnored private let history: any RecordHistory
  @ObservationIgnored private let cache: any RecordBookCache
  /// Buổi còn trong outbox (#429): buổi đã xoá mà lệnh chưa gửi không được
  /// đóng góp vào bảng tốt-nhất của lần làm mới.
  @ObservationIgnored private let pending: (any PendingWrites)?
  @ObservationIgnored private var log = SessionChangeLog()

  public init(
    userId: String, history: any RecordHistory, cache: any RecordBookCache, pending: (any PendingWrites)? = nil
  ) {
    self.pending = pending
    self.userId = userId
    self.history = history
    self.cache = cache
  }

  /// Cache trước, rồi server. Server hỏng thì giữ bảng đang có.
  public func load() async {
    if bests == nil, let cached = try? await cache.load(userId: userId) {
      bests = cached
    }
    await refresh()
  }

  public func refresh() async {
    let mark = log.mark
    guard let queued = await pending.changes(userId: userId),
      let fetched = try? await history.recentSessionSets(userId: userId, limit: PersonalRecords.historyLimit)
    else { return }
    // Hàng có `id` (`{id, sets}`) nhận lớp phủ; hàng chỉ có `sets` (nguồn cũ)
    // giữ nguyên.
    let rows = PendingSessions.apply(queued + log.settle(since: mark), to: fetched.filter { $0["id"] != nil })
      + fetched.filter { $0["id"] == nil }
    let fresh = PersonalRecords.bests(from: rows.flatMap { PersonalRecords.sets(fromJSON: $0["sets"] ?? $0) })
    bests = fresh
    try? await cache.save(userId: userId, fresh)
  }

  /// Buổi vừa chốt / ghi lại (hàng outbox): gộp vào bảng ngay, và nhớ để lần
  /// làm mới đang bay không làm mất nó.
  public func absorb(row: JSONValue) async {
    if row["id"] != nil { log.record(.upsert(row)) }
    await absorb(setsJSON: row["sets"])
  }

  /// A logged session was rewritten and a number may have gone DOWN: the best is a max, so it is rebuilt from the
  /// history with this version in place instead of merged in.
  ///
  /// Buổi đã ghi được sửa: số có thể giảm (100 → 10), mà tốt-nhất là phép max — dựng lại thay vì gộp.
  public func replace(row: JSONValue) async {
    log.record(.upsert(row))
    await refresh()
  }

  /// Buổi bị xoá trên máy: tốt-nhất là phép max, không gỡ được tại chỗ —
  /// người gọi làm mới (`refresh`), và lớp phủ loại buổi này khỏi bản server.
  public func forget(sessionId: String) {
    log.record(.delete(id: sessionId, at: nil))
  }

  /// Buổi vừa chốt thành lịch sử (`sets` trong hàng outbox).
  public func absorb(setsJSON: JSONValue?) async {
    let merged = PersonalRecords.bests(from: PersonalRecords.sets(fromJSON: setsJSON), into: bests ?? [:])
    bests = merged
    try? await cache.save(userId: userId, merged)
  }
}
