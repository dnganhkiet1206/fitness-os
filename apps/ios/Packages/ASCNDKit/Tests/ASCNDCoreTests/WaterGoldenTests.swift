import ASCNDCore
import Foundation
import Testing

/// Golden nước uống (#527 Phase 3): `Fixtures/water-golden.json` là output của
/// CHÍNH `units.ts`, `water-scale.ts`, `water-presets.ts` của RN và các biểu
/// thức hiển thị của `water.tsx` / `water-chart.tsx` trên hàm RN thật
/// (`apps/ios/tools/water-golden/gen.mjs`; bước cổng `verify.sh` sinh lại và so
/// từng byte). Expected KHÔNG sửa tay cho xanh.
struct WaterGoldenTests {
  struct Golden: Decodable {
    struct Volume: Decodable { let ml: Double; let unit: String; let out: Double }
    struct ToMl: Decodable { let value: Double; let unit: String; let out: Int }
    struct Scale: Decodable { let needMl: Double; let unit: String; let ml: Int; let display: Double }
    struct Axis: Decodable { let value: Double; let unit: String; let out: String }
    struct Screen: Decodable {
      let ml: Int
      let unit: String
      let bigValue: String
      let targetLabel: String
      let chartVolume: String
      let entry: String
    }
    struct Average: Decodable { let totals: [Int]; let unit: String; let out: String }
    let presets: [String: [Int]]
    let displayVolume: [Volume]
    let volumeToMl: [ToMl]
    let scaleTop: [Scale]
    let axisLabel: [Axis]
    let screen: [Screen]
    /// Trung bình của RN (chia 7) — không còn so: native chia cho ngày có ghi (26/10, `WaterAverageTests`).
    let average: [Average]
  }

  static let golden: Golden = {
    let url = Bundle.module.url(forResource: "water-golden", withExtension: "json", subdirectory: "Fixtures")!
    // swiftlint:disable:next force_try
    return try! JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
  }()

  private func unit(_ s: String) -> Water.Unit { s == "oz" ? .oz : .ml }

  @Test func presetsAreTheRNSets() {
    #expect(Water.quickAmounts(.ml) == Self.golden.presets["ml"])
    #expect(Water.quickAmounts(.oz) == Self.golden.presets["oz"])
  }

  @Test func displayVolumeMatchesRN() {
    for c in Self.golden.displayVolume {
      #expect(Water.displayVolume(c.ml, unit(c.unit)) == c.out, "\(c.ml) \(c.unit)")
    }
  }

  @Test func volumeToMlMatchesRN() {
    for c in Self.golden.volumeToMl {
      #expect(Water.toMl(c.value, unit(c.unit)) == c.out, "\(c.value) \(c.unit)")
    }
  }

  @Test func scaleTopMatchesRN() {
    for c in Self.golden.scaleTop {
      let top = Water.scaleTop(needMl: c.needMl, unit(c.unit))
      #expect(top.ml == c.ml && top.display == c.display, "\(c.needMl) \(c.unit)")
    }
  }

  @Test func axisLabelMatchesRN() {
    for c in Self.golden.axisLabel {
      #expect(Water.axisLabel(c.value, unit(c.unit)) == c.out, "\(c.value) \(c.unit)")
    }
  }

  /// Gồm ca hai bên cách đều: 1125 ml → "1.13L" (JS `toFixed`), không "1.12L".
  @Test func screenStringsMatchRN() {
    for c in Self.golden.screen {
      let u = unit(c.unit)
      #expect(Water.bigValue(totalMl: c.ml, u) == c.bigValue, "\(c.ml) \(c.unit)")
      #expect(Water.targetLabel(Double(c.ml), u) == c.targetLabel, "\(c.ml) \(c.unit)")
      #expect(Water.chartVolume(Double(c.ml), u) == c.chartVolume, "\(c.ml) \(c.unit)")
      #expect(Water.entryAmount(c.ml, u) == c.entry, "\(c.ml) \(c.unit)")
    }
  }
}

/// Một định nghĩa "trung bình nước" cho mọi màn (audit vòng 3, 26/10): màn Nước chia cho
/// đủ 7 ngày (53 oz ≈ 1,6 L) còn Tiến bộ chia cho ngày có ghi (2,2 L) — cùng tổng, khác số.
struct WaterAverageTests {
  static func week(_ totals: [Int]) -> [WaterDay] {
    let start = LocalDate("2026-10-20")!
    return totals.enumerated().map { WaterDay(date: start.adding(days: $0.offset), totalMl: $0.element) }
  }

  @Test func dividesByLoggedDaysOnly() {
    let a = Water.loggedAverage(Self.week([2500, 2000, 1750, 0, 3000, 1250, 500]))
    #expect(a?.days == 6)
    #expect(abs((a?.ml ?? 0) - 11000.0 / 6) < 0.001)
    // RN (`water-chart.tsx`, chia 7) in "1.57L" / "0.04L" cho hai tuần này.
    let en = Locale(identifier: "en_US")
    #expect(Water.shortLabel(ml: a?.ml ?? 0, .ml, locale: en) == "1.8 L")
    #expect(Water.shortLabel(ml: a?.ml ?? 0, .oz, locale: en) == "62 oz")
    let one = Water.loggedAverage(Self.week([250, 0, 0, 0, 0, 0, 0]))
    #expect(one?.days == 1 && one?.ml == 250)
  }

  @Test func noLoggedDayIsNil() {
    #expect(Water.loggedAverage(Self.week([0, 0, 0, 0, 0, 0, 0])) == nil)
    #expect(Water.loggedAverage([Double]()) == nil)
  }

  /// Màn Nước (ngày từ sổ Nước) và Tiến bộ (`daily_logs.water_ml`, ô trống = nil → 0)
  /// đi chung một hàm, nên cùng tổng cho cùng số.
  @Test func waterScreenAndProgressAgree() {
    let totals = [0, 1800, 2200, 0, 2600, 0, 1900]
    let screen = Water.loggedAverage(Self.week(totals))
    let progressColumn: [Double?] = totals.map { $0 > 0 ? Double($0) : nil }
    let progress = Water.loggedAverage(progressColumn.map { $0 ?? 0 })
    #expect(screen?.ml == progress?.ml)
    #expect(screen?.days == 4 && progress?.days == 4)
    #expect(screen?.ml == 2125)
  }

  /// Tiến bộ theo đơn vị người dùng: "2,1 / 2,5 L" hay "72 / 85 oz", như Dinh dưỡng.
  @Test func shortPartsFollowUnit() {
    let vi = Locale(identifier: "vi_VN"), en = Locale(identifier: "en_US")
    #expect(Water.shortNumber(ml: 2125, .ml, locale: vi) == "2,1")
    #expect(Water.shortNumber(ml: 2125, .oz, locale: en) == "72")
    #expect(Water.shortUnit(.ml) == "L" && Water.shortUnit(.oz) == "oz")
    #expect(Water.shortLabel(ml: 2500, .oz, locale: en) == "85 oz")
    #expect(Water.shortLabel(ml: 2500, .ml, locale: vi) == "2,5 L")
  }
  /// 22/12: màn Nước hiện "1.80L" ở ngày đang chạm và VoiceOver đọc "0.00L" trong app tiếng Việt.
  @Test func dayAndAmountNumbersFollowTheAppLanguage() {
    let vi = Locale(identifier: "vi_VN"), en = Locale(identifier: "en_US"), es = Locale(identifier: "es_ES")
    #expect(Water.dayLabel(ml: 1850, .ml, locale: vi) == "1,85 L")
    #expect(Water.dayLabel(ml: 1800, .ml, locale: vi) == "1,8 L")
    #expect(Water.dayLabel(ml: 0, .ml, locale: vi) == "0 L")
    #expect(Water.dayLabel(ml: 1850, .ml, locale: en) == "1.85 L")
    #expect(Water.dayLabel(ml: 1850, .oz, locale: vi) == "63 oz")
    #expect(Water.amountNumber(1500, locale: vi) == "1.500")
    #expect(Water.amountNumber(1500, locale: en) == "1,500")
    #expect(Water.amountNumber(8.5, locale: es) == "8,5")
    #expect(Water.limitLabel(.ml, locale: vi) == "2.000 ml")
    #expect(Water.limitLabel(.oz, locale: en) == "68 oz")
    #expect(Water.entryAmount(1500, .ml, locale: vi) == "1.500")
  }
}

/// Các luật nhỏ của màn đọc thẳng từ nguồn RN.
struct WaterRuleTests {
  /// `Number(profile?.water_target_ml) || 2500`.
  @Test func targetFallsBackTo2500() {
    #expect(Water.target(nil) == 2500)
    #expect(Water.target(0) == 2500)
    #expect(Water.target(.nan) == 2500)
    #expect(Water.target(2700) == 2700)
  }

  /// `Math.min(100, …)` và `Math.round(pct)`.
  @Test func percentIsCappedAndRoundedHalfUp() {
    #expect(Water.percent(totalMl: 5000, targetMl: 2500) == 100)
    #expect(Water.percentLabel(Water.percent(totalMl: 1250, targetMl: 2500)) == "50%")
    #expect(Water.percentLabel(Water.percent(totalMl: 25, targetMl: 2000)) == "1%")  // 1.25 → 1
    #expect(Water.percentLabel(Water.percent(totalMl: 30, targetMl: 2000)) == "2%")  // 1.5 → 2
  }

  /// Ô nhập tay: lọc ký tự, phẩy ĐẦU thành chấm, rỗng là 0, hai dấu là NaN.
  @Test func manualTextParsesLikeNumber() {
    #expect(Water.sanitize("3a3 0ml") == "330")
    #expect(Water.sanitize("1234567") == "123456")
    #expect(Water.parse("1,5") == 1.5)
    #expect(Water.parse("5.") == 5)
    #expect(Water.parse(".5") == 0.5)
    #expect(Water.parse("") == 0)
    #expect(Water.parse(".") == nil)
    #expect(Water.parse("1,5,5") == nil)
    #expect(Water.parse("1..2") == nil)
  }

  /// Quá rào thì nói và không lưu; đúng rào thì lưu được; 0 / rỗng không lưu.
  @Test func manualCeilingRefusesWithoutClamping() {
    #expect(Water.check("2000", .ml) == Water.ManualCheck(amount: 2000, valid: true, tooMuch: false))
    #expect(Water.check("2001", .ml) == Water.ManualCheck(amount: 2001, valid: false, tooMuch: true))
    #expect(Water.check("68", .oz).valid && !Water.check("68.1", .oz).valid && Water.check("68.1", .oz).tooMuch)
    #expect(!Water.check("", .ml).valid && !Water.check("", .ml).tooMuch)
    #expect(!Water.check("0", .ml).valid)
    #expect(Water.limitLabel(.ml) == "2000 ml" && Water.limitLabel(.oz) == "68 oz")
  }

  /// `useWaterWeek`: đúng 7 ngày cũ → mới, ngày trống là 0, ngoài khung bỏ.
  @Test func weekIsSevenDaysOldestFirst() {
    let today = LocalDate("2026-10-08")!
    let week = Water.week(
      [
        WaterRow(id: "a", date: today, amountMl: 250), WaterRow(id: "b", date: today, amountMl: 500),
        WaterRow(id: "c", date: today.adding(days: -6), amountMl: 300),
        WaterRow(id: "d", date: today.adding(days: -7), amountMl: 999),
      ], today: today)
    #expect(week.map(\.date) == (0...6).map { today.adding(days: $0 - 6) })
    #expect(week.map(\.totalMl) == [300, 0, 0, 0, 0, 0, 750])
  }

  /// `newestFirst`: `logged_at` ↓, rồi `created_at` ↓, rồi `id` ↓ (#134).
  @Test func newestFirstBreaksTiesDeterministically() {
    let t = EpochMillis(1_000)
    let logs = [
      WaterLog(id: "a", amountMl: 1, loggedAt: t, createdAt: EpochMillis(5)),
      WaterLog(id: "c", amountMl: 1, loggedAt: t, createdAt: EpochMillis(5)),
      WaterLog(id: "b", amountMl: 1, loggedAt: t, createdAt: EpochMillis(9)),
      WaterLog(id: "z", amountMl: 1, loggedAt: EpochMillis(999), createdAt: EpochMillis(99)),
    ]
    #expect(Water.newestFirst(logs).map(\.id) == ["b", "c", "a", "z"])
  }

  /// Hàng outbox mang đúng hàng mà `applyOfflineWrite` upsert.
  @Test func outboxRowIsTheRNUpsert() throws {
    let at = try #require(EpochMillis(iso8601: "2026-10-08T07:30:00.000Z"))
    let e = Water.entry(id: "ABC", userId: "u1", amountMl: 330, date: LocalDate("2026-10-08")!, at: at, createdAt: at)
    #expect(e.id == "abc" && e.kind == "water" && e.userId == "u1")
    #expect(e.payload == .object([
      "id": .string("abc"), "user_id": .string("u1"), "amount_ml": .number(330), "date": .string("2026-10-08"),
      "logged_at": .string("2026-10-08T07:30:00.000Z"),
    ]))
    let back = try #require(Water.pendingLog(e))
    #expect(back.log == WaterLog(id: "abc", amountMl: 330, loggedAt: at, createdAt: nil, pending: true))
    #expect(back.row == WaterRow(id: "abc", date: LocalDate("2026-10-08")!, amountMl: 330))
  }
}

/// Nhãn ngắn của nước cho Hôm nay / "Trong ngày" (native, 13/10): đúng đơn vị
/// đã chọn, oz số nguyên, lít một chữ số lẻ theo locale.
struct WaterShortLabelTests {
  static let vi = Locale(identifier: "vi_VN")
  static let en = Locale(identifier: "en_US")

  @Test func ozIsWholeAndFollowsTheUnit() {
    #expect(Water.shortLabel(ml: 1931, .oz, locale: Self.en) == "65 oz")
    #expect(Water.progressLabel(ml: 0, targetMl: 1931, .oz, locale: Self.en) == "0 / 65 oz")
    #expect(Water.stepLabel(.oz) == "+8 oz")
    #expect(Water.stepMl(.oz) == 237)
  }

  @Test func litresHaveOneDecimalInTheAppLocale() {
    #expect(Water.shortLabel(ml: 1900, .ml, locale: Self.vi) == "1,9 L")
    #expect(Water.progressLabel(ml: 750, targetMl: 1900, .ml, locale: Self.vi) == "0,8 / 1,9 L")
    #expect(Water.progressLabel(ml: 2000, targetMl: 2500, .ml, locale: Self.en) == "2 / 2.5 L")
    #expect(Water.stepLabel(.ml) == "+250 ml")
    #expect(Water.stepMl(.ml) == 250)
  }
}
