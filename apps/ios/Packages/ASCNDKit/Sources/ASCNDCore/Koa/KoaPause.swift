import Foundation

/// A pause with a return date (illness, travel, recovery): no training reminders and no penalties while
/// paused.
///
/// Tạm nghỉ có hẹn ngày quay lại (Koa Ecosystem V2, Kiệt duyệt 02/11): ốm, đi xa, cần hồi phục.
/// Trong lúc nghỉ: không nhắc tập, phòng Koa không bám bụi, Daily Plan chỉ gợi việc nhẹ, Tuần của
/// Koa không tính những ngày ấy, Nhịp 30 ngày gọi tên là "tạm nghỉ". Hết hẹn thì tự hết, không cần
/// bấm gì; Koa chào như một lần quay lại.
public struct KoaPause: Sendable, Hashable, Codable {
  public static let maxDays = 14

  public let start: LocalDate
  /// Ngày nghỉ cuối cùng (tính cả ngày này).
  public let last: LocalDate

  /// Nghỉ `days` ngày tính từ `today`, giới hạn 1…`maxDays`.
  public init(from today: LocalDate, days: Int) {
    start = today
    last = today.adding(days: min(Self.maxDays, max(1, days)) - 1)
  }

  public init(start: LocalDate, last: LocalDate) {
    self.start = start
    self.last = max(start, min(last, start.adding(days: Self.maxDays - 1)))
  }

  /// Đợt đọc từ server: GIỮ độ dài thật (KOA-T54 (6): trước kẹp lặng lẽ về `maxDays`, một đợt 20 ngày đặt ở máy
  /// khác mất 6 ngày nghỉ — Tuần của Koa, Nhịp 30 ngày đếm sai). Trần `maxDays` chỉ cho đợt người dùng tạo mới.
  /// `nil` khi ngày cuối trước ngày đầu.
  public init?(stored start: LocalDate, last: LocalDate) {
    guard last >= start else { return nil }
    self.start = start
    self.last = last
  }

  public func contains(_ day: LocalDate) -> Bool { day >= start && day <= last }
  /// KOA-T54 (6): đang nghỉ khi hôm nay NẰM TRONG đợt (trước chỉ xét ngày cuối — đợt chưa bắt đầu cũng "đang nghỉ").
  public func active(on today: LocalDate) -> Bool { contains(today) }
  /// Ngày đầu tiên tập lại.
  public var returnDay: LocalDate { last.adding(days: 1) }
  public func daysLeft(from today: LocalDate) -> Int { max(0, last.daysSinceEpoch - today.daysSinceEpoch + 1) }

  /// Kết thúc sớm: hôm nay là ngày quay lại, không tính là ngày nghỉ.
  public func ended(on today: LocalDate) -> KoaPause? {
    today <= start ? nil : KoaPause(start: start, last: today.adding(days: -1))
  }
}

extension ReminderContext {
  /// Ngày đang tạm nghỉ không có lời nhắc tập (cả lời nhắc của Koa).
  public func paused(_ pause: KoaPause?, today: LocalDate) -> ReminderContext {
    guard let pause, pause.active(on: today) else { return self }
    var ctx = self
    var planned = ctx.plannedByOffset ?? [:]
    for offset in 0..<14 where pause.contains(today.adding(days: offset)) { planned[offset] = false }
    ctx.plannedByOffset = planned
    return ctx
  }
}

/// The `koa_pauses` table: one row per person, overwritten, never deleted.
///
/// Bảng `koa_pauses` (migration `20261103120000`, deploy 03/11 khi Kiệt duyệt): mỗi người một
/// dòng, ghi đè. Không xoá: kết thúc sớm là ghi một đợt đã qua.
public enum KoaPauseSync {
  public static let table = "koa_pauses"

  public static func query(userId: String) -> RowQuery {
    RowQuery(table: table, columns: "starts_on,ends_on", filters: [.eq("user_id", .string(userId))], limit: 1)
  }

  public static func decode(_ row: JSONValue?) -> KoaPause? {
    guard let s = row?["starts_on"]?.stringValue.flatMap(LocalDate.init),
      let e = row?["ends_on"]?.stringValue.flatMap(LocalDate.init)
    else { return nil }
    return KoaPause(stored: s, last: e)
  }

  /// `nil` = không nghỉ: ghi một ngày đã qua để dòng cũ hết hiệu lực.
  public static func row(_ pause: KoaPause?, userId: String, today: LocalDate) -> [String: JSONValue] {
    let p = pause ?? KoaPause(start: today.adding(days: -1), last: today.adding(days: -1))
    return [
      "user_id": .string(userId), "starts_on": .string(p.start.description), "ends_on": .string(p.last.description),
    ]
  }
}

/// Past pauses in the last `keepDays` days, including the current one.
///
/// Các đợt tạm nghỉ trong `keepDays` ngày gần nhất, cả đợt đang có (03/11). Đợt đã qua vẫn là
/// ngày nghỉ: Nhịp 30 ngày ghi "tạm nghỉ", phòng Koa không tính bụi cho những ngày ấy, Tuần của
/// Koa không tính chúng vào đích. Trước đây chỉ nhớ đợt đang có, nên vừa quay lại là phòng bám
/// bụi cho đúng những ngày đã nghỉ.
public struct KoaPauseLog: Sendable, Hashable, Codable {
  /// Đủ cho Nhịp 30 ngày và bụi phòng (đọc 30 ngày), dư một tháng.
  public static let keepDays = 60

  /// Theo ngày bắt đầu, không chồng nhau.
  public private(set) var spells: [KoaPause]

  public init(_ spells: [KoaPause] = []) {
    self.spells = spells.sorted { $0.start < $1.start }
  }

  public func contains(_ day: LocalDate) -> Bool { spells.contains { $0.contains(day) } }

  /// Đặt đợt nghỉ mới từ `today`, hoặc kết thúc sớm (`nil`). Đợt đang có hay sắp tới dừng ở hôm qua;
  /// đợt đã qua giữ nguyên.
  public func setting(_ pause: KoaPause?, today: LocalDate) -> KoaPauseLog {
    var out = spells.compactMap { $0.last < today ? $0 : $0.ended(on: today) }
    if let pause { out.append(pause) }
    return KoaPauseLog(out).pruned(today: today)
  }

  /// Ghép đợt đang có đọc từ `koa_pauses` (đặt ở máy khác) nếu sổ chưa có.
  public func including(_ current: KoaPause?, today: LocalDate) -> KoaPauseLog {
    guard let current, !spells.contains(current) else { return self }
    return setting(current, today: current.start).pruned(today: today)
  }

  public func pruned(today: LocalDate) -> KoaPauseLog {
    KoaPauseLog(spells.filter { $0.last >= today.adding(days: -Self.keepDays) })
  }
}

/// The `koa_pause_log` table: one row per pause, keyed by (person, start day).
///
/// Bảng `koa_pause_log` (migration `20261104120000`, deploy 04/11 khi Kiệt duyệt): một dòng mỗi
/// đợt, khoá (người, ngày bắt đầu). Không xoá: đợt bị huỷ ngay hôm đầu ghi `ends_on` trước
/// `starts_on` và bị bỏ qua khi đọc. Đọc/ghi hỏng thì sổ nằm trên máy, gửi bù sau.
public enum KoaPauseLogSync {
  public static let table = "koa_pause_log"
  public static let conflict = "user_id,starts_on"

  public static func query(userId: String, today: LocalDate) -> RowQuery {
    RowQuery(
      table: table, columns: "starts_on,ends_on",
      filters: [
        .eq("user_id", .string(userId)),
        .gte("ends_on", .string(today.adding(days: -KoaPauseLog.keepDays).description)),
      ], limit: 100)
  }

  /// Mọi đợt từng có (không cắt 60 ngày): Gains tính lại từ đầu lịch sử nên đích tuần cũ có Tạm nghỉ phải
  /// giữ đúng mãi — cắt bớt thì thưởng đủ tuần cũ biến mất, Gains tụt (KOA-T20).
  public static func queryAll(userId: String) -> RowQuery {
    RowQuery(table: table, columns: "starts_on,ends_on", filters: [.eq("user_id", .string(userId))], limit: 1000)
  }

  /// Như `decode` nhưng giữ mọi đợt (cho Gains).
  public static func decodeAll(_ rows: [JSONValue]) -> KoaPauseLog {
    KoaPauseLog(rows.compactMap { r -> KoaPause? in
      guard let s = r["starts_on"]?.stringValue.flatMap(LocalDate.init),
        let e = r["ends_on"]?.stringValue.flatMap(LocalDate.init), e >= s
      else { return nil }
      return KoaPause(stored: s, last: e)
    })
  }

  /// Hợp hai sổ (server đầy đủ + máy): đợt nào có ở một bên thì giữ; trùng ngày bắt đầu thì lấy bên máy.
  public static func merged(_ server: KoaPauseLog, _ local: KoaPauseLog) -> KoaPauseLog {
    let mine = Set(local.spells.map(\.start))
    return KoaPauseLog(local.spells + server.spells.filter { !mine.contains($0.start) })
  }

  public static func decode(_ rows: [JSONValue], today: LocalDate) -> KoaPauseLog {
    let spells = rows.compactMap { r -> KoaPause? in
      guard let s = r["starts_on"]?.stringValue.flatMap(LocalDate.init),
        let e = r["ends_on"]?.stringValue.flatMap(LocalDate.init)
      else { return nil }
      return KoaPause(stored: s, last: e)
    }
    return KoaPauseLog(spells).pruned(today: today)
  }

  /// Dòng cần ghi để server đi từ `old` tới `new`: đợt mới hay đổi ngày cuối, và đợt đã bị huỷ.
  public static func rows(from old: KoaPauseLog, to new: KoaPauseLog, userId: String) -> [[String: JSONValue]] {
    func row(_ start: LocalDate, _ last: LocalDate) -> [String: JSONValue] {
      ["user_id": .string(userId), "starts_on": .string(start.description), "ends_on": .string(last.description)]
    }
    let kept = Set(new.spells.map(\.start))
    let changed = new.spells.filter { !old.spells.contains($0) }.map { row($0.start, $0.last) }
    let cancelled = old.spells.filter { !kept.contains($0.start) }.map { row($0.start, $0.start.adding(days: -1)) }
    return changed + cancelled
  }

  /// Dòng cần gửi khi đẩy sổ trên máy (`local`, đã cắt 60 ngày) so với bản đã gửi lần cuối (`synced`).
  /// `synced` cắt theo CÙNG mốc trước khi so: đợt chỉ rơi khỏi sổ máy vì đã cũ KHÔNG phải đợt bị huỷ —
  /// trước đây bị gửi lên như huỷ (ghi đè `ends_on`), Gains tính lại mất thưởng đủ tuần cũ (Devin #1002).
  public static func pushRows(synced: KoaPauseLog, local: KoaPauseLog, today: LocalDate, userId: String) -> [[String: JSONValue]] {
    rows(from: synced.pruned(today: today), to: local, userId: userId)
  }

  /// Toàn bộ sổ, để gửi lại khi lần trước chưa gửi được (ghi đè theo khoá, gửi lại không sao).
  public static func rows(_ log: KoaPauseLog, userId: String) -> [[String: JSONValue]] {
    rows(from: KoaPauseLog(), to: log, userId: userId)
  }
}
