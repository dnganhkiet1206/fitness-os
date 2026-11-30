@testable import ASCNDCore
import Foundation
import Testing

/// Dựng dữ liệu Phòng thí nghiệm của Koa từ các bảng (29/11): ngày thiếu số bị bỏ, không đoán.
struct KoaLabDataTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let d = LocalDate("2026-11-20")!

  @Test func nightsBelongToTheEveningTheyStart() {
    let rows: [JSONValue] = [
      .object(["bedtime": .string("2026-11-20T22:30:00Z")]),  // đêm 20, sớm
      .object(["bedtime": .string("2026-11-22T00:30:00Z")]),  // đêm 21, muộn
      .object(["bedtime": .string("2026-11-22T23:10:00Z")]),  // đêm 22, muộn…
      .object(["bedtime": .string("2026-11-22T21:00:00Z")]),  // …nhưng có bản ghi sớm hơn cùng đêm → sớm
      .object(["bedtime": .string("2026-11-23T14:00:00Z")]),  // ngủ trưa: bỏ
      .object(["bedtime": .null]),
    ]
    let n = KoaLabData.earlyNights(rows, in: Self.utc)
    #expect(n == [Self.d: true, Self.d.adding(days: 1): false, Self.d.adding(days: 2): true])
  }

  @Test func restWalksOnlyOnRealRestDays() {
    let week = KoaGains.Week(planned: [0], rest: [])  // thứ Hai có buổi
    let mon = LocalDate("2026-11-16")!
    let days = [
      KoaGains.Day(date: mon, personalRecord: false),  // T2 tập
      KoaGains.Day(date: mon.adding(days: 1), personalRecord: false, kind: .walk),  // T3 đi bộ
      KoaGains.Day(date: mon.adding(days: 3), personalRecord: false, kind: .walk),  // T5 đi bộ…
      KoaGains.Day(date: mon.adding(days: 3), personalRecord: false, kind: .cardio),  // …và chạy: không phải ngày nghỉ
      KoaGains.Day(date: mon.adding(days: 7), personalRecord: false, kind: .walk),  // T2 tuần sau: ngày có lịch
    ]
    let r = KoaLabData.restWalks(days, week: week)
    #expect(r[mon] == nil && r[mon.adding(days: 3)] == nil && r[mon.adding(days: 7)] == nil)
    #expect(r[mon.adding(days: 1)] == true && r[mon.adding(days: 2)] == false && r[mon.adding(days: 6)] == false)
  }

  @Test func samplesPairEachDayWithTheNextAndSkipMissingNumbers() {
    let logs: [JSONValue] = [
      .object(["date": .string("2026-11-20"), "protein_g": .number(150), "volume_load": .number(0), "readiness_score": .number(60)]),
      .object(["date": .string("2026-11-21"), "protein_g": .number(80), "volume_load": .number(5200), "readiness_score": .number(72)]),
      .object(["date": .string("2026-11-22"), "protein_g": .null, "volume_load": .null, "readiness_score": .number(55)]),
    ]
    let rows = KoaLabData.Rows(
      dailyLogs: logs, sleeps: [.object(["bedtime": .string("2026-11-20T22:00:00Z")])],
      biometrics: [
        .object(["hrv_rmssd_ms": .number(40), "date_time": .string("2026-11-21T07:00:00Z")]),
        .object(["hrv_rmssd_ms": .number(60), "date_time": .string("2026-11-21T08:00:00Z")]),
      ])
    let s = KoaLabData.samples(rows, gains: [], week: .none, proteinTargetG: 120, in: Self.utc)
    #expect(s[.earlySleepVolume] == [KoaLab.Sample(date: Self.d, condition: true, outcome: 5200)])
    #expect(s[.proteinReadiness] == [
      KoaLab.Sample(date: Self.d, condition: true, outcome: 72), KoaLab.Sample(date: Self.d.adding(days: 1), condition: false, outcome: 55),
    ])
    #expect(KoaLabData.hrvMeans(rows.biometrics, in: Self.utc) == [Self.d.adding(days: 1): 50])
    // chưa biết mục tiêu đạm → không có cặp đạm
    #expect(KoaLabData.samples(rows, gains: [], week: .none, proteinTargetG: nil, in: Self.utc)[.proteinReadiness] == nil)
  }
}
