@testable import ASCNDCore
import Foundation
import Testing

/// RDY-01: backfill 28 ngày HRV / nhịp tim nghỉ / giấc ngủ khi cấp quyền —
/// dedupe theo id ổn định, thiếu dữ liệu là vắng mặt (không chấm 0), ghi tay
/// thắng từng đêm, và nền đủ ngay ngày đầu thay vì chờ ≥7 ngày.
struct HealthBackfillTests {
  static let utc = TimeZone(identifier: "UTC")!
  static let day: Int64 = 86_400_000
  /// 2026-12-21T09:00Z.
  static let now = EpochMillis(iso8601: "2026-12-21T09:00:00.000Z")!

  private func reading(_ value: Double, daysAgo: Int, uuid: String) -> HealthData.Reading {
    HealthData.Reading(value: value, at: Self.now - Int64(daysAgo) * Self.day, uuid: uuid)
  }

  @Test func historyRowsDedupeAndDropInvalid() {
    let rows = HealthData.biometricHistoryRows(
      hr: [reading(55, daysAgo: 2, uuid: "r2"), reading(54, daysAgo: 1, uuid: "r1"),
           reading(55, daysAgo: 2, uuid: "r2"), reading(0, daysAgo: 0, uuid: "r0"),
           reading(.nan, daysAgo: 0, uuid: "rn"), reading(56, daysAgo: 0, uuid: "")],
      hrv: [reading(60, daysAgo: 2, uuid: "h2"), reading(-3, daysAgo: 1, uuid: "h1")])
    #expect(rows.map(\.externalId) == ["hk:r2", "hk:h2", "hk:r1"])
    #expect(rows.allSatisfy { ($0.hrBpm ?? 1) > 0 && ($0.hrvSdnnMs ?? 1) > 0 })
  }

  /// Một loại bị từ chối quyền = mảng rỗng; loại còn lại vẫn chảy, không bịa số.
  @Test func missingKindStaysAbsent() {
    let rows = HealthData.biometricHistoryRows(hr: [reading(55, daysAgo: 1, uuid: "r1")], hrv: [])
    #expect(rows.count == 1)
    #expect(rows.first?.hrvSdnnMs == nil)
    #expect(HealthData.biometricHistoryRows(hr: [], hrv: []).isEmpty)
  }

  private func sleepSample(daysAgo: Int, value: Int = 1) -> HealthData.SleepSample {
    // Ngủ 22:00 hôm trước → 06:00 ngày `daysAgo` (UTC).
    let wake = EpochMillis(iso8601: "2026-12-21T06:00:00.000Z")! - Int64(daysAgo) * Self.day
    return HealthData.SleepSample(start: wake - 8 * 3_600_000, end: wake, value: value, externalUUID: nil)
  }

  @Test func nightsSplitsClustersAndSkipsMissing() {
    let nights = HealthData.nights([
      sleepSample(daysAgo: 0), sleepSample(daysAgo: 1), sleepSample(daysAgo: 3),
      sleepSample(daysAgo: 5, value: 0),  // chỉ inBed: không thành giấc 0 phút
    ])
    #expect(nights.count == 3)
    #expect(nights.allSatisfy { $0.asleepMin == 480 })
    #expect(Set(nights.map(\.externalId)).count == 3)
    #expect(HealthData.lastNight([sleepSample(daysAgo: 0), sleepSample(daysAgo: 1)])?.waketime
      == nights.last?.waketime)
    // Cụm cuối chỉ inBed (cách đêm thật > 90′): lastNight giữ semantics cũ
    // là nil (golden), trong khi backfill vẫn giữ đêm thật trước đó.
    let trailing = HealthData.SleepSample(
      start: Self.now + 3_600_000, end: Self.now + 2 * 3_600_000, value: 0, externalUUID: nil)
    #expect(HealthData.lastNight([sleepSample(daysAgo: 0), trailing]) == nil)
    #expect(HealthData.nights([sleepSample(daysAgo: 0), trailing]).count == 1)
  }

  @Test func backfillWindowIs28LocalDays() {
    let w = HealthData.windows(now: Self.now, in: Self.utc)
    #expect(w.backfillSince == EpochMillis(iso8601: "2026-11-24T00:00:00.000Z"))
    #expect(w.backfillSleepSince == w.backfillSince - Self.day)
    #expect(HealthData.backfillDays == 28)
  }

  @Test func shouldBackfillMatrix() {
    #expect(HealthSync.shouldBackfill(state: nil, currentEarliestMillis: nil))
    let unlimited = HealthSync.BackfillState(earliestMillis: 0, kinds: [.hrv, .rhr, .sleep])
    #expect(!HealthSync.shouldBackfill(state: unlimited, currentEarliestMillis: nil))
    #expect(!HealthSync.shouldBackfill(state: unlimited, currentEarliestMillis: 123))
    let limited = HealthSync.BackfillState(earliestMillis: 1_000, kinds: [.rhr, .sleep])
    #expect(!HealthSync.shouldBackfill(state: limited, currentEarliestMillis: 1_000))
    #expect(!HealthSync.shouldBackfill(state: limited, currentEarliestMillis: 2_000))
    // Cửa sổ mở rộng (ngày sớm nhất lùi / hết giới hạn) → backfill lại.
    #expect(HealthSync.shouldBackfill(state: limited, currentEarliestMillis: 500))
    #expect(HealthSync.shouldBackfill(state: limited, currentEarliestMillis: nil))
    // Loại dữ liệu mới xuất hiện sau khi cấp thêm quyền → backfill lại.
    #expect(HealthSync.needsBackfill(state: limited, afterSeeing: [.hrv]))
    #expect(!HealthSync.needsBackfill(state: limited, afterSeeing: [.rhr, .sleep]))
    #expect(HealthSync.BackfillState(encoded: limited.encoded) == limited)
    #expect(HealthSync.BackfillState(encoded: "junk") == nil)
  }

  /// Ngày đầu đã đủ nền: 27 ngày lịch sử + hôm nay → HRV/RHR được chấm;
  /// chỉ 6 ngày lịch sử → hai chiều vắng mặt, không chấm khi thiếu dữ liệu.
  @Test func baselineReadyOnDayOneOnlyWithEnoughHistory() {
    func input(historyDays: Int) -> ReadinessInput {
      ReadinessInput(
        hrvToday: 60, rhrToday: 55, sleepMinLastNight: 480, sleepTargetMin: 480, sleepDebt7dMin: 0,
        trainingLoad7d: 0, trainingLoad28d: 0, trainingDays28d: nil, sorenessToday: nil, illness: false,
        painFlagMax: nil, hrvHistory28d: Array(repeating: 60.0, count: historyDays),
        rhrHistory28d: Array(repeating: 55.0, count: historyDays))
    }
    let full = ReadinessEngine.compute(input(historyDays: 27))
    #expect(full?.subscores["hrv"] != nil)
    #expect(full?.subscores["rhr"] != nil)
    #expect(full?.confidence == .high)
    let short = ReadinessEngine.compute(input(historyDays: 6))
    #expect(short?.subscores["hrv"] == nil)
    #expect(short?.subscores["rhr"] == nil)
  }

  /// Một lượt backfill trọn: nhiều đêm + nhiều mẫu, trùng lặp bị dedupe,
  /// đêm ghi tay thắng, ngày lịch sử được dựng lại, chạy lại cùng id.
  @Test func syncWritesHistoryOncePerIdentity() async throws {
    let store = HealthSyncTests.Store()
    let bio = HealthData.biometricHistoryRows(
      hr: (0...9).map { reading(55, daysAgo: $0, uuid: "r\($0)") },
      hrv: (0...9).map { reading(60, daysAgo: $0, uuid: "h\($0)") })
    let nights = HealthData.nights((0...9).map { sleepSample(daysAgo: $0) })
    // Đêm 2 ngày trước đã có bản ghi tay → bản Health của đêm ấy bị bỏ.
    let manualBed = nights[7].bedtime
    store.tables["sleep_logs"] = [.object([
      "user_id": .string("u1"), "id": .string("m"), "source": .string("manual"),
      "bedtime": .string(manualBed), "external_id": .null,
    ])]
    func snapshot() -> HealthSync.Snapshot {
      HealthSync.Snapshot(
        bio: bio + bio, steps: nil, activeKcal: nil, exerciseMinutes: nil, sleep: nights.last,
        workouts: [], stepDays: [], sleepHistory: nights + nights)
    }
    try await HealthSync.run(snapshot(), userId: "u1", lang: "en", store: store, now: Self.now, in: Self.utc)
    let bioRows = store.upserts.first { $0.table == "biometric_samples" }?.rows ?? []
    #expect(bioRows.count == 20)
    #expect(Set(bioRows.compactMap { $0["external_id"]?.stringValue }).count == 20)
    let sleepRows = store.upserts.first { $0.table == "sleep_logs" }?.rows ?? []
    #expect(sleepRows.count == 9, "10 đêm trừ 1 đêm ghi tay thắng")
    #expect(!sleepRows.contains { $0["bedtime"]?.stringValue == manualBed })
    let rebuilt = Set((store.tables["daily_logs"] ?? []).compactMap { $0["date"]?.stringValue })
    #expect(rebuilt.contains("2026-12-12"))
    #expect(rebuilt.contains("2026-12-21"))

    // Đồng bộ lại: cùng tập external_id, không nhân đôi danh tính.
    let store2 = HealthSyncTests.Store()
    try await HealthSync.run(snapshot(), userId: "u1", lang: "en", store: store2, now: Self.now, in: Self.utc)
    let ids1 = Set(bioRows.compactMap { $0["external_id"]?.stringValue })
    let ids2 = Set((store2.upserts.first { $0.table == "biometric_samples" }?.rows ?? [])
      .compactMap { $0["external_id"]?.stringValue })
    #expect(ids1 == ids2)
  }
}
