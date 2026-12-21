import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn RPE (Kiệt 15/12): một chỗ cho cả RPE mục tiêu và RPE thực tế.
///
/// Set chưa tập → đặt MỤC TIÊU; set đã tập → chấm THỰC TẾ (buổi đã lưu thì
/// ghi lại buổi). "Mọi set" áp cho cả bài theo cùng luật. Thang 10…6 kèm
/// "còn mấy rep" để người mới hiểu RPE nghĩa là gì.
struct RpeSheet: View {
  let controller: WorkoutSessionController
  let key: String

  /// Hỏi RPE ngay sau mỗi set (mặc định tắt).
  static let askEachSetKey = "workout.rpe.askEachSet"

  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @AppStorage(RpeSheet.askEachSetKey) private var askEachSet = false
  @State private var allSets = false
  @State private var errorText: String?
  @State private var working = false

  private static let scale = [10, 9, 8, 7, 6]

  private var row: PlannedSet? { controller.rows.first { $0.key == key } }
  private var groupRows: [PlannedSet] {
    guard let row else { return [] }
    let g = WorkoutFocus.exerciseKey(row)
    return controller.rows.filter { WorkoutFocus.exerciseKey($0) == g }
  }
  private func isDone(_ r: PlannedSet) -> Bool { controller.progress.done[r.key] == true }

  /// Số RPE thực tế đã chấm, `nil` nếu chưa.
  private func actual(_ r: PlannedSet) -> Int? {
    controller.progress.rpeActual[r.key] == true ? controller.progress.rpe[r.key] : nil
  }

  private func selected() -> Int? {
    guard let row else { return nil }
    return isDone(row) ? actual(row) : WorkoutDay.targetRpe(row, controller.progress)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
          Picker(String(localized: "rpe.sheet.scope"), selection: $allSets) {
            Text(String(localized: "rpe.sheet.thisSet")).tag(false)
            Text(String(localized: "rpe.sheet.allSets")).tag(true)
          }
          .pickerStyle(.segmented)

          Text(prompt)
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)

          VStack(spacing: DS.Spacing.xs) {
            ForEach(Self.scale, id: \.self) { v in scaleRow(v) }
          }

          comparison

          Toggle(isOn: $askEachSet) {
            VStack(alignment: .leading, spacing: 2) {
              Text(String(localized: "rpe.sheet.askEachSet"))
                .font(DS.TextStyle.body.weight(.semibold))
              Text(String(localized: "rpe.sheet.askEachSet.hint"))
                .font(DS.TextStyle.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
          .tint(WorkoutsHomeView.accent)
        }
        .padding(DS.Spacing.card)
      }
      .navigationTitle(row?.exerciseName ?? "")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button(String(localized: "rpe.sheet.done")) { dismiss() }
        }
      }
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

  private var prompt: String {
    if allSets { return String(localized: "rpe.sheet.prompt.all") }
    guard let row else { return "" }
    return isDone(row) ? String(localized: "rpe.sheet.prompt.actual") : String(localized: "rpe.sheet.prompt.target")
  }

  private func meaning(_ v: Int) -> String {
    switch v {
    case 10: String(localized: "rpe.sheet.meaning.10")
    case 6: String(localized: "rpe.sheet.meaning.6")
    default: String(localized: "rpe.sheet.meaning.left \(10 - v)")
    }
  }

  private func scaleRow(_ v: Int) -> some View {
    let on = !allSets && selected() == v
    return Button {
      Task { await apply(v) }
    } label: {
      HStack(spacing: DS.Spacing.md) {
        Text(verbatim: "\(v)")
          .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
          .frame(width: 40)
          .foregroundStyle(on ? Color.white : WorkoutsHomeView.accent)
        Text(meaning(v))
          .font(DS.TextStyle.body)
          .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
          .frame(maxWidth: .infinity, alignment: .leading)
        if on {
          Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white)
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 52)
      .background(
        on ? WorkoutsHomeView.accent : DS.Color.secondary.swiftUI,
        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(working)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityLabel(Text(String(localized: "rpe.sheet.a11y \(v) \(meaning(v))")))
  }

  /// Một bảng gọn cho từng set của bài (Kiệt 17/12: gộp, bớt chữ): rep đã làm / mục tiêu
  /// (đỏ khi hụt) và RPE — số đậm là RPE tự chấm, số mờ là mục tiêu. Không đoán RPE từ rep.
  private var comparison: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      VStack(spacing: 0) {
        HStack {
          Text(String(localized: "ws.edit.col.set")).frame(width: 44, alignment: .leading)
          Text(String(localized: "rpe.sheet.col.reps")).frame(maxWidth: .infinity, alignment: .leading)
          Text(String(localized: "rpe.sheet.col.rpe")).frame(width: 56, alignment: .trailing)
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        ForEach(Array(groupRows.enumerated()), id: \.element.key) { i, r in
          Divider().opacity(0.5)
          HStack {
            Text(verbatim: "\(i + 1)")
              .fontWeight(r.key == key ? .bold : .regular)
              .frame(width: 44, alignment: .leading)
            repsCell(r).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "\(actual(r) ?? WorkoutDay.targetRpe(r, controller.progress))")
              .fontWeight(actual(r) == nil ? .regular : .bold)
              .foregroundStyle(actual(r) == nil ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
              .frame(width: 56, alignment: .trailing)
          }
          .font(DS.TextStyle.mono(.body))
          .padding(.horizontal, DS.Spacing.md)
          .frame(minHeight: 40)
          .accessibilityElement(children: .ignore)
          // Provenance must not be bold-vs-faded only: VoiceOver hears whether the RPE is the
          // athlete's own rating or the target.
          .accessibilityLabel(Text(rowA11y(index: i, row: r)))
        }
      }
      .todayCard()
      Text(String(localized: "rpe.sheet.legend"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  /// VoiceOver label for one comparison row: set number, reps, and RPE with its provenance.
  private func rowA11y(index: Int, row r: PlannedSet) -> String {
    let p = controller.performed(r)
    let reps: String
    if let d = p.durationSec {
      reps = isDone(r) ? "\(d)s" : "–"
    } else if isDone(r) {
      reps = r.reps > 0 ? "\(p.reps)/\(r.reps)" : "\(p.reps)"
    } else {
      reps = r.reps > 0 ? "–/\(r.reps)" : "–"
    }
    if let actual = actual(r) {
      return String(localized: "rpe.sheet.row.a11y.actual \(index + 1) \(reps) \(actual)")
    }
    let target = WorkoutDay.targetRpe(r, controller.progress)
    return String(localized: "rpe.sheet.row.a11y.target \(index + 1) \(reps) \(target)")
  }

  /// "8/10" sau khi tập (đỏ khi hụt mục tiêu), "–/10" khi chưa tập.
  @ViewBuilder private func repsCell(_ r: PlannedSet) -> some View {
    let p = controller.performed(r)
    if let d = p.durationSec {
      Text(verbatim: isDone(r) ? "\(d)s" : "–")
        .foregroundStyle(isDone(r) ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
    } else if isDone(r) {
      let short = r.reps > 0 && p.reps < r.reps
      Text(verbatim: r.reps > 0 ? "\(p.reps)/\(r.reps)" : "\(p.reps)")
        .foregroundStyle(short ? DS.Color.destructive.swiftUI : DS.Color.foreground.swiftUI)
    } else {
      Text(verbatim: r.reps > 0 ? "–/\(r.reps)" : "–")
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  /// Set chưa tập → mục tiêu; set đã tập → thực tế (đã lưu thì ghi lại buổi).
  private func apply(_ v: Int) async {
    working = true
    defer { working = false }
    let targets = allSets ? groupRows : row.map { [$0] } ?? []
    await controller.setTargetRpe(v, for: targets.filter { !isDone($0) }.map(\.key))
    for r in targets where isDone(r) && actual(r) != v {
      if controller.canEdit(r.key) {
        await controller.setRpe(v, for: r.key)
      } else if controller.canRemove(r.key) {
        do {
          try await controller.editLoggedSet(r.key, rpe: v, toKg: unit.toKg)
        } catch {
          errorText = String(localized: "ws.edit.error.body")
          return
        }
      }
    }
    if !allSets { dismiss() }
  }
}
