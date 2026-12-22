import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Sửa các set đã tập của một bài (Kiệt 15/12): quên thêm set hay gõ sai thì
/// sửa được, kể cả khi buổi đã lưu — khi ấy cả buổi được ghi lại.
///
/// Tạ / rep / RPE là bản nháp, chỉ ghi khi bấm "Lưu". Thêm set (chép set cuối)
/// và bỏ set ghi ngay, bỏ set phải xác nhận.
struct EditExerciseSetsSheet: View {
  let controller: WorkoutSessionController
  let group: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale
  @State private var weight: [String: String] = [:]
  @State private var reps: [String: String] = [:]
  @State private var rpe: [String: Int] = [:]
  @State private var initial: [String: Draft] = [:]
  @State private var removing: PlannedSet?
  @State private var working = false
  @State private var errorText: String?

  private struct Draft: Equatable {
    var weight: String
    var reps: String
    var rpe: Int?
  }

  private static let rpeScale = [6, 7, 8, 9, 10]

  private var rows: [PlannedSet] { controller.rows.filter { WorkoutFocus.exerciseKey($0) == group } }
  private var doneRows: [PlannedSet] { rows.filter { controller.progress.done[$0.key] == true } }
  private var name: String { rows.first?.exerciseName ?? "" }
  private var saved: Bool { controller.loggedSessionId != nil }
  private var decimalSeparator: String { locale.decimalSeparator ?? "." }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          if saved {
            Label(String(localized: "ws.edit.savedBanner"), systemImage: "checkmark.seal.fill")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .padding(DS.Spacing.sm + 4)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(WorkoutsHomeView.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          }
          VStack(spacing: 0) {
            header
            ForEach(Array(doneRows.enumerated()), id: \.element.key) { i, row in
              Divider().opacity(0.5)
              setRow(i + 1, row)
            }
          }
          .todayCard()
          if hasBlankReps {
            Text("manualLog.needReps")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
              .padding(.horizontal, 4)
          }
          let open = rows.count - doneRows.count
          if open > 0 {
            Text(open == 1 ? String(localized: "ws.edit.openSets.one") : String(localized: "ws.edit.openSets \(open)"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, 4)
          }
          if rows.count < WorkoutPlanning.maxSets {
            Button {
              Task { await addSet() }
            } label: {
              Label(String(localized: "ws.edit.addSet"), systemImage: "plus")
                .font(DS.TextStyle.headline)
                .foregroundStyle(WorkoutsHomeView.accent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .overlay(
                  Capsule().strokeBorder(
                    WorkoutsHomeView.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(working)
            Text(String(localized: "ws.edit.addSetHint"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(maxWidth: .infinity)
          }
        }
        .padding(DS.Spacing.card)
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(name)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button(String(localized: "ws.add.cancel")) { UnsavedInput.close(dirty: changed) { dismiss() } }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(String(localized: "ws.edit.save")) { Task { await save() } }
            .fontWeight(.semibold)
            .disabled(working || !changed || hasBlankReps)
        }
      }
    }
    .keepsUnsaved(changed)
    .onAppear(perform: seed)
    .onChange(of: doneRows.map(\.key)) { _, _ in seed() }
    .confirmationDialog(
      String(localized: "ws.edit.remove.title"),
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      titleVisibility: .visible,
      presenting: removing
    ) { row in
      Button(String(localized: "ws.edit.remove.confirm"), role: .destructive) { Task { await remove(row) } }
    } message: { _ in
      Text(
        !saved ? String(localized: "ws.edit.remove.body")
          : controller.loggedKeys.count == 1 ? String(localized: "ws.edit.remove.lastBody")
          : String(localized: "ws.edit.remove.savedBody"))
    }
    .alert(
      String(localized: "ws.edit.error.title"),
      isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })
    ) {
      Button(String(localized: "workout.ok")) { errorText = nil }
    } message: {
      Text(errorText ?? "")
    }
  }

  // MARK: - Hàng

  private var header: some View {
    HStack(spacing: DS.Spacing.sm) {
      Text(String(localized: "ws.edit.col.set")).frame(width: 40, alignment: .leading)
      Text(unit.label).frame(maxWidth: .infinity, alignment: .leading)
      Text(String(localized: "ws.edit.col.reps")).frame(maxWidth: .infinity, alignment: .leading)
      Text(String(localized: "ws.edit.col.rpe")).frame(width: 64, alignment: .leading)
      Color.clear.frame(width: 36)
    }
    .font(DS.TextStyle.footnote.weight(.semibold))
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.sm)
  }

  private func setRow(_ n: Int, _ row: PlannedSet) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Text(verbatim: "\(n)")
        .font(DS.TextStyle.mono(.body).weight(.semibold))
        .frame(width: 40, alignment: .leading)
        .accessibilityLabel(Text(String(localized: "ws.edit.setNumber \(n)")))
      field(Binding(get: { weight[row.key] ?? "" }, set: { weight[row.key] = $0 }), keyboard: .decimalPad)
        .accessibilityLabel(Text(String(localized: "ws.edit.weight \(n)")))
      field(Binding(get: { reps[row.key] ?? "" }, set: { reps[row.key] = $0 }), keyboard: .numbersAndPunctuation)
        .overlay {
          if blankReps(row.key) {
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DS.Color.destructive.swiftUI, lineWidth: 1.5)
          }
        }
        .accessibilityLabel(Text(String(localized: "ws.edit.reps \(n)")))
      Menu {
        ForEach(Self.rpeScale.reversed(), id: \.self) { v in
          Button {
            rpe[row.key] = v
          } label: {
            Text(verbatim: "RPE \(v) · " + CountText.repsLeft(max(0, 10 - v)))
          }
        }
      } label: {
        Text(verbatim: rpe[row.key].map(String.init) ?? "–")
          .font(DS.TextStyle.mono(.body).weight(.semibold))
          .frame(width: 64, height: 40)
          .background(DS.Color.secondary.swiftUI, in: Capsule())
          .foregroundStyle(rpe[row.key] == nil ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
      }
      .accessibilityLabel(Text(String(localized: "ws.edit.rpe \(n)")))
      Button {
        removing = row
      } label: {
        Image(systemName: "minus.circle")
          .font(.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 36, height: 44)
      }
      .buttonStyle(.plain)
      .disabled(working)
      .accessibilityLabel(Text(String(localized: "ws.edit.remove \(n)")))
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.xs)
  }

  private func field(_ text: Binding<String>, keyboard: UIKeyboardType) -> some View {
    TextField("", text: text, prompt: Text(verbatim: "0"))
      .font(DS.TextStyle.mono(.body).weight(.semibold))
      .keyboardType(keyboard)
      .multilineTextAlignment(.leading)
      .padding(.horizontal, 10)
      .frame(maxWidth: .infinity, minHeight: 40)
      .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  // MARK: - Dữ liệu

  private func draft(of row: PlannedSet) -> Draft {
    let p = controller.progress
    let w = NumberInput.display(p.weightText[row.key] ?? unit.seed(row.weightKg), decimalSeparator: decimalSeparator)
    let r = p.repsText[row.key] ?? NumberInput.plannedReps(row.reps)
    let e = p.rpeActual[row.key] == true ? p.rpe[row.key] : nil
    return Draft(weight: w, reps: r, rpe: e)
  }

  /// Nạp bản nháp cho hàng mới; hàng đang sửa giữ chữ người dùng gõ.
  private func seed() {
    for row in doneRows where initial[row.key] == nil {
      let d = draft(of: row)
      initial[row.key] = d
      weight[row.key] = d.weight
      reps[row.key] = d.reps
      rpe[row.key] = d.rpe
    }
  }

  private func current(_ key: String) -> Draft {
    Draft(weight: weight[key] ?? "", reps: reps[key] ?? "", rpe: rpe[key])
  }

  private var changed: Bool {
    doneRows.contains { initial[$0.key] != nil && current($0.key) != initial[$0.key] }
  }

  /// Ô rep trống hay không đọc được: `WorkoutDay.performed` khi ấy lấy số rep của KẾ HOẠCH, nên lưu là ghi một
  /// con số người dùng không gõ (22/12).
  private func blankReps(_ key: String) -> Bool { reps[key].map { !RepEntry.parse($0).isEntered } ?? false }
  private var hasBlankReps: Bool { doneRows.contains { blankReps($0.key) } }

  private func save() async {
    working = true
    defer { working = false }
    for row in doneRows {
      guard let before = initial[row.key] else { continue }
      let now = current(row.key)
      guard now != before else { continue }
      let w = now.weight != before.weight ? now.weight : nil
      let r = now.reps != before.reps ? now.reps.trimmingCharacters(in: .whitespaces) : nil
      let e = now.rpe != before.rpe ? now.rpe : nil
      if controller.canEdit(row.key) {
        if let w { await controller.setWeightText(w, for: row.key) }
        if let r { await controller.setRepsText(r, for: row.key) }
        if let e { await controller.setRpe(e, for: row.key) }
      } else if controller.canRemove(row.key) {
        do {
          try await controller.editLoggedSet(row.key, weightText: w, repsText: r, rpe: e, toKg: unit.toKg)
        } catch {
          errorText = String(localized: "ws.edit.error.body")
          return
        }
      }
      initial[row.key] = now
    }
    dismiss()
  }

  private func addSet() async {
    working = true
    defer { working = false }
    guard await controller.addSetCopying(to: group) != nil else {
      errorText = String(localized: "ws.edit.error.body")
      return
    }
    if saved {
      do {
        _ = try await controller.append(toKg: unit.toKg)
      } catch {
        errorText = String(localized: "ws.edit.error.body")
      }
    }
  }

  private func remove(_ row: PlannedSet) async {
    working = true
    defer { working = false }
    if controller.canRemove(row.key) {
      do {
        _ = try await controller.removeLoggedSet(row.key, toKg: unit.toKg)
      } catch {
        errorText = String(localized: "ws.edit.error.body")
        return
      }
    } else if controller.progress.done[row.key] == true {
      await controller.toggle(row.key)
    }
    initial[row.key] = nil
  }
}
