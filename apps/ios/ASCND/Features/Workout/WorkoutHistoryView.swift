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
// - xoá: vuốt, VÀ một nút luôn thấy (vuốt là "vô hình cho tới khi đoán ra"),
//   luôn hỏi lại trước (`sessions.tsx:64`).
// Khác RN (cải tiến, không mất gì): có cache mà làm mới lỗi thì vẫn hiện danh
// sách kèm dải báo, thay vì giấu cả danh sách.
// - kcal mỗi buổi (`sessions.tsx:235`, `session-row.tsx:106`): ƯỚC LƯỢNG tính
//   lúc hiện từ `sets` + RPE của hàng và hồ sơ (`SessionEnergy`, golden RN),
//   `~N kcal`; hồ sơ chưa có / chưa đủ thì ẩn, không bao giờ một số bịa. Số
//   theo ngôn ngữ app như mọi số khác của màn (RN: locale máy — #527 6103811310).
import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

public struct WorkoutHistoryView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
  /// Hồ sơ của phiên (RootGate) — đọc MỘT lần cho cả danh sách, như RN
  /// (`sessions.tsx:59`); `nil` (preview) = không có kcal.
  @Environment(ProfileBook.self) private var profileBook: ProfileBook?

  public init(book: HistoryBook) {
    self.book = book
  }

  public var body: some View {
    content
      .navigationTitle(String(localized: "history.title"))
      .ascndPage()
      .task { if !book.loaded { await book.load() } }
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
        Text(String(format: String(localized: "history.delete.message"), entry.templateName))
      }
      .alert(String(localized: "async.error.generic"), isPresented: $deleteFailed) {
        Button(String(localized: "common.cancel"), role: .cancel) {}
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
      DSEmptyState(
        systemImage: "dumbbell", title: String(localized: "history.empty.title"),
        actionTitle: flow == nil ? nil : String(localized: "manualLog.open"),
        action: flow == nil ? nil : { showsManualLog = true })
        .sheet(isPresented: $showsManualLog) {
          if let flow { ManualLogView(flow: flow) }
        }
    } else {
      list
    }
  }

  /// `energyProfileFrom(profile)` — tuổi theo ngày địa phương hôm nay.
  private var energyBody: SessionEnergy.Body? {
    SessionEnergy.body(profile: profileBook?.profile, today: LocalDate(EpochMillis(Date()), in: .current))
  }

  private var shown: [HistoryEntry] {
    guard let filter else { return book.entries }
    return book.entries.filter { $0.templateName == filter }
  }

  private var list: some View {
    let months = HistoryMonths.group(shown, timeZone: .current, now: EpochMillis(Date()))
    let energy = energyBody
    return List {
      if book.failure != nil {
        staleBanner
      }
      Section {
        weeklyChart
          .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        let names = HistoryWeeks.names(book.entries)
        if names.count > 1 {
          filterChips(names)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
        }
      }
      ForEach(months) { m in
        Section {
          ForEach(m.entries) { e in
            row(e, peak: m.peakKg, kcal: SessionEnergy.kcal(of: e, body: energy))
              .swipeActions(edge: .trailing) {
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
      HStack(alignment: .firstTextBaseline) {
        Text(String(localized: "history.weekly"))
          .font(DS.TextStyle.headline)
        Spacer()
        if let last = weeks.last {
          Text(String(localized: "history.thisWeek \(volume(last.volumeKg))"))
            .font(DS.TextStyle.mono(.footnote).weight(.semibold))
            .foregroundStyle(accent)
        }
      }
      Chart(weeks) { w in
        BarMark(
          x: .value("week", w.start.calendarDate, unit: .weekOfYear),
          y: .value("kg", unit.convert(Double(w.volumeKg))))
          .foregroundStyle(w.id == weeks.last?.id ? accent : accent.opacity(0.35))
          .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      }
      .chartYAxis {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
          AxisGridLine().foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.08))
          AxisValueLabel()
        }
      }
      .chartXAxis {
        AxisMarks(values: .stride(by: .weekOfYear, count: 2)) { _ in
          AxisValueLabel(format: .dateTime.day().month(.abbreviated))
        }
      }
      .frame(height: 140)
      .accessibilityLabel(Text(String(localized: "history.weekly")))
    }
  }

  private func filterChips(_ names: [String]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DS.Spacing.xs) {
        chip(String(localized: "history.filter.all"), on: filter == nil) { filter = nil }
        ForEach(names, id: \.self) { n in
          chip(n, on: filter == n) { filter = filter == n ? nil : n }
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
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: monthMeta(m))
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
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

  /// "4 buổi · 48.200 kg" / "4 sessions · 106,263 lb" — không có khối lượng
  /// thì chỉ số buổi (RN `sessions.tsx:187`: `Math.round(displayWeight(volume))`).
  private func monthMeta(_ m: HistoryMonth) -> String {
    let n = m.entries.count
    let count = String(format: String(localized: n == 1 ? "history.month.sessions.one" : "history.month.sessions.other"), n)
    return m.volumeKg > 0 ? "\(count)  ·  \(volume(m.volumeKg))" : count
  }

  /// Khối lượng theo đơn vị của tài khoản (#527 1.9-A, `session-row.tsx:98`).
  private func volume(_ kg: Int) -> String {
    "\(unit.volume(Double(kg)).formatted(.number.locale(.app))) \(unit.label)"
  }

  // MARK: - Hàng

  private func row(_ e: HistoryEntry, peak: Int, kcal: Int?) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      // Phần thông tin: MỘT phần tử VoiceOver. Nút xoá đứng riêng để vẫn bấm
      // được (không `.combine` cả hàng — P2 #523).
      // Chạm vào phần thông tin: chi tiết của buổi (SessionDetail, #527 Phase 2/8).
      NavigationLink {
        SessionDetailView(book: book, id: e.id)
      } label: {
        HStack(spacing: DS.Spacing.md) {
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Spacing.xs) {
              // Tên dài (audit vòng 5): tối đa 2 dòng — không đẩy ngày xuống dòng.
              Text(verbatim: e.templateName)
                .font(DS.TextStyle.headline)
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .lineLimit(2)
              if e.prDetected {
                Image(systemName: "trophy.fill")
                  .font(.caption)
                  .foregroundStyle(DS.Color.readinessYellow.swiftUI)
              }
            }
            HStack(spacing: DS.Spacing.xs) {
              Text(e.at.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
              // Dấu ngã: ƯỚC LƯỢNG, không phải số đo (`session-row.tsx:100`).
              if let kcal {
                Text(verbatim: "·")
                Text(String(format: String(localized: "history.kcal"), kcal.formatted(.number.locale(.app))))
                  .monospacedDigit()
              }
            }
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            // Thanh tỉ lệ với buổi nặng nhất tháng (RN `volumeRatio`). Màu của Tập như biểu đồ
            // 8 tuần ngay trên (trước 29/10 xanh — trùng màu Nước).
            if peak > 0 {
              GeometryReader { g in
                Capsule()
                  .fill(DS.Color.metricRose.swiftUI.opacity(0.6))
                  .frame(width: max(4, g.size.width * Double(e.volumeKg) / Double(peak)))
              }
              .frame(height: 3)
            }
          }
          Spacer(minLength: DS.Spacing.sm)
          VStack(alignment: .trailing, spacing: 4) {
            Text(verbatim: volume(e.volumeKg))
              .font(DS.TextStyle.body.monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Text(String(format: String(localized: "history.sets"), e.completedSets, e.exerciseCount))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: rowLabel(e, kcal: kcal)))
      }
      .buttonStyle(.plain)
      .accessibilityHint(Text("sd.open.hint"))
      // Nút xoá luôn thấy — vuốt chỉ là lối tắt (RN "the button stays").
      Button { pendingDelete = e } label: {
        Image(systemName: "trash")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(minWidth: 44, minHeight: 44)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(Text(String(format: String(localized: "history.delete.a11y"), e.templateName)))
    }
  }

  /// "Push A, 4.200 kg, 12 hiệp, thứ Hai 5 thg 10[, khoảng 312 kcal tiêu hao
  /// (ước lượng)][, Kỷ lục cá nhân]".
  private func rowLabel(_ e: HistoryEntry, kcal: Int?) -> String {
    var parts = [
      String(
        format: String(localized: "history.a11y.row"), e.templateName, unit.volume(Double(e.volumeKg)), unit.label,
        e.completedSets),
      e.at.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.app)),
    ]
    if let kcal {
      parts.append(String(format: String(localized: "history.a11y.kcal"), kcal.formatted(.number.locale(.app))))
    }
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
