import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

struct GroceryRoute: Hashable {}

/// Danh sách đi chợ (#527, N1) — `app/grocery.tsx` @ fac9ac2 trên `GroceryBook`.
///
/// Như RN:
/// - ô "Thêm món cần mua…" + nút thêm (tắt khi ô rỗng); thêm chỉ online;
/// - "Từ meal plan của bạn": món của thực đơn gần nhất chưa có trong danh sách,
///   chạm để thêm kèm lượng ("400g" / "×3");
/// - mỗi món: ô tick (vai checkbox, đọc tên + lượng + "đang chờ gửi") và nút
///   xoá là HAI nút cạnh nhau; xoá hỏi lại;
/// - tick qua lớp Trạng thái (#161): đổi ngay, mất mạng giữ ý và nói một lần;
/// - đọc hỏng là màn lỗi có thử lại, không bao giờ "Danh sách trống".
struct GroceryView: View {
  let book: GroceryBook

  @Environment(AppServices.self) private var services
  @State private var draft = ""
  @State private var message: String?
  @State private var pendingDelete: GroceryItem?
  @FocusState private var focused: Bool

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        addRow
        if !book.suggestions.isEmpty { fromPlan }
        if let message {
          Text(message)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        content
      }
      .padding(DS.Spacing.md)
    }
    .navigationTitle(Text(String(localized: "grocery.title")))
    .ascndPage()
    .refreshable { await book.refresh() }
    .loadTask {
      await book.refresh()
      // Ý tick khôi phục từ đĩa (AUD-29): danh sách đã đọc thì nhận lại, gửi khi có mạng.
      book.reattach(writer: services.stateWriter)
    }
    .onChange(of: services.stateWriter.notice) { _, notice in
      switch notice {
      case .gone: message = String(localized: "state.gone")
      case .failed: message = String(localized: "grocery.nothingWritten")
      case nil: return
      }
      services.stateWriter.clearNotice()
    }
  }

  // MARK: - Thêm

  /// Kiệt duyệt mock 14/12: ô gõ và nút + chung một thẻ; nút + màu bữa (màu của Dinh dưỡng)
  /// khi gõ được, xám khi ô rỗng.
  private var addRow: some View {
    let ready = Grocery.cleanName(draft) != nil && !book.busy
    let accent = MascotRoomView.signalColor(.meal)
    return HStack(spacing: DS.Spacing.sm) {
      TextField(String(localized: "grocery.add.placeholder"), text: $draft)
        .autocorrectionDisabled()
        .focused($focused)
        .submitLabel(.done)
        .onSubmit(submit)
        .font(DS.TextStyle.body)
      Button(action: submit) {
        Image(systemName: "plus")
          .font(.system(size: 16, weight: .bold))
          .foregroundStyle(ready ? Color.white : DS.Color.mutedForeground.swiftUI)
          .frame(width: 36, height: 36)
          .background(ready ? accent : DS.Color.muted.swiftUI, in: Circle())
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle())
      .disabled(!ready)
      .accessibilityLabel(Text(String(localized: "grocery.add.a11y")))
      .dsHaptic(.button, trigger: book.items.count)
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, 4)
    .frame(minHeight: 52)
    .dsCard(radius: DS.Radius.lg)
  }

  private func submit() {
    guard Grocery.cleanName(draft) != nil else { return }
    let name = draft
    draft = ""
    Task {
      let outcome = await book.add(name, online: services.sync.online)
      // Chưa thêm được (mất mạng, máy chủ hỏng): trả lại chữ vừa gõ, trừ khi đã gõ món khác (22/12).
      if outcome != .done, draft.isEmpty { draft = name }
      report(outcome)
    }
  }

  // MARK: - Từ thực đơn

  private var fromPlan: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Label(String(localized: "grocery.fromPlan"), systemImage: "fork.knife")
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      FlowRows(spacing: DS.Spacing.sm, centered: false) {
        ForEach(book.suggestions) { s in
        Button {
          Task { report(await book.add(s.name, quantity: s.amount, online: services.sync.online)) }
        } label: {
          HStack(spacing: 6) {
            Text(verbatim: s.name).font(DS.TextStyle.footnote.weight(.semibold)).lineLimit(1)
            Text(verbatim: Grocery.quantityLabel(s.amount, locale: .app)).font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Image(systemName: "plus").font(.system(size: 11, weight: .bold))
          }
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .padding(.horizontal, 12)
          .frame(minHeight: 36)
          .background(DS.Color.secondary.swiftUI, in: Capsule())
        }
        .buttonStyle(TodayPressStyle())
        .disabled(book.busy)
        .accessibilityLabel(Text(verbatim: "\(s.name), \(Grocery.quantityLabel(s.amount, locale: .app))"))
        }
      }
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
  }

  // MARK: - Danh sách

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, minHeight: 120)
    case .failed:
      DSErrorView(message: String(localized: "async.loadFailed")) { Task { await book.refresh() } }
    case .ready(let items) where items.isEmpty:
      KoaEmptyCard(
        symbol: "cart", mood: .curious, title: String(localized: "grocery.empty.title"),
        message: String(localized: "grocery.empty.hint"))
    case .ready(let items):
      // Hai nhóm (mock 14/12): "Cần mua" trên, "Đã mua" (gạch ngang) dưới — mỗi nhóm một thẻ.
      let done = items.filter { book.shownChecked($0, writer: services.stateWriter) }
      let left = items.filter { !book.shownChecked($0, writer: services.stateWriter) }
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        if !left.isEmpty {
          FormCaption(text: String(localized: "grocery.section.toBuy \(left.count)"))
          FormGroup { rows(left) }
        }
        if !done.isEmpty {
          FormCaption(text: String(localized: "grocery.section.bought \(done.count)"))
            .padding(.top, left.isEmpty ? 0 : DS.Spacing.sm)
          FormGroup { rows(done) }
        }
      }
    }
  }

  @ViewBuilder private func rows(_ list: [GroceryItem]) -> some View {
    ForEach(list) { item in
      row(item)
      if item.id != list.last?.id { FormDivider() }
    }
  }

  private func row(_ item: GroceryItem) -> some View {
    let checked = book.shownChecked(item, writer: services.stateWriter)
    let pending = book.isPending(item, writer: services.stateWriter)
    let quantity = item.quantity.map { Grocery.quantityLabel($0, locale: .app) }
    let label = [quantity.map { "\(item.name), \($0)" } ?? item.name, pending ? String(localized: "state.pending") : nil]
      .compactMap { $0 }.joined(separator: ", ")
    return HStack(spacing: DS.Spacing.md) {
      Button {
        let wasEmpty = services.stateWriter.size == 0
        let outcome = book.setChecked(item, checked: !checked, writer: services.stateWriter)
        if outcome == .queued, !services.sync.online, wasEmpty { message = String(localized: "state.queued") }
      } label: {
        HStack(spacing: DS.Spacing.md) {
          ZStack {
            Circle().stroke(checked ? DS.Color.readinessGreen.swiftUI : DS.Color.controlOutline.swiftUI, lineWidth: 1.5)
            if checked {
              Circle().fill(DS.Color.readinessGreen.swiftUI)
              Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
            }
          }
          .frame(width: 24, height: 24)
          (Text(verbatim: item.name)
            .foregroundStyle(checked ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
            + Text(verbatim: quantity.map { "  \($0)" } ?? "")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI))
            .font(DS.TextStyle.body)
            .strikethrough(checked, color: DS.Color.mutedForeground.swiftUI)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
          if pending {
            Circle().fill(DS.Color.mutedForeground.swiftUI.opacity(0.8)).frame(width: 6, height: 6)
              .accessibilityHidden(true)
          }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .dsHaptic(.selection, trigger: checked)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: label))
      .accessibilityAddTraits(checked ? [.isButton, .isSelected] : .isButton)
      Button {
        pendingDelete = item
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(book.busy)
      .accessibilityLabel(Text(String(localized: "grocery.remove.a11y \(item.name)")))
      // Gắn vào chính nút ✕: popover trỏ đúng món sắp xoá.
      .alert(
        String(localized: "grocery.delete.confirm \(item.name)"),
        isPresented: Binding(
          get: { pendingDelete?.id == item.id }, set: { if !$0 { pendingDelete = nil } })
      ) {
        Button(String(localized: "grocery.delete"), role: .destructive) {
          Task { report(await book.remove(id: item.id, online: services.sync.online)) }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      }
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.vertical, 2)
  }

  private func report(_ outcome: GroceryBook.WriteOutcome) {
    switch outcome {
    case .done, .emptyName: message = nil
    case .onlineOnly: message = String(localized: "grocery.onlineOnly")
    case .nothingWritten: message = String(localized: "grocery.nothingWritten")
    case .failed: message = String(localized: "async.error.generic")
    }
    if let message { AccessibilityNotification.Announcement(message).post() }
  }
}

/// Hàng "Danh sách đi chợ" ở phân đoạn Kế hoạch ăn (`ShortcutRow` của RN):
/// "còn N món" khi danh sách có món; đọc chưa xong / hỏng thì không có số.
struct GroceryRow: View {
  let book: GroceryBook
  /// Hàng trong thẻ danh sách lối tắt của Kế hoạch ăn (thiết kế lại 13/10):
  /// vòng biểu tượng, không có thẻ riêng.
  var plain = false
  @Environment(AppServices.self) private var services

  var body: some View {
    NavigationLink(value: GroceryRoute()) {
      if plain { plainRow } else { cardRow }
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .loadTask { if case .loading = book.phase { await book.refresh() } }
  }

  private var leftText: String? {
    guard !book.items.isEmpty else { return nil }
    let n = book.remaining(writer: services.stateWriter)
    return n == 1 ? String(localized: "grocery.left.one") : String(localized: "grocery.left.other \(n)")
  }

  private var cardRow: some View {
    HStack {
      Label(String(localized: "grocery.title"), systemImage: "cart")
        .font(DS.TextStyle.headline)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(1)
      Spacer()
      if let leftText {
        Text(verbatim: leftText)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Image(systemName: "chevron.right")
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .padding(DS.Spacing.md)
    .frame(minHeight: 56)
    .todayCard()
    .contentShape(Rectangle())
  }

  private var plainRow: some View {
    let tint = MascotRoomView.signalColor(.meal)
    return HStack(spacing: 12) {
      Image(systemName: "cart.fill")
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 34, height: 34)
        .background(Circle().fill(tint.opacity(0.12)))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(String(localized: "grocery.title"))
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        if let leftText {
          Text(verbatim: leftText)
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.caption.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 8)
    .frame(minHeight: 60)
    .contentShape(Rectangle())
  }
}
