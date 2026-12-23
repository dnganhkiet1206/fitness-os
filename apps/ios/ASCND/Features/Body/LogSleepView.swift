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
  /// Mở thẳng ở một đêm cũ chưa ghi (từ màn Giấc ngủ), theo ngày thức dậy.
  var night: LocalDate?

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var logger: SleepLogger?
  @State private var bed = SleepLog.Clock.defaultBed
  @State private var wake = SleepLog.Clock.defaultWake
  /// Giai đoạn của Health (chuỗi phút) — gửi nguyên khi lưu; người dùng không sửa.
  @State private var stages = ["", "", ""]
  @State private var survey = SleepSurvey()
  @State private var message: String?
  @State private var confirming = 0
  @State private var prefilled = false
  /// Giờ đang hiện lấy từ đâu khi không có Health / đêm đã ghi (Kiệt 16/12): lịch ngủ người
  /// dùng tự đặt, không thì giờ quen. `nil` = người dùng đã tự chọn / Health / đã ghi.
  @State private var autoSource: AutoSource?
  @Environment(ProfileBook.self) private var profileBook: ProfileBook?

  private enum AutoSource { case schedule, usual }
  /// Đêm qua đã ghi rồi → hỏi trước khi ghi lại (Kiệt 14/12).
  @State private var askRelog = false
  /// Độ cuộn của nội dung — thẻ ảnh trên cùng co lại theo nó rồi ghim (Kiệt 05/12: nút đóng,
  /// "Đêm qua" và điểm phải luôn thấy khi cuộn).
  @State private var scrollY: CGFloat = 0

  private static let heroMax: CGFloat = 236
  private static let heroMin: CGFloat = 138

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
        Color.clear.frame(height: Self.heroMax)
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
    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
      scrollY = y
    }
    .ignoresSafeArea(edges: .top)
    .scrollIndicators(.hidden)
    .background(DS.Color.background.swiftUI)
    .overlay(alignment: .top) { hero.ignoresSafeArea(edges: .top) }
    .safeAreaInset(edge: .bottom) { saveBar }
    .fullSheet()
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
    .alert(
      logger?.pastDay == nil ? String(localized: "sleepLog.relog.title") : String(localized: "sleepLog.relogPast.title"),
      isPresented: $askRelog
    ) {
      Button(String(localized: "common.cancel"), role: .cancel) {
        // Vừa chọn đêm này từ menu: quay về đêm qua, không đóng cả màn.
        guard let logger, logger.pastDay != nil, night == nil else { return dismiss() }
        Task {
          await logger.choose(nil)
          restart()
        }
      }
      Button(String(localized: "sleepLog.relog.confirm")) {}
    } message: {
      if let m = logger?.logged?.minutes {
        let length = String(localized: "today.d.sleep \(m / 60) \(m % 60)")
        Text(
          verbatim: logger?.pastDay == nil
            ? String(localized: "sleepLog.relog.message \(length)") : String(localized: "sleepLog.relogPast.message \(length)"))
      }
    }
    .loadTask {
      guard logger == nil else { return }
      let l = makeLogger()
      logger = l
      await l?.choose(night)
      prefill()
      // Đã có giấc chính hôm nay mà không phải lối "đã nói với Koa bao lâu" → hỏi trước.
      if l?.logged != nil, presetMinutes == nil { askRelog = true }
    }
    .onDisappear { logger?.close() }
  }

  // MARK: - Phần màn

  /// Thẻ ảnh ghim trên cùng: cao 236 khi chưa cuộn, co theo độ cuộn tới 138 rồi đứng yên;
  /// kéo xuống quá đầu thì giãn ra. Nút đóng, "Đêm qua" và điểm luôn nằm trong thẻ.
  private var hero: some View {
    let height = max(Self.heroMin, Self.heroMax - scrollY)
    let pinned = scrollY > Self.heroMax - Self.heroMin
    return Color.clear
      .frame(height: height)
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
            Text(verbatim: nightName)
              .font(DS.TextStyle.sized(12, .semibold))
              .textCase(.uppercase)
              .opacity(0.8)
            Text(verbatim: durationText)
              .font(DS.TextStyle.sized(36, .bold).monospacedDigit())
              .contentTransition(.numericText())
          }
          Spacer(minLength: 8)
          scoreBubble
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
      }
      .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: pinned ? 22 : 0, bottomTrailingRadius: pinned ? 22 : 0, style: .continuous))
      .shadow(color: .black.opacity(pinned ? 0.18 : 0), radius: 8, y: 3)
      .accessibilityElement(children: .combine)
      .overlay(alignment: .topLeading) { closeButton }
      .overlay(alignment: .topTrailing) { nightPicker }
  }

  private var durationText: String {
    SleepInsights.duration(Double(span.minutes))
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
          Text(verbatim: "\(score)").font(DS.TextStyle.sized(15, .bold).monospacedDigit())
        }
        .frame(width: 36, height: 36)
        VStack(alignment: .leading, spacing: 0) {
          Text(ScoreExplainer.bandTitle(SleepSurvey.Band(score: score))).font(DS.TextStyle.sized(13, .bold))
          Text("sleepv2.score.of").font(DS.TextStyle.sized(10.5)).opacity(0.8)
        }
      }
      .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 7)
      .glassBubble()
      .transition(.scale(scale: 0.9).combined(with: .opacity))
    } else {
      Text("sleepv2.noScore \(survey.answered)")
        .font(DS.TextStyle.sized(12, .semibold))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassBubble()
    }
  }

  private func name(_ day: LocalDate) -> String {
    // Nói rõ là ngày THỨC DẬY: "Thứ Hai" trơ trọi có thể hiểu là tối thứ Hai đi ngủ.
    String(localized: "sleepLog.wokeOn \(day.calendarDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(.app)))")
  }

  private var nightName: String { logger?.pastDay.map(name) ?? String(localized: "sleepv2.lastNight") }

  /// Ghi bù (22/12): quên ghi một đêm thì chọn lại đêm ấy ở đây. Ngày là ngày thức dậy, như danh sách đêm.
  private var nightPicker: some View {
    Menu {
      Picker(String(localized: "sleepLog.night"), selection: Binding(get: { logger?.pastDay }, set: { switchNight($0) })) {
        Text("sleepv2.lastNight").tag(LocalDate?.none)
        ForEach(logger?.pastDays ?? [], id: \.self) { Text(verbatim: name($0)).tag(LocalDate?.some($0)) }
      }
    } label: {
      Label(String(localized: "sleepLog.night"), systemImage: "calendar")
        .font(DS.TextStyle.sized(13, .semibold))
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .glassBubble()
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .padding(.trailing, 14)
    .padding(.top, 10)
    .accessibilityValue(Text(verbatim: nightName))
    .accessibilityIdentifier("sleepLog.night")
  }

  /// Đổi đêm: câu trả lời và giờ của đêm trước không đi theo.
  private func switchNight(_ day: LocalDate?) {
    guard let logger, logger.pastDay != day else { return }
    Task {
      await logger.choose(day)
      restart()
      askRelog = logger.logged != nil
    }
  }

  private func restart() {
    survey = SleepSurvey()
    stages = ["", "", ""]
    message = nil
    bed = .defaultBed
    wake = .defaultWake
    autoSource = nil
    prefilled = false
    prefill()
  }

  private var closeButton: some View {
    Button {
      dismiss()
    } label: {
      Image(systemName: "xmark")
        .font(DS.TextStyle.sized(14, .bold))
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
    VStack(alignment: .leading, spacing: 10) {
      // Chữ rất lớn: hai ô giờ xếp dọc. Đặt cạnh nhau thì ô chọn giờ đẩy cả trang tràn khỏi hai mép (22/12).
      let large = typeSize.isAccessibilitySize
      let row = large ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
      row {
        timeBox("sleepLog.bedtime", "moon.fill", userBinding($bed))
        Image(systemName: large ? "arrow.down" : "arrow.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.6))
          .accessibilityHidden(true)
        timeBox("sleepLog.wake", "sun.max.fill", userBinding($wake))
      }
      // ~~Dòng "Điền theo lịch ngủ của bạn"~~ bỏ 17/12 (Kiệt, gọn màn); giờ vẫn chỉ điền sẵn, chưa lưu
      // tới khi bấm Lưu. Nút "Ngủ như hôm qua" chỉ hiện khi giờ đang khác hôm qua (trước: hiện mờ).
      if let y = logger?.previousNight, y.bed != bed || y.wake != wake {
        Button {
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
            bed = y.bed
            wake = y.wake
            autoSource = nil
          }
          AccessibilityNotification.Announcement(String(localized: "sleepLog.likeYesterday.done")).post()
        } label: {
          Label(
            String(localized: "sleepLog.likeYesterday \(ClockText.text(y.bed)) \(ClockText.text(y.wake))"),
            systemImage: "arrow.counterclockwise")
            .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(DS.Color.primary.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DS.Color.secondary.swiftUI, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sleepLog.likeYesterday")
      }
    }
    .sleepCard()
  }

  /// Ô giờ người dùng tự chỉnh: bỏ dòng "theo lịch" vì giờ không còn từ lịch.
  private func userBinding(_ value: Binding<SleepLog.Clock>) -> Binding<SleepLog.Clock> {
    Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; autoSource = nil })
  }

  private func timeBox(_ key: String.LocalizationValue, _ icon: String, _ value: Binding<SleepLog.Clock>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Label(String(localized: key), systemImage: icon)
        .font(DS.TextStyle.sized(11.5, .semibold))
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
        Text("sleepv2.stages.title").font(DS.TextStyle.sized(16, .bold))
        Spacer()
        Label(String(localized: "sleepv2.stages.source"), systemImage: "applewatch")
          .font(DS.TextStyle.sized(11, .semibold))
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
            .font(DS.TextStyle.sized(11))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Text(verbatim: "\(Int(values[i]) / 60)h\(String(format: "%02d", Int(values[i]) % 60))")
              .font(DS.TextStyle.sized(15, .bold).monospacedDigit())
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
      // ~~"Chạm để chọn"~~ bỏ 17/12 (Kiệt, gọn màn): các ô đã là nút.
      Text(logger?.pastDay == nil ? "sleepv2.survey.title" : "sleepLog.survey.past").font(DS.TextStyle.sized(16, .bold))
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
    // Token `standard` (12/12, cùng 0,25 s, thay `.snappy` viết tay).
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: survey)
  }

  private func question<T: Hashable>(
    _ title: LocalizedStringKey, options: [T], selection: Binding<T?>, id: String, label: @escaping (T) -> String
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(DS.TextStyle.sized(14, .semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
      // Chữ rất lớn: hai cột, không thì "30–60p" bị cắt thành "30–6…" (22/12).
      let row = typeSize.isAccessibilitySize
        ? AnyLayout(TwoColumns(spacing: 7)) : AnyLayout(HStackLayout(spacing: 7))
      row {
        ForEach(Array(options.enumerated()), id: \.offset) { i, option in
          let on = selection.wrappedValue == option
          let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
          Button {
            selection.wrappedValue = on ? nil : option
          } label: {
            Text(verbatim: label(option))
              .font(DS.TextStyle.sized(13.5, on ? .semibold : .medium))
              .lineLimit(1)
              .minimumScaleFactor(0.75)
              .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
              .padding(.horizontal, 4)
              .frame(maxWidth: .infinity, minHeight: 44)
              .background(on ? DS.Color.metricPurple.swiftUI : DS.Color.secondary.swiftUI.opacity(0.55), in: shape)
              .overlay(shape.strokeBorder(on ? Color.clear : DS.Color.border.swiftUI.opacity(0.8), lineWidth: 0.75))
              .shadow(color: on ? DS.Color.metricPurple.swiftUI.opacity(0.3) : .clear, radius: 5, y: 2)
              .contentShape(shape)
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(on ? .isSelected : [])
          .accessibilityIdentifier("sleepLog.\(id).\(i)")
        }
      }
      .dsHaptic(.selection, trigger: selection.wrappedValue)
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text(title))
    }
    .padding(.top, 12)
  }

  private var saveBar: some View {
    Button {
      requestSave()
    } label: {
      Text(score == nil ? "sleepv2.saveTimes" : "sleepLog.save")
        .font(DS.TextStyle.sized(17, .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(DS.Color.primaryForeground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(DS.Color.primary.swiftUI, in: Capsule())
    }
    .buttonStyle(.plain)
    .disabled(!canSave)
    .opacity(canSave ? 1 : 0.5)
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .ascndBottomBar()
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
    // Đêm đã ghi tay: bắt đầu từ giờ đã lưu, không phải 23:00–7:00.
    if !prefilled, let saved = logger?.logged {
      prefilled = true
      bed = saved.bed
      wake = saved.wake
    }
    // Chưa có gì: điền theo lịch ngủ người dùng tự đặt, không thì giờ quen (Kiệt 16/12).
    if !prefilled {
      if let s = SleepLog.schedule(profileBook?.profile) {
        bed = s.bed
        wake = s.wake
        autoSource = .schedule
      } else if let u = logger?.usual {
        bed = u.bed
        wake = u.wake
        autoSource = .usual
      }
      prefilled = autoSource != nil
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

/// Thẻ "Đêm qua của bạn": nói bằng lời thường đêm qua ngủ thế nào, điểm nằm đâu trên thang,
/// điều gì kéo điểm xuống và một mẹo cho điều nặng nhất. Kiệt 05/12: bản "Bắt đầu 10 / −2 /
/// luật cố định" hợp với dev, không hợp với người dùng.
struct ScoreExplainer: View {
  let survey: SleepSurvey
  let minutes: Int

  var body: some View {
    let score = survey.score(minutes: minutes)
    let hurts = survey.deductions(minutes: minutes)
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 4) {
        Text(score == nil ? "sleepv2.read.titlePending" : "sleepv2.read.title")
          .font(DS.TextStyle.sized(12, .semibold))
          .textCase(.uppercase)
          .tracking(0.6)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(verbatim: score.map { Self.verdict(SleepSurvey.Band(score: $0)) } ?? String(localized: "sleepv2.read.pending"))
          .font(DS.TextStyle.sized(score == nil ? 15 : 18, score == nil ? .medium : .bold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      ScoreScale(score: score)
      if score != nil {
        if hurts.isEmpty {
          Label {
            Text("sleepv2.read.none")
          } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Color.readinessGreen.swiftUI)
          }
          .font(DS.TextStyle.sized(14))
        } else {
          VStack(alignment: .leading, spacing: 8) {
            Text("sleepv2.read.hurt")
              .font(DS.TextStyle.sized(13, .semibold))
              .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
            ForEach(hurts, id: \.self) { d in
              HStack(spacing: 10) {
                Image(systemName: Self.icon(d))
                  .font(DS.TextStyle.sized(13, .semibold))
                  .foregroundStyle(DS.Color.metricPurple.swiftUI)
                  .frame(width: 28, height: 28)
                  .background(DS.Color.metricPurple.swiftUI.opacity(0.1), in: Circle())
                Text(verbatim: Self.deductionLabel(d))
                  .font(DS.TextStyle.sized(14))
                  .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(verbatim: String(localized: "sleepv2.read.points \(d.points)"))
                  .font(DS.TextStyle.sized(12, .semibold).monospacedDigit())
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            }
          }
          if let top = hurts.max(by: { $0.points < $1.points }) {
            HStack(alignment: .top, spacing: 10) {
              Image(systemName: "lightbulb.fill")
                .font(DS.TextStyle.sized(13))
                .foregroundStyle(DS.Color.goldLight.swiftUI)
                .padding(.top, 1)
              Text(verbatim: Self.tip(top))
                .font(DS.TextStyle.sized(13.5))
                .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.96, green: 0.76, blue: 0.28).opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
        }
      }
    }
    .sleepCard()
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("sleepLog.explain")
  }

  /// Một câu nói đêm qua thế nào, theo mức điểm.
  static func verdict(_ b: SleepSurvey.Band) -> String {
    switch b {
    case .poor: String(localized: "sleepv2.read.poor")
    case .fair: String(localized: "sleepv2.read.fair")
    case .good: String(localized: "sleepv2.read.good")
    case .great: String(localized: "sleepv2.read.great")
    }
  }

  static func icon(_ d: SleepSurvey.Deduction) -> String {
    switch d {
    case .latency: "hourglass"
    case .wakings: "moon.zzz"
    case .rested: "battery.25percent"
    case .shortNight: "clock"
    }
  }

  /// Mẹo cho điều kéo điểm xuống nhiều nhất (lời khuyên vệ sinh giấc ngủ phổ thông).
  static func tip(_ d: SleepSurvey.Deduction) -> String {
    switch d {
    case .latency: String(localized: "sleepv2.tip.latency")
    case .wakings: String(localized: "sleepv2.tip.wakings")
    case .rested: String(localized: "sleepv2.tip.rested")
    case .shortNight: String(localized: "sleepv2.tip.short")
    }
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

/// Thanh bốn mức (Kém / Tạm / Khá / Tốt) với chấm đánh dấu điểm hiện tại; chưa có điểm thì
/// chỉ có thanh.
private struct ScoreScale: View {
  let score: Int?

  private static let colors: [Color] = [
    DS.Color.metricRose.swiftUI, DS.Color.metricOrangeGraphic.swiftUI,
    DS.Color.metricCyan.swiftUI, DS.Color.readinessGreen.swiftUI,
  ]

  var body: some View {
    GeometryReader { geo in
      let bands = SleepSurvey.Band.allCases
      let gap: CGFloat = 3
      let unit = (geo.size.width - gap * CGFloat(bands.count - 1)) / 10
      let current = score.map { SleepSurvey.Band(score: $0) }
      VStack(alignment: .leading, spacing: 6) {
        ZStack(alignment: .leading) {
          HStack(spacing: gap) {
            ForEach(Array(bands.enumerated()), id: \.offset) { i, band in
              Capsule()
                .fill(Self.colors[i].opacity(current == nil || current == band ? 0.9 : 0.28))
                .frame(width: unit * CGFloat(band.range.count), height: 8)
            }
          }
          if let score {
            let x = geo.size.width * (CGFloat(score) - 0.5) / 10
            Circle()
              .fill(Color.white)
              .frame(width: 18, height: 18)
              .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI, lineWidth: 3))
              .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
              .offset(x: x - 9)
          }
        }
        .frame(height: 18)
        HStack(spacing: gap) {
          ForEach(bands, id: \.self) { band in
            Text(ScoreExplainer.bandShort(band))
              .font(DS.TextStyle.sized(11.5, current == band ? .bold : .medium))
              .foregroundStyle(current == band ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
              .frame(width: unit * CGFloat(band.range.count))
          }
        }
      }
    }
    .frame(height: 40)
    .accessibilityHidden(true)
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
