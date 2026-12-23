import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Bảng tình trạng hệ thống cho admin (Kiệt 14/12/2026) — chỉ đọc. Lối vào ở mục Quản trị của
/// Cài đặt; người không phải admin không thấy lối vào, và server chặn nếu gọi thẳng.
struct AdminOpsHealthScreen: View {
  @Environment(AppServices.self) private var services
  @State private var book: AdminOpsBook?
  /// Tính năng đang chờ lý do để tắt.
  @State private var pausing: AdminAISwitch?

  /// Hộp báo UIKit, hiện ngay khi gán (xem `ConfirmAlert`).
  private var message: String? {
    get { nil }
    nonmutating set { if let newValue { ConfirmAlert.ok(newValue) } }
  }

  var body: some View {
    Group {
      if let book {
        content(book)
      } else {
        DSLoadingView()
      }
    }
    .toggleStyle(InkAccentSwitch())
    .navigationTitle(Text("admin.ops.health.title"))
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    .loadTask {
      if book == nil, let id = services.session.session?.userId { book = services.makeAdminOps(userId: id) }
      await book?.loadHealth()
    }
    .sheet(item: $pausing) { sw in
      ModerationReasonSheet(
        title: String(localized: "admin.ops.switches.offtitle"),
        message: String(localized: "admin.ops.switches.offbody"),
        requiresReason: true,
        confirmTitle: String(localized: "admin.ops.switches.off"),
        destructive: true
      ) { reason, _ in Task { await setSwitch(sw.kind, enabled: false, reason: reason) } }
    }
  }

  private func setSwitch(_ kind: String, enabled: Bool, reason: String?) async {
    guard let book else { return }
    switch await book.setSwitch(kind: kind, enabled: enabled, reason: reason) {
    case .success: break
    case .failure(.server(code: "22023")): message = String(localized: "admin.ops.refund.short")
    case .failure(let f): message = ModerationFailureText.text(f)
    }
  }

  /// Bật thì đổi ngay; tắt thì hỏi lý do trước (sheet).
  private func toggle(_ sw: AdminAISwitch) -> Binding<Bool> {
    Binding(
      get: { sw.enabled },
      set: { on in
        if on {
          Task { await setSwitch(sw.kind, enabled: true, reason: nil) }
        } else {
          pausing = sw
        }
      })
  }

  @ViewBuilder private func content(_ book: AdminOpsBook) -> some View {
    switch book.healthPhase {
    case .loading:
      DSLoadingView()
    case .notStaff:
      DSEmptyState(
        systemImage: "shield.slash", title: String(localized: "admin.ops.health.title"),
        message: String(localized: "community.mod.notstaff"))
    case .failed:
      DSErrorView(
        message: book.failure.map(ModerationFailureText.text) ?? String(localized: "community.mod.loadfailed")
      ) { Task { await book.loadHealth() } }
    case .ready:
      if let h = book.health { list(h, book: book) }
    }
  }

  private func list(_ h: AdminOpsHealth, book: AdminOpsBook) -> some View {
    PaperList {
      Section {
        AdminOpsNumberRow(label: "admin.ops.uncertain", value: h.uncertainOpen, warn: true)
        AdminOpsNumberRow(label: "admin.ops.stuck", value: h.stuckReserved, warn: true)
        AdminOpsNumberRow(label: "admin.ops.ledger", value: h.ledgerMismatch, warn: true)
      } header: {
        Text("admin.ops.checks")
      } footer: {
        if !h.needsAttention { Text("admin.ops.allgood").foregroundStyle(DS.Color.mutedForeground.swiftUI) }
      }
      Section {
        if h.aiToday.isEmpty {
          Text("admin.ops.today.empty").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        ForEach(h.aiToday) { f in
          VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Text(verbatim: f.kind).font(DS.TextStyle.headline)
            HStack(spacing: DS.Spacing.md) {
              AdminStat(label: String(localized: "admin.ops.today.calls"), value: f.calls)
              AdminStat(label: String(localized: "admin.ops.today.errors"), value: f.errors, warn: f.errors > 0)
              AdminStat(label: String(localized: "admin.ops.uncertain.short"), value: f.uncertain, warn: f.uncertain > 0)
            }
          }
          .accessibilityElement(children: .combine)
        }
      } header: {
        Text("admin.ops.today")
      }
      Section {
        ForEach(book.switches) { sw in
          Toggle(isOn: toggle(sw)) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
              Text(verbatim: sw.kind)
              if !sw.enabled {
                Text("admin.ops.switches.paused")
                  .font(DS.TextStyle.footnote.weight(.semibold))
                  .foregroundStyle(DS.Color.readinessYellow.swiftUI)
                if let reason = sw.reason {
                  Text(verbatim: reason)
                    .font(DS.TextStyle.footnote)
                    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                }
              }
            }
          }
          .disabled(book.isSwitching(sw.kind))
          .accessibilityIdentifier("admin.switch.\(sw.kind)")
        }
      } header: {
        Text("admin.ops.switches")
      } footer: {
        Text("admin.ops.switches.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Section {
        AdminOpsNumberRow(label: "admin.ops.users.total", value: h.usersTotal)
        AdminOpsNumberRow(label: "admin.ops.users.new7d", value: h.usersNew7d)
        AdminOpsNumberRow(label: "admin.ops.users.ai7d", value: h.aiActive7d)
      } header: {
        Text("admin.ops.users")
      }
      Section {
        AdminOpsNumberRow(label: "admin.ops.feedback", value: h.feedbackNew)
        AdminOpsNumberRow(label: "admin.ops.refunds7d", value: h.refunds7d)
      }
    }
    .refreshable { await book.loadHealth() }
  }
}

/// Lượt AI & gói của một người (màn chi tiết người dùng của admin → hàng "Lượt AI & gói").
/// Không có dữ liệu sức khoẻ. Mỗi lần gọi AI đã xong có nút "Hoàn lượt này" (lý do bắt buộc).
struct AdminUserAIScreen: View {
  let userId: String

  @Environment(AppServices.self) private var services
  @State private var book: AdminOpsBook?
  @State private var refundTarget: AdminAIOperation?
  /// Phạm vi đang chờ nhập lý do để reset lượt hôm nay.
  @State private var resetTarget: ResetScope?

  /// One feature, or every feature (`kind == nil`).
  struct ResetScope: Identifiable {
    let kind: String?
    let calls: Int
    var id: String { kind ?? "*" }
  }

  /// Hộp báo UIKit, hiện ngay khi gán (xem `ConfirmAlert`).
  private var message: String? {
    get { nil }
    nonmutating set { if let newValue { ConfirmAlert.ok(newValue) } }
  }

  var body: some View {
    Group {
      if let book {
        content(book)
      } else {
        DSLoadingView()
      }
    }
    .navigationTitle(Text("admin.ops.account.title"))
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    .loadTask {
      if book == nil, let id = services.session.session?.userId { book = services.makeAdminOps(userId: id) }
      await book?.loadAccount(id: userId)
    }
    .sheet(item: $refundTarget) { op in
      ModerationReasonSheet(
        title: String(localized: "admin.ops.refund"),
        message: String(localized: "admin.ops.refund.body"),
        requiresReason: true,
        confirmTitle: String(localized: "admin.ops.refund")
      ) { reason, _ in Task { await runRefund(op, reason: reason) } }
    }
    .sheet(item: $resetTarget) { scope in
      ModerationReasonSheet(
        title: scope.kind == nil
          ? String(localized: "admin.ops.reset.all")
          : String(localized: "admin.ops.reset.one \(scope.kind ?? "")"),
        message: String(localized: "admin.ops.reset.body \(scope.calls)"),
        requiresReason: true,
        confirmTitle: String(localized: "admin.ops.reset.confirm")
      ) { reason, _ in Task { await runReset(scope, reason: reason) } }
    }
  }

  /// Ngày UTC hôm nay dạng `yyyy-MM-dd`, đúng dạng `ai_usage.day` (server đếm theo UTC).
  static func utcToday(_ now: Date = .now) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withFullDate]
    f.timeZone = TimeZone(identifier: "UTC")
    return f.string(from: now)
  }

  @ViewBuilder private func content(_ book: AdminOpsBook) -> some View {
    switch book.accountPhase {
    case .loading:
      DSLoadingView()
    case .notStaff:
      DSEmptyState(
        systemImage: "shield.slash", title: String(localized: "admin.ops.account.title"),
        message: String(localized: "community.mod.notstaff"))
    case .failed:
      DSErrorView(
        message: book.failure.map(ModerationFailureText.text) ?? String(localized: "community.mod.loadfailed")
      ) { Task { await book.loadAccount(id: userId) } }
    case .ready:
      if let a = book.account { list(a, book: book) }
    }
  }

  private func list(_ a: AdminAIAccount, book: AdminOpsBook) -> some View {
    PaperList {
      Section {
        LabeledContent {
          if let tier = a.tier { Text(verbatim: tier) } else { Text("admin.ops.account.free") }
        } label: {
          Text("admin.ops.account.plan")
        }
        if let expires = a.tierExpiresAt {
          LabeledContent {
            Text(verbatim: ModerationTargetScreen.dateText(expires))
          } label: {
            Text("admin.ops.account.expires")
          }
        }
        if let created = a.createdAt {
          LabeledContent {
            Text(verbatim: ModerationTargetScreen.dateText(created))
          } label: {
            Text("admin.ops.account.joined")
          }
        }
        if let last = a.lastSignInAt {
          LabeledContent {
            Text(verbatim: ModerationTargetScreen.dateText(last))
          } label: {
            Text("admin.ops.account.lastsignin")
          }
        }
        AdminOpsNumberRow(label: "admin.ops.account.credits", value: a.creditsRemaining)
        if a.creditsReserved > 0 {
          AdminOpsNumberRow(label: "admin.ops.account.reserved", value: a.creditsReserved)
        }
      } footer: {
        Text("admin.ops.account.privacy").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Section {
        if a.usage.isEmpty {
          Text("admin.ops.account.nooperations").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        ForEach(a.usage, id: \.self) { u in
          LabeledContent {
            Text(verbatim: "\(u.calls)").monospacedDigit()
          } label: {
            Text(verbatim: "\(u.day) · \(u.kind)")
          }
        }
      } header: {
        Text("admin.ops.account.usage")
      }
      resetSection(book: book)
      Section {
        if a.operations.isEmpty {
          Text("admin.ops.account.nooperations").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        ForEach(a.operations) { op in operationRow(op, book: book) }
      } header: {
        Text("admin.ops.account.operations")
      }
    }
    .refreshable { await book.loadAccount(id: userId) }
  }

  /// Lượt hôm nay theo tính năng, mỗi dòng một nút reset; cuối là reset tất cả (Kiệt 16/12/2026).
  @ViewBuilder private func resetSection(book: AdminOpsBook) -> some View {
    let today = book.todayUsage(today: Self.utcToday())
    Section {
      if today.isEmpty {
        Text("admin.ops.reset.none").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      ForEach(today, id: \.self) { u in
        HStack(spacing: DS.Spacing.sm) {
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: u.kind).font(DS.TextStyle.headline)
            Text("admin.ops.reset.calls \(u.calls)")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .monospacedDigit()
          }
          Spacer(minLength: 0)
          Button {
            resetTarget = ResetScope(kind: u.kind, calls: u.calls)
          } label: {
            Text("admin.ops.reset.button").font(DS.TextStyle.footnote.weight(.semibold))
          }
          .buttonStyle(.bordered)
          .controlSize(.small)
          .disabled(book.resetting)
        }
        .padding(.vertical, DS.Spacing.xs)
      }
      if today.count > 1 {
        Button {
          resetTarget = ResetScope(kind: nil, calls: today.reduce(0) { $0 + $1.calls })
        } label: {
          Label(String(localized: "admin.ops.reset.all"), systemImage: "arrow.counterclockwise")
        }
        .disabled(book.resetting)
      }
    } header: {
      Text("admin.ops.reset.header")
    } footer: {
      Text("admin.ops.reset.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  private func runReset(_ scope: ResetScope, reason: String) async {
    guard let book else { return }
    switch await book.resetUsage(kind: scope.kind, reason: reason) {
    case .success(let r):
      message =
        r.nothingToReset
        ? String(localized: "admin.ops.reset.nothing")
        : String(localized: "admin.ops.reset.done \(r.callsReset)")
    case .failure(.server(code: "22023")):
      message = String(localized: "admin.ops.refund.short")
    case .failure(.server(code: "54000")):
      message = String(localized: "admin.ops.reset.limit")
    case .failure(let f):
      message = ModerationFailureText.text(f)
    }
  }

  private func operationRow(_ op: AdminAIOperation, book: AdminOpsBook) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: op.kind).font(DS.TextStyle.headline)
        if op.paid {
          Text("admin.ops.op.paid")
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.metricOrange.swiftUI)
        }
        Spacer(minLength: 0)
        Text(Self.statusText(op.status))
          .font(DS.TextStyle.caption)
          .foregroundStyle(op.failed ? DS.Color.readinessYellow.swiftUI : DS.Color.mutedForeground.swiftUI)
      }
      Text(verbatim: ModerationTargetScreen.dateText(op.createdAt) + (op.errorCode.map { " · \($0)" } ?? ""))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      if op.autoReleased {
        Label(String(localized: "admin.ops.op.autoreleased"), systemImage: "arrow.uturn.backward.circle")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else if op.refunded {
        Label(String(localized: "admin.ops.op.refunded"), systemImage: "arrow.uturn.backward.circle")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else if op.refundable {
        Button {
          refundTarget = op
        } label: {
          Label(String(localized: "admin.ops.refund"), systemImage: "arrow.uturn.backward")
            .font(DS.TextStyle.footnote.weight(.semibold))
        }
        .buttonStyle(.borderless)
        .disabled(book.isRefunding(op.id))
      }
    }
    .padding(.vertical, DS.Spacing.xs)
  }

  private func runRefund(_ op: AdminAIOperation, reason: String) async {
    guard let book else { return }
    switch await book.refund(operation: op.id, reason: reason) {
    case .success(let r):
      message =
        r.alreadyRefunded
        ? String(localized: "admin.ops.refund.already")
        : r.tokensSkipped ? String(localized: "admin.ops.refund.tokensskipped") : String(localized: "admin.ops.refund.done")
    case .failure(.server(code: "22023")):
      message = String(localized: "admin.ops.refund.short")
    case .failure(.server(code: "54000")):
      message = String(localized: "admin.ops.refund.limit")
    case .failure(let f):
      message = ModerationFailureText.text(f)
    }
  }

  static func statusText(_ s: String) -> LocalizedStringKey {
    switch s {
    case "settled": "admin.ops.op.status.settled"
    case "released": "admin.ops.op.status.released"
    case "uncertain": "admin.ops.op.status.uncertain"
    default: "admin.ops.op.status.reserved"
    }
  }
}

/// Một hàng nhãn + số (số đơn sắc; tô vàng khi `warn` và khác 0).
struct AdminOpsNumberRow: View {
  let label: LocalizedStringKey
  let value: Int
  var warn = false

  var body: some View {
    LabeledContent {
      Text(verbatim: "\(value)")
        .monospacedDigit()
        .foregroundStyle(warn && value > 0 ? DS.Color.readinessYellow.swiftUI : DS.Color.mutedForeground.swiftUI)
    } label: {
      Text(label)
    }
  }
}
