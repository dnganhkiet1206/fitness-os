import ASCNDCore
import ASCNDDesignSystem
import CoreImage.CIFilterBuiltins
import SwiftUI

/// A QR code on white with the ASCND mark in the middle. Always white: dark-mode inversion would stop some cameras from
/// reading it. The error correction covers the modules hidden by the mark.
///
/// Logo ở giữa (Kiệt 02/01/2027). Mã mời ngắn nên dùng mức sửa lỗi cao nhất; mã mang cả các set thì dài hơn, mức vừa và
/// logo nhỏ hơn. `url` còn `nil` thì giữ đúng chỗ, tấm không nhảy cỡ.
struct QRCard: View {
  let url: URL?
  var dense = false

  private var side: CGFloat { dense ? 340 : 240 }

  var body: some View {
    RoundedRectangle(cornerRadius: 24, style: .continuous)
      .fill(.white)
      .overlay {
        if let url, let image = Self.image(url.absoluteString, dense: dense) {
          Image(decorative: image, scale: 1).interpolation(.none).resizable().scaledToFit()
            .overlay {
              GeometryReader { g in
                let pad = g.size.width * (dense ? 0.16 : 0.24)
                Image("BrandMark").resizable().renderingMode(.template).scaledToFit()
                  .foregroundStyle(.black)
                  .padding(pad * 0.13)
                  .frame(width: pad, height: pad)
                  .background(.white, in: RoundedRectangle(cornerRadius: pad * 0.22, style: .continuous))
                  .position(x: g.size.width / 2, y: g.size.height / 2)
              }
            }
            .padding(16)
        } else {
          ProgressView().tint(.black)
        }
      }
      .aspectRatio(1, contentMode: .fit)
      .frame(maxWidth: side)
      .accessibilityElement()
      .accessibilityLabel(Text("buddy.qr"))
      .accessibilityAddTraits(.isImage)
      .accessibilityIdentifier("buddy.qr")
  }

  static func image(_ text: String, dense: Bool) -> CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(text.utf8)
    filter.correctionLevel = dense ? "M" : "H"
    return filter.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }
  }
}

/// Invite one person: a code, a QR and a link, or type the code they gave you.
struct BuddyInviteView: View {
  let book: BuddyBook
  @Environment(\.dismiss) private var dismiss
  @State private var share = false
  @State private var code: String?
  @State private var typed = ""
  @State private var failure: String?
  @State private var accepting: Accepting?
  private struct Accepting: Identifiable { let id: String }

  var body: some View {
    PaperList {
      Section {
        Toggle(isOn: $share) {
          VStack(alignment: .leading, spacing: 2) {
            Text("buddy.share.live").font(DS.TextStyle.headline)
            Text("buddy.share.live.sub").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .accessibilityIdentifier("buddy.invite.share")
        if let code, let url = BuddyLink.url(code: code) {
          VStack(spacing: DS.Spacing.md) {
            QRCard(url: url)
            Text(verbatim: BuddyLink.shown(code))
              .font(DS.TextStyle.title2.monospaced())
              .textSelection(.enabled)
              .accessibilityLabel(Text(verbatim: code.map(String.init).joined(separator: " ")))
            ShareLink(item: String(localized: "buddy.share.message \(BuddyLink.shown(code)) \(url.absoluteString)")) {
              Label("buddy.share.send", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.wideFilled)
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, DS.Spacing.sm)
        }
      } footer: {
        Text("buddy.invite.note")
      }
      Section(String(localized: "buddy.enter.title")) {
        TextField(String(localized: "buddy.enter.field"), text: $typed)
          .textInputAutocapitalization(.characters)
          .autocorrectionDisabled()
          .monospaced()
          .accessibilityIdentifier("buddy.code")
        Button { accepting = BuddyLink.code(from: typed).map { Accepting(id: $0) } } label: { Text("buddy.enter.go") }
          .disabled(BuddyLink.code(from: typed) == nil)
          .accessibilityIdentifier("buddy.code.go")
      }
      if let failure {
        Section { Text(verbatim: failure).foregroundStyle(DS.Color.destructive.swiftUI) }
      }
    }
    .toggleStyle(InkAccentSwitch())
    .navigationTitle(Text("buddy.invite"))
    .navigationBarTitleDisplayMode(.inline)
    .ascndPage()
    // Đổi công tắc là một mã mới: mã cũ hết hiệu lực nên không thể mang quyền cũ.
    .task(id: share) {
      do throws(BuddyFailure) {
        code = try await book.invite(share: share)
        failure = nil
      } catch {
        if !Task.isCancelled { failure = error.message }
      }
    }
    .sheet(item: $accepting) { a in
      // Không bọc `NavigationStack`: tấm vừa nội dung đo nó cao bằng 0 và hiện trống.
      BuddyAcceptForm(book: book, code: a.id) { dismiss() }.mediumSheet()
    }
  }
}

/// Who is inviting, whether I share back, and one button. Nothing happens before the button.
private struct BuddyAcceptForm: View {
  let book: BuddyBook
  let code: String
  var onDone: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name: String?
  @State private var share = false
  @State private var failure: String?
  @State private var working = false

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      if let name {
        let shown = name.isEmpty ? String(localized: "duo.partner") : name
        HStack(spacing: DS.Spacing.sm) {
          BuddyAvatar(name: shown, lit: true, size: 52)
          Text("buddy.accept.title \(shown)").font(DS.TextStyle.title2).fixedSize(horizontal: false, vertical: true)
        }
        Toggle(isOn: $share) {
          VStack(alignment: .leading, spacing: 2) {
            Text("buddy.share.live").font(DS.TextStyle.headline)
            Text("buddy.share.live.sub").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .toggleStyle(InkAccentSwitch())
        Button(action: accept) { Text("buddy.accept") }
          .buttonStyle(.wideFilled)
          .disabled(working)
          .accessibilityIdentifier("buddy.accept")
        Button(String(localized: "common.cancel")) { dismiss() }.buttonStyle(.wideOutline)
      } else if failure == nil {
        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
      }
      if let failure {
        Text(verbatim: failure).font(DS.TextStyle.body).foregroundStyle(DS.Color.destructive.swiftUI)
        if name == nil { Button(String(localized: "common.close")) { dismiss() }.buttonStyle(.wideOutline) }
      }
    }
    .padding(DS.Spacing.card)
    .task {
      do throws(BuddyFailure) { name = try await book.peek(code) } catch { failure = error.message }
    }
  }

  private func accept() {
    working = true
    Task {
      defer { working = false }
      do throws(BuddyFailure) {
        try await book.accept(code, share: share)
        await BuddyAlerts.askPermission()
        dismiss()
        onDone()
      } catch { failure = error.message }
    }
  }
}

/// What an `ascnd://buddy` link opens: sets scanned from a friend's phone, an invite, or one after the other.
struct BuddyLinkView: View {
  let flow: WorkoutFlow
  let code: String?
  let handoff: BuddyHandoff?
  @Environment(BuddyBook.self) private var book: BuddyBook?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale
  @State private var kept: String?
  @State private var failed = false
  @State private var working = false

  var body: some View {
    Group {
      if let handoff, kept == nil {
        keepForm(handoff)
      } else if let code, let book, book.phase != .unavailable {
        VStack(spacing: 0) {
          if let kept { Label { Text(verbatim: kept) } icon: { Image(systemName: "checkmark.circle.fill") }.padding(.top, DS.Spacing.card) }
          BuddyAcceptForm(book: book, code: code) { dismiss() }
        }
      } else {
        VStack(spacing: DS.Spacing.md) {
          Text(verbatim: kept ?? String(localized: "buddy.error.gone")).font(DS.TextStyle.headline).multilineTextAlignment(.center)
          Button(String(localized: "common.close")) { dismiss() }.buttonStyle(.wideFilled)
        }
        .padding(DS.Spacing.card)
      }
    }
    .mediumSheet()
  }

  private func keepForm(_ h: BuddyHandoff) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      Text("handoff.title \(h.sets.count)").font(DS.TextStyle.title2)
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        ForEach(Array(h.e.enumerated()), id: \.offset) { _, e in
          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: e.n).font(DS.TextStyle.headline)
            Text(verbatim: h.sets.filter { $0.name == e.n }.map(line).joined(separator: ", "))
              .font(DS.TextStyle.number(15, .subheadline))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .accessibilityElement(children: .combine)
        }
      }
      if failed { Text("handoff.failed").font(DS.TextStyle.body).foregroundStyle(DS.Color.destructive.swiftUI) }
      Button {
        working = true
        Task {
          defer { working = false }
          do throws(WorkoutFlow.KeepRefusal) {
            kept = String(localized: "handoff.saved \(try await flow.keep(h))")
          } catch {
            if error == .already { kept = String(localized: "handoff.already") } else { failed = true }
          }
        }
      } label: { Text("handoff.keep") }
        .buttonStyle(.wideFilled)
        .disabled(working)
        .accessibilityIdentifier("handoff.keep")
      Button(String(localized: "common.cancel")) { dismiss() }.buttonStyle(.wideOutline)
    }
    .padding(DS.Spacing.card)
  }

  private func line(_ s: (name: String, kg: Double, reps: RepEntry, warmup: Bool)) -> String {
    let reps = s.reps.durationSec.map { "\($0)s" } ?? "\(s.reps.reps)"
    guard s.kg > 0 else { return s.reps.durationSec == nil ? String(localized: "xi.reps.other \(s.reps.reps)") : reps }
    return "\(unit.localizedLoad(s.kg, locale: locale) ?? unit.load(s.kg)) × \(reps)"
  }
}

/// The QR at the end of a shared-phone workout. Works without a server; with one, the same code also invites.
struct HandoffSheet: View {
  let partner: String
  let handoff: BuddyHandoff?
  @Environment(BuddyBook.self) private var book: BuddyBook?
  @Environment(\.dismiss) private var dismiss
  @State private var code: String?
  @State private var ready = false

  var body: some View {
    VStack(spacing: DS.Spacing.md) {
      if let handoff, handoff.text != nil {
        Text("handoff.show.title \(partner) \(handoff.sets.count)").font(DS.TextStyle.title2).multilineTextAlignment(.center)
        QRCard(url: ready ? BuddyLink.url(code: code, handoff: handoff) : nil, dense: true)
        Text(code == nil ? "handoff.show.note" : "handoff.show.note.invite")
          .font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI).multilineTextAlignment(.center)
      } else {
        Text("handoff.tooLong").font(DS.TextStyle.headline).multilineTextAlignment(.center)
      }
      Button(String(localized: "common.close")) { dismiss() }.buttonStyle(.wideOutline)
    }
    .padding(DS.Spacing.card)
    .mediumSheet()
    .task {
      // Mất mạng hay chưa có máy chủ: mã vẫn mang đủ các set, chỉ thiếu lời mời.
      if let book, book.phase == .ready { code = try? await book.invite(share: false) }
      ready = true
    }
  }
}
