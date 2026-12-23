@testable import ASCNDCore
import Foundation
import Testing

/// RDY-02: chip đau cơ / ốm một chạm — tín hiệu vào điểm + kế hoạch thật,
/// đau cơ không bị bỏ qua khi không có tải, không hỏi lặp, ghi không xoá số đo.
struct SorenessCheckInTests {
  static func input(
    sleep: Double = 480, load7d: Double = 0, load28d: Double = 0, days: Double? = nil,
    soreness: Double? = nil, ill: Bool = false
  ) -> ReadinessInput {
    ReadinessInput(
      hrvToday: nil, rhrToday: nil, sleepMinLastNight: sleep, sleepTargetMin: 480, sleepDebt7dMin: 0,
      trainingLoad7d: load7d, trainingLoad28d: load28d, trainingDays28d: days, sorenessToday: soreness,
      illness: ill, painFlagMax: nil, hrvHistory28d: [], rhrHistory28d: [])
  }

  // MARK: Engine — soreness không phụ thuộc tải

  /// Không tải đo được: đau nhiều vẫn trừ điểm ngay (trước RDY-02: không đổi).
  @Test func highSorenessLowersScoreWithoutAnyLoad() throws {
    let base = try #require(ReadinessEngine.compute(Self.input()))
    let sore = try #require(ReadinessEngine.compute(Self.input(soreness: 8)))
    #expect(base.score == 100)
    #expect(sore.score == 74)
    #expect(sore.status == .yellow)
    #expect(sore.subscores["load"] == nil)
  }

  /// Vừa (5) trừ 3; nhẹ (2) và ngưỡng 4 không trừ — chủ đích, copy nói rõ.
  @Test func moderateSorenessCostsThreeLightCostsNothing() throws {
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 5))).score == 97)
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 2))).score == 100)
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 4))).score == 100)
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 10))).score == 74)
  }

  /// Có tải: chỉ trừ một lần — điểm tải giữ nguyên, tổng trừ đúng một lần.
  @Test func sorenessIsNotSubtractedTwiceWithLoad() throws {
    let base = try #require(ReadinessEngine.compute(
      Self.input(load7d: 700, load28d: 2800, days: 28)))
    let sore = try #require(ReadinessEngine.compute(
      Self.input(load7d: 700, load28d: 2800, days: 28, soreness: 6)))
    #expect(sore.subscores["load"] == base.subscores["load"])
    #expect(base.score - sore.score == 6)
  }

  /// Đau cơ một mình không bịa điểm; ốm vẫn chặn 35 và thắng đau cơ.
  @Test func sorenessAloneMakesNoScoreAndIllnessStillCaps() throws {
    #expect(ReadinessEngine.compute(Self.input(sleep: 0, soreness: 8)) == nil)
    let ill = try #require(ReadinessEngine.compute(Self.input(soreness: 8, ill: true)))
    #expect(ill.score == 35)
    #expect(ill.status == .red)
  }

  /// Giá trị hỏng ngoài thang không kéo điểm âm / không sập.
  @Test func corruptSorenessIsClampedOrIgnored() throws {
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 99))).score == 74)
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: .nan))).score == 100)
    #expect(try #require(ReadinessEngine.compute(Self.input(soreness: 0))).score == 100)
  }

  // MARK: Chip mapping + không hỏi lặp

  @Test func chipLevelsMapToTheTenPointScale() {
    #expect(SorenessCheckIn.Level.light.value == 2)
    #expect(SorenessCheckIn.Level.moderate.value == 5)
    #expect(SorenessCheckIn.Level.high.value == 8)
    #expect(SorenessCheckIn.Level.fine.value == 1)
    #expect(SorenessCheckIn.level(forSoreness: 1) == .fine)
    #expect(SorenessCheckIn.level(forSoreness: 2) == .light)
    #expect(SorenessCheckIn.level(forSoreness: 3) == .light)
    #expect(SorenessCheckIn.level(forSoreness: 4) == .moderate)
    #expect(SorenessCheckIn.level(forSoreness: 6) == .moderate)
    #expect(SorenessCheckIn.level(forSoreness: 7) == .high)
    #expect(SorenessCheckIn.level(forSoreness: 10) == .high)
    #expect(SorenessCheckIn.level(forSoreness: nil) == nil)
    #expect(SorenessCheckIn.level(forSoreness: 0) == nil)
    #expect(SorenessCheckIn.level(forSoreness: .nan) == nil)
    // Mức "nhiều" chạm ngưỡng hạ cường độ của Daily Plan; "vừa" thì chưa.
    #expect(Double(SorenessCheckIn.Level.high.value) >= DailyPlan.Recovery.highSorenessThreshold)
    #expect(Double(SorenessCheckIn.Level.moderate.value) < DailyPlan.Recovery.highSorenessThreshold)
  }

  @Test func answeredTodayIsNotAskedAgain() {
    #expect(!SorenessCheckIn.answered(soreness: nil, ill: false))
    #expect(SorenessCheckIn.answered(soreness: 2, ill: false))
    #expect(SorenessCheckIn.answered(soreness: nil, ill: true))
    #expect(!SorenessCheckIn.answered(soreness: .nan, ill: false))
  }

  /// Một chạm giữ nửa còn lại: chọn đau cơ không xoá ốm, bật/tắt ốm không xoá đau cơ.
  @Test func oneTapPreservesTheOtherHalf() {
    let a = SorenessCheckIn.applying(.soreness(.high), soreness: nil, ill: true)
    #expect(a.soreness == 8 && a.ill)
    let b = SorenessCheckIn.applying(.ill(true), soreness: 5, ill: false)
    #expect(b.soreness == 5 && b.ill)
    let c = SorenessCheckIn.applying(.ill(false), soreness: 8, ill: true)
    #expect(c.soreness == 8 && !c.ill)
  }

  // MARK: Ghi merge — không xoá số đo của ngày

  @Test func checkInRowPreservesManualMeasurements() {
    let existing: JSONValue = .object([
      "id": .string("old-1"), "source": .string("manual"), "hr_bpm": .number(58),
      "hrv_rmssd_ms": .number(62), "spo2_pct": .number(97), "soreness_1_10": .null,
      "illness_flag": .bool(false),
    ])
    let row = BiometricLog.checkInRow(
      existing: existing, id: "old-1", userId: "u1", at: EpochMillis(Int64(0)), soreness: 8, ill: false)
    #expect(row["hr_bpm"] == .number(58))
    #expect(row["hrv_rmssd_ms"] == .number(62))
    #expect(row["spo2_pct"] == .number(97))
    #expect(row["soreness_1_10"] == .number(8))
    #expect(row["source"] == .string("manual"))
  }
}

/// Kho giả cho chip: hàng hôm nay tuỳ chọn, ghi nhận upsert.
private final class ChipRows: RowStore, @unchecked Sendable {
  private let lock = NSLock()
  private let existing: [JSONValue]
  private var _upserts: [[String: JSONValue]] = []
  var upserts: [[String: JSONValue]] { lock.withLock { _upserts } }
  init(existing: [JSONValue] = []) { self.existing = existing }
  func select(_ q: RowQuery) async throws(RowStoreError) -> [JSONValue] {
    q.table == "biometric_samples" ? existing : []
  }
  func insert(_ table: String, _ row: [String: JSONValue]) async throws(RowStoreError) {}
  func update(_ table: String, _ row: [String: JSONValue], where filters: [RowQuery.Filter]) async throws(RowStoreError)
    -> Int
  { 1 }
  func upsert(_ table: String, _ rows: [[String: JSONValue]], onConflict: String) async throws(RowStoreError) {
    lock.withLock { _upserts += rows }
  }
}

private final class ChipQueue: PlanWriteStore, @unchecked Sendable {
  private let lock = NSLock()
  private var rows: [OutboxEntry] = []
  var entries: [OutboxEntry] { lock.withLock { rows } }
  func enqueue(_ entries: [OutboxEntry]) async throws { lock.withLock { rows += entries } }
  func pending(userId: String) async throws -> [OutboxEntry] { lock.withLock { rows } }
}

private struct ChipClock: WallClock {
  func now() -> Date { Date(timeIntervalSince1970: 1_791_610_200) }
}

@MainActor
struct SorenessCheckInLoggerTests {
  private static func make(_ rows: ChipRows, _ queue: ChipQueue? = ChipQueue()) -> BiometricLogger {
    BiometricLogger(
      userId: "u1", store: rows, outbox: queue, clock: ChipClock(),
      timeZone: TimeZone(identifier: "UTC")!, makeId: { "NEW-1" })
  }

  private static let manualToday: JSONValue = .object([
    "id": .string("old-1"), "source": .string("manual"), "date_time": .string("2026-10-10T01:00:00.000Z"),
    "hr_bpm": .number(58), "hrv_rmssd_ms": .number(62), "soreness_1_10": .number(5),
    "illness_flag": .bool(false),
  ])

  /// Chạm "nhiều": ghi đè đúng hàng tay, số đo giữ nguyên, trạng thái cập nhật.
  @Test func tapHighMergesIntoTodaysManualRow() async {
    let rows = ChipRows(existing: [Self.manualToday])
    let l = Self.make(rows)
    await l.loadCheckIn()
    #expect(l.checkIn?.soreness == 5 && l.checkIn?.ill == false)
    #expect(await l.submitCheckIn(.soreness(.high), online: true) == .saved)
    let r = rows.upserts.first
    #expect(r?["id"] == .string("old-1"))
    #expect(r?["hr_bpm"] == .number(58))
    #expect(r?["hrv_rmssd_ms"] == .number(62))
    #expect(r?["soreness_1_10"] == .number(8))
    #expect(l.checkIn?.soreness == 8)
  }

  /// Chạm "đang ốm" giữ đau cơ đã báo; chạm "đã khoẻ" cũng vậy. Đổi mức trong
  /// ngày ghi tiếp được (không bị cờ `done` của form chặn).
  @Test func illnessTapPreservesSorenessAndCanChangeAgain() async {
    let rows = ChipRows(existing: [Self.manualToday])
    let l = Self.make(rows)
    #expect(await l.submitCheckIn(.ill(true), online: true) == .saved)
    #expect(rows.upserts.last?["soreness_1_10"] == .number(5))
    #expect(rows.upserts.last?["illness_flag"] == .bool(true))
    #expect(await l.submitCheckIn(.ill(false), online: true) == .saved)
    #expect(rows.upserts.last?["soreness_1_10"] == .number(5))
    #expect(rows.upserts.last?["illness_flag"] == .bool(false))
  }

  /// Mất mạng: xếp hàng mới chỉ mang tự báo (không ghi đè số đo), dùng được ở outbox.
  @Test func offlineTapQueuesANewRow() async throws {
    let queue = ChipQueue()
    let l = Self.make(ChipRows(existing: [Self.manualToday]), queue)
    await l.loadCheckIn()
    #expect(await l.submitCheckIn(.soreness(.high), online: false) == .queued)
    let e = try #require(queue.entries.first)
    #expect(e.kind == BiometricLog.kind)
    #expect(BiometricLog.isRow(e))
    #expect(e.payload["soreness_1_10"] == .number(8))
    #expect(e.payload["hr_bpm"] == .null)
    #expect(l.checkIn?.soreness == 8)
  }
}
