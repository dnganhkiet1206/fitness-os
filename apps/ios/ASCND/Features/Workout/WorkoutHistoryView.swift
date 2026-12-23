// Buổi tập đã ghi — port RN `app/sessions.tsx` (#375, #400).
//
// Đọc `HistoryBook` (Core, local-first): cache hiện ngay, buổi vừa chốt hiện
// ngay, xoá đi qua outbox. View chỉ trình bày + hỏi lại trước khi xoá.
//
// Giữ như RN:
// - 90 ngày, mới trước, nhóm theo tháng ĐỊA PHƯƠNG; đầu tháng có số buổi, tổng
//   khối lượng và % so với tháng trước (`HistoryMonths`, cùng luật loại tháng
//   đang chạy / tháng bị cửa sổ cắt);
// - đọc LỖI không phải lịch sử RỖNG: lỗi khi chưa có gì để hiện → màn lỗi có
//   thử lại, không bao giờ nói "chưa tập buổi nào";
// - xoá: luôn hỏi lại trước (`sessions.tsx:64`). ~~Vuốt VÀ một nút luôn thấy~~
//   17/12 (Kiệt, gọn màn): bỏ nút thùng rác trên từng hàng; xoá bằng vuốt hay
//   nhấn giữ (menu), VoiceOver đọc được qua hành động của hàng.
// Khác RN (cải tiến, không mất gì): có cache mà làm mới lỗi thì vẫn hiện danh
// sách kèm dải báo, thay vì giấu cả danh sách.
// - 17/12 (Kiệt: "quá nhiều thông tin cũng không giúp ích"): hàng bỏ kcal ước
//   lượng và thanh tỉ lệ; đầu tháng bỏ "N buổi · X kg" (khối lượng đã có ở biểu
//   đồ và từng hàng), giữ % so với tháng trước; tên buổi hiện bản ngắn
//   (`shortName`). `SessionEnergy` vẫn dùng cho vòng hoạt động.
import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

private struct SessionRoute: Hashable { let id: String }

public struct WorkoutHistoryView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  let book: HistoryBook
  @State private var pendingDelete: HistoryEntry?
  /// Đơn vị tạ của tài khoản (#527 1.9-A) — số lưu vẫn là kg.
  @Environment(\.weightUnit) private var unit
  /// Luồng tập của phiên — mở màn ghi tay từ trạng thái rỗng. `nil` (preview)
  /// = không có nút.
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @State private var showsManualLog = false
  @State private var deleteFailed = false
  /// Lọc theo tên buổi (14/10). `nil` = mọi buổi.
  @State private var filter: String?

  public init(book: HistoryBook) {
    self.book = book
  }

  public var body: some View {
    content
      .navigationTitle(String(localized: "history.title"))
      // Gắn ở cấp trang, không ở hàng: hàng trôi khỏi màn (gập máy, xoay, đổi cỡ chữ) thì trang chi tiết đang sửa số
      // vẫn mở (22/12).
      .navigationDestination(for: SessionRoute.self) { SessionDetailView(book: book, id: $0.id) }
      .ascndPage()
      .loadTask { if !book.loaded { await book.load() } }
      .refreshable { await book.refresh() }
      .alert(
        String(localized: "history.delete.title"),
        isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
        presenting: pendingDelete
      ) { entry in
        Button(String(localized: "history.delete.confirm"), role: .destructive) {
          Task { await delete(entry) }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      } message: { entry in
        Text(String(format: String(localized: "history.delete.message"), Self.fullName(entry.templateName)))
      }
      .alert(String(localized: "async.error.generic"), isPresented: $deleteFailed) {
        Button(String(localized: "common.ok"), role: .cancel) {}
      }
  }

  @ViewBuilder private var content: some View {
    if !book.loaded {
      DSLoadingView(message: String(localized: "history.loading"))
    } else if book.entries.isEmpty, book.failure != nil {
      // Lỗi trả lời TRƯỚC trường hợp rỗng, không bao giờ thay cho nó (RN).
      DSErrorView(message: String(localized: "history.loadFailed")) {
        Task { await book.refresh() }
      }
    } else if book.entries.isEmpty {
      // Rỗng thì chỉ đường ghi buổi (`sessions.tsx:146`, `nLogWorkoutBtn`).
      ScrollView {
        KoaEmptyCard(
          symbol: "dumbbell", title: String(localized: "history.empty.title"),
          actionTitle: flow == nil ? nil : String(localized: "manualLog.open"),
          action: flow == nil ? nil : { showsManualLog = true })
          .padding(DS.Spacing.md)
      }
        .sheet(isPresented: $showsManualLog) {
          if let flow { ManualLogView(flow: flow) }
        }
    } else {
      list
    }
  }

  private var shown: [HistoryEntry] {
    guard let filter else { return book.entries }
    return book.entries.filter { $0.templateName == filter }
  }

  private var list: some View {
    let months = HistoryMonths.group(shown, timeZone: .current, now: EpochMillis(Date()))
    return List {
      if book.failure != nil {
        staleBanner
      }
      Section {
        weeklyChart
          .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
      }
      // Mục riêng: chung mục thì thẻ biểu đồ mất bo góc ở đáy.
      let names = HistoryWeeks.names(book.entries)
      if names.count > 1 {
        Section {
          filterChips(names)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        .listSectionSpacing(.compact)
      }
      ForEach(months) { m in
        Section {
          ForEach(m.entries) { e in
            row(e)
              .swipeActions(edge: .trailing) {
                Button(role: .destructive) { pendingDelete = e } label: {
                  Label(String(localized: "history.delete.confirm"), systemImage: "trash")
                }
                .tint(DS.Color.destructive.swiftUI)  // iOS 26: không đặt thì nút vuốt theo màu nhấn chung (xám)
              }
              .contextMenu {
                Button(role: .destructive) { pendingDelete = e } label: {
                  Label(String(localized: "history.delete.confirm"), systemImage: "trash")
                }
              }
          }
        } header: {
          monthHeader(m)
        }
      }
    }
    .listStyle(.insetGrouped)
  }

  // MARK: - Biểu đồ tuần + lọc (14/10)

  /// Khối lượng 8 tuần gần nhất, tuần này tô đậm; theo bộ lọc đang chọn.
  private var weeklyChart: some View {
    let weeks = HistoryWeeks.weeks(shown, timeZone: .current, now: EpochMillis(Date()))
    let accent = WorkoutsHomeView.accent
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      AdaptiveRow(alignment: .firstTextBaseline) {
        Text(String(localized: "history.weekly"))
          .font(DS.TextStyle.headline)
          .frame(maxWidth: .infinity, alignment: .leading)
        if let last = weeks.last {
          Text(String(localized: "history.thisWeek \(volume(last.volumeKg))"))
            .font(DS.TextStyle.mono(.footnote).weight(.semibold))
            .foregroundStyle(accent)
        }
      }
      Chart(weeks) { w in
        BarMark(
          x: .value("week", w.start.calendarDate, unit: .weekOfYear, calendar: Self.mondayWeeks),
          y: .value("kg", unit.convert(Double(w.volumeKg))))
          .foregroundStyle(w.id == weeks.last?.id ? accent : accent.opacity(0.35))
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
          .accessibilityLabel(Text(verbatim: Self.weekSpan(w.start)))
          .accessibilityValue(Text(verbatim: volume(w.volumeKg)))
      }
      .chartYAxis {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
          AxisGridLine().foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.08))
          AxisValueLabel()
        }
      }
      .chartXAxis {
        AxisMarks(values: .stride(by: .weekOfYear, count: typeSize.isAccessibilitySize ? 4 : 2, calendar: Self.mondayWeeks)) { _ in
          AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(.app))
        }
      }
      .frame(height: 140)
      .accessibilityLabel(Text(String(localized: "history.weekly")))
    }
  }

  /// Tuần của app bắt đầu Thứ Hai ở mọi máy. Lịch của máy đặt vùng Mỹ bắt đầu Chủ nhật: trục từng ghi
  /// "13 thg 12" dưới cột của tuần 14 – 20 (22/12).
  private static var mondayWeeks: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.firstWeekday = 2
    return c
  }

  private static func weekSpan(_ monday: LocalDate) -> String {
    let f = Date.FormatStyle().day().month(.wide).locale(.app)
    return "\(monday.calendarDate.formatted(f)) – \(monday.adding(days: 6).calendarDate.formatted(f))"
  }

  private func filterChips(_ names: [String]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DS.Spacing.xs) {
        chip(String(localized: "history.filter.all"), on: filter == nil) { filter = nil }
        ForEach(names, id: \.self) { n in
          chip(Self.shortName(n), on: filter == n) { filter = filter == n ? nil : n }
        }
      }
      .padding(.horizontal, DS.Spacing.md)
    }
    .dsHaptic(.selection, trigger: filter)
  }

  private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
    Button {
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { action() }
    } label: {
      Text(verbatim: title)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .lineLimit(1)
        .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
        .padding(.horizontal, 14)
        .frame(minHeight: 36)
        .background(on ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI.opacity(0.06), in: Capsule())
    }
    .buttonStyle(.plain)
    .frame(minHeight: 44)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  // MARK: - Đầu tháng

  private func monthHeader(_ m: HistoryMonth) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(monthLabel(m))
        .font(DS.TextStyle.footnote.weight(.semibold))
        .textCase(.uppercase)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityAddTraits(.isHeader)
      if let change = m.changePercent, change != 0 {
          // Xanh CHỈ khi tăng; giảm là màu chìm — một tháng nhẹ hơn là deload
          // ngang với bỏ tập, tô đỏ là gọi mọi tháng nghỉ theo kế hoạch là thất
          // bại (RN `monthChange`).
          HStack(spacing: 2) {
            Image(systemName: change > 0 ? "arrow.up.right" : "arrow.down.right")
              .accessibilityHidden(true)
            Text(String(format: String(localized: change > 0 ? "history.month.up" : "history.month.down"), abs(change)))
          }
          .font(DS.TextStyle.caption.weight(.semibold).monospacedDigit())
          .foregroundStyle(change > 0 ? DS.Color.readinessGreen.swiftUI : DS.Color.mutedForeground.swiftUI)
      }
    }
    .padding(.vertical, DS.Spacing.xs)
  }

  /// "Tháng 9 năm 2026" theo ngôn ngữ app (RN `toLocaleDateString(month long, year)`).
  private func monthLabel(_ m: HistoryMonth) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .current
    let date = cal.date(from: DateComponents(year: m.year, month: m.month, day: 15)) ?? Date()
    return date.formatted(.dateTime.month(.wide).year().locale(.app))
  }

  /// Short display name: the part before an em dash ("Full Body B — Back & Shoulders"
  /// → "Full Body B"). Filtering and VoiceOver keep the full name.
  ///
  /// Tên ngắn để hiện: phần trước "—"; lọc và VoiceOver vẫn dùng tên đầy đủ.
  static func shortName(_ stored: String) -> String {
    let name = fullName(stored)
    guard let r = name.range(of: " — ") else { return name }
    let head = name[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
    return head.isEmpty ? name : head
  }

  /// Buổi không đặt tên được lưu là "Workout" (`WorkoutSessionRecord`): hiện bằng ngôn ngữ của app (22/12).
  static func fullName(_ stored: String) -> String {
    stored == "Workout" ? String(localized: "sd.title.fallback") : stored
  }

  /// Khối lượng theo đơn vị của tài khoản (#527 1.9-A, `session-row.tsx:98`).
  private func volume(_ kg: Int) -> String {
    "\(unit.volume(Double(kg)).formatted(.number.locale(.app))) \(unit.label)"
  }

  // MARK: - Hàng

  private func row(_ e: HistoryEntry) -> some View {
    // Cả hàng: MỘT phần tử VoiceOver; xoá là hành động của hàng (vuốt / menu).
    // Chạm: chi tiết của buổi (SessionDetail, #527 Phase 2/8).
    NavigationLink(value: SessionRoute(id: e.id)) {
      AdaptiveRow(spacing: DS.Spacing.md, stackedSpacing: DS.Spacing.xs) {
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: DS.Spacing.xs) {
            // Tên dài (audit vòng 5): tối đa 2 dòng — không đẩy ngày xuống dòng.
            Text(verbatim: Self.shortName(e.templateName))
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(2)
            if e.prDetected {
              Image(systemName: "trophy.fill")
                .font(.caption)
                .foregroundStyle(DS.Color.readinessYellow.swiftUI)
            }
          }
          Text(e.at.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
          // Buổi toàn tay không: "0 kg" đọc như chưa làm gì, nên số set lên dòng chính (22/12).
          Text(verbatim: e.volumeKg > 0 ? volume(e.volumeKg) : CountText.sets(e.completedSets))
            .font(DS.TextStyle.body.monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Text(
            verbatim: (e.volumeKg > 0 ? CountText.sets(e.completedSets) + " · " : "")
              + CountText.exercises(e.exerciseCount)
          )
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .fixedSize()
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: rowLabel(e)))
    }
    .buttonStyle(.plain)
    .accessibilityHint(Text("sd.open.hint"))
    .accessibilityAction(named: Text(String(format: String(localized: "history.delete.a11y"), Self.fullName(e.templateName)))) {
      pendingDelete = e
    }
  }

  /// "Push A, 4.200 kg, 12 hiệp, thứ Hai 5 thg 10[, Kỷ lục cá nhân]".
  private func rowLabel(_ e: HistoryEntry) -> String {
    // Đúng những gì hàng vẽ ra: khối lượng có dấu ngăn nghìn, kèm số bài (22/12).
    var parts = [Self.fullName(e.templateName)]
    if e.volumeKg > 0 { parts.append(volume(e.volumeKg)) }
    parts += [
      CountText.sets(e.completedSets), CountText.exercises(e.exerciseCount),
      e.at.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.app)),
    ]
    if e.prDetected { parts.append(String(localized: "history.pr")) }
    return parts.joined(separator: ", ")
  }

  private var staleBanner: some View {
    HStack(spacing: DS.Spacing.xs) {
      Image(systemName: "wifi.slash")
        .accessibilityHidden(true)
      Text(String(localized: "history.offline"))
        .font(DS.TextStyle.caption)
    }
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .frame(maxWidth: .infinity)
  }

  // MARK: - Xoá

  private func delete(_ entry: HistoryEntry) async {
    pendingDelete = nil
    do throws(HistoryBook.DeleteRefusal) {
      try await book.delete(entry.id)
    } catch {
      // `notFound`: buổi đã biến khỏi danh sách (xoá ở nơi khác) — không báo.
      if case .storage = error { deleteFailed = true }
    }
  }
}
