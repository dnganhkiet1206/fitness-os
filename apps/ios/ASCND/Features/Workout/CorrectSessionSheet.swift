import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Fixes the weights and reps of a session that is already in the history (`HistoryBook.correct`). Everything is a draft
/// until "Save"; the whole session is rewritten once.
///
/// Sửa số của một buổi đã ghi (22/12): trước đây gõ nhầm chỉ còn cách xoá cả buổi. Mọi ô là bản nháp tới khi bấm Lưu.
struct CorrectSessionSheet: View {
  let book: HistoryBook
  let detail: SessionDetail

  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale
  @State private var weight: [Int: String] = [:]
  @State private var reps: [Int: String] = [:]
  @State private var saving = false
  @State private var failed = false

  private var sets: [SessionDetail.SetLine] { detail.exercises.flatMap(\.sets) }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          Text("sd.correct.hint")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          ForEach(Array(detail.exercises.enumerated()), id: \.offset) { _, e in card(e) }
          if hasBlankReps {
            Text("sd.correct.needReps")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
          }
        }
        .padding(DS.Spacing.card)
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(Text("sd.correct.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: changed) { dismiss() } }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(String(localized: "ws.edit.save")) { Task { await save() } }
            .fontWeight(.semibold)
            .disabled(saving || !changed || hasBlankReps)
        }
      }
    }
    .pageSheet()
    .keepsUnsaved(changed)
    .alert(String(localized: "ws.edit.error.title"), isPresented: $failed) {
      Button(String(localized: "common.ok"), role: .cancel) {}
    } message: {
      Text("ws.edit.error.body")
    }
  }

  private func card(_ e: SessionDetail.Exercise) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      Text(verbatim: e.name)
        .font(DS.TextStyle.headline)
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: DS.Spacing.sm) {
        Text("ws.edit.col.set").frame(width: 40, alignment: .leading)
        Text(verbatim: unit.label).frame(maxWidth: .infinity, alignment: .leading)
        Text("ws.edit.col.reps").frame(maxWidth: .infinity, alignment: .leading)
      }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .accessibilityHidden(true)
      ForEach(e.sets, id: \.position) { row(e, $0) }
    }
    .padding(DS.Spacing.md)
    .todayCard()
  }

  private func row(_ e: SessionDetail.Exercise, _ s: SessionDetail.SetLine) -> some View {
    // VoiceOver đếm theo hàng trong bài, để set khởi động và lần hạ tạ cũng có tên riêng.
    let nth = (e.sets.firstIndex { $0.position == s.position } ?? 0) + 1
    return HStack(spacing: DS.Spacing.sm) {
      Group {
        if s.technique == .drop {
          Image(systemName: "arrow.turn.down.right").foregroundStyle(WorkoutsHomeView.accent)
        } else if let n = s.number {
          Text(verbatim: "\(n)")
        } else {
          Image(systemName: "flame.fill").foregroundStyle(WorkoutsHomeView.accent)
        }
      }
      .font(DS.TextStyle.mono(.body).weight(.semibold))
      .frame(width: 40, alignment: .leading)
      .accessibilityHidden(true)
      field(binding($weight, s.position, weightText(s)), .decimalPad)
        .accessibilityLabel(Text(verbatim: "\(e.name), " + String(localized: "ws.edit.weight \(nth)")))
      field(binding($reps, s.position, repsText(s)), .numbersAndPunctuation)
        .overlay {
          if blankReps(s) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DS.Color.destructive.swiftUI, lineWidth: 1.5)
          }
        }
        .accessibilityLabel(Text(verbatim: "\(e.name), " + String(localized: "ws.edit.reps \(nth)")))
    }
  }

  private func field(_ text: Binding<String>, _ keyboard: UIKeyboardType) -> some View {
    TextField("", text: text, prompt: Text(verbatim: "0"))
      .font(DS.TextStyle.mono(.body).weight(.semibold))
      .keyboardType(keyboard)
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private func binding(_ store: Binding<[Int: String]>, _ key: Int, _ initial: String) -> Binding<String> {
    Binding(get: { store.wrappedValue[key] ?? initial }, set: { store.wrappedValue[key] = $0 == initial ? nil : $0 })
  }

  // MARK: - Dữ liệu

  private func weightText(_ s: SessionDetail.SetLine) -> String {
    NumberInput.display(unit.seed(s.weightKg ?? 0), decimalSeparator: locale.decimalSeparator ?? ".")
  }

  private func repsText(_ s: SessionDetail.SetLine) -> String {
    if let d = s.durationSec, (s.reps ?? 0) == 0 { return "\(d)s" }
    return NumberInput.plannedReps(s.reps ?? 0)
  }

  /// `weight` / `reps` chỉ giữ ô KHÁC số đã lưu, nên có gì trong đó là có thay đổi.
  private var changed: Bool { !weight.isEmpty || !reps.isEmpty }
  private func blankReps(_ s: SessionDetail.SetLine) -> Bool {
    reps[s.position].map { !RepEntry.parse($0).isEntered } ?? false
  }
  private var hasBlankReps: Bool { sets.contains(where: blankReps) }

  private func save() async {
    saving = true
    defer { saving = false }
    var changes: [Int: SessionCorrection.Change] = [:]
    for s in sets where weight[s.position] != nil || reps[s.position] != nil {
      changes[s.position] = .init(
        weightKg: weight[s.position].map { unit.toKg(Double(NumberInput.decimal($0)) ?? 0) },
        entry: reps[s.position].map { RepEntry.parse($0) })
    }
    do {
      try await book.correct(detail.id, changes)
      dismiss()
    } catch {
      failed = true
    }
  }
}
