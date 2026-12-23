import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Danh sách buổi tập đã lưu (#527 Phase 2) — `app/templates.tsx` @ fac9ac2,
/// trên kế hoạch của `TodayController.library` (server ⊕ lệnh chưa gửi) và
/// `PlanEditor` để xoá.
///
/// RN behavior (giữ nguyên):
/// - mới trước (`newestFirst`); ô tìm chỉ hiện khi có hơn 6 buổi;
/// - tìm theo tên hoặc loại; tìm trượt thì nói đúng chữ đã tìm và KHÔNG mời
///   tạo buổi (`:105`) — trống thật thì mời tạo;
/// - xoá hỏi lại trước (`Alert`); lỗi đọc ≠ trống (`LoadFailed`);
/// - nút "Tạo mới" luôn ở cuối.
struct TemplateListView: View {
  let flow: WorkoutFlow
  @Environment(\.weightUnit) private var unit
  @State private var search = ""
  @State private var pendingDelete: WorkoutTemplate?
  @State private var showsBuilder = false
  @State private var editing: WorkoutTemplate?
  @State private var deleteFailed = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var templates: [WorkoutTemplate] { flow.today.library?.templates ?? [] }
  private var shown: [WorkoutTemplate] { TemplateDraft.listed(templates, search: search) }
  private var query: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Trang trống lần đầu: thẻ của Koa đã có nút "Tạo mới".
  private var isEmptyFirstUse: Bool { templates.isEmpty && flow.today.library != nil && query.isEmpty }

  var body: some View {
    content
      .navigationTitle(Text("wb.list.title"))
      .ascndPage()
      .safeAreaInset(edge: .bottom) {
        if !isEmptyFirstUse {
          DSButton(String(localized: "wb.createNew"), style: .primary) { showsBuilder = true }
            .disabled(flow.plan == nil)
            .padding(DS.Spacing.md)
            .ascndBottomBar()
        }
      }
      // Trước mọi sheet / màn con (01/11): màn mở ra không thừa hưởng kéo để làm mới.
      .refreshable { await flow.refresh() }
      .sheet(isPresented: $showsBuilder) {
        TemplateFormView(flow: flow)
      }
      .sheet(item: $editing) { t in
        TemplateFormView(flow: flow, editing: t)
      }
      .alert(
        String(localized: "wb.delete.title"),
        isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
        presenting: pendingDelete
      ) { t in
        Button(String(localized: "wb.delete.title"), role: .destructive) {
          Task { await delete(t) }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      }
      .alert(String(localized: "workout.finishError.generic"), isPresented: $deleteFailed) {
        Button(String(localized: "workout.ok")) {}
      }
  }

  @ViewBuilder private var content: some View {
    if !shown.isEmpty {
      List {
        ForEach(shown, id: \.id) { t in
          row(t)
        }
      }
      .listRowSpacing(DS.Spacing.xs)
      .modifier(SearchWhenMany(count: templates.count, search: $search))
    } else if flow.today.library == nil, flow.today.failure != nil {
      DSErrorView(message: String(localized: "history.loadFailed")) {
        Task { await flow.refresh() }
      }
    } else if !query.isEmpty {
      // Tìm trượt: nói đúng chữ đã tìm, không mời tạo buổi.
      DSEmptyState(systemImage: "magnifyingglass", title: String(localized: "wb.list.noMatch \(query)"))
        .modifier(SearchWhenMany(count: templates.count, search: $search))
    } else {
      // Trang trống: nút nằm ngay trong thẻ cạnh lời mời, đáy trang không lặp lại (23/12).
      ScrollView {
        KoaEmptyCard(
          spot: .templates, title: String(localized: "wb.list.empty"), actionTitle: String(localized: "wb.createNew"),
          action: flow.plan == nil ? nil : { showsBuilder = true })
          .padding(DS.Spacing.md)
      }
    }
  }

  /// Kiệt 14/12 ("đẹp, dễ bấm, dễ hiểu"): cả hàng là một nút bung / thu; dòng phụ kể tên bài để
  /// phân biệt các buổi cùng tên; buổi trùng bài với buổi khác mang nhãn cam; xoá là nút có chữ
  /// trong phần bung (và vuốt trái / giữ lâu), không còn thùng rác nhỏ sát mũi tên.
  private func row(_ t: WorkoutTemplate) -> some View {
    let sets = t.exercises.reduce(0) { $0 + $1.sets }
    // DisclosureGroup (luật #466: hàng buổi tập là control có trait button), vẽ lại bằng
    // `TemplateRowDisclosure` cho cả hàng bấm được.
    return DisclosureGroup {
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(t.exercises.enumerated()), id: \.offset) { i, e in
          HStack(spacing: DS.Spacing.sm) {
            Text(verbatim: "\(i + 1)")
              .font(DS.TextStyle.caption.weight(.bold).monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(width: 18, alignment: .leading)
            Text(verbatim: e.exerciseName)
              .font(DS.TextStyle.body)
              .lineLimit(1)
            Spacer(minLength: DS.Spacing.sm)
            Text(verbatim: prescription(e))
              .font(DS.TextStyle.footnote.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .padding(.vertical, 7)
          .accessibilityElement(children: .combine)
        }
        Button {
          editing = t
        } label: {
          Label(String(localized: "wb.list.editThis"), systemImage: "pencil")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DS.Color.foreground.swiftUI.opacity(0.07), in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .foregroundStyle(DS.Color.foreground.swiftUI)
        }
        .buttonStyle(.plain)
        .disabled(flow.plan == nil)
        .padding(.top, DS.Spacing.sm)
        Button(role: .destructive) {
          pendingDelete = t
        } label: {
          Label(String(localized: "wb.list.deleteThis"), systemImage: "trash")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DS.Color.destructive.swiftUI.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        .buttonStyle(.plain)
        .disabled(flow.plan == nil)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.xs)
      }
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        // 17/12 (Kiệt, gọn màn): tên ngắn như Lịch sử buổi; VoiceOver đọc tên đủ.
        Text(verbatim: WorkoutHistoryView.shortName(t.name))
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
          .accessibilityLabel(Text(verbatim: t.name))
        if let preview = preview(t) {
          Text(verbatim: preview)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
        HStack(spacing: 6) {
          Text(verbatim: CountText.session(exercises: t.exercises.count, sets: sets))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          if let twin = twins[t.id] {
            Label(String(localized: "wb.dup.badge \(twin)"), systemImage: "square.on.square")
              .font(DS.TextStyle.caption.weight(.semibold))
              .foregroundStyle(.orange)
              .lineLimit(1)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .disclosureGroupStyle(TemplateRowDisclosure(reduceMotion: reduceMotion))
    .accessibilityAction(named: Text(String(localized: "wb.edit.a11y \(t.name)"))) {
      if flow.plan != nil { editing = t }
    }
    .accessibilityAction(named: Text(String(localized: "wb.delete.a11y \(t.name)"))) {
      if flow.plan != nil { pendingDelete = t }
    }
    .swipeActions {
      if flow.plan != nil {
        Button(role: .destructive) { pendingDelete = t } label: {
          Label(String(localized: "wb.delete.short"), systemImage: "trash")
        }
        .tint(DS.Color.destructive.swiftUI)  // iOS 26: không đặt thì nút vuốt theo màu nhấn chung (xám)
        Button { editing = t } label: {
          Label(String(localized: "wb.edit.short"), systemImage: "pencil")
        }
        .tint(DS.Color.metricSteel.swiftUI)
      }
    }
    .contextMenu {
      if flow.plan != nil {
        Button { editing = t } label: {
          Label(String(localized: "wb.edit.short"), systemImage: "pencil")
        }
        Button(role: .destructive) { pendingDelete = t } label: {
          Label(String(localized: "wb.delete.short"), systemImage: "trash")
        }
      }
    }
  }

  /// "Bench Press · Incline Dumbbell Press · +1"
  private func preview(_ t: WorkoutTemplate) -> String? {
    let names = t.exercises.map(\.exerciseName)
    guard !names.isEmpty else { return nil }
    let head = names.prefix(2).joined(separator: " · ")
    return names.count > 2 ? "\(head) · +\(names.count - 2)" : head
  }

  /// Buổi có đúng các bài của một buổi MỚI hơn → tên buổi kia (để nhãn "Trùng bài với …").
  private var twins: [String: String] {
    var seen: [[String]: String] = [:]
    var out: [String: String] = [:]
    for t in templates.sorted(by: WorkoutTemplate.newestFirst) {
      let key = TemplateDraft.exerciseKeys(t.exercises)
      guard !key.isEmpty else { continue }
      if let first = seen[key] { out[t.id] = first } else { seen[key] = t.name }
    }
    return out
  }

  /// "3 × 10 · 60 kg" — tạ 0 không hiện.
  private func prescription(_ e: TemplateExercise) -> String {
    let base = "\(e.sets) × \(e.reps)"
    guard let load = unit.localizedLoad(e.weightKg) else { return base }
    return "\(base) · \(load)"
  }

  private func delete(_ t: WorkoutTemplate) async {
    guard let plan = flow.plan else { return }
    do throws(PlanEditor.Refusal) {
      try await plan.delete(templateId: t.id)
    } catch {
      deleteFailed = true
    }
  }
}

/// Ô tìm chỉ khi có hơn 6 buổi (`templates.tsx:72`).
private struct SearchWhenMany: ViewModifier {
  let count: Int
  @Binding var search: String

  @ViewBuilder func body(content: Content) -> some View {
    if count > 6 {
      content.searchable(text: $search, prompt: Text("wb.list.search"))
    } else {
      content
    }
  }
}

/// Hàng buổi tập bung / thu (Kiệt 14/12): cả hàng là một nút, mũi tên xoay; nội dung hiện dưới.
private struct TemplateRowDisclosure: DisclosureGroupStyle {
  let reduceMotion: Bool

  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { configuration.isExpanded.toggle() }
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          configuration.label
          Image(systemName: "chevron.down")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .rotationEffect(.degrees(configuration.isExpanded ? 180 : 0))
            .accessibilityHidden(true)
        }
        .padding(.vertical, DS.Spacing.sm)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityValue(Text(configuration.isExpanded ? "wb.list.a11y.open" : "wb.list.a11y.closed"))
      if configuration.isExpanded {
        configuration.content
          .transition(.opacity)
      }
    }
  }
}
