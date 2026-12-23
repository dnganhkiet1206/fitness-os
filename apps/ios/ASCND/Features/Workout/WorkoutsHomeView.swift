import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Trang gốc tab Tập luyện (#527) — `app/(tabs)/workouts/index.tsx` +
/// `components/ascnd/today-training.tsx` @ fac9ac2; thiết kế lại 14/10 (chủ
/// dự án duyệt mock, `docs/design/workouts/REDESIGN.md`).
///
/// Như RN:
/// - ~~hai phân đoạn Buổi tập | Cơ thể~~ — GĐ3 (Kiệt duyệt 21/10, mock
///   `gd3-four-areas.html`): Tập luyện chỉ còn việc tập; Cơ thể sang tab Tiến bộ
///   (`BodySection`);
/// - dải tuần (Thứ Hai → Chủ nhật: đã tập / có buổi / nghỉ), chạm → kế hoạch tuần;
/// - thẻ hôm nay bốn trạng thái: có buổi → "Bắt đầu buổi tập" (nút đặc);
///   đã tập → nút nhạt; ngày nghỉ → gợi ý vận động nhẹ + chọn buổi; chưa có
///   kế hoạch → "Chọn buổi tập";
/// - ~~"Mẫu buổi tập (n)" trên trang, "Thư viện & lịch sử" ở hàng dưới~~ —
///   Kiệt 15/11 đổi chỗ: "Thư viện bài tập" (lưới nhóm cơ + "Xem tất cả") nằm
///   ngay trên trang; hàng dưới là "Mẫu buổi tập & lịch sử"
///   (`TemplatesHistoryView`), rồi "Tiến bộ từng bài".
///
/// Khác RN:
/// - trạng thái thứ năm "Đang tập" (đã tick, chưa chốt): màn tập là lớp toàn
///   màn hình, thu xuống vẫn giữ tiến độ — thẻ nói còn bao nhiêu set và mời
///   "Tiếp tục";
/// - gợi ý ngày nghỉ là chữ (RN: ô bấm không làm gì ngoài rung).
struct WorkoutsHomeView: View {
  let flow: WorkoutFlow
  var onOpenSession: () -> Void = {}
  /// Zoom space of the live-workout cover: the plan card grows into the session and shrinks back.
  ///
  /// Không gian zoom của lớp buổi tập (thẻ buổi phóng thành màn tập, thu nhỏ thì về thẻ — 03/12).
  var sessionZoom: Namespace.ID?
  /// Chuyển cảnh zoom của trang (Kiệt 03/12: chỗ nào liên kết thì liền mạch như một khối).
  @Namespace private var zoom
  /// Chiều cao hàng tiêu đề, cho chỗ ghim của hàng nút (`performanceScrollSync`).
  @State private var titleHeight: CGFloat = 0

  @Environment(AppServices.self) private var services
  @Environment(PerformanceNav.self) private var performanceNav: PerformanceNav?
  @State private var showsManualLog = false
  @State private var showsPicker = false

  static let accent = MascotRoomView.signalColor(.workout)


  private var userId: String { flow.today.userId }

  var body: some View {
    ScrollView {
      // Hàng nút Performance ghim ở đầu khi cuộn (Kiệt 03/12: đổi trang không phải cuộn ngược lên).
      LazyVStack(alignment: .leading, spacing: DS.Spacing.md, pinnedViews: [.sectionHeaders]) {
        titleRow.performanceHeader()
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
        Section {
          // Màn rộng (iPad, iPhone Duo mở): tuần và buổi hôm nay bên trái, thư viện bên phải (22/12).
          PageColumns(alignment: .leading) {
            // Dải ngày + chú giải + dòng gợi ý là MỘT nhóm sát nhau (Kiệt 10/12: "khoảng trống khá rộng" —
            // trước là ba khối, mỗi khối cách 16 pt).
            VStack(spacing: 6) { weekStrip }
            hero.modifier(ZoomSource(id: "session", space: sessionZoom))
          } trailing: {
            librarySection
            tools
          }
        } header: {
          PerformanceSwitcher().performanceSwitcherVisibility()
        }
      }
      .padding(DS.Spacing.md)
      .padding(.bottom, DS.Spacing.lg)
    }
    .mainPage()
    // Độ cuộn mà hàng nút bắt đầu ghim: lề trên + tiêu đề + khoảng cách.
    .performanceScrollSync(pin: titleHeight > 0 ? DS.Spacing.md * 2 + titleHeight : 0)
    .refreshable { await flow.refresh() }
    // Sao yêu thích bài tập (đồng bộ) + độ phổ biến từ số liệu thật (16/11).
    .loadTask {
      await services.syncExerciseFavorites(userId: userId)
      await services.refreshExercisePopularity()
    }
    // Đầu trang trong nội dung như Hôm nay / Dinh dưỡng.
    .navigationTitle(Text("tab.workouts"))
    .toolbar(.hidden, for: .navigationBar)
    .statusBarScrim()
    // Trong Performance nền giấy chung nằm ở `PerformanceTab` (hai trang một khối).
    .background { if performanceNav == nil { TodayAmbient(accent: .workout) } }
    .performanceStackBackground()
    // iOS 26: sau một lần zoom, vuốt-về ở trang gốc làm cả trang co lại (#636) — khoá ở gốc.
    .background { RootSwipeGuard() }
    .sheet(isPresented: $showsManualLog) { ManualLogView(flow: flow) }
    .sheet(isPresented: $showsPicker) { WorkoutPickerSheet(flow: flow) }
  }

  // MARK: - Đầu trang

  private var titleRow: some View {
    HStack(spacing: DS.Spacing.sm) {
      PerformanceTitle(fallback: "tab.workouts")
      Spacer(minLength: 0)
      if let history = flow.history {
        NavigationLink {
          WorkoutHistoryView(book: history).todayZoom("round.history", in: zoom)
        } label: {
          Image(systemName: "clock.arrow.circlepath")
            .font(.body.weight(.semibold))
            // Vòng 40 pt cố định: chặn cỡ biểu tượng ở cỡ chữ trợ năng (soát AX3 03/12).
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 40, height: 40)
            .background(Circle().fill(.thinMaterial))
            .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.12), lineWidth: 0.75))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle())
        .matchedTransitionSource(id: "round.history", in: zoom)
        .accessibilityLabel(Text("history.title"))
      }
    }
  }

  // MARK: - Dải tuần

  @ViewBuilder private var weekStrip: some View {
    let days = WorkoutHome.week(today: flow.today.today, library: flow.today.library, trained: flow.today.trained)
    // dải ngày chung của app (Kiệt 13/11): T2→CN có số ngày, hôm nay tô màu tab, chấm = trạng thái
    let marked = days.map { WeekDay(date: $0.date, mark: Self.mark($0.status)) }
    let strip = WeekDayStrip(
      days: marked, today: flow.today.today,
      selected: flow.today.today, accent: Self.accent
    )
    .padding(.top, DS.Spacing.sm)
    // Cùng bộ dấu với Kế hoạch tuần (Kiệt 28/11).
    .environment(\.weekDayPlanMarks, true)
    if flow.plan != nil {
      NavigationLink {
        WeekPlanView(flow: flow, onOpenToday: onOpenSession).todayZoom("week", in: zoom)
      } label: {
        strip.contentShape(Rectangle())
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(Text("workoutshome.plan"))
          .accessibilityValue(Text(verbatim: WeekDay.spoken(marked)))
      }
      .buttonStyle(.plain)
      // Dải tuần phóng thành bảng Kế hoạch tuần (dòng gợi ý bên dưới cũng phóng từ dải).
      .matchedTransitionSource(id: "week", in: zoom)
    } else {
      strip
    }
    // ~~Chú giải bộ dấu~~ bỏ 17/12 (Kiệt, gọn màn) — chú giải đầy đủ ở Kế hoạch tuần, mở bằng dải hay dòng dưới.
    // Gợi ý dải tuần bấm được (Kiệt 29/11): dòng nhỏ dưới chú giải, bấm cũng mở Kế hoạch tuần.
    if flow.plan != nil {
      NavigationLink {
        WeekPlanView(flow: flow, onOpenToday: onOpenSession).todayZoom("week", in: zoom)
      } label: {
        HStack(spacing: 3) {
          Text(String(localized: "workoutshome.plan.hint"))
          Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
        }
        .font(DS.TextStyle.caption)
        .foregroundStyle(Self.accent)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 32)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .padding(.top, -DS.Spacing.xs)
      .accessibilityIdentifier("workoutshome.plan.hint")
    }
  }

  /// Trạng thái ngày của kế hoạch → chấm của dải ngày chung.
  static func mark(_ s: DayStatus) -> WeekDay.Mark {
    switch s {
    case .done: .done
    case .todo: .planned
    case .missed: .missed
    case .rest: .rest
    case .unplanned: .none
    }
  }

  // MARK: - Thẻ hôm nay

  private var planRows: [PlannedSet] {
    flow.session?.rows ?? flow.today.plan?.sessionPlan?.rows ?? []
  }

  private var heroState: WorkoutHome.Hero {
    let progress = flow.session.map { WorkoutHome.setProgress($0.rows, done: $0.progress.done) } ?? (0, 0)
    return WorkoutHome.hero(cta: flow.today.cta, phase: flow.session?.phase, progress: progress)
  }

  @ViewBuilder private var hero: some View {
    switch heroState {
    case .loading:
      RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
        .fill(DS.Color.foreground.swiftUI.opacity(0.05))
        .frame(height: 180)
        .accessibilityLabel(Text("workout.loading"))
    case .start:
      planCard(eyebrow: eyebrow, title: templateName) {
        primaryButton(String(localized: "today.start"), systemImage: "play.fill", fill: Self.ink, inkText: true) {
          onOpenSession()
        }
      }
    case .inProgress(let done, let total):
      planCard(eyebrow: String(localized: "wh.inProgress"), title: templateName, highlighted: true) {
        VStack(alignment: .leading, spacing: 6) {
          ProgressView(value: Double(done), total: Double(max(total, 1)))
            .tint(Self.accent)
          HStack {
            Text(String(localized: "wh.progress \(done) \(total)"))
              .font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Spacer(minLength: 0)
            if let s = flow.session, s.plan.date == flow.today.today, let start = s.startedAt {
              WorkoutClock(startedAt: start)
            }
          }
        }
        primaryButton(String(localized: "wh.continue"), systemImage: "arrow.right", fill: Self.accent) { onOpenSession() }
      }
    case .done:
      statusCard(
        symbol: "checkmark.seal.fill", symbolColor: Self.accent, title: String(localized: "today.status.done"),
        message: templateName.map { String(format: String(localized: "today.done.message"), $0) }
      ) {
        if flow.session?.isLogged == true {
          secondaryButton(String(localized: "wh.viewSession"), systemImage: "list.bullet") { onOpenSession() }
        }
        secondaryButton(String(localized: "today.cta.extra"), systemImage: "plus") { showsManualLog = true }
      }
    case .rest:
      restCard
    case .pick:
      statusCard(
        symbol: "calendar.badge.plus", symbolColor: Self.accent, title: String(localized: "today.status.unplanned"),
        message: String(localized: "today.unplanned.message")
      ) {
        if flow.plan != nil {
          primaryButton(String(localized: "today.choosePlan"), systemImage: "calendar", fill: Self.ink, inkText: true) {
            showsPicker = true
          }
        }
        secondaryButton(String(localized: "today.cta.logFree"), systemImage: "square.and.pencil") { showsManualLog = true }
      }
    }
  }

  private var templateName: String? {
    flow.session?.plan.templateName ?? flow.today.plan?.template?.name
  }

  private var eyebrow: String {
    String(localized: "wh.eyebrow \(Self.longWeekday(flow.today.today))")
  }

  /// Thẻ có buổi: dòng nhỏ, tên buổi, "bài · set · phút", danh sách bài, nút.
  private func planCard<Actions: View>(
    eyebrow: String, title: String?, highlighted: Bool = false, @ViewBuilder actions: () -> Actions
  ) -> some View {
    let lines = WorkoutHome.lines(planRows)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 4) {
        HStack {
          Text(verbatim: eyebrow)
            .font(DS.TextStyle.caption.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.6)
            .foregroundStyle(Self.accent)
          Spacer()
          // Đổi buổi của hôm nay (nút "…" của RN) — chưa tick set nào mới đổi.
          if !highlighted, flow.plan != nil {
            Button { showsPicker = true } label: {
              Image(systemName: "arrow.left.arrow.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .frame(width: 32, height: 32)
                .background(Circle().fill(DS.Color.foreground.swiftUI.opacity(0.05)))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("wpk.change"))
          }
        }
        .frame(minHeight: 32)
        if let title {
          Text(verbatim: title)
            .font(DS.TextStyle.title.weight(.bold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .accessibilityAddTraits(.isHeader)
        }
        if !lines.isEmpty {
          // 17/12 (Kiệt, gọn màn): ~~"4 bài · 8 set · ~15 phút"~~ chỉ còn số phút — danh sách bài ngay dưới
          // đã có từng bài, số set và "+N bài nữa".
          Text(String(localized: "today.minutes \(WorkoutHome.minutes(lines))"))
            .font(DS.TextStyle.number(13, .footnote))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      if !lines.isEmpty {
        VStack(spacing: 0) {
          ForEach(Array(lines.prefix(4).enumerated()), id: \.element.id) { i, l in
            if i > 0 { Divider().opacity(0.5) }
            HStack {
              Text(verbatim: l.name).font(DS.TextStyle.body).lineLimit(1)
              Spacer(minLength: DS.Spacing.sm)
              Text(verbatim: "\(l.sets) × \(l.reps)")
                .font(DS.TextStyle.number(14, .body))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .frame(minHeight: 36)
            .accessibilityElement(children: .combine)
          }
          if lines.count > 4 {
            Text(String(localized: "wh.more \(lines.count - 4)"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.top, 4)
          }
        }
      }
      actions()
    }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .overlay {
      if highlighted {
        RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Self.accent, lineWidth: 1.5)
      }
    }
  }

  private func statusCard<Actions: View>(
    symbol: String, symbolColor: Color, title: String, message: String?, @ViewBuilder actions: () -> Actions
  ) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        Image(systemName: symbol)
          .font(.title2)
          .foregroundStyle(symbolColor)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: eyebrow)
            .font(DS.TextStyle.caption.weight(.semibold))
            .textCase(.uppercase)
            .tracking(0.6)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Text(verbatim: title)
            .font(DS.TextStyle.title.weight(.bold))
            .accessibilityAddTraits(.isHeader)
        }
      }
      if let message {
        Text(verbatim: message)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      actions()
    }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
  }

  /// Ngày nghỉ: thẻ chung `RestDayCard` + vẫn có đường tập.
  private var restCard: some View {
    RestDayCard(eyebrow: eyebrow) {
      HStack(spacing: DS.Spacing.sm) {
        if flow.plan != nil {
          secondaryButton(String(localized: "wh.rest.pick"), systemImage: "calendar") { showsPicker = true }
        }
        secondaryButton(String(localized: "today.cta.logFree"), systemImage: "square.and.pencil") { showsManualLog = true }
      }
    }
  }

  /// Nút "mực": nền theo màu chữ của chế độ (đen ở sáng, sáng ở tối) — chữ
  /// phải là màu nền, không phải trắng cố định (14/10, rà chế độ tối).
  static let ink = DS.Color.foreground.swiftUI

  private func buttonLabel(_ title: String, systemImage: String, fill: Color?, inkText: Bool = false) -> some View {
    Label(title, systemImage: systemImage)
      .font(DS.TextStyle.headline)
      .foregroundStyle(fill == nil ? DS.Color.foreground.swiftUI : inkText ? DS.Color.background.swiftUI : Color.white)
      .frame(maxWidth: .infinity, minHeight: 50)
      .background {
        if let fill {
          Capsule().fill(fill)
        } else {
          Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.18), lineWidth: 1)
        }
      }
      .contentShape(Capsule())
  }

  private func primaryButton(_ title: String, systemImage: String, fill: Color, inkText: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) { buttonLabel(title, systemImage: systemImage, fill: fill, inkText: inkText) }
      .buttonStyle(TodayPressStyle())
      // Chỉ rung khi buổi THẬT SỰ bắt đầu (pha → `.active`): pha đổi vì các
      // lý do khác (tải xong, chốt buổi) không rung — chốt buổi đã có
      // `.workoutCompleted` ở `WorkoutView`, rung thêm ở đây thành rung đôi.
      .dsHaptic(.workoutStarted, trigger: flow.session?.phase) { _, new in new == .active }
  }

  private func secondaryButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { buttonLabel(title, systemImage: systemImage, fill: nil) }
      .buttonStyle(TodayPressStyle())
  }

  // MARK: - Thư viện

  /// Thư viện bài tập ngay trên trang (Kiệt 15/11: "đưa thư viện ra bên ngoài
  /// trang tập luyện chính thay cho mẫu buổi tập"): lưới nhóm cơ + lối vào
  /// toàn bộ thư viện. Mẫu buổi tập chuyển vào "Mẫu buổi tập & lịch sử".
  @ViewBuilder private var librarySection: some View {
    if let library = flow.library {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack {
          Text("workoutshome.library")
            .font(DS.TextStyle.title)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .accessibilityAddTraits(.isHeader)
          Spacer()
          NavigationLink {
            ExercisesView(library: library, insights: flow.insights, guides: flow.guides).todayZoom("lib.all", in: zoom)
          } label: {
            Text("workoutshome.seeall")
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(Self.accent)
              .frame(minHeight: 44)
              .contentShape(Rectangle())
          }
          .matchedTransitionSource(id: "lib.all", in: zoom)
        }
        .padding(.horizontal, 4)
        .padding(.top, DS.Spacing.sm)
        MuscleGrid(library: library, insights: flow.insights, guides: flow.guides)
      }
    } else if flow.today.failure != nil {
      DSErrorView(message: String(localized: "history.loadFailed")) {
        Task { await flow.refresh() }
      }
    }
  }

  // MARK: - Công cụ

  @ViewBuilder private var tools: some View {
    VStack(spacing: 0) {
      if flow.history != nil || flow.today.library != nil {
        NavigationLink {
          TemplatesHistoryView(flow: flow).todayZoom("tool.templates", in: zoom)
        } label: {
          Self.toolRow("dumbbell.fill", String(localized: "wh.templatesHistory"), sub: templatesLine)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: "tool.templates", in: zoom)
      }
      if let insights = flow.insights {
        Divider().padding(.leading, 58).opacity(0.6)
        NavigationLink {
          ExerciseInsightView(insights: insights, today: flow.today).todayZoom("tool.insight", in: zoom)
        } label: {
          Self.toolRow("chart.line.uptrend.xyaxis", String(localized: "workoutshome.insight"), sub: nil)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: "tool.insight", in: zoom)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
    .todayCard()
  }

  /// "7 mẫu · 13 buổi gần đây" dưới hàng "Mẫu buổi tập & lịch sử".
  private var templatesLine: String? {
    let t = flow.today.library?.templates.count ?? 0
    let n = flow.history?.entries.count ?? 0
    let parts = [t == 1 ? String(localized: "wh.templatesCount.one") : t > 0 ? String(localized: "wh.templatesCount \(t)") : nil,
                 n > 0 ? String(localized: "wh.sessions \(n)") : nil].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  static func toolRow(_ symbol: String, _ title: String, sub: String?, tint: Color = Self.accent) -> some View {
    HStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(tint)
        .frame(width: 32, height: 32)
        .background(tint.opacity(0.12), in: Circle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: title).font(DS.TextStyle.body).foregroundStyle(DS.Color.foreground.swiftUI)
        if let sub {
          Text(verbatim: sub).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      Spacer()
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 60)
    .contentShape(Rectangle())
  }

  // MARK: - Chữ

  static func longWeekday(_ d: LocalDate) -> String {
    d.calendarDate.formatted(Date.FormatStyle().weekday(.wide).locale(.app))
  }

  static func longDay(_ d: LocalDate) -> String {
    d.calendarDate.formatted(Date.FormatStyle().weekday(.wide).day().month(.wide).locale(.app))
  }

  static func statusText(_ s: DayStatus) -> String {
    switch s {
    case .todo: String(localized: "today.status.todo")
    case .done: String(localized: "today.status.done")
    case .missed: String(localized: "today.status.missed")
    case .rest: String(localized: "today.status.rest")
    case .unplanned: String(localized: "today.status.unplanned")
    }
  }
}

/// Vào thư viện theo NHÓM CƠ. Kiệt 11/12 ("làm cả 3 ý"):
/// - bản đồ cơ trước / sau, mỗi nhóm tô đậm theo số set 7 ngày (`MuscleWeek`), chạm vào cơ → thư viện
///   chỉ nhóm ấy;
/// - dưới là một hàng thẻ vuốt ngang (không lẻ ô, không cần nút mở rộng): nhóm có bài, nghỉ lâu nhất
///   trước, kèm "N ngày chưa tập"; nhóm chưa có bài nằm cuối, mờ.
struct MuscleGrid: View {
  let library: ExerciseLibrary
  var insights: InsightBook?
  var guides: ExerciseGuideBook?
  @Environment(\.locale) private var locale
  @State private var opened: MuscleGroup?
  /// Ô nhóm cơ phóng thành thư viện lọc theo nhóm ấy (03/12).
  @Namespace private var zoom

  private var lang: MuscleGroup.Language { MuscleGroup.Language(locale: locale) }

  var body: some View {
    let counts = MuscleGroup.counts(library.exercises)
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    let performances = insights?.performances ?? []
    let loads = MuscleWeek.loads(performances, library: library.exercises, today: today)
    // Tổng thật (Kiệt 15/12): không cộng theo nhóm — bài nhiều nhóm bị đếm lặp, bài gõ tay bị bỏ.
    let total = MuscleWeek.totalSets(performances, today: today)
    let filled = MuscleGroup.tileOrder.filter { (counts[$0] ?? 0) > 0 }
    let empty = MuscleGroup.tileOrder.filter { (counts[$0] ?? 0) == 0 }
    let chips = MuscleWeek.restFirst(filled, loads: loads) + empty
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      // ~~Tiêu đề "Theo nhóm cơ"~~ bỏ 17/12 (Kiệt, gọn màn): ngay dưới "Thư viện bài tập", hình cơ đã tự nói.
      map(loads, total: total)
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.sm) {
          ForEach(chips, id: \.self) { g in
            NavigationLink {
              ExercisesView(library: library, only: g, insights: insights, guides: guides).todayZoom("mg.\(g)", in: zoom)
            } label: {
              chip(g, count: counts[g] ?? 0, load: loads[g])
            }
            .buttonStyle(TodayPressStyle())
            .matchedTransitionSource(id: "mg.\(g)", in: zoom)
          }
        }
        .padding(.vertical, 2)
      }
      .scrollClipDisabled()
    }
    .pushes($opened) { g in
      ExercisesView(library: library, only: g, insights: insights, guides: guides)
    }
    .loadTask {
      if !library.loaded { await library.load() }
      if let insights, !insights.loaded { await insights.load() }
    }
  }

  /// Hai hình trước / sau; chạm vào cơ nào mở nhóm ấy.
  private func map(_ loads: [MuscleGroup: MuscleWeek.Load], total: Int) -> some View {
    let trained = loads.values.filter { $0.sets > 0 }.count
    return VStack(spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.lg) {
        ForEach([true, false], id: \.self) { front in
          VStack(spacing: 4) {
            MuscleBodyMap(front: front, accent: WorkoutsHomeView.accent) { MuscleWeek.intensity(loads[$0]) } onTap: {
              opened = $0
            }
            .frame(height: 190)
            Text(String(localized: front ? "lib.map.front" : "lib.map.back"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .frame(maxWidth: .infinity)
        }
      }
      // Một hàng khi đủ chỗ; không đủ (chữ lớn, tiếng Tây Ban Nha trên iPhone nhỏ) thì chú giải Ít → Nhiều
      // xuống dòng riêng — cùng hàng thì "Más" gãy thành "Má / s" (22/12).
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 6) {
          setsLine(total)
          groupsLine(trained, joined: true)
          Spacer(minLength: 6)
          legend
        }
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 6) {
            setsLine(total)
            groupsLine(trained, joined: true)
          }
          .fixedSize()
          legend
        }
        VStack(alignment: .leading, spacing: 6) {
          setsLine(total)
          groupsLine(trained, joined: false)
          legend
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity)
    .todayCard()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(String(localized: "lib.week.sets \(total)") + " " + String(localized: "lib.week.groups \(trained)"))
  }

  private func setsLine(_ total: Int) -> some View {
    Text(String(localized: "lib.week.sets \(total)"))
      .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
      .foregroundStyle(DS.Color.foreground.swiftUI)
  }

  /// Đứng riêng một dòng thì bỏ dấu "·" nối ở đầu.
  private func groupsLine(_ trained: Int, joined: Bool) -> some View {
    let groups = String(localized: "lib.week.groups \(trained)")
    return Text(verbatim: joined ? groups : groups.trimmingCharacters(in: CharacterSet(charactersIn: "· ")))
      .font(DS.TextStyle.footnote.monospacedDigit())
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private var legend: some View {
    HStack(spacing: 4) {
      Text(String(localized: "lib.map.less"))
      HStack(spacing: 2) {
        ForEach([0.25, 0.5, 0.75, 1.0], id: \.self) { o in
          RoundedRectangle(cornerRadius: 2).fill(WorkoutsHomeView.accent.opacity(o)).frame(width: 10, height: 10)
        }
      }
      Text(String(localized: "lib.map.more"))
    }
    .font(DS.TextStyle.caption)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  private func chip(_ g: MuscleGroup, count: Int, load: MuscleWeek.Load?) -> some View {
    let resting = count > 0 && (load?.lastTrainedDays.map { $0 >= MuscleWeek.restingDays } ?? true)
    return HStack(spacing: 10) {
      MuscleMapIcon(group: g, accent: WorkoutsHomeView.accent)
        .frame(width: 40, height: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: g.label(lang))
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        Text(sub(count: count, load: load))
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(resting ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
      }
    }
    .padding(.leading, 10)
    .padding(.trailing, 14)
    .frame(minHeight: 60)
    .todayCard()
    .opacity(count == 0 ? 0.55 : 1)
    .accessibilityElement(children: .combine)
  }

  private func sub(count: Int, load: MuscleWeek.Load?) -> String {
    let n = String(localized: "lib.count \(count)")
    guard count > 0 else { return n }
    let rest: String
    switch load?.lastTrainedDays {
    case nil: rest = String(localized: "lib.rest.never")
    case 0?: rest = String(localized: "lib.rest.today")
    case let d?: rest = String(localized: "lib.rest.days \(d)")
    }
    return n + " · " + rest
  }
}
