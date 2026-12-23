import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Chữ trên thẻ / chi tiết của một nhóm (mock bản 10): một dòng đếm, một dòng số, một câu
/// nên làm gì. Số theo ngôn ngữ app; cân theo đơn vị người dùng.
extension ProgressStyle {
  static func n(_ x: Double, _ digits: Int = 0) -> String {
    x.formatted(.number.precision(.fractionLength(0...digits)).locale(.app))
  }

  /// "7h30" / "6h".
  static func hours(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    return m % 60 == 0 ? "\(m / 60)h" : String(format: "%dh%02d", m / 60, m % 60)
  }

  static func count(_ r: ProgressStatus.Result) -> String {
    switch r.group {
    case .training:
      r.of == 0 ? String(localized: "ps.c.noPlan") : String(localized: "ps.c.training \(r.have) \(r.of)")
    case .steps: String(localized: "ps.c.steps \(r.have) \(r.of)")
    case .nutrition: String(localized: "ps.c.nutrition \(r.have) \(r.of)")
    case .sleep: String(localized: "ps.c.sleep \(r.have) \(r.of)")
    case .recovery: String(localized: "ps.c.recovery \(r.have) \(r.of)")
    case .body: String(localized: "ps.c.body \(r.have)")
    }
  }

  /// Dòng số; `nil` khi chưa có gì để so.
  static func numbers(_ r: ProgressStatus.Result, unit: WeightUnit) -> String? {
    switch r.group {
    case .training:
      // Đầu tuần: "tới hôm qua lẽ ra đã có 0 buổi" không nói gì (Kiệt 14/12).
      guard r.of > 0, !r.isNewWeek, let due = r.today else { return nil }
      return Int(due) == 1 ? String(localized: "ps.n.training.one") : String(localized: "ps.n.training \(Int(due))")
    case .steps:
      guard let avg = r.average else { return nil }
      // Hôm nay chưa có số → chỉ nói trung bình, không "—" lơ lửng (24/10).
      guard let today = r.today else { return String(localized: "ps.n.steps \(n(avg))") }
      return String(localized: "ps.n.stepsToday \(n(today)) \(n(avg))")
    case .nutrition:
      guard let avg = r.average, let t = r.target else { return nil }
      return String(localized: "ps.n.protein \(n(avg)) \(n(t))")
    case .sleep:
      guard let avg = r.average, let t = r.target else { return nil }
      return String(localized: "ps.n.sleep \(hours(avg)) \(hours(t))")
    case .recovery:
      guard let avg = r.average else { return nil }
      return String(localized: "ps.n.recovery \(n(avg))")
    case .body:
      // Lần cân gần nhất + thay đổi trong 4 tuần (đúng số mà "Tốt / Cần chú ý" xét).
      guard let last = r.today, let change = r.target else { return nil }
      let delta = unit.display(abs(change))
      let sign = change > 0.05 ? "+" : change < -0.05 ? "−" : ""
      return String(localized: "ps.n.weight \("\(n(unit.display(last), 1)) \(unit.label)") \("\(sign)\(n(delta, 1)) \(unit.label)")")
    }
  }

  static func advice(_ r: ProgressStatus.Result, unit: WeightUnit) -> String? {
    // Cơ thể đổi quá ~1 % cân nặng / tuần (Kiệt 27/10): nói tốc độ, kèm "hướng dẫn chung".
    if r.level == .attention, let note = r.bodyNote, note != .offTrack, let weekly = r.weeklyKg {
      let pace = "\(n(unit.display(abs(weekly)), 1)) \(unit.label)"
      return note == .gainingFast
        ? String(localized: "ps.a.body.gainFast \(pace)") : String(localized: "ps.a.body.lossFast \(pace)")
    }
    if r.isNewWeek { return String(localized: "ps.a.training.newWeek") }
    switch r.level {
    case .good: return String(localized: "ps.a.good")
    case .insufficient: return nil
    case .attention, .near:
      switch r.group {
      case .training:
        // "Thêm một buổi là kịp" chỉ đúng khi thiếu đúng một buổi.
        let behind = Int(r.today ?? 0) - r.have
        return behind > 1 ? String(localized: "ps.a.training.behind \(behind)") : String(localized: "ps.a.training")
      case .steps: return String(localized: "ps.a.steps")
      case .nutrition: return String(localized: "ps.a.nutrition")
      case .sleep: return String(localized: "ps.a.sleep")
      case .recovery: return String(localized: "ps.a.recovery")
      case .body: return String(localized: "ps.a.body")
      }
    }
  }

  /// "0 / 7 đêm · cần 3".
  static func missing(_ r: ProgressStatus.Result) -> String {
    r.group == .training ? String(localized: "ps.c.noPlan") : String(localized: "ps.m.need \(count(r)) \(r.need)")
  }

  /// Số một dòng trên hàng kết quả, kèm mục tiêu khi có (Kiệt 11/12: "7.000 / 8.000", "104 / 150 g").
  /// Trung bình 7 ngày — đúng số mà "Tốt / Cần chú ý" xét.
  static func glance(_ r: ProgressStatus.Result, unit: WeightUnit) -> String {
    switch r.group {
    case .training:
      return r.of > 0 ? "\(r.have) / \(r.of)" : "—"
    case .steps:
      guard let avg = r.average ?? r.today else { return "\(r.have)/\(r.of)" }
      return r.target.map { "\(n(avg)) / \(n($0))" } ?? n(avg)
    case .nutrition:
      guard let avg = r.average else { return "\(r.have)/\(r.of)" }
      return r.target.map { "\(n(avg)) / \(n($0)) g" } ?? "\(n(avg)) g"
    case .sleep:
      guard let avg = r.average else { return "\(r.have)/\(r.of)" }
      return r.target.map { "\(hours(avg)) / \(hours($0))" } ?? hours(avg)
    case .recovery:
      if let avg = r.average { return n(avg) }
      return "\(r.have)/\(r.of)"
    case .body:
      guard let last = r.today else { return "\(r.have)" }
      return "\(n(unit.display(last), 1)) \(unit.label)"
    }
  }

  /// Dòng lý do ngắn trên hàng kết quả: nói THIẾU GÌ thay vì chỉ "Cần chú ý" (Kiệt 11/12).
  /// Không tính được khoảng thiếu thì về chữ trạng thái.
  static func reason(_ r: ProgressStatus.Result, unit: WeightUnit) -> String {
    if r.isNewWeek { return String(localized: "ps.l.newWeek") }
    if r.level == .near { return nearReason(r) }
    guard r.level == .attention else { return word(r.level) }
    switch r.group {
    case .training:
      let behind = Int(r.today ?? 0) - r.have
      if behind > 0 { return String(localized: "ps.gap.training \(behind)") }
    case .steps:
      if let avg = r.average, let t = r.target, t > avg { return String(localized: "ps.gap.steps \(n(roundTo(t - avg, 100)))") }
    case .nutrition:
      if let avg = r.average, let t = r.target, t > avg { return String(localized: "ps.gap.protein \(n(t - avg))") }
    case .sleep:
      if let avg = r.average, let t = r.target, t > avg {
        let m = Int((t - avg).rounded())
        return String(localized: "ps.gap.sleep \(m < 60 ? String(localized: "ps.minutes \(m)") : hours(Double(m)))")
      }
    case .body:
      if let note = r.bodyNote, let weekly = r.weeklyKg, note != .offTrack {
        let pace = "\(n(unit.display(abs(weekly)), 1)) \(unit.label)"
        return String(localized: note == .gainingFast ? "ps.gap.gainFast \(pace)" : "ps.gap.lossFast \(pace)")
      }
    case .recovery: break
    }
    return word(r.level)
  }

  /// "Gần đạt" (Kiệt 11/12): cùng khoảng thiếu nhưng nói theo hướng "thêm chút là đạt".
  static func nearReason(_ r: ProgressStatus.Result) -> String {
    switch r.group {
    case .training:
      let behind = max(1, Int(r.today ?? 0) - r.have)
      return String(localized: "ps.near.training \(behind)")
    case .steps:
      if let avg = r.average, let t = r.target, t > avg { return String(localized: "ps.near.steps \(n(roundTo(t - avg, 100)))") }
    case .nutrition:
      if let avg = r.average, let t = r.target, t > avg { return String(localized: "ps.near.protein \(n(t - avg))") }
    case .sleep:
      if let avg = r.average, let t = r.target, t > avg {
        let m = Int((t - avg).rounded())
        return String(localized: "ps.near.sleep \(m < 60 ? String(localized: "ps.minutes \(m)") : hours(Double(m)))")
      }
    case .recovery: return String(localized: "ps.near.recovery")
    case .body: break
    }
    return word(.near)
  }

  private static func roundTo(_ x: Double, _ step: Double) -> Double { max(step, (x / step).rounded() * step) }

  /// 0…1 cho vòng nhỏ: buổi / trung bình so với mục tiêu. Cơ thể không có tỉ lệ —
  /// vòng đầy khi tốt, nửa khi cần chú ý.
  static func ringFraction(_ r: ProgressStatus.Result) -> Double {
    switch r.group {
    case .training:
      guard r.of > 0 else { return 0 }
      return min(1, Double(r.have) / Double(r.of))
    case .steps, .nutrition, .sleep:
      if let value = r.average ?? r.today, let target = r.target, target > 0 {
        return min(1, value / target)
      }
      guard r.of > 0 else { return 0 }
      return min(1, Double(r.have) / Double(r.of))
    case .recovery:
      guard let avg = r.average else { return 0 }
      return min(1, avg / 100)
    case .body:
      switch r.level {
      case .good: return 1
      case .near: return 0.75
      case .attention: return 0.45
      case .insufficient: return 0
      }
    }
  }
}

/// Kết quả liếc được: một thẻ, mỗi nhóm một hàng (vòng nhỏ màu nhóm + tên + chữ
/// trạng thái ngắn + số chính). Câu giải thích và dòng số đầy đủ ở trang chi tiết.
struct ProgressResultsList: View {
  let results: [ProgressStatus.Result]
  let open: (ProgressStatus.Result) -> Void

  /// Thiếu nhiều nhất trước (Kiệt 11/12): "Cần chú ý", rồi "Gần đạt" — mỗi mức theo tỉ lệ đạt
  /// tăng dần — rồi "Tốt", "Chưa đủ dữ liệu".
  static func sorted(_ rs: [ProgressStatus.Result]) -> [ProgressStatus.Result] {
    func byFraction(_ level: ProgressStatus.Level) -> [ProgressStatus.Result] {
      rs.filter { $0.level == level }.enumerated()
        .sorted { a, b in
          let fa = ProgressStyle.ringFraction(a.element), fb = ProgressStyle.ringFraction(b.element)
          return fa != fb ? fa < fb : a.offset < b.offset
        }.map(\.element)
    }
    return byFraction(.attention) + byFraction(.near) + rs.filter { $0.level != .attention && $0.level != .near }
  }

  var body: some View {
    let rows = Self.sorted(results)
    // Chỉ hai nhóm hụt nhất mang màu nhấn — mục nào cũng vàng thì không còn gì nổi.
    let loud = Set(rows.filter { $0.level == .attention }.prefix(2).map(\.group))
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.element.group) { i, r in
        if i > 0 { Divider().padding(.leading, 30).opacity(0.6) }
        ProgressResultCard(result: r, loud: loud.contains(r.group)) { open(r) }
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("progress.results")
  }
}

/// Một hàng kết quả (Kiệt 11/12): vạch màu nhóm, tên, lý do cụ thể ("Thiếu 46 g đạm mỗi ngày"),
/// thanh mảnh tỉ lệ đạt mục tiêu, số kèm mục tiêu. Câu "nên làm gì" ở chi tiết.
struct ProgressResultCard: View {
  let result: ProgressStatus.Result
  /// Lý do mang màu "Cần chú ý" — chỉ hai nhóm hụt nhất.
  var loud = true
  let open: () -> Void
  @Environment(\.weightUnit) private var unit

  var body: some View {
    let name = ProgressStyle.name(result.group)
    let reason = ProgressStyle.reason(result, unit: unit)
    let glance = ProgressStyle.glance(result, unit: unit)
    let tint = ProgressStyle.color(result.group)
    let fraction = ProgressStyle.ringFraction(result)
    Button(action: open) {
      HStack(spacing: 12) {
        Capsule().fill(tint).frame(width: 5).padding(.vertical, 12)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 5) {
          // Số đứng cùng dòng với tên, câu nhận xét có cả chiều ngang bên dưới: câu dài (tiếng Tây Ban Nha,
          // iPhone nhỏ) không còn đẩy số xuống dưới và làm tên nhỏ lại, khác các hàng cạnh (22/12).
          VStack(alignment: .leading, spacing: 1) {
            ViewThatFits(in: .horizontal) {
              HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
                title(name)
                Spacer(minLength: DS.Spacing.sm)
                number(glance)
              }
              VStack(alignment: .leading, spacing: 2) {
                title(name)
                number(glance)
              }
            }
            reasonLine(reason)
          }
          ProgressBarThin(fraction: fraction, tint: tint)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .padding(.leading, 12)
      .padding(.trailing, DS.Spacing.md)
      .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: "\(name), \(reason), \(glance)"))
    .accessibilityHint(Text("ps.open.hint"))
    .accessibilityAddTraits(.isButton)
    .accessibilityIdentifier("progress.result.\(result.group.rawValue)")
  }

  private func title(_ name: String) -> some View {
    Text(verbatim: name)
      .font(DS.TextStyle.headline)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .lineLimit(1)
  }

  private func reasonLine(_ reason: String) -> some View {
    Text(verbatim: reason)
      .font(DS.TextStyle.caption)
      .foregroundStyle((result.level == .attention && !loud) || result.isNewWeek
        ? DS.Color.mutedForeground.swiftUI : ProgressStyle.tint(result.level))
      .fixedSize(horizontal: false, vertical: true)
  }

  private func number(_ glance: String) -> some View {
    Text(verbatim: glance)
      .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .lineLimit(1)
      .fixedSize()
  }
}

/// Thanh mảnh tỉ lệ đạt mục tiêu (thay vòng nhỏ, Kiệt 11/12). Không chuyển động.
private struct ProgressBarThin: View {
  let fraction: Double
  let tint: Color

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(DS.Color.ringTrack.swiftUI)
        Capsule().fill(tint).frame(width: geo.size.width * max(0, min(1, fraction)))
      }
    }
    .frame(height: 4)
  }
}

/// "Cần thêm dữ liệu": mỗi nhóm một dòng (icon, tên, còn thiếu bao nhiêu) + nút Ghi khi
/// có màn ghi cho nhóm ấy.
struct ProgressMissingCard: View {
  let results: [ProgressStatus.Result]
  /// Có kế hoạch tuần để mở: hàng Tập luyện chưa có lịch hiện nút "Lên lịch".
  var canPlan = false
  let log: (ProgressStatus.Group) -> Void

  static func canLog(_ g: ProgressStatus.Group) -> Bool { [.sleep, .nutrition, .recovery, .body].contains(g) }

  var body: some View {
    VStack(spacing: 0) {
      ForEach(Array(results.enumerated()), id: \.element.group) { i, r in
        if i > 0 { Divider().padding(.leading, 48).opacity(0.6) }
        HStack(spacing: 12) {
          Image(systemName: ProgressStyle.symbol(r.group))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(ProgressStyle.color(r.group))
            .frame(width: 24)
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: ProgressStyle.name(r.group)).font(DS.TextStyle.body.weight(.semibold))
            Text(verbatim: ProgressStyle.missing(r)).font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer(minLength: 0)
          if r.group == .training, r.of == 0, canPlan {
            Button { log(.training) } label: { Text("ps.plan") }
              .buttonStyle(.dsPillSecondary)
          } else if Self.canLog(r.group) {
            Button { log(r.group) } label: { Text("ps.log") }
              // họ nút chung (Kiệt 12/11 bỏ xanh dương ngoài số liệu): viên viền mảnh
              .buttonStyle(.dsPillSecondary)
            .accessibilityLabel(Text("ps.log.a11y \(ProgressStyle.name(r.group))"))
          }
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
  }
}

/// Trạng thái một nhóm: chữ "Tốt / Cần chú ý", dòng đếm, dòng số, lời khuyên. Đầu trang nhóm, và đầu
/// màn đầy đủ khi hàng Kết quả mở thẳng màn ấy (Kiệt 04/12: "Vào thẳng màn đầy đủ").
struct ProgressStatusHeader: View {
  let result: ProgressStatus.Result
  /// Dòng "trung bình … mục tiêu …". Tắt trên màn đầy đủ: ô số của màn ấy đã nói đúng số này.
  var numbers = true
  @Environment(\.weightUnit) private var unit

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ProgressStatusWord(level: result.level, font: .system(size: 26, weight: .bold), newWeek: result.isNewWeek)
        .tracking(-0.4)
      // Chưa đủ dữ liệu: câu "cần ít nhất…" bên dưới đã mở đầu bằng đúng dòng đếm này (20/12: in hai lần).
      if ProgressStyle.advice(result, unit: unit) != nil || result.group == .training {
        Text(verbatim: ProgressStyle.count(result))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      if numbers, let line = ProgressStyle.numbers(result, unit: unit) {
        Text(verbatim: line)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(verbatim: ProgressStyle.advice(result, unit: unit) ?? ProgressStyle.missing(result))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.85))
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Hàng con của Dinh dưỡng (calo, nước) kèm chữ trạng thái. Đạm và số ngày có ghi bữa đã ở
/// `ProgressStatusHeader` — trước 04/12 hiện lại ở đây thành hai hàng trùng (Kiệt: "có bị lặp lại k,
/// nếu có thì bỏ bớt"). `kcal: false` trên màn "Dinh dưỡng 7 ngày", vốn đã có ô "Kcal TB".
struct ProgressNutritionRows: View {
  let s: ProgressStatusBook.Snapshot
  var kcal = true
  @Environment(AppServices.self) private var services

  var body: some View {
    let kcalRow = Self.ratio(s.kcal, s.kcalTarget, low: 0.85, high: 1.15)
    let water = Self.ratio(s.waterMl, s.waterTargetMl, low: 0.8, high: .infinity)
    let waterDays = Water.loggedAverage(s.waterMl.map { $0 ?? 0 })?.days ?? 0
    let unit = services.preferences.volumeUnit
    var rows: [(String, ProgressStatus.Level, String)] = [
      (String(localized: "ps.m.water"), water.0,
       String(localized: "ps.m.avg \(water.1.map { Water.shortNumber(ml: $0, unit, locale: .app) } ?? "–") \(Water.shortNumber(ml: s.waterTargetMl, unit, locale: .app)) \(Water.shortUnit(unit))")
         + " · " + String(localized: "insight.sub.days \("\(waterDays)/\(s.days.count)")")),
    ]
    if kcal {
      rows.insert(
        (String(localized: "ps.m.kcal"), kcalRow.0,
         String(localized: "ps.m.avg \(kcalRow.1.map { ProgressStyle.n($0) } ?? "–") \(ProgressStyle.n(s.kcalTarget)) \("kcal")")),
        at: 0)
    }
    return VStack(spacing: 0) {
      ForEach(rows.indices, id: \.self) { i in
        if i > 0 { Divider().opacity(0.6) }
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: rows[i].0).font(DS.TextStyle.body)
            Text(verbatim: rows[i].2).font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          Spacer()
          ProgressStatusWord(level: rows[i].1, font: DS.TextStyle.footnote.weight(.semibold))
        }
        .padding(.vertical, 10)
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .todayCard()
  }

  /// Chỉ số con: ≥ 3 ngày có số; trong [low, high] × mục tiêu là Tốt. Trung bình
  /// chia cho ngày có số (như `Water.loggedAverage`); chưa đủ ngày vẫn trả trung bình
  /// thật (trước 26/10 trả 0 → "Trung bình 0" cạnh "Chưa đủ dữ liệu"), không có ngày nào → nil.
  static func ratio(_ v: [Double?], _ target: Double, low: Double, high: Double) -> (ProgressStatus.Level, Double?) {
    let have = v.compactMap { $0 }
    let avg = have.isEmpty ? nil : have.reduce(0, +) / Double(have.count)
    guard let avg, have.count >= ProgressStatus.minDays, target > 0 else { return (.insufficient, avg) }
    return (avg >= target * low && avg <= target * high ? .good : .attention, avg)
  }
}

/// Chi tiết một nhóm: chữ trạng thái, một câu, biểu đồ 7 ngày với đường mục tiêu, chỉ số con. Từ 04/12
/// chỉ còn cho Tập luyện, Cơ thể, và nhóm mà màn đầy đủ chưa dựng được (xem `AssistantTab.groupScreen`).
struct ProgressGroupView: View {
  let result: ProgressStatus.Result
  let snapshot: ProgressStatusBook.Snapshot?
  /// Bảy ngày gần nhất (`ProgressStatus.trainingWindow`), không phải Tuần của Koa: dải ngày khớp số ở
  /// "Kết quả", nên không hiện tiêu đề "Tuần của Koa".
  let week: KoaWeek.State?
  var openTrends: (() -> Void)?
  /// Màn Vận động / Giấc ngủ đầy đủ — lưới "Tất cả công cụ" không lặp hai tên này.
  var openSteps: (() -> Void)?
  var openSleep: (() -> Void)?
  /// Màn "Dinh dưỡng 7 ngày" (cùng màn mở từ nút tròn "7 ngày" ở Performance).
  var openNutrition: (() -> Void)?
  /// Kéo để làm mới (Kiệt 26/10) — cùng lượt đọc lại như tab Tiến bộ.
  var refresh: () async -> Void = {}
  @Environment(WorkoutFlow.self) private var flow
  @Environment(AppServices.self) private var services

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        ProgressStatusHeader(result: result)
        content
        Text("ps.about.short")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(DS.Spacing.md)
    }
    .refreshable { await refresh() }
    .loadTask { if result.group == .training { await services.ensureKoaGainsHistory() } }
    .navigationTitle(Text(verbatim: ProgressStyle.name(result.group)))
    .ascndPage()
  }

  @ViewBuilder private var content: some View {
    switch result.group {
    case .training:
      if let week {
        TodayWeekStrip(
          days: week.days.map { .init(date: $0.date, trained: $0.trained, planned: $0.planned, rest: $0.rest) },
          today: flow.today.today, target: week.target, showsHeader: false)
          .padding(DS.Spacing.md)
          .todayCard()
        // Hôm nay còn buổi theo lịch → mở buổi ấy ở Tập luyện (cùng đường với Hôm nay).
        if let today = week.days.first(where: { $0.date == flow.today.today }), today.planned, !today.trained {
          DSButton(String(localized: "today.start"), style: .primary) { services.sessionRequest += 1 }
        }
      }
      if let h = services.koaGainsHistory {
        let paused = services.koaPausedDay(userId: flow.today.userId, today: flow.today.today)
        let rhythm = KoaRhythm.state(h.days, week: h.week, paused: paused, today: flow.today.today)
        KoaRhythmCard(state: rhythm, projection: GainsProjection.project(h.days, week: h.week, today: flow.today.today))
          // Xem Nhịp: một sự kiện mỗi ngày (#793), cuộn qua lại không đếm thêm.
          .onAppear {
            Telemetry.once(
              .rhythmViewed, key: KoaAnalytics.rhythmKey(today: flow.today.today), userId: flow.today.userId,
              KoaAnalytics.rhythmProps(rhythm))
          }
      }
      NavigationLink {
        KoaJourneyView()
      } label: {
        WorkoutsHomeView.toolRow("point.topleft.down.to.point.bottomright.curvepath", String(localized: "journey.title"),
                                 sub: String(localized: "journey.row.sub"), tint: ProgressStyle.color(.training))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("progress.journey")
      .todayCard()
    case .body:
      BodySection(userId: flow.today.userId, today: flow.today.today, status: result.level, onChanged: refresh)
    // Biểu đồ 7 ngày chỉ vẽ ở MỘT nơi (Kiệt 04/12: "xem các biểu đồ ... có bị lặp lại k, nếu có thì
    // bỏ bớt"): màn đầy đủ một chạm phía dưới (Bước chân, Giấc ngủ — 7 ngày, Xu hướng, Dinh dưỡng
    // 7 ngày) đã có đúng biểu đồ ấy, chi tiết hơn. Trang nhóm giữ trạng thái + số + lời khuyên + lối
    // sang; chỉ khi không mở được màn đầy đủ thì trang nhóm tự vẽ biểu đồ.
    case .steps:
      if let openSteps {
        deeper("figure.walk", String(localized: "assistant.tool.steps"),
               String(localized: "assistant.tool.steps.hint"), openSteps)
      } else {
        chart(values: snapshot?.steps, target: result.target, label: String(localized: "ps.chart.steps"))
      }
    case .sleep:
      if let openSleep {
        deeper("moon.fill", String(localized: "assistant.tool.sleep"),
               String(localized: "assistant.tool.sleep.hint"), openSleep)
      } else {
        chart(values: snapshot?.sleepMinutes.map { $0.map { $0 / 60 } }, target: result.target.map { $0 / 60 },
              label: String(localized: "ps.chart.sleep"), unit: "h")
      }
    case .recovery:
      if openTrends == nil {
        chart(values: snapshot?.readiness, target: result.target, label: String(localized: "ps.chart.recovery"))
      }
      if let openTrends {
        Button(action: openTrends) {
          WorkoutsHomeView.toolRow("chart.line.uptrend.xyaxis", String(localized: "assistant.trends"), sub: nil,
                                   tint: ProgressStyle.color(.recovery))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("assistant.trends"))
        .todayCard()
      }
    case .nutrition:
      if openNutrition == nil {
        chart(values: snapshot?.protein, target: result.target, label: String(localized: "ps.chart.protein"), unit: "\u{00A0}g")
      }
      if let s = snapshot { ProgressNutritionRows(s: s) }
      if let openNutrition {
        deeper("chart.bar.xaxis", String(localized: "insights.title"), String(localized: "ps.nutrition.more"), openNutrition)
      }
    }
  }

  /// Lối sang màn đầy đủ (mục tiêu bước, tầng ngủ) — cùng hàng công cụ với các trang khác.
  private func deeper(_ symbol: String, _ title: String, _ sub: String, _ open: @escaping () -> Void) -> some View {
    Button(action: open) {
      WorkoutsHomeView.toolRow(symbol, title, sub: sub, tint: ProgressStyle.color(result.group))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: title))
    .todayCard()
  }

  /// Tiêu đề nói đo gì và đơn vị nào; đường mục tiêu có nhãn; ngày chưa ghi là một vạch
  /// xám dưới đáy (trước 29/10 để trống, trông như lỗi — Kiệt: "biểu đồ khó hiểu").
  private func chart(values: [Double?]?, target: Double?, label: String, unit: String = "") -> some View {
    let days = snapshot?.days ?? []
    let vals = values ?? []
    let tint = ProgressStyle.color(result.group)
    let top = Swift.max(vals.compactMap { $0 }.max() ?? 0, target ?? 0, 1)
    let missing = vals.contains { $0 == nil }
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      ChartHeader(goal: target.map { ChartGoalKey(value: unit == "h" ? SleepInsights.goal($0) : ProgressStyle.n($0, 0) + unit) }) {
        Text(verbatim: label).font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(tint)
      }
      Chart {
        ForEach(Array(zip(days, vals).enumerated()), id: \.offset) { _, pair in
          // Ngày chưa ghi: vạch thấp màu xám (2% đỉnh), không phải cột 0 vô hình.
          BarMark(x: .value("d", Self.shortWeekday(pair.0)), y: .value("v", pair.1 ?? top * 0.02))
            .foregroundStyle(pair.1 == nil ? DS.Color.mutedForeground.swiftUI.opacity(0.35) : tint)
            .cornerRadius(5)
        }
        if let target {
          RuleMark(y: .value("t", target))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
      }
      .chartYScale(domain: 0...(top * 1.12))
      // Ba mốc: ở cỡ chữ trợ năng năm mốc chồng lên nhau.
      .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) }
      .frame(height: 170)
      .accessibilityLabel(Text(verbatim: label))
      // VoiceOver đọc số từng ngày và mục tiêu, không chỉ tên nhóm (23/10).
      .accessibilityValue(Text(verbatim: Self.spoken(days, vals, target: target)))
      if missing {
        Text("ps.chart.missing")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .padding(DS.Spacing.md)
    .todayCard()
  }

  /// "Thứ Năm 4.323, Thứ Sáu chưa có, …; mục tiêu 10.000".
  static func spoken(_ days: [LocalDate], _ values: [Double?], target: Double?) -> String {
    let none = String(localized: "ps.l.insufficient")
    var parts = zip(days, values).map { d, v in
      "\(d.calendarDate.formatted(Date.FormatStyle().weekday(.wide).locale(.app))) \(v.map { ProgressStyle.n($0, 1) } ?? none)"
    }
    if let target { parts.append(String(localized: "ps.a11y.goal \(ProgressStyle.n(target, 1))")) }
    return parts.joined(separator: ", ")
  }

  /// "T2"…"CN" dưới cột: "Thứ 2" thành "…" ở cỡ chữ trợ năng.
  static func shortWeekday(_ d: LocalDate) -> String {
    d.calendarDate.formatted(Date.FormatStyle().weekday(.short).locale(.app))
  }
}
