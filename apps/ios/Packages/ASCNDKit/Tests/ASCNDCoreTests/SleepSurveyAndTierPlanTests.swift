import Testing

@testable import ASCNDCore

struct SleepSurveyTests {
  @Test func noScoreUntilAllThreeAnswered() {
    #expect(SleepSurvey().score(minutes: 460) == nil)
    #expect(SleepSurvey(latency: .under15, wakings: .never).score(minutes: 460) == nil)
    #expect(SleepSurvey(latency: .under15, wakings: .never).answered == 2)
  }

  @Test func perfectNightIsTen() {
    let s = SleepSurvey(latency: .under15, wakings: .never, rested: .fresh)
    #expect(s.score(minutes: 480) == 10)
    #expect(s.deductions(minutes: 480).isEmpty)
  }

  @Test func mockExampleIsSeven() {
    // Mock A: 15–30p (−1), 1–2 lần (−1), Ổn (−1), 7g40p.
    let s = SleepSurvey(latency: .from15to30, wakings: .oneOrTwo, rested: .okay)
    #expect(s.score(minutes: 460) == 7)
    #expect(s.deductions(minutes: 460) == [.latency(.from15to30), .wakings(.oneOrTwo), .rested(.okay)])
    #expect(SleepSurvey.Band(score: 7) == .good)
  }

  @Test func shortNightCostsOnePoint() {
    let s = SleepSurvey(latency: .under15, wakings: .never, rested: .fresh)
    #expect(s.score(minutes: 359) == 9)
    #expect(s.score(minutes: 360) == 10)
    #expect(s.deductions(minutes: 300) == [.shortNight])
  }

  @Test func worstNightClampsToOne() {
    let s = SleepSurvey(latency: .over60, wakings: .threePlus, rested: .veryTired)
    #expect(s.score(minutes: 200) == 1)
  }

  @Test func everyScoreHasABand() {
    for score in SleepSurvey.range {
      #expect(SleepSurvey.Band(score: score).range.contains(score))
    }
  }

  @Test func unansweredNightSavesNullQuality() {
    let span = SleepLog.Span(bed: EpochMillis(0), wake: EpochMillis(8 * 3_600_000), minutes: 480)
    let row = SleepLog.row(userId: "u", span: span, quality: nil, stages: [])
    #expect(row["quality"] == .null)
    let entry = SleepLog.entry(id: "a", userId: "u", row: row, createdAt: EpochMillis(1))
    #expect(SleepLog.isRow(entry))
  }

  @Test func ratedAverageSkipsUnratedNights() {
    func night(_ q: Double) -> SleepInsights.Night {
      SleepInsights.Night(
        id: "\(q)", bedtime: nil, waketime: nil, minutes: 480, deepH: 0, remH: 0, lightH: 0, stagesKnown: false,
        quality: q)
    }
    let s = SleepInsights.stats([night(8), night(0), night(.nan), night(6)], targetHours: 8)
    #expect(s?.avgRated == 7)
    #expect(SleepInsights.stats([night(0)], targetHours: 8)?.avgRated == nil)
  }
}

struct TierPlanTests {
  @Test func loggingIsNeverAFeature() {
    // Chỉ năm tính năng có khoá; ghi dữ liệu không nằm trong danh sách.
    #expect(PremiumFeature.allCases.count == 5)
  }

  @Test func tiersUnlockInOrder() {
    #expect(TierPlan.includes(.scanFood, tier: .plus))
    #expect(TierPlan.includes(.scanFood, tier: .max))
    #expect(!TierPlan.includes(.scanFood, tier: .free))
    #expect(!TierPlan.includes(.full3DLibrary, tier: .plus))
    #expect(TierPlan.includes(.full3DLibrary, tier: .max))
    #expect(TierPlan.access(.longTrends, tier: .free, usedThisWeek: 0) == .locked(upgrade: .plus))
    #expect(TierPlan.access(.longTrends, tier: .plus, usedThisWeek: 0) == .included)
    // Release cannot deliver the 3D library yet, so it must not be sold.
    #expect(!TierPlan.advertisedFeatures.contains(.full3DLibrary))
    #expect(TierPlan.advertisedFeatures.contains(.longTrends))
  }

  @Test func freeGetsThreeSharedAICallsAWeek() {
    #expect(TierPlan.access(.scanFood, tier: .free, usedThisWeek: 0) == .freeAllowance(remaining: 3))
    #expect(TierPlan.access(.bodyCheck, tier: .free, usedThisWeek: 2) == .freeAllowance(remaining: 1))
    #expect(TierPlan.access(.scanFood, tier: .free, usedThisWeek: 3) == .locked(upgrade: .plus))
    #expect(TierPlan.access(.weeklyAISummary, tier: .free, usedThisWeek: 0) == .locked(upgrade: .plus))
    #expect(TierPlan.access(.scanFood, tier: .plus, usedThisWeek: 99) == .included)
  }

  @Test func releaseDoesNotEnforceYet() {
    #expect(TierPlan.enforcedWhenStoreConfigured == true)
  }

  @Test func weekStartsMonday() throws {
    let fri = try #require(LocalDate("2026-12-04"))
    let mon = try #require(LocalDate("2026-11-30"))
    let sun = try #require(LocalDate("2026-12-06"))
    let nextMon = try #require(LocalDate("2026-12-07"))
    #expect(TierPlan.weekStart(fri) == mon)
    #expect(TierPlan.weekStart(mon) == mon)
    #expect(TierPlan.weekStart(sun) == mon)
    #expect(TierPlan.usedThisWeek([mon, fri, nextMon, mon.adding(days: -1)], today: sun) == 2)
  }

  @Test func hypotheticalPrices() {
    #expect(TierPlan.hypotheticalPrice(.free, .year) == nil)
    #expect(TierPlan.perMonth(yearPrice: 749_000) == 62_400)
    #expect(TierPlan.yearlySaving(.plus) == 37)
    #expect(TierPlan.yearlySaving(.max) == 34)
  }
}

struct RememberedTierTests {
  private let day: Int64 = 86_400_000
  private let last = RememberedTier(userId: "a", tier: .plus, readAt: EpochMillis(0))

  @Test func aLostConnectionKeepsThePlanForAWeek() {
    #expect(RememberedTier.fallback(last, userId: "a", now: EpochMillis(7 * day)) == .plus)
    #expect(RememberedTier.fallback(last, userId: "a", now: EpochMillis(7 * day + 1)) == .free)
  }

  @Test func neverForAnotherAccountAnEarlierClockOrNoAnswer() {
    #expect(RememberedTier.fallback(last, userId: "b", now: EpochMillis(day)) == .free)
    #expect(RememberedTier.fallback(last, userId: nil, now: EpochMillis(day)) == .free)
    #expect(RememberedTier.fallback(last, userId: "a", now: EpochMillis(-1)) == .free)
    #expect(RememberedTier.fallback(nil, userId: "a", now: EpochMillis(day)) == .free)
  }
}
