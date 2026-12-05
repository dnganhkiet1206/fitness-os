import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn ghi giấc ngủ (#527, làm lại 05/12 theo mock `docs/design/mocks/sleep-log-and-plans.html`,
/// Kiệt duyệt).
///
/// - Ảnh Koa ngủ (cùng tranh thẻ Giấc ngủ ở Hôm nay) mang thời lượng và điểm.
/// - Giờ đi ngủ / giờ dậy (mặc định 23:00 / 07:00); thời lượng ngoài 10–960 phút thì báo và
///   khoá nút.
/// - KHÔNG còn ô nhập phút Sâu / REM / Nhẹ: không ai tự biết. Giai đoạn chỉ hiện khi Apple
///   Health đã đo đêm đó, và chỉ để xem.
/// - Ba câu chạm (`SleepSurvey`) thay năm biểu tượng không chữ. Không câu nào chọn sẵn; chưa
///   đủ ba câu thì không có điểm và đêm được lưu với `quality = null`.
/// - Thẻ "Cách tính điểm" luôn hiện thang điểm và từng dòng trừ điểm (Kiệt 05/12: điểm phải
///   có chú thích).
/// - Đêm của Apple Health: điền sẵn; lưu mà có sửa giờ thì hỏi lại. Mất mạng: xếp hàng.
///
/// Không ghi ngược Apple Health (guardrail #527). Mở từ deep link `ascnd://log-sleep`.
struct LogSleepView: View {
  let makeLogger: () -> SleepLogger?
  var onDone: () -> Void = {}
  /// Số phút người dùng vừa nói với Koa (16/10): giờ ngủ = giờ dậy − số phút này.
  var presetMinutes: Int?

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var logger: SleepLogger?
  @State private var bed = SleepLog.Clock.defaultBed
  @State private var wake = SleepLog.Clock.defaultWake
  /// Giai đoạn của Health (chuỗi phút) — gửi nguyên khi lưu; người dùng không sửa.
  @State private var stages = ["", "", ""]
  @State private var survey = SleepSurvey()
  @State private var message: String?
  @State private var confirming = 0
  @State private var prefilled = false

  private var span: SleepLog.Span {
    logger?.span(bed: bed, wake: wake) ?? SleepLog.lastNight(bed: bed, wake: wake, ref: EpochMillis(Date()), in: .current)
  }

  private var score: Int? { survey.score(minutes: span.minutes) }

  private var durationError: String? {
    SleepLog.durationBad(span.minutes)
      ? String(localized: "weight.outOfRange \("10") \("960") \(String(localized: "sleepLog.minutes"))") : nil
  }

  private var canSave: Bool {
    guard let logger, !logger.submitting, !logger.done else { return false }
    return durationError == nil
  }

  /// Phút từng giai đoạn của đêm Health (sâu, REM, nhẹ) — rỗng khi không có đồng hồ.
  private var healthStages: [Double] {
    let owned = SleepLog.healthStages(logger?.healthNight)
    let values = SleepLog.stageColumns.map { owned[$0] ?? 0 }
    return values.contains { $0 > 0 } ? values : []
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 14) {
        hero
        VStack(spacing: 12) {
          if logger?.healthNight != nil {
            Text(String(localized: "sleepLog.healthNote"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          times
          if !healthStages.isEmpty { stagesCard }
          surveyCard
          ScoreExplainer(survey: survey, minutes: span.minutes)
          ForEach([durationError, message].compactMap { $0 }, id: \.self) { text in
            Text(verbatim: text)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        .padding(.horizontal, DS.Spacing.md)
      }
      .padding(.bottom, DS.Spacing.lg)
    }
    .ignoresSafeArea(edges: .top)
    .scrollIndicators(.hidden)
    .background(DS.Color.background.swiftUI)
    .safeAreaInset(edge: .bottom) { saveBar }
    .accessibilityIdentifier("sleepLog.screen")
    .alert(
      String(localized: "sleepLog.override.title"),
      isPresented: Binding(get: { confirming > 0 }, set: { if !$0 { confirming = 0 } })
    ) {
      Button(String(localized: "common.cancel"), role: .cancel) {}
      Button(String(localized: "sleepLog.override.confirm")) { Task { await save() } }
    } message: {
      Text(String(localized: "sleepLog.override.message \(confirming)"))
    }
    .task {
      guard logger == nil else { return }
      let l = makeLogger()
      logger = l
      await l?.load()
      prefill()
    }
    .onDisappear { logger?.close() }
  }

  // MARK: - Phần màn

  private var hero: some View {
    Color.clear
      .frame(height: 236)
      .overlay {
        Image("DaySleepScene")
          .resizable()
          .scaledToFill()
          .accessibilityHidden(true)
      }
      .overlay {
        LinearGradient(
          stops: [
            .init(color: .black.opacity(0.18), location: 0), .init(color: .clear, location: 0.35),
            .init(color: Color(red: 0.12, green: 0.09, blue: 0.31).opacity(0.85), location: 1),
          ], startPoint: .top, endPoint: .bottom)
      }
      .overlay(alignment: .bottom) {
        HStack(alignment: .bottom) {
          VStack(alignment: .leading, spacing: 0) {
            Text("sleepv2.lastNight")
              .font(.system(size: 12, weight: .semibold))
              .textCase(.uppercase)
              .opacity(0.8)
            Text(verbatim: durationText)
              .font(.system(size: 36, weight: .bold).monospacedDigit())
              .contentTransition(.numericText())
          }
          Spacer(minLength: 8)
          scoreBubble
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
      }
      .clipped()
      .accessibilityElement(children: .combine)
      // Nút đóng cuộn cùng ảnh, để không đè lên chữ "Đêm qua" khi cuộn.
      .overlay(alignment: .topLeading) { closeButton }
  }

  private var durationText: String {
    String(localized: "sleepv2.hm \(span.minutes / 60) \(String(format: "%02d", span.minutes % 60))")
  }

  @ViewBuilder private var scoreBubble: some View {
    if let score {
      HStack(spacing: 9) {
        ZStack {
          Circle().stroke(.white.opacity(0.25), lineWidth: 4)
          Circle()
            .trim(from: 0, to: CGFloat(score) / 10)
            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(-90))
          Text(verbatim: "\(score)").font(.system(size: 15, weight: .bold).monospacedDigit())
        }
        .frame(width: 36, height: 36)
        VStack(alignment: .leading, spacing: 0) {
          Text(ScoreExplainer.bandTitle(SleepSurvey.Band(score: score))).font(.system(size: 13, weight: .bold))
          Text("sleepv2.score.of").font(.system(size: 10.5)).opacity(0.8)
        }
      }
      .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 7)
      .glassBubble()
      .transition(.scale(scale: 0.9).combined(with: .opacity))
    } else {
      Text("sleepv2.noScore \(survey.answered)")
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassBubble()
    }
  }

  private var closeButton: some View {
    Button {
      dismiss()
    } label: {
      Image(systemName: "xmark")
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 36, height: 36)
        .glassBubble(circle: true)
        .frame(width: 44, height: 44)
    }
    .padding(.leading, 10)
    .padding(.top, 10)
    .accessibilityLabel(Text("common.cancel"))
    .accessibilityIdentifier("sleepLog.close")
  }

  private var times: some View {
    HStack(spacing: 10) {
      timeBox("sleepLog.bedtime", "moon.fill", $bed)
      Image(systemName: "arrow.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.6))
        .accessibilityHidden(true)
      timeBox("sleepLog.wake", "sun.max.fill", $wake)
    }
    .sleepCard()
  }

  private func timeBox(_ key: String.LocalizationValue, _ icon: String, _ value: Binding<SleepLog.Clock>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Label(String(localized: key), systemImage: icon)
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      DatePicker(
        String(localized: key),
        selection: Binding(
          get: {
            Calendar.current.date(
              bySettingHour: value.wrappedValue.hour, minute: value.wrappedValue.minute, second: 0, of: Date()) ?? Date()
          },
          set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            value.wrappedValue = SleepLog.Clock(hour: c.hour ?? 0, minute: c.minute ?? 0)
          }),
        displayedComponents: .hourAndMinute
      )
      .labelsHidden()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  private static let stageTints: [Color] = [
    Color(red: 0.29, green: 0.25, blue: 0.72), Color(red: 0.69, green: 0.48, blue: 0.90),
    Color(red: 0.42, green: 0.63, blue: 0.85),
  ]
  private static let stageKeys: [String.LocalizationValue] = ["sleepLog.deep", "sleepLog.rem", "sleepLog.light"]

  private var stagesCard: some View {
    let values = healthStages
    let total = max(values.reduce(0, +), 1)
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("sleepv2.stages.title").font(.system(size: 16, weight: .bold))
        Spacer()
        Label(String(localized: "sleepv2.stages.source"), systemImage: "applewatch")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .padding(.horizontal, 8).padding(.vertical, 3)
          .background(DS.Color.secondary.swiftUI, in: Capsule())
      }
      GeometryReader { geo in
        HStack(spacing: 2) {
          ForEach(values.indices, id: \.self) { i in
            Self.stageTints[i].frame(width: max(0, geo.size.width * values[i] / total - 2))
          }
        }
        .clipShape(Capsule())
      }
      .frame(height: 10)
      .accessibilityHidden(true)
      HStack(alignment: .top) {
        ForEach(values.indices, id: \.self) { i in
          VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
              RoundedRectangle(cornerRadius: 2.5).fill(Self.stageTints[i]).frame(width: 8, height: 8)
              Text(String(localized: Self.stageKeys[i]))
            }
            .font(.system(size: 11))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Text(verbatim: "\(Int(values[i]) / 60)h\(String(format: "%02d", Int(values[i]) % 60))")
              .font(.system(size: 15, weight: .bold).monospacedDigit())
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
        }
      }
    }
    .sleepCard()
  }

  private var surveyCard: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text("sleepv2.survey.title").font(.system(size: 16, weight: .bold))
        Spacer()
        Text("sleepv2.survey.hint")
          .font(.system(size: 11.5))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(.bottom, 10)
      question("sleepv2.q.latency", options: SleepSurvey.Latency.allCases, selection: $survey.latency, id: "latency") {
        ScoreExplainer.latencyLabel($0)
      }
      question("sleepv2.q.wakings", options: SleepSurvey.Wakings.allCases, selection: $survey.wakings, id: "wakings") {
        ScoreExplainer.wakingsLabel($0)
      }
      question("sleepv2.q.rested", options: SleepSurvey.Rested.allCases, selection: $survey.rested, id: "rested") {
        ScoreExplainer.restedLabel($0)
      }
    }
    .sleepCard()
    .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: survey)
  }

  private func question<T: Hashable>(
    _ title: LocalizedStringKey, options: [T], selection: Binding<T?>, id: String, label: @escaping (T) -> String
  ) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
      HStack(spacing: 2) {
        ForEach(Array(options.enumerated()), id: \.offset) { i, option in
          let on = selection.wrappedValue == option
          Button {
            selection.wrappedValue = on ? nil : option
          } label: {
            Text(verbatim: label(option))
              .font(.system(size: 12.5, weight: on ? .bold : .medium))
              .lineLimit(1)
              .minimumScaleFactor(0.8)
              .foregroundStyle(on ? DS.Color.metricPurple.swiftUI : DS.Color.secondaryForeground.swiftUI)
              .frame(maxWidth: .infinity, minHeight: 34)
              .background {
                if on {
                  RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(DS.Color.card.swiftUI)
                    .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
                    .overlay(
                      RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(DS.Color.metricPurple.swiftUI.opacity(0.3), lineWidth: 1))
                }
              }
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(on ? .isSelected : [])
          .accessibilityIdentifier("sleepLog.\(id).\(i)")
        }
      }
      .padding(3)
      .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .dsHaptic(.selection, trigger: selection.wrappedValue)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text(title))
    }
    .padding(.top, 8)
  }

  private var saveBar: some View {
    Button {
      requestSave()
    } label: {
      Text(score == nil ? "sleepv2.saveTimes" : "sleepLog.save")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(DS.Color.primaryForeground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(DS.Color.primary.swiftUI, in: Capsule())
    }
    .buttonStyle(.plain)
    .disabled(!canSave)
    .opacity(canSave ? 1 : 0.5)
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .background(DS.Color.background.swiftUI.ignoresSafeArea(edges: .bottom))
    .accessibilityIdentifier("sleepLog.save")
  }

  // MARK: - Hành động

  /// Điền sẵn MỘT lần từ đêm của Health — không giật chữ khỏi tay người đang chọn.
  private func prefill() {
    guard !prefilled else { return }
    if let night = logger?.healthNight {
      prefilled = true
      if let b = SleepLog.millis(night["bedtime"]) { bed = SleepLog.clock(EpochMillis(b), in: .current) }
      if let w = SleepLog.millis(night["waketime"]) { wake = SleepLog.clock(EpochMillis(w), in: .current) }
      stages = SleepLog.prefill(SleepLog.healthStages(night))
    }
    // Độ dài người dùng đã xác nhận với Koa thắng: giữ giờ dậy, lùi giờ ngủ.
    if let m = presetMinutes, m > 0 {
      prefilled = true
      let total = ((wake.hour * 60 + wake.minute - m) % 1440 + 1440) % 1440
      bed = SleepLog.Clock(hour: total / 60, minute: total % 60)
    }
  }

  /// Mất mạng: xếp hàng ngay. Có mạng: có sửa giờ của Health thì hỏi lại trước.
  private func requestSave() {
    guard let logger else { return }
    if services.sync.online {
      let n = logger.healthChanges(span: span, stages: stages)
      if n > 0 {
        confirming = n
        return
      }
    }
    Task { await save() }
  }

  private func save() async {
    guard let logger else { return }
    message = nil
    switch await logger.submit(span: span, quality: score, stages: stages, online: services.sync.online) {
    case .saved:
      AccessibilityNotification.Announcement(String(localized: "sleepLog.saved")).post()
      onDone()
      dismiss()
    case .queued:
      AccessibilityNotification.Announcement(String(localized: "weight.queued")).post()
      onDone()
      dismiss()
    case .invalid, .unavailable:
      break
    case .replaceGone:
      show(String(localized: "sleepLog.gone"))
    case .failed:
      show(String(localized: "async.error.generic"))
    }
  }

  private func show(_ text: String) {
    message = text
    AccessibilityNotification.Announcement(text).post()
  }
}

/// Thẻ "Cách tính điểm": thang điểm bốn mức và từng dòng trừ điểm của câu trả lời hiện tại
/// (Kiệt 05/12: điểm giấc ngủ phải có chú thích để người dùng hiểu).
struct ScoreExplainer: View {
  let survey: SleepSurvey
  let minutes: Int

  var body: some View {
    let score = survey.score(minutes: minutes)
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Image(systemName: "info.circle.fill").foregroundStyle(DS.Color.metricPurple.swiftUI)
        Text("sleepv2.explain.title").font(.system(size: 15, weight: .bold))
      }
      bands(current: score.map { SleepSurvey.Band(score: $0) })
      if let score {
        VStack(spacing: 6) {
          line(String(localized: "sleepv2.explain.start"), "10", strong: false)
          ForEach(survey.deductions(minutes: minutes), id: \.self) { d in
            line(Self.deductionLabel(d), "−\(d.points)", strong: false)
          }
          Divider()
          line(String(localized: "sleepv2.explain.total"), "\(score)/10", strong: true)
        }
        .font(.system(size: 13))
      } else {
        Text("sleepv2.explain.pending")
          .font(.system(size: 12.5))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text("sleepv2.explain.method")
        .font(.system(size: 11.5))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
    }
    .sleepCard()
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("sleepLog.explain")
  }

  private func bands(current: SleepSurvey.Band?) -> some View {
    HStack(spacing: 4) {
      ForEach(SleepSurvey.Band.allCases, id: \.self) { band in
        let on = band == current
        VStack(spacing: 1) {
          Text(verbatim: "\(band.range.lowerBound)–\(band.range.upperBound)")
            .font(.system(size: 12, weight: .bold).monospacedDigit())
          Text(Self.bandShort(band)).font(.system(size: 10.5, weight: .medium))
        }
        .foregroundStyle(on ? Color.white : DS.Color.secondaryForeground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(
          on ? DS.Color.metricPurple.swiftUI : DS.Color.secondary.swiftUI,
          in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      }
    }
  }

  private func line(_ label: String, _ value: String, strong: Bool) -> some View {
    HStack {
      Text(verbatim: label)
        .foregroundStyle(strong ? DS.Color.foreground.swiftUI : DS.Color.secondaryForeground.swiftUI)
      Spacer()
      Text(verbatim: value).monospacedDigit()
    }
    .fontWeight(strong ? .bold : .regular)
  }

  static func bandTitle(_ b: SleepSurvey.Band) -> String {
    switch b {
    case .poor: String(localized: "sleepv2.band.poor")
    case .fair: String(localized: "sleepv2.band.fair")
    case .good: String(localized: "sleepv2.band.good")
    case .great: String(localized: "sleepv2.band.great")
    }
  }

  static func bandShort(_ b: SleepSurvey.Band) -> String {
    switch b {
    case .poor: String(localized: "sleepv2.bandShort.poor")
    case .fair: String(localized: "sleepv2.bandShort.fair")
    case .good: String(localized: "sleepv2.bandShort.good")
    case .great: String(localized: "sleepv2.bandShort.great")
    }
  }

  static func latencyLabel(_ l: SleepSurvey.Latency) -> String {
    switch l {
    case .under15: String(localized: "sleepv2.latency.0")
    case .from15to30: String(localized: "sleepv2.latency.1")
    case .from30to60: String(localized: "sleepv2.latency.2")
    case .over60: String(localized: "sleepv2.latency.3")
    }
  }

  static func wakingsLabel(_ w: SleepSurvey.Wakings) -> String {
    switch w {
    case .never: String(localized: "sleepv2.wakings.0")
    case .oneOrTwo: String(localized: "sleepv2.wakings.1")
    case .threePlus: String(localized: "sleepv2.wakings.2")
    }
  }

  static func restedLabel(_ r: SleepSurvey.Rested) -> String {
    switch r {
    case .veryTired: String(localized: "sleepv2.rested.0")
    case .tired: String(localized: "sleepv2.rested.1")
    case .okay: String(localized: "sleepv2.rested.2")
    case .fresh: String(localized: "sleepv2.rested.3")
    }
  }

  static func deductionLabel(_ d: SleepSurvey.Deduction) -> String {
    switch d {
    case .latency(let l): String(localized: "sleepv2.d.latency \(latencyLabel(l))")
    case .wakings(let w): String(localized: "sleepv2.d.wakings \(wakingsLabel(w))")
    case .rested(let r): String(localized: "sleepv2.d.rested \(restedLabel(r).lowercased())")
    case .shortNight: String(localized: "sleepv2.explain.short")
    }
  }
}

extension View {
  /// Thẻ trắng của màn ghi giấc ngủ (cùng mặt thẻ của mock: bo 22, viền mảnh, bóng ấm).
  fileprivate func sleepCard() -> some View {
    padding(.horizontal, 15)
      .padding(.vertical, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 22, style: .continuous)
          .stroke(DS.Color.border.swiftUI.opacity(0.6), lineWidth: 0.5))
  }

  /// Bong bóng kính trên ảnh (nút đóng, điểm) — nền đặc khi Giảm trong suốt.
  fileprivate func glassBubble(circle: Bool = false) -> some View {
    modifier(GlassBubble(circle: circle))
  }
}

private struct GlassBubble: ViewModifier {
  let circle: Bool
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: circle ? 18 : 22, style: .continuous)
    content
      .background {
        if reduceTransparency {
          shape.fill(Color(red: 0.16, green: 0.13, blue: 0.36))
        } else {
          shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark)
        }
      }
      .overlay(shape.stroke(.white.opacity(0.3), lineWidth: 0.5))
  }
}
