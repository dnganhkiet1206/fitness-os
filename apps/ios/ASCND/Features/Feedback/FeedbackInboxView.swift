import ASCNDCore
import ASCNDDesignSystem
import SwiftUI
import UIKit

/// Hộp thư góp ý admin (Lát 2, Kiệt duyệt mock `feedback-admin.html` 14/12/2026): lọc theo trạng
/// thái và loại, mới nhất trước, 50 dòng một lần. Đổi trạng thái chỉ ở màn chi tiết (Kiệt chốt:
/// không vuốt hàng).
struct FeedbackInboxScreen: View {
  let book: FeedbackInboxBook
  @State private var openId: FeedbackRef?

  var body: some View {
    content
      .navigationTitle(Text("feedback.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .refreshable { await book.load() }
      .task { if book.phase != .ready { await book.load() } }
      .navigationDestination(item: $openId) { ref in FeedbackDetailScreen(book: book, id: ref.id) }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView()
    case .failed:
      DSErrorView(
        message: book.failure.map(ModerationFailureText.text) ?? String(localized: "community.mod.loadfailed")
      ) { Task { await book.load() } }
    case .notStaff:
      DSEmptyState(
        systemImage: "lock", title: String(localized: "feedback.title"),
        message: String(localized: "feedback.admin.notadmin"))
    case .ready:
      list
    }
  }

  private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: DS.Spacing.md) {
        filters
        if book.visible.isEmpty {
          DSEmptyState(
            systemImage: "tray", title: String(localized: "feedback.title"),
            message: String(localized: "feedback.admin.empty"))
        } else {
          ForEach(book.visible) { item in
            Button { openId = FeedbackRef(id: item.id) } label: {
              DSCard { FeedbackInboxRow(item: item) }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("feedback.admin.row")
            .onAppear {
              if item.id == book.visible.last?.id { Task { await book.loadMore() } }
            }
          }
          if book.loadingMore { ProgressView().frame(maxWidth: .infinity) }
        }
      }
      .padding(DS.Spacing.md)
    }
  }

  private var filters: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.sm) {
          ForEach(FeedbackStatus.allCases, id: \.self) { s in
            let n = book.counts[s]
            FeedbackChip(
              title: n > 0 && s != .done && s != .wontfix
                ? "\(FeedbackText.status(s)) · \(n)" : FeedbackText.status(s),
              on: book.status == s
            ) { Task { await book.select(status: s, kind: book.kind) } }
          }
        }
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.sm) {
          FeedbackChip(title: String(localized: "feedback.admin.all"), on: book.kind == nil) {
            Task { await book.select(status: book.status, kind: nil) }
          }
          ForEach(Feedback.Kind.allCases, id: \.self) { k in
            FeedbackChip(title: FeedbackText.kind(k), on: book.kind == k) {
              Task { await book.select(status: book.status, kind: k) }
            }
          }
        }
      }
    }
    .dsHaptic(.selection, trigger: book.status)
    .dsHaptic(.selection, trigger: book.kind)
  }
}

struct FeedbackRef: Hashable, Identifiable {
  let id: String
}

/// Tên hiển thị của trạng thái / loại.
enum FeedbackText {
  static func status(_ s: FeedbackStatus) -> String {
    switch s {
    case .new: String(localized: "feedback.status.new")
    case .inProgress: String(localized: "feedback.status.inprogress")
    case .done: String(localized: "feedback.status.done")
    case .wontfix: String(localized: "feedback.status.wontfix")
    }
  }

  static func kind(_ k: Feedback.Kind) -> String {
    switch k {
    case .problem: String(localized: "feedback.kind.problem")
    case .idea: String(localized: "feedback.kind.idea")
    case .metric: String(localized: "feedback.kind.metric")
    }
  }

  static func kind(of item: FeedbackItem) -> String { item.kind.map(kind) ?? item.kindRaw }

  static func color(of item: FeedbackItem) -> Color {
    switch item.kind {
    case .problem: DS.Color.destructive.swiftUI
    case .idea: DS.Color.metricBlue.swiftUI
    case .metric: DS.Color.metricOrange.swiftUI
    case nil: DS.Color.mutedForeground.swiftUI
    }
  }

  /// "Calories eaten 870 kcal — should be ~1,650" khi có chỉ số; không thì nguyên tin.
  static func metricLine(_ item: FeedbackItem) -> String? {
    guard let metric = item.metric else { return nil }
    var s = metric
    if let shown = item.shownValue { s += " · \(shown)" }
    if let expected = item.expectedValue { s += " → \(expected)" }
    return s
  }
}

private struct FeedbackChip: View {
  let title: String
  let on: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(verbatim: title)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .lineLimit(1)
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        .foregroundStyle(on ? DS.Color.primaryForeground.swiftUI : DS.Color.foreground.swiftUI)
        .background(
          Capsule().fill(on ? DS.Color.primary.swiftUI : DS.Color.secondary.swiftUI))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

private struct FeedbackInboxRow: View {
  let item: FeedbackItem

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: FeedbackText.kind(of: item))
          .font(DS.TextStyle.caption.weight(.bold))
          .foregroundStyle(FeedbackText.color(of: item))
          .padding(.horizontal, DS.Spacing.sm)
          .padding(.vertical, 2)
          .background(Capsule().fill(FeedbackText.color(of: item).opacity(0.15)))
        Text(verbatim: [item.screen, PostHeaderView.agoText(item.createdAt)].compactMap(\.self).joined(separator: " · "))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
        Spacer(minLength: 0)
        if item.screenshotPath != nil {
          Image(systemName: "photo")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityLabel(Text("feedback.screenshot"))
        }
      }
      if let line = FeedbackText.metricLine(item) {
        Text(verbatim: line)
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
      }
      Text(verbatim: item.message)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(3)
        .multilineTextAlignment(.leading)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Chi tiết một góp ý: tin, ảnh (link ký tạm), máy, trạng thái (lưu ngay khi chạm), ghi chú riêng
/// của admin (lưu khi rời màn).
struct FeedbackDetailScreen: View {
  let book: FeedbackInboxBook
  let id: String
  @State private var note = ""
  @State private var noteLoaded = false
  @State private var shotURL: URL?
  @State private var showShot = false
  @State private var error: String?
  @State private var saved = 0
  @FocusState private var noteFocused: Bool

  var body: some View {
    Group {
      if let item = book.item(id: id) {
        detail(item)
      } else {
        DSEmptyState(systemImage: "tray", title: String(localized: "feedback.title"), message: String(localized: "feedback.admin.empty"))
      }
    }
    .navigationTitle(Text(verbatim: book.item(id: id).map(FeedbackText.kind(of:)) ?? ""))
    .ascndPage()
    .navigationBarTitleDisplayMode(.inline)
    .task {
      guard let item = book.item(id: id) else { return }
      if !noteLoaded {
        note = item.adminNote ?? ""
        noteLoaded = true
      }
      shotURL = await book.screenshotURL(for: item)
    }
    .onDisappear { Task { await saveNote() } }
    .fullScreenCover(isPresented: $showShot) { FeedbackScreenshotView(url: shotURL) }
    .dsHaptic(.selection, trigger: saved)
  }

  private func detail(_ item: FeedbackItem) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        DSCard {
          VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            if let line = FeedbackText.metricLine(item) {
              Text(verbatim: line).font(DS.TextStyle.headline)
            }
            Text(verbatim: item.message)
              .font(DS.TextStyle.body)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
        HStack(alignment: .top, spacing: DS.Spacing.md) {
          if item.screenshotPath != nil {
            Button { showShot = true } label: { thumbnail }
              .buttonStyle(.plain)
              .disabled(shotURL == nil)
              .accessibilityLabel(Text("feedback.admin.shot.open"))
          }
          meta(item)
        }
        Text("feedback.admin.status")
          .font(DS.TextStyle.caption.weight(.bold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Picker(String(localized: "feedback.admin.status"), selection: statusBinding(item)) {
          ForEach(FeedbackStatus.allCases, id: \.self) { s in Text(verbatim: FeedbackText.status(s)).tag(s) }
        }
        .pickerStyle(.segmented)
        .disabled(book.isSaving(id))
        .accessibilityIdentifier("feedback.admin.status")
        TextField(String(localized: "feedback.admin.note"), text: $note, axis: .vertical)
          .lineLimit(3...8)
          .focused($noteFocused)
          .padding(DS.Spacing.md)
          .background(RoundedRectangle(cornerRadius: DS.Radius.md).fill(DS.Color.secondary.swiftUI))
          .onChange(of: noteFocused) { _, focused in if !focused { Task { await saveNote() } } }
          .accessibilityIdentifier("feedback.admin.note")
        if let error {
          Text(verbatim: error)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
      }
      .padding(DS.Spacing.md)
    }
    .scrollDismissesKeyboard(.interactively)
  }

  private var thumbnail: some View {
    AsyncImage(url: shotURL) { phase in
      if let image = phase.image {
        image.resizable().scaledToFill()
      } else {
        DS.Color.secondary.swiftUI.overlay { ProgressView() }
      }
    }
    .frame(width: 84, height: 150)
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
    .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).stroke(DS.Color.border.swiftUI))
  }

  private func meta(_ item: FeedbackItem) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      metaLine("feedback.admin.meta.screen", item.screen)
      metaLine("feedback.admin.meta.sent", Self.sentText(item.createdAt))
      metaLine("feedback.admin.meta.app", item.appVersion)
      metaLine("feedback.admin.meta.device", [item.device, item.os].compactMap(\.self).joined(separator: " · "))
      metaLine("feedback.admin.meta.locale", item.locale)
      HStack(spacing: DS.Spacing.xs) {
        Text("feedback.admin.meta.user").font(DS.TextStyle.footnote.weight(.semibold))
        Text(verbatim: String(item.userId.prefix(8)) + "…")
          .font(DS.TextStyle.footnote.monospaced())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Button(String(localized: "feedback.admin.copy")) { UIPasteboard.general.string = item.userId }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .accessibilityHint(Text("feedback.admin.copy.hint"))
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func metaLine(_ label: LocalizedStringKey, _ value: String?) -> some View {
    if let value, !value.isEmpty {
      HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
        Text(label).font(DS.TextStyle.footnote.weight(.semibold))
        Text(verbatim: value)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
  }

  static func sentText(_ iso: String) -> String? {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let date = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    return date?.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(.app))
  }

  private func statusBinding(_ item: FeedbackItem) -> Binding<FeedbackStatus> {
    Binding(
      get: { book.item(id: id)?.status ?? item.status },
      set: { s in
        Task {
          switch await book.setStatus(id: id, s) {
          case .done:
            error = nil
            saved += 1
          case .failed(let f): error = ModerationFailureText.text(f)
          case .ignored: break
          }
        }
      })
  }

  private func saveNote() async {
    guard noteLoaded else { return }
    switch await book.setNote(id: id, note) {
    case .done: error = nil
    case .failed(let f): error = ModerationFailureText.text(f)
    case .ignored: break
    }
  }
}

/// Ảnh màn hình toàn màn, tải qua link ký tạm; không lưu xuống máy.
private struct FeedbackScreenshotView: View {
  let url: URL?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ZStack(alignment: .topTrailing) {
      Color.black.ignoresSafeArea()
      AsyncImage(url: url) { phase in
        if let image = phase.image {
          image.resizable().scaledToFit()
        } else if phase.error != nil {
          Text("feedback.admin.shot.failed").foregroundStyle(.white)
        } else {
          ProgressView().tint(.white)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      Button { dismiss() } label: {
        Image(systemName: "xmark.circle.fill")
          .font(.title)
          .symbolRenderingMode(.hierarchical)
          .foregroundStyle(.white)
          .padding(DS.Spacing.md)
      }
      .accessibilityLabel(Text("feedback.admin.shot.close"))
    }
  }
}
