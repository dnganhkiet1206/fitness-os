import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thẻ sẵn sàng (#527 Phase 4/9) — `readiness-gauge.tsx` @ fac9ac2 trên
/// `ReadinessBook`: đọc điểm / trạng thái / giải thích / lời khuyên / ACWR mà
/// engine (#552) đã ghi vào `daily_logs`, KHÔNG tính lại.
///
/// - có điểm: vòng nhỏ + nhãn trạng thái + lời khuyên, thang ba vùng, rồi năm yếu tố, mỗi yếu tố một hàng gọi tên
///   đầy đủ; hàng nào có trang riêng thì chạm mở trang ấy (23/12: trước là vòng 264 với năm cột chữ rất nhỏ);
/// - chưa có điểm: ba cách để có điểm, làm được ngay thì chạm là mở;
/// - đang tải / lỗi (có nút thử lại). Nút ⓘ mở tấm giải thích (`ReadinessExplainerSheet`).
///
/// Màu hàng ACWR đọc CÙNG bảng vùng với thẻ tập luyện.
struct ReadinessCardView: View {
  let book: ReadinessBook
  let lang: AppPreferences.Lang
  /// Đường đi sâu sang màn sinh trắc học — Today (B) quyết định đẩy màn nào.
  var onOpenBiometrics: (() -> Void)? = nil
  /// Ô Tải / ACWR là chi tiết của thẻ Tập luyện (Kiệt duyệt mock 20/12): chạm ô hay hàng "Xem tải
  /// tập luyện" mở thẻ ấy. `nil` = không có lối.
  var onOpenTraining: (() -> Void)? = nil
  /// Ghi giấc ngủ đêm qua: cách nhanh nhất để có điểm khi thẻ còn trống. `nil` = hàng ấy chỉ để đọc.
  var onLogSleep: (() -> Void)? = nil

  @State private var helpOpen = false
  /// Ngày đọc được sớm nhất của Apple Health (iOS 27, mili giây) — cùng khoá
  /// `HealthSyncCoordinator` ghi; đổi thì thẻ tự vẽ lại. 0 = không biết.
  @AppStorage(HealthSyncCoordinator.earliestReadableDateKey) private var earliestReadableMs: Double = 0

  /// Cửa sổ lịch sử HealthKit đã biết trên máy này (iOS 27).
  private var historyWindow: HealthHistoryWindow {
    HealthHistoryWindow.fromStored(millis: Int64(earliestReadableMs), in: .current)
  }

  /// Kho đếm lời nhắc (`ascnd-help-nudge`), theo người.
  static let nudges = HelpNudge(store: UserDefaultsStore())

  /// Trang hero của Today (`ReadinessGauge` / `EmptyHero` trong `HeroPanel`):
  /// không có nền thẻ — nằm thẳng trên trang; đệm trên 24, dưới 8, ngang 20.
  var body: some View {
    Group {
      switch book.phase {
      case .loading:
        ProgressView()
          .frame(maxWidth: .infinity, minHeight: 160)
          .accessibilityLabel(Text(String(localized: "rd.loading")))
      case .failed:
        VStack(spacing: DS.Spacing.sm) {
          Text(String(localized: "async.loadFailed")).font(DS.TextStyle.footnote)
          Button(String(localized: "common.retry")) { Task { await book.load() } }
            .buttonStyle(.dsPillSecondary)
            .frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
      case .empty:
        empty
      case .ready(let day):
        ready(day)
      }
    }
    .padding(DS.Spacing.md)
    .sheet(isPresented: $helpOpen) { ReadinessExplainerSheet() }
  }

  static let ring: CGFloat = 108
  static let stroke: CGFloat = 9

  // MARK: - Chưa có điểm (`EmptyHero`)

  /// Không bao giờ "0": chưa đo được không phải điểm tệ nhất. Thẻ nói ba cách có điểm, cách nào làm được
  /// ngay thì chạm là mở. 23/12: trước là vòng 264 trống nửa màn hình, rồi một đoạn văn năm dòng.
  private var empty: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 4) {
        Text("rd.title").groupTitle()
        Text(String(localized: "rd.empty.message"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 0) {
        way("moon.fill", DS.Color.metricPurple.swiftUI, String(localized: "rd.need.sleep"), String(localized: "rd.need.sleep.sub"), action: onLogSleep)
        Divider().padding(.leading, 44).opacity(0.6)
        way("heart.fill", DS.Color.destructive.swiftUI, String(localized: "rd.need.heart"), String(localized: "rd.need.heart.sub"), action: onOpenBiometrics)
        Divider().padding(.leading, 44).opacity(0.6)
        way("dumbbell.fill", DS.Color.metricRose.swiftUI, String(localized: "rd.need.load"), String(localized: "rd.need.load.sub"), action: onOpenTraining)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Một hàng của thẻ (cách để có điểm, hay một yếu tố của điểm): biểu tượng màu của nhóm, tên, số, và mũi tên khi
  /// chạm được.
  @ViewBuilder private func way(
    _ symbol: String, _ tint: Color, _ title: String, _ sub: String?, value: String? = nil, unit: String? = nil,
    valueTint: Color = DS.Color.foreground.swiftUI, action: (() -> Void)?
  ) -> some View {
    let row = HStack(spacing: 12) {
      IconTile(symbol, tint: tint)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: title).font(DS.TextStyle.body).foregroundStyle(DS.Color.foreground.swiftUI)
        if let sub {
          Text(verbatim: sub).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      if let value {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
          Text(verbatim: value).font(DS.TextStyle.headline.monospacedDigit()).foregroundStyle(valueTint)
          if let unit { Text(verbatim: unit).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI) }
        }
        .fixedSize()
      }
      if action != nil {
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
    }
    .padding(.vertical, DS.Spacing.sm)
    .frame(minHeight: 56)
    .contentShape(Rectangle())
    if let action {
      Button(action: action) { row }.buttonStyle(TodayPressStyle())
    } else {
      row.accessibilityElement(children: .combine)
    }
  }

  /// `openHelp`: mở giải thích, chủ đề này xong.
  private func openHelp() {
    helpOpen = true
    Self.nudges.noteHelpOpened(HelpNudge.readiness, userId: book.userId)
  }

  // MARK: - Có điểm

  private func ready(_ day: ReadinessCard.Day) -> some View {
    let score = day.score ?? 0
    let copy = ReadinessCopyStore.copy
    // Chỉ có tải tập, chưa có HRV / RHR / giấc ngủ → như Hôm nay: chưa chấm
    // (`AssistantSummary.provisional`). 19/10: màn này hiện "80 · Sẵn sàng tập"
    // trong khi Hôm nay nói "Chưa đủ dữ liệu để chấm".
    let hasRecovery = copy.map { ReadinessCard.hasRecoverySignal(day.explain, copy: $0) } ?? true
    let provisional = AssistantSummary.provisional(score: day.score, hasRecovery: hasRecovery)
    let color = provisional ? DS.Color.mutedForeground.swiftUI : Self.statusColor(day.status)
    let subs = copy.map { ReadinessCard.subscores(day.explain, copy: $0) } ?? [:]
    let confidence = ReadinessCard.confidence(subscores: subs)
    // Chưa chấm thì không khuyên cách tập (19/10: "Tập theo kế hoạch — đẩy top set…" ngay dưới "Chưa đủ dữ
    // liệu để chấm"), và không cần thang điểm.
    let advice = provisional
      ? String(localized: "rd.provisional.reason")
      : Self.advice(day.recommendation)
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      HStack {
        Text("rd.title").groupTitle()
        Spacer(minLength: 0)
        Button(action: openHelp) {
          Image(systemName: "info.circle")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "rd.help.a11y")))
      }
      .padding(.vertical, -10)
      .padding(.trailing, -10)

      AdaptiveRow(spacing: DS.Spacing.md, stackedSpacing: DS.Spacing.md) {
        dial(day, score: score, color: color, provisional: provisional)
        VStack(alignment: .leading, spacing: 4) {
          Text(provisional ? String(localized: "rd.provisional.title") : Self.statusLabel(day.status))
            .font(DS.TextStyle.title2)
            .foregroundStyle(provisional ? DS.Color.foreground.swiftUI : color)
            .fixedSize(horizontal: false, vertical: true)
          if !advice.isEmpty {
            Text(verbatim: advice)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .contentShape(Rectangle())
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: (provisional
        ? String(localized: "rd.provisional.title")
        : String(localized: "rd.a11y \(score) \(Self.statusLabel(day.status))")) + ". " + advice))
      .wrongNumberMenu {
        provisional ? nil : Feedback.Metric(name: String(localized: "feedback.metric.readiness"), shown: "\(score)/100")
      }

      if !provisional { scale(day.status, score: score) }

      VStack(spacing: 0) {
        let tiles = ReadinessCard.tiles(subscores: subs, acwr: day.acwr)
        ForEach(tiles, id: \.kind) { t in
          if t.kind != tiles.first?.kind { Divider().padding(.leading, 44).opacity(0.6) }
          factor(t)
        }
      }

      if let confidence, confidence.level != .high {
        note(Self.confidenceText(confidence.measured, low: confidence.level == .low))
      }
      // iOS 27: Apple Health chỉ cho đọc một cửa sổ lịch sử — ghi rõ để điểm không bị đọc như tính trên đủ lịch
      // sử. Không biết cửa sổ thì không hiện gì.
      if let history = Self.historyNote(window: historyWindow, date: book.date) { note(history) }
    }
  }

  private func note(_ text: String) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.caption)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func dial(_ day: ReadinessCard.Day, score: Int, color: Color, provisional: Bool) -> some View {
    ZStack {
      Circle().stroke(ThinBar.track, lineWidth: Self.stroke)
      Circle()
        .trim(from: 0, to: provisional ? 0 : min(max(Double(score) / 100, 0), 1))
        .stroke(
          LinearGradient(colors: [Self.statusDeep(day.status), color], startPoint: .topLeading, endPoint: .bottomTrailing),
          style: StrokeStyle(lineWidth: Self.stroke, lineCap: .round)
        )
        .rotationEffect(.degrees(-90))
      Text(verbatim: provisional ? "—" : "\(score)")
        .font(DS.TextStyle.number(38).weight(.bold).monospacedDigit())
        .foregroundStyle(provisional ? DS.Color.foreground.swiftUI : color)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
    .frame(width: Self.ring - Self.stroke, height: Self.ring - Self.stroke)
    .padding(Self.stroke / 2)
  }

  private func scale(_ status: ReadinessResult.Status, score: Int) -> some View {
    BandScale(
      bands: [
        .init(share: 0.5, color: DS.Color.readinessRed.swiftUI, label: "0–49"),
        .init(share: 0.25, color: DS.Color.readinessYellowGraphic.swiftUI, label: "50–74"),
        .init(share: 0.25, color: DS.Color.readinessGreen.swiftUI, label: "75–100"),
      ],
      current: status == .red ? 0 : status == .yellow ? 1 : 2, position: Double(score) / 100)
  }

  /// Một yếu tố của điểm. Hàng chạm được mở trang riêng của chỉ số ấy (một nguồn cho mỗi số, Kiệt 20/12): tải
  /// tập → Tập luyện, nhịp tim → Sinh trắc học, giấc ngủ chưa ghi → ghi giấc ngủ.
  private func factor(_ t: ReadinessCard.Tile) -> some View {
    let missing = t.subscore == nil && t.acwr == nil
    let action: (() -> Void)? = switch t.kind {
    case .hrv, .rhr: onOpenBiometrics
    case .load, .acwr: onOpenTraining
    case .sleep: missing ? onLogSleep : nil
    }
    let look = Self.look(t.kind)
    return way(
      look.symbol, look.tint, Self.tileLabel(t.kind), missing ? Self.tileUnit(t) : Self.tileSub(t.kind),
      value: missing ? nil : Self.tileValue(t), unit: t.subscore == nil ? nil : "/100",
      valueTint: Self.toneColor(t.tone), action: action)
  }

  private static func look(_ k: ReadinessCard.Tile.Kind) -> (symbol: String, tint: Color) {
    switch k {
    case .hrv: ("waveform.path.ecg", DS.Color.destructive.swiftUI)
    case .rhr: ("heart.fill", DS.Color.destructive.swiftUI)
    case .sleep: ("moon.fill", DS.Color.metricPurple.swiftUI)
    case .load: ("dumbbell.fill", DS.Color.metricRose.swiftUI)
    case .acwr: ("chart.line.uptrend.xyaxis", DS.Color.metricRose.swiftUI)
    }
  }

  // MARK: - Chữ, màu

  /// Lời khuyên theo khoá engine lưu (`recommendationKey`). Chữ của app, không lấy từ `readiness-copy.json` (bản RN
  /// dùng "ACWR", "top set + backoff", "zone 2" và nói "chưa có buổi tập nào" khi chỉ là chưa chấm RPE, 23/12).
  /// Khoá lạ = văn xuôi cũ đã lưu: giữ nguyên.
  static func advice(_ key: String?) -> String {
    switch key {
    case "green_no_load": String(localized: "rd.advice.green_no_load")
    case "green_optimal": String(localized: "rd.advice.green_optimal")
    case "green_watch": String(localized: "rd.advice.green_watch")
    case "listen": String(localized: "rd.advice.listen")
    case "red_load_only": String(localized: "rd.advice.red_load_only")
    case "red_recover": String(localized: "rd.advice.red_recover")
    case "red_rest": String(localized: "rd.advice.red_rest")
    case "yellow_reduce": String(localized: "rd.advice.yellow_reduce")
    case "yellow_sleep": String(localized: "rd.advice.yellow_sleep")
    default: key ?? ""
    }
  }

  static func statusLabel(_ s: ReadinessResult.Status) -> String {
    switch s {
    case .green: String(localized: "rd.status.train")
    case .yellow: String(localized: "rd.status.moderate")
    case .red: String(localized: "rd.status.recover")
    }
  }

  static func statusColor(_ s: ReadinessResult.Status) -> Color {
    switch s {
    case .green: DS.Color.readinessGreen.swiftUI
    case .yellow: DS.Color.readinessYellow.swiftUI
    case .red: DS.Color.readinessRed.swiftUI
    }
  }

  /// Đầu dải màu của cung (`ZONE_DEEP` của RN, bản sáng).
  static func statusDeep(_ s: ReadinessResult.Status) -> Color {
    switch s {
    case .green: Color(hex: "#006e48")
    case .yellow: Color(hex: "#725e00")
    case .red: Color(hex: "#c30039")
    }
  }

  static func toneColor(_ t: ReadinessCard.Tone) -> Color {
    switch t {
    case .green: DS.Color.readinessGreen.swiftUI
    case .yellow: DS.Color.readinessYellow.swiftUI
    case .red: DS.Color.readinessRed.swiftUI
    case .muted: DS.Color.mutedForeground.swiftUI
    }
  }

  /// Tên yếu tố, viết đủ chữ: HRV giữ nguyên vì là tên quen dùng, có dòng phụ nói nó là gì.
  static func tileLabel(_ k: ReadinessCard.Tile.Kind) -> String {
    switch k {
    case .hrv: "HRV"
    case .rhr: String(localized: "rd.tile.rhr")
    case .sleep: String(localized: "rd.tile.sleep")
    case .load: String(localized: "rd.tile.load")
    case .acwr: String(localized: "rd.tile.acwr")
    }
  }

  static func tileSub(_ k: ReadinessCard.Tile.Kind) -> String? {
    switch k {
    case .hrv: String(localized: "rd.tile.hrv.sub")
    case .acwr: String(localized: "rd.tile.acwr.sub")
    default: nil
    }
  }

  static func tileValue(_ t: ReadinessCard.Tile) -> String {
    if let v = t.subscore { return String(v) }
    if let a = t.acwr { return Units.display(a, locale: .app) }
    return "—"
  }

  static func tileUnit(_ t: ReadinessCard.Tile) -> String {
    switch t.need {
    case .readings: return String(localized: "rd.need.readings")
    case .night: return String(localized: "rd.need.night")
    case .session, nil: return String(localized: "rd.need.session")
    }
  }

  static func confidenceText(_ measured: Int, low: Bool) -> String {
    let base =
      measured == 1
      ? String(localized: "rd.confidence.one") : String(localized: "rd.confidence.other \(measured)")
    return low ? "\(base)\(String(localized: "rd.confidence.lowSuffix"))" : base
  }

  /// Ghi chú "lịch sử giới hạn" (iOS 27): `nil` khi không biết hoặc không
  /// giới hạn — khi ấy phần chi tiết như trước.
  static func historyNote(window: HealthHistoryWindow, date: LocalDate) -> String? {
    switch window.note(through: date) {
    case .short: String(localized: "rd.history.short")
    case .limited: String(localized: "rd.history.limited")
    case nil: nil
    }
  }
}

/// Câu chữ của thẻ (`readiness-copy.json`, chép máy từ `readiness-i18n.ts`):
/// đọc một lần. `nil` chỉ khi tệp đi kèm app hỏng — khi ấy thẻ không hiện dòng
/// giải thích / lời khuyên, chứ không bịa.
enum ReadinessCopyStore {
  static let copy: ReadinessCard.Copy? = {
    guard let url = Bundle.main.url(forResource: "readiness-copy", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode(ReadinessCard.Copy.self, from: data)
  }()
}
