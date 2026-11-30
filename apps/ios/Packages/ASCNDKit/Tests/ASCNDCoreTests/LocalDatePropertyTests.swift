@testable import ASCNDCore
import Foundation
import Testing

/// Test thuộc tính lô 2 (Kiệt giao 29/11, #527): `LocalDate` và cửa sổ ngày theo múi giờ.
///
/// - **L1–L4: vét cạn mọi ngày 1600–2400.** `daysSinceEpoch` ↔ y/m/d hai chiều, `description` ↔
///   `init?(String)`, `mondayIndex` khớp `Calendar` của Foundation, `weekStart` là thứ Hai chứa ngày
///   ấy (KOA-T21: trước có bản chép tay theo Chủ nhật = 0), thứ tự khớp số ngày.
/// - **L5: ngày không có thật bị từ chối** (30/02, 29/02 năm không nhuận, 1900 không nhuận, 2000 nhuận).
/// - **W1–W3: mọi múi × mọi lần đổi giờ 2024–2027** (#233, Lord Howe): hai cách tính "ngày của
///   thời điểm t" độc lập phải khớp — `LocalDate(t, in:)` (số học trên độ lệch múi) và cửa sổ
///   `DailyLog.dayRange` (nửa đêm của `Calendar`). Cửa sổ liền nhau, dài đúng 24 giờ trừ phần đổi giờ.
@Suite struct LocalDatePropertyTests {
  static let first = LocalDate("1600-01-01")!.daysSinceEpoch
  static let last = LocalDate("2400-12-31")!.daysSinceEpoch

  // MARK: L1–L4

  @Test func everyDayRoundTripsAndMatchesFoundation() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    var prev: LocalDate?
    var failures = 0
    for n in Self.first...Self.last {
      let d = LocalDate(daysSinceEpoch: n)
      var ok = d.daysSinceEpoch == n  // L1
      ok = ok && LocalDate(d.description) == d  // L2
      ok = ok && (1...12).contains(d.month) && (1...LocalDate.daysIn(month: d.month, year: d.year)).contains(d.day)
      if let p = prev {
        // L1: ngày kế tiếp đúng lịch (sang tháng / năm).
        let next = p.day < LocalDate.daysIn(month: p.month, year: p.year)
          ? (p.year, p.month, p.day + 1) : p.month < 12 ? (p.year, p.month + 1, 1) : (p.year + 1, 1, 1)
        ok = ok && (d.year, d.month, d.day) == next && p < d
      }
      // L3: thứ khớp Foundation (Chủ nhật = 1 … Thứ Bảy = 7) — lấy mẫu mỗi 13 ngày cho nhanh, đủ phủ 7 thứ.
      if n % 13 == 0 {
        let date = Date(timeIntervalSince1970: TimeInterval(n) * 86_400)
        let c = utc.dateComponents([.year, .month, .day, .weekday], from: date)
        ok = ok && c.year == d.year && c.month == d.month && c.day == d.day
        ok = ok && (c.weekday! + 5) % 7 == d.mondayIndex
      }
      // L1: thời điểm UTC đầu và cuối ngày (cả trước 1970: chia phải làm tròn xuống).
      let utcZone = utc.timeZone
      ok = ok && LocalDate(EpochMillis(Int64(n) * 86_400_000), in: utcZone) == d
      ok = ok && LocalDate(EpochMillis(Int64(n + 1) * 86_400_000 - 1), in: utcZone) == d
      // L4: thứ Hai của tuần.
      let w = d.weekStart
      ok = ok && w.mondayIndex == 0 && w <= d && d.daysSinceEpoch - w.daysSinceEpoch < 7
      if !ok {
        failures += 1
        if failures <= 5 { Issue.record("L1–L4: ngày \(n) → \(d)") }
      }
      prev = d
    }
    #expect(failures == 0, "L1–L4: \(failures) ngày sai")
  }

  // MARK: L5

  @Test(arguments: [
    "2023-02-29", "1900-02-29", "2100-02-29", "2026-02-30", "2026-04-31", "2026-13-01", "2026-00-10",
    "2026-01-00", "2026-1-01", "26-01-01", "2026-01-01T00", "2026/01/01", "+026-01-01", "2026-01- 1", "",
  ])
  func impossibleDatesAreRejected(text: String) {
    #expect(LocalDate(text) == nil, "L5: nhận \(text)")
  }

  @Test(arguments: ["2024-02-29", "2000-02-29", "1600-02-29", "2026-12-31", "0001-01-01"])
  func realDatesAreAccepted(text: String) {
    #expect(LocalDate(text)?.description == text, "L5: từ chối \(text)")
  }

  // MARK: W1–W3

  /// Mọi lần đổi độ lệch (DST hay đổi luật) của một múi trong 2024–2027.
  static func transitions(_ tz: TimeZone) -> [Date] {
    var out: [Date] = []
    var t = Date(timeIntervalSince1970: 1_704_067_200)  // 2024-01-01
    let end = Date(timeIntervalSince1970: 1_830_297_600)  // 2028-01-01
    while let n = tz.nextDaylightSavingTimeTransition(after: t), n < end, out.count < 20 {
      out.append(n)
      t = n
    }
    return out
  }

  struct Mismatch: CustomStringConvertible {
    let zone: String
    let what: String
    var description: String { "\(zone): \(what)" }
  }

  /// Kiểm ba ngày quanh một thời điểm; trả các chỗ lệch.
  static func check(_ tz: TimeZone, around t: Date) -> [Mismatch] {
    var out: [Mismatch] = []
    let id = tz.identifier
    let center = LocalDate(EpochMillis(t), in: tz)
    for d in (-1...1).map({ center.adding(days: $0) }) {
      let start = DailyLog.midnight(d, tz), end = DailyLog.midnight(d.adding(days: 1), tz)
      // W2: cửa sổ dài đúng 24 giờ trừ phần độ lệch thay đổi. Múi đổi giờ đúng 00:00 (Cairo, Havana,
      // Asuncion…) không có nửa đêm: mốc là giờ hợp lệ đầu tiên (01:00), và chỉ được như vậy ngay
      // sau một khoảng trống giờ.
      func offset(_ m: EpochMillis) -> Int64 { Int64(tz.secondsFromGMT(for: m.date)) * 1000 }
      func tod(_ m: EpochMillis) -> Int64 { ((m.millis + offset(m)) % 86_400_000 + 86_400_000) % 86_400_000 }
      for m in [start, end] where tod(m) != 0 {
        let gap = offset(m) - offset(EpochMillis(m.millis - 1))
        if gap <= 0 || tod(m) > gap {
          out.append(Mismatch(zone: id, what: "W2 mốc \(m.millis) lúc \(tod(m)) ms mà không sau khoảng trống giờ"))
        }
      }
      let expected = 86_400_000 - (offset(end) - offset(start)) - tod(start) + tod(end)
      if end.millis - start.millis != expected {
        out.append(Mismatch(zone: id, what: "W2 ngày \(d) dài \(end.millis - start.millis) ms, chờ \(expected)"))
      }
      // W1: hai đầu cửa sổ thuộc đúng ngày.
      if LocalDate(start, in: tz) != d {
        out.append(Mismatch(zone: id, what: "W1 nửa đêm \(d) (\(start.millis)) là ngày \(LocalDate(start, in: tz))"))
      }
      if LocalDate(EpochMillis(end.millis - 1), in: tz) != d {
        out.append(Mismatch(zone: id, what: "W1 cuối ngày \(d) là ngày \(LocalDate(EpochMillis(end.millis - 1), in: tz))"))
      }
      // W3: trong cửa sổ, mỗi 15 phút, ngày của t luôn là d.
      var s = start.millis
      while s < end.millis {
        if LocalDate(EpochMillis(s), in: tz) != d {
          out.append(Mismatch(zone: id, what: "W3 \(s) trong cửa sổ \(d) mà là ngày \(LocalDate(EpochMillis(s), in: tz))"))
          break
        }
        s += 900_000
      }
    }
    // Cửa sổ trả ra cho query khớp nửa đêm.
    let w = DailyLog.dayRange(center, in: tz)
    if w.start != WorkoutSessionRecord.iso8601(DailyLog.midnight(center, tz)) || w.end != DailyLog.dayRange(center.adding(days: 1), in: tz).start {
      out.append(Mismatch(zone: id, what: "W2 dayRange \(center) không liền với ngày sau"))
    }
    return out
  }

  /// Múi mà nửa đêm có HAI lần (lùi giờ đúng 00:00 → 23:00): `Calendar` chọn lần đầu, còn
  /// `LocalDate` coi giờ lặp lại là hôm trước. Ghim từng múi: một múi mới vào / ra danh sách này
  /// là tin cần đọc, không phải chuyện chỉnh số.
  static func midnightRepeats(_ tz: TimeZone, at t: Date) -> Bool {
    let before = tz.secondsFromGMT(for: t.addingTimeInterval(-1)), after = tz.secondsFromGMT(for: t)
    guard after < before else { return false }
    let localAfter = Int64(t.timeIntervalSince1970) + Int64(after)
    return ((localAfter % 86_400) + 86_400) % 86_400 >= Int64(86_400 - (before - after))
  }

  @Test func dayWindowsAgreeWithLocalDateInEveryZone() {
    var mismatches: [Mismatch] = []
    var repeating: Set<String> = []
    var checked = 0
    for id in TimeZone.knownTimeZoneIdentifiers {
      guard let tz = TimeZone(identifier: id) else { continue }
      let ts = Self.transitions(tz)
      // Múi không đổi giờ: vẫn kiểm vài ngày thường.
      for t in ts.isEmpty ? [Date(timeIntervalSince1970: 1_780_000_000)] : ts {
        checked += 1
        let found = Self.check(tz, around: t)
        if found.isEmpty { continue }
        if Self.midnightRepeats(tz, at: t) {
          repeating.insert(id)
        } else {
          mismatches += found
        }
      }
    }
    #expect(checked > 400)
    #expect(mismatches.isEmpty, "W1–W3: \(mismatches.count) chỗ lệch, ví dụ \(mismatches.prefix(5))")
    // Phản ví dụ đã biết, ghim lại: lùi giờ lúc nửa đêm. Chỉ cho phép trong tập này.
    let known: Set<String> = Self.knownMidnightRepeat
    #expect(repeating.isSubset(of: known), "múi mới có nửa đêm lặp: \(repeating.subtracting(known).sorted())")
  }

  /// Đo 29/11 (tzdata của Foundation trên Linux, 442 múi, 1457 lần đổi giờ 2024–2027): không múi nào
  /// lùi giờ đúng nửa đêm trong giai đoạn này, nên tập rỗng. Có múi mới vào đây thì đọc trước khi thêm.
  static let knownMidnightRepeat: Set<String> = []
}
