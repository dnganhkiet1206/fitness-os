import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Thay bài" trong buổi (WRK-03): chạm một gợi ý là thay xong — không qua
/// màn setup. Gợi ý xếp hạng ở lõi (`ExerciseSwap.suggestions`); mỗi hàng
/// nói rõ phần nào của prescription được giữ, phần nào không, và bài thay
/// thế không tương đương hoàn toàn với bài cũ. Tìm kiếm ở dưới cho ca gợi
/// ý không khớp (vẫn cùng luật mang prescription, vẫn giải thích trước
/// khi chạm).
struct SwapExerciseSheet: View {
  let original: ExerciseSwap.Original
  /// Phần chưa tập của bài cũ, đúng prescription hôm nay.
  let remaining: [ExerciseSwap.RemainingSet]
  /// Set đã xong của bài cũ: ở lại dưới tên cũ, sheet nói rõ.
  let doneCount: Int
  let library: ExerciseLibrary?
  let inWorkoutNames: [String]
  let inWorkoutIds: [String]
  let usage: [String: Int]
  let favorites: Set<String>
  let last: @MainActor (String) -> LastPerformance?
  let onSwap: @MainActor (LibraryExercise, ExerciseSwap.Plan) async -> Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.weightUnit) private var unit
  @State private var query = ""
  @State private var saving = false

  private var lang: MuscleGroup.Language { MuscleGroup.Language(locale: locale) }
  private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var suggestions: [ExerciseSwap.Suggestion] {
    ExerciseSwap.suggestions(
      for: original, in: library?.exercises ?? [],
      excludingNames: Set(inWorkoutNames), excludingIds: Set(inWorkoutIds),
      usage: usage, favorites: favorites, limit: 4)
  }

  private var searchHits: [LibraryExercise] {
    guard !trimmed.isEmpty else { return [] }
    let taken = Set(inWorkoutNames.map(PersonalRecords.exerciseKey))
    let takenIds = Set(inWorkoutIds.map { $0.lowercased() })
    let own = PersonalRecords.exerciseKey(original.name)
    let ranked = ExerciseSearch.rank(library?.exercises ?? [], query: trimmed, usage: usage, favorites: favorites)
    return Array(ranked.filter {
      let key = PersonalRecords.exerciseKey($0.name)
      return key != own && !taken.contains(key) && !takenIds.contains($0.id.lowercased())
    }.prefix(25))
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          notice
        }
        Section {
          HStack(spacing: DS.Spacing.sm) {
            Image(systemName: "magnifyingglass").foregroundStyle(DS.Color.mutedForeground.swiftUI)
            TextField(String(localized: "ws.swap.searchPrompt"), text: $query)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .submitLabel(.done)
            if !query.isEmpty {
              Button {
                query = ""
              } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(DS.Color.mutedForeground.swiftUI)
              }
              .buttonStyle(TapTargetStyle())
              .accessibilityLabel(Text("ws.add.clear"))
            }
          }
          .frame(minHeight: 44)
        }
        if trimmed.isEmpty {
          if !suggestions.isEmpty {
            Section(String(localized: "ws.swap.suggestions")) {
              ForEach(suggestions) { suggestion in
                candidateRow(suggestion.exercise, reason: reasonLine(suggestion))
              }
            }
          } else if library?.loaded == false {
            Section { ProgressView().frame(maxWidth: .infinity) }
          } else {
            Section {
              Text(String(localized: "ws.swap.noSuggestions"))
                .font(DS.TextStyle.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
        } else if !searchHits.isEmpty {
          Section(String(localized: "ws.add.library")) {
            ForEach(searchHits) { exercise in
              candidateRow(exercise, reason: nil)
            }
          }
        } else {
          Section {
            Text(String(localized: "ws.swap.noResults"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
      }
      .listStyle(.insetGrouped)
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(String(localized: "ws.swap.title \(original.name)"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button(String(localized: "ws.add.cancel")) { dismiss() }
        }
      }
    }
    .loadTask {
      if let library, !library.loaded { await library.load() }
    }
  }

  /// Koa nói thẳng giới hạn: không tương đương, tạ không mang từ bài cũ,
  /// set đã xong giữ nguyên.
  private var notice: some View {
    HStack(alignment: .top, spacing: DS.Spacing.sm) {
      MascotFigureView(emotion: .happy, wearsOwn: true, size: 40, animated: false)
        .frame(width: 44, height: 50)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(String(localized: "ws.swap.notice"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        Text(
          doneCount > 0
            ? String(localized: "ws.swap.doneStay \(doneCount) \(remaining.count)")
            : String(localized: "ws.swap.remaining \(remaining.count)")
        )
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.vertical, DS.Spacing.xs)
  }

  private func candidateRow(_ exercise: LibraryExercise, reason: String?) -> some View {
    let plan = ExerciseSwap.plan(
      originalKind: original.kind, candidate: exercise, remaining: remaining, last: last(exercise.name))
    return Button {
      Task { await swap(to: exercise, plan: plan) }
    } label: {
      HStack(alignment: .top, spacing: DS.Spacing.sm) {
        ExerciseThumb(name: exercise.primaryName, thumbnail: nil, linked: false, size: 40)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: exercise.primaryName)
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          if let meta = metaLine(exercise) {
            Text(verbatim: meta)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
          }
          if let reason {
            Text(verbatim: reason)
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(WorkoutsHomeView.accent)
              .fixedSize(horizontal: false, vertical: true)
          }
          Text(verbatim: transferLine(plan))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
          Text(verbatim: compatibilityLine(plan))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        Image(systemName: "arrow.left.arrow.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
          .accessibilityHidden(true)
      }
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(saving)
    .accessibilityLabel(Text(verbatim: "\(exercise.primaryName). \(transferLine(plan)). \(compatibilityLine(plan))"))
  }

  private func swap(to exercise: LibraryExercise, plan: ExerciseSwap.Plan) async {
    saving = true
    let ok = await onSwap(exercise, plan)
    saving = false
    if ok { dismiss() }
  }

  private func metaLine(_ exercise: LibraryExercise) -> String? {
    var parts: [String] = []
    if let subtitle = exercise.localSubtitle { parts.append(subtitle) }
    let muscle = MuscleGroup.label(exercise.muscleGroup, lang)
    if !muscle.isEmpty { parts.append(muscle) }
    let gear = Equipment.label(exercise.equipment, lang)
    if !gear.isEmpty { parts.append(gear) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  private func reasonLine(_ suggestion: ExerciseSwap.Suggestion) -> String? {
    var parts: [String] = []
    if suggestion.samePrimaryMuscle {
      parts.append(String(localized: "ws.swap.reason.sameMuscle"))
    } else if suggestion.sharedMuscles > 0 {
      parts.append(String(localized: "ws.swap.reason.sharedMuscle"))
    }
    if suggestion.differentEquipment == true {
      parts.append(String(localized: "ws.swap.reason.differentEquipment"))
    }
    if suggestion.isFavorite {
      parts.append(String(localized: "ws.swap.reason.favorite"))
    } else if suggestion.sessions > 0 {
      parts.append(suggestion.sessions == 1
        ? String(localized: "ws.swap.reason.familiar.one") : String(localized: "ws.swap.reason.familiar \(suggestion.sessions)"))
    }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// "Giữ 3 set × 8 · RPE 8 · nghỉ 120s · tạ lần trước 45 kg" — hoặc nói rõ
  /// reps/tạ không mang sang.
  private func transferLine(_ plan: ExerciseSwap.Plan) -> String {
    let working = plan.sets.filter { !$0.warmup }
    let shown = working.first ?? plan.sets.first
    // Còn toàn set khởi động thì đếm cả chúng — không hiện "Giữ 0 set".
    let setCount = working.isEmpty ? plan.sets.count : working.count
    var parts: [String] = []
    if let shown {
      if plan.repsKept, let reps = shown.repsText {
        parts.append(String(localized: "ws.swap.keepSets \(CountText.sets(setCount) + " × " + reps)"))
      } else {
        parts.append(String(localized: "ws.swap.keepSets \(CountText.sets(setCount))"))
      }
      parts.append("RPE \(shown.targetRpe)")
      parts.append(String(localized: "ws.swap.rest \(shown.restSeconds)"))
    }
    if let seed = plan.seedWeightKg {
      let load = unit.localizedLoad(seed, locale: locale) ?? unit.load(seed)
      parts.append(String(localized: "ws.swap.seedLoad \(load)"))
    } else if plan.compatibility != .timedMismatch {
      parts.append(String(localized: "ws.swap.noSeedLoad"))
    }
    if !plan.repsKept {
      parts.append(String(localized: "ws.swap.repsNotKept"))
    }
    return parts.joined(separator: " · ")
  }

  private func compatibilityLine(_ plan: ExerciseSwap.Plan) -> String {
    switch plan.compatibility {
    case .compatible: String(localized: "ws.swap.compatible")
    case .stimulusDiffers: String(localized: "ws.swap.stimulusDiffers")
    case .loadNotComparable: String(localized: "ws.swap.loadNotComparable")
    case .timedMismatch: String(localized: "ws.swap.timedMismatch")
    case .unknownKind: String(localized: "ws.swap.unknownKind")
    }
  }
}
