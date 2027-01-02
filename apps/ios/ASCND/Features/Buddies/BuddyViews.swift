import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

// Bạn tập (Kiệt 02/01/2027, mock 2 màn 2–4): thấy bạn mình đang tập gì, cổ vũ, tập theo buổi của họ.

extension BuddyCheer {
  var text: String {
    switch self {
    case .go: String(localized: "buddy.cheer.go")
    case .strong: String(localized: "buddy.cheer.strong")
    case .almost: String(localized: "buddy.cheer.almost")
    }
  }
}

extension BuddyFailure {
  var message: String {
    switch self {
    case .offline: String(localized: "buddy.error.offline")
    case .gone: String(localized: "buddy.error.gone")
    case .ownInvite: String(localized: "buddy.error.own")
    case .full: String(localized: "buddy.error.full")
    case .unavailable, .server: String(localized: "buddy.error.server")
    }
  }
}

struct BuddyAvatar: View {
  let name: String
  var lit = false
  var size: CGFloat = 40

  var body: some View {
    Text(verbatim: String(name.prefix(1)).uppercased())
      .font(.system(size: size * 0.42, weight: .bold))  // vòng cố định: chữ cái không lớn theo cỡ chữ
      .foregroundStyle(lit ? Color.white : DS.Color.foreground.swiftUI)
      .frame(width: size, height: size)
      .background(lit ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI.opacity(0.1), in: Circle())
      .accessibilityHidden(true)
  }
}

/// The training page's buddies: who is training now, then the rest, then the way to invite someone.
struct BuddySection: View {
  let flow: WorkoutFlow
  var onOpenSession: () -> Void
  @Environment(BuddyBook.self) private var book: BuddyBook?

  var body: some View {
    // Chưa đọc được hay máy chủ chưa có thì cả mục ẩn: trang tập không hiện lỗi của một việc phụ.
    if let book, book.phase == .ready {
      VStack(alignment: .leading, spacing: 0) {
        SectionHeading(String(localized: "buddy.title")) { EmptyView() }
          .padding(.top, DS.Spacing.sm)
          .padding(.horizontal, -4)
        ForEach(book.buddies.sorted { $0.isTraining && !$1.isTraining }) { b in
          NavigationLink {
            BuddyDetailView(flow: flow, book: book, id: b.id, onOpenSession: onOpenSession)
          } label: {
            BuddyRow(buddy: b)
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("buddy.row")
          Divider().opacity(0.6)
        }
        NavigationLink {
          BuddyInviteView(book: book)
        } label: {
          HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "plus")
              .font(.body.weight(.semibold))
              .frame(width: 40, height: 40)
              .background(DS.Color.foreground.swiftUI.opacity(0.06), in: Circle())
              .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
              Text("buddy.invite").font(DS.TextStyle.headline)
              if book.buddies.isEmpty {
                Text("buddy.invite.lead").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
            }
            Spacer(minLength: 0)
          }
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(minHeight: 62)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("buddy.invite")
      }
      .padding(.horizontal, 4)
    }
  }
}

private struct BuddyRow: View {
  let buddy: Buddy

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      BuddyAvatar(name: buddy.shownName, lit: buddy.isTraining)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: buddy.shownName).font(DS.TextStyle.headline).foregroundStyle(DS.Color.foreground.swiftUI)
        Text(verbatim: line)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(buddy.isTraining ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
    }
    .frame(minHeight: 62)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }

  private var line: String {
    guard buddy.theyShare else { return String(localized: "buddy.notSharing") }
    guard let live = buddy.live else { return String(localized: "buddy.week \(buddy.week ?? 0)") }
    return live.active
      ? String(localized: "buddy.now \(live.exercise) \(live.set) \(live.sets)")
      : "\(live.workout) · \(live.startedAt.date.formatted(.relative(presentation: .named).locale(.app)))"
  }
}

// MARK: - Một người bạn

struct BuddyDetailView: View {
  let flow: WorkoutFlow
  let book: BuddyBook
  let id: String
  var onOpenSession: () -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale
  @State private var failure: String?
  @State private var cheerTick = 0
  @State private var working = false

  var body: some View {
    Group {
      if let b = book.buddies.first(where: { $0.id == id }) { list(b) } else { Color.clear.onAppear { dismiss() } }
    }
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    .dsHaptic(.setCompleted, trigger: cheerTick)
  }

  private func list(_ b: Buddy) -> some View {
    PaperList {
      if let live = b.live, b.theyShare { liveSection(b, live) } else {
        Section {
          Text(b.theyShare ? String(localized: "buddy.nothingYet \(b.shownName)") : String(localized: "buddy.notSharing.long \(b.shownName)"))
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      if let week = b.week {
        Section(String(localized: "buddy.week.title")) {
          count(String(localized: "duo.you"), myWeek)
          count(b.shownName, week)
        }
      }
      Section {
        Toggle(isOn: bind(b, \.shareLive)) {
          label("buddy.share.live", "buddy.share.live.sub")
        }
        .accessibilityIdentifier("buddy.share.live")
        Toggle(isOn: bind(b, \.shareWeights)) { label("buddy.share.weights", nil) }
          .disabled(!b.shareLive)
      } header: {
        Text("buddy.share.title \(b.shownName)")
      } footer: {
        Text("buddy.share.never")
      }
      Section {
        Toggle(isOn: bind(b, \.notify)) { label("buddy.notify", "buddy.notify.sub") }
      }
      Section {
        Button(role: .destructive) {
          ConfirmAlert.present(
            title: String(localized: "buddy.remove.title \(b.shownName)"), message: String(localized: "buddy.remove.body"),
            confirm: String(localized: "buddy.remove"), cancel: String(localized: "common.cancel")
          ) { run { try await book.remove(id) } }
        } label: { Text("buddy.remove").foregroundStyle(DS.Color.destructive.swiftUI) }
        .accessibilityIdentifier("buddy.remove")
      }
    }
    .toggleStyle(InkAccentSwitch())
    .navigationTitle(Text(verbatim: b.shownName))
    .refreshable { await book.refresh() }
    .alert(
      failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    ) { Button(String(localized: "common.close")) {} }
  }

  @ViewBuilder private func liveSection(_ b: Buddy, _ live: Buddy.Live) -> some View {
    Section {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack(spacing: DS.Spacing.sm) {
          BuddyAvatar(name: b.shownName, lit: live.active, size: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: live.active ? live.exercise : live.workout).font(DS.TextStyle.title2)
            Text(verbatim: detail(live)).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .accessibilityElement(children: .combine)
        ProgressView(value: Double(min(live.done, live.total)), total: Double(max(1, live.total))).tint(WorkoutsHomeView.accent)
          .accessibilityLabel(Text("wh.progress \(live.done) \(live.total)"))
        if live.active {
          if book.hasCheered(b) {
            Text("buddy.cheered").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI).frame(minHeight: 44)
          } else {
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 8) { cheerButtons(b) }
              VStack(alignment: .leading, spacing: 8) { cheerButtons(b) }
            }
            Text("buddy.cheer.when \(b.shownName)")
              .font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
      }
      .padding(.vertical, 6)
    }
    if !live.plan.isEmpty {
      Section {
        ForEach(Array(live.plan.enumerated()), id: \.offset) { _, item in
          HStack {
            Text(verbatim: item.name).font(DS.TextStyle.body)
            Spacer(minLength: DS.Spacing.sm)
            Text(verbatim: item.reps > 0 ? "\(item.sets) × \(item.reps)" : "\(item.sets)")
              .font(DS.TextStyle.number(15, .subheadline)).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .accessibilityElement(children: .combine)
        }
        Button { follow(b, live) } label: { Text("buddy.follow") }
          .buttonStyle(.wideFilled)
          .disabled(working || !flow.canFollow)
          .listRowSeparator(.hidden)
          .accessibilityIdentifier("buddy.follow")
      } header: {
        Text("buddy.plan \(b.shownName)")
      } footer: {
        Text(flow.canFollow ? "buddy.follow.note" : "buddy.follow.busy")
      }
    }
  }

  private func cheerButtons(_ b: Buddy) -> some View {
    ForEach(BuddyCheer.allCases, id: \.self) { kind in
      Button {
        cheerTick += 1
        run { try await book.cheer(b, kind) }
      } label: {
        Text(verbatim: kind.text)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .lineLimit(1)
          .padding(.horizontal, 14)
          .frame(minHeight: 44)
          .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Capsule())
      }
      .buttonStyle(.plain)
    }
  }

  private func detail(_ live: Buddy.Live) -> String {
    guard live.active else {
      return "\(String(localized: "duo.sets \(live.done)")) · \(live.startedAt.date.formatted(.relative(presentation: .named).locale(.app)))"
    }
    var text = String(localized: "buddy.set \(live.set) \(live.sets)")
    if let kg = live.kg, let reps = live.reps {
      text += " · " + (kg > 0 ? "\(unit.localizedLoad(kg, locale: locale) ?? unit.load(kg)) × \(reps)" : reps)
    }
    return text
  }

  private var myWeek: Int {
    let today = flow.today.today
    return (0..<7).count { flow.today.trained.contains(today.adding(days: -$0)) }
  }

  private func count(_ name: String, _ n: Int) -> some View {
    HStack {
      Text(verbatim: name)
      Spacer()
      Text("buddy.sessions \(n)").foregroundStyle(DS.Color.mutedForeground.swiftUI).monospacedDigit()
    }
    .font(DS.TextStyle.body)
    .accessibilityElement(children: .combine)
  }

  private func label(_ title: LocalizedStringKey, _ sub: LocalizedStringKey?) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(DS.TextStyle.headline)
      if let sub { Text(sub).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI) }
    }
  }

  private func bind(_ b: Buddy, _ path: WritableKeyPath<Buddy, Bool>) -> Binding<Bool> {
    Binding(get: { b[keyPath: path] }, set: { on in run { try await book.set(b.id) { $0[keyPath: path] = on } } })
  }

  private func run(_ work: @escaping @MainActor () async throws -> Void) {
    Task { do { try await work() } catch { failure = (error as? BuddyFailure ?? .server).message } }
  }

  /// Một chạm: buổi của bạn mình thành buổi hôm nay và mở ra luôn.
  private func follow(_ b: Buddy, _ live: Buddy.Live) {
    working = true
    Task {
      defer { working = false }
      do {
        try await flow.follow(live, name: "\(live.workout) (\(b.shownName))")
        book.follow(b)
        dismiss()
        onOpenSession()
      } catch { failure = String(localized: "buddy.error.server") }
    }
  }
}

// MARK: - Trong buổi tập

/// One line in the workout: what the buddy is doing and who is ahead at this minute. Sets only, never weights.
struct BuddyStrip: View {
  let book: BuddyBook
  let mine: BuddyStatus?
  @State private var tick = 0

  var body: some View {
    if let b = book.companion, let live = b.live {
      HStack(spacing: DS.Spacing.sm) {
        BuddyAvatar(name: b.shownName, lit: live.active, size: 34)
        TimelineView(.periodic(from: .now, by: 20)) { context in
          VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: live.active ? "\(b.shownName): \(live.exercise) \(live.set)/\(live.sets)" : String(localized: "buddy.following \(b.shownName)"))
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
            if let pace = pace(b, live, at: context.date) {
              Text(verbatim: pace).font(DS.TextStyle.caption.monospacedDigit()).foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        Spacer(minLength: 0)
        if live.active {
          let sent = book.hasCheered(b)
          Button {
            tick += 1
            Task { try? await book.cheer(b, .strong) }
          } label: {
            Image(systemName: sent ? "hands.clap.fill" : "hands.clap")
              .font(.body.weight(.semibold))
              .foregroundStyle(sent ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI)
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(sent)
          .accessibilityLabel(Text("buddy.cheer.a11y \(b.shownName)"))
        } else {
          Button { book.unfollow() } label: {
            Image(systemName: "xmark")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(width: 44, height: 44)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text("common.close"))
        }
      }
      .padding(.leading, 9)
      .frame(minHeight: 48)
      .background(DS.Color.foreground.swiftUI.opacity(0.06), in: Capsule())
      .dsHaptic(.setCompleted, trigger: tick)
      .accessibilityIdentifier("buddy.strip")
    }
  }

  /// So số set xong ở cùng một phút của buổi, mỗi người tính từ lúc mình bắt đầu.
  private func pace(_ b: Buddy, _ live: Buddy.Live, at now: Date) -> String? {
    guard let mine else { return nil }
    let gap = live.done(at: max(0, Int(now.timeIntervalSince(mine.startedAt.date)))) - mine.done
    if gap > 0 { return String(localized: "buddy.pace.behind \(b.shownName) \(gap)") }
    if gap < 0 { return String(localized: "buddy.pace.ahead \(b.shownName) \(-gap)") }
    return String(localized: "buddy.pace.even")
  }
}

/// A cheer that arrived with the set just finished, over the workout for a few seconds.
private struct BuddyCheers: ViewModifier {
  @Environment(BuddyBook.self) private var book: BuddyBook?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    let cheer = book?.cheers.first
    content
      .overlay(alignment: .top) {
        if let cheer {
          let name = cheer.name.isEmpty ? String(localized: "duo.partner") : cheer.name
          HStack(spacing: DS.Spacing.sm) {
            BuddyAvatar(name: name, lit: true, size: 34)
            Text(verbatim: "\(name): \(cheer.kind.text)")
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.foreground.swiftUI)
          }
          .padding(.leading, 8)
          .padding(.trailing, 20)
          .frame(minHeight: 52)
          .background(.regularMaterial, in: Capsule())
          .overlay { Capsule().strokeBorder(WorkoutsHomeView.accent.opacity(0.5), lineWidth: 1) }
          .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
          .accessibilityIdentifier("buddy.cheer")
          .task(id: cheer.id) {
            AccessibilityNotification.Announcement("\(name): \(cheer.kind.text)").post()
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            book?.cheers.removeAll { $0.id == cheer.id }
          }
        }
      }
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: cheer)
      .dsHaptic(.setCompleted, trigger: cheer?.id)
  }
}

extension View {
  func buddyCheers() -> some View { modifier(BuddyCheers()) }
}
