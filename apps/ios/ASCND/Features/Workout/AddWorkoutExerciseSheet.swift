import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// "Thêm bài" trong buổi (Kiệt 15/12): tìm → chọn → hỏi số set, RPE, nghỉ.
///
/// Gõ đúng tên một bài đã có (khác hoa thường, dấu, khoảng trắng, số nhiều)
/// thì tự nhận — bài đang có trong buổi thì gộp, thêm set. Gõ sai một hai chữ
/// thì hỏi "Ý bạn là …?". Không bao giờ tự đổi tên người dùng gõ.
struct AddWorkoutExerciseSheet: View {
  /// Một bài đang có trong buổi.
  struct Existing: Hashable {
    let key: String
    let name: String
    let exerciseId: String?
    let sets: Int
    let rpe: Int
    let rest: Int
  }

  /// Điều người dùng chọn, giao cho controller.
  struct Choice {
    let name: String
    let exerciseId: String?
    let joining: String?
    let sets: Int
    let rpe: Int?
    let rest: Int
  }

  let inWorkout: [Existing]
  let library: ExerciseLibrary?
  let lastSets: @MainActor (String) -> Int?
  let onAdd: @MainActor (Choice) async -> Bool

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var query = ""
  @State private var picked: Picked?
  @State private var suggestion: Suggestion?
  @State private var sets = 3
  @State private var rpe: Int? = 8
  @State private var rest = 90
  @State private var saving = false
  /// Sheet khai thiết bị của tôi (WRK-04).
  @State private var editingEquipment = false
  @FocusState private var searchFocused: Bool

  private struct Picked: Equatable {
    let name: String
    let exerciseId: String?
    let joining: Existing?
  }

  private struct Suggestion: Identifiable {
    let typed: String
    let candidate: ExerciseNameMatch.Candidate
    var id: String { typed + "→" + candidate.name }
  }

  private static let rpeScale = [6, 7, 8, 9, 10]
  private static let rests = [60, 90, 120, 180]

  var body: some View {
    NavigationStack {
      Group {
        if let picked {
          setup(picked)
        } else {
          search
        }
      }
      .navigationTitle(picked == nil ? String(localized: "ws.add.title") : String(localized: "ws.add.setupTitle"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if picked != nil {
            Button {
              withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { picked = nil }
            } label: {
              Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("ws.add.back"))
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button(String(localized: "ws.add.cancel")) { dismiss() }
        }
      }
    }
    .loadTask {
      if let library, !library.loaded { await library.load() }
    }
    .sheet(isPresented: $editingEquipment) {
      if let equipmentBook {
        EquipmentProfileSheet(book: equipmentBook) { editingEquipment = false }
      }
    }
    .alert(
      suggestion.map { String(localized: "ws.add.didYouMean \($0.candidate.name)") } ?? "",
      isPresented: Binding(get: { suggestion != nil }, set: { if !$0 { suggestion = nil } }),
      presenting: suggestion
    ) { s in
      Button(String(localized: "ws.add.useSuggestion")) { pick(s.candidate) }
      Button(String(localized: "ws.add.keepTyped \(s.typed)")) { pick(name: s.typed, exerciseId: nil) }
      Button(String(localized: "ws.add.cancel"), role: .cancel) {}
    } message: { s in
      Text(String(localized: "ws.add.didYouMean.body \(s.typed)"))
    }
  }

  // MARK: - Bước 1: tìm

  private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var workoutHits: [Existing] {
    guard !trimmed.isEmpty else { return inWorkout }
    let q = ExerciseNameMatch.normalized(trimmed)
    return inWorkout.filter {
      let n = ExerciseNameMatch.normalized($0.name)
      return n.contains(q) || ExerciseNameMatch.resolve(trimmed, in: [candidate($0)]) != .none
    }
  }

  /// Nhớ theo chữ tìm + thư viện + bài đã có trong buổi (18/12): thân màn đọc `libraryHits` hai lần mỗi
  /// lần dựng, và dựng lại cả khi chọn số set / RPE / nghỉ — trước đây mỗi lần là một lượt xếp hạng cả
  /// thư viện.
  @State private var hitsMemo = ListMemo<HitsKey, (hits: [LibraryExercise], candidates: [LibraryExercise])>()

  private struct HitsKey: Equatable {
    let query: String
    let library: LibrarySignature
    let taken: [String]
    let equipment: EquipmentProfile
  }

  /// Profile thiết bị (WRK-04): gợi ý thư viện chỉ gồm bài tập được với thiết
  /// bị đang có. Bài đang có trong buổi và tên gõ tay chính xác không bị lọc —
  /// ý định rõ ràng của người dùng thắng bộ lọc gợi ý, buổi đang tập không đổi.
  private var equipmentBook: EquipmentProfileBook? {
    library.map { EquipmentProfileShared.book(for: $0.userId) }
  }

  private var hits: (hits: [LibraryExercise], candidates: [LibraryExercise]) {
    let list = library?.exercises ?? []
    let key = HitsKey(
      query: trimmed, library: LibrarySignature(list), taken: inWorkout.map(\.name),
      equipment: equipmentBook?.profile ?? EquipmentProfile())
    return hitsMemo.value(for: key) { rankHits(list) }
  }

  private var libraryHits: [LibraryExercise] { hits.hits }

  private func rankHits(_ list: [LibraryExercise]) -> (hits: [LibraryExercise], candidates: [LibraryExercise]) {
    let ranked = trimmed.isEmpty ? ExerciseSearch.popularFirst(list) : ExerciseSearch.rank(list, query: trimmed)
    let taken = Set(inWorkout.map { ExerciseNameMatch.normalized($0.name) })
    let candidates = ranked.filter { !taken.contains(ExerciseNameMatch.normalized($0.name)) }
    guard let equipmentBook else { return (Array(candidates.prefix(25)), candidates) }
    var visible = equipmentBook.profile.visible(candidates, now: equipmentBook.now)
    if trimmed.isEmpty { visible = equipmentBook.profile.preferredFirst(visible) }
    return (Array(visible.prefix(25)), candidates)
  }

  private var search: some View {
    List {
      if let equipmentBook {
        Section {
          EquipmentFilterChip(book: equipmentBook) { editingEquipment = true }
          EquipmentHiddenBanner(
            book: equipmentBook, candidates: hits.candidates,
            lang: MuscleGroup.Language(locale: .app))
        }
        .listRowBackground(Color.clear)
      }
      Section {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: "magnifyingglass").foregroundStyle(DS.Color.mutedForeground.swiftUI)
          TextField(String(localized: "ws.add.searchPrompt"), text: $query)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($searchFocused)
            .onSubmit(submitTyped)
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
        if !trimmed.isEmpty {
          Button(action: submitTyped) {
            Label(String(localized: "ws.add.useTyped \(trimmed)"), systemImage: "plus.circle.fill")
              .font(DS.TextStyle.headline)
              .foregroundStyle(WorkoutsHomeView.accent)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .contentShape(Rectangle())
          }
        }
      }
      if !workoutHits.isEmpty {
        Section(String(localized: "ws.add.inWorkout")) {
          ForEach(workoutHits, id: \.key) { e in
            Button {
              pick(name: e.name, exerciseId: e.exerciseId, joining: e)
            } label: {
              row(e.name, detail: CountText.sets(e.sets) + " · " + String(localized: "ws.add.tapMore"), joined: true)
            }
          }
        }
      }
      if !libraryHits.isEmpty {
        Section(trimmed.isEmpty ? String(localized: "ws.add.popular") : String(localized: "ws.add.library")) {
          ForEach(libraryHits) { e in
            Button {
              pick(name: e.name, exerciseId: e.id)
            } label: {
              row(e.primaryName, detail: e.localSubtitle ?? e.muscleGroup, joined: false)
            }
          }
        }
      } else if library?.loaded == false {
        Section { ProgressView().frame(maxWidth: .infinity) }
      }
    }
    .listStyle(.insetGrouped)
    .scrollDismissesKeyboard(.interactively)
    .onAppear { searchFocused = true }
  }

  private func row(_ name: String, detail: String?, joined: Bool) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      ExerciseThumb(name: name, thumbnail: nil, linked: false, size: 40)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: name)
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        if let detail, !detail.isEmpty {
          Text(verbatim: detail)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
      }
      Spacer(minLength: 0)
      Image(systemName: joined ? "plus.square.on.square" : "chevron.right")
        .font(.footnote.weight(.semibold))
        .foregroundStyle(joined ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI)
    }
    .frame(minHeight: 48)
    .contentShape(Rectangle())
  }

  // MARK: - Nhận tên

  private func candidate(_ e: Existing) -> ExerciseNameMatch.Candidate {
    .init(name: e.name, exerciseId: e.exerciseId, source: .workout(e.key))
  }

  private var candidates: [ExerciseNameMatch.Candidate] {
    var out = inWorkout.map(candidate)
    for e in library?.exercises ?? [] {
      out.append(.init(name: e.name, exerciseId: e.id, source: .library))
      if e.primaryName != e.name { out.append(.init(name: e.primaryName, exerciseId: e.id, source: .library)) }
    }
    return out
  }

  /// Gõ xong (Enter / "Thêm “…”"): trùng thì nhận, gần giống thì hỏi, khác hẳn thì dùng tên đã gõ.
  private func submitTyped() {
    let typed = trimmed
    guard !typed.isEmpty else { return }
    switch ExerciseNameMatch.resolve(typed, in: candidates) {
    case .exact(let c): pick(c)
    case .typo(let c): suggestion = Suggestion(typed: typed, candidate: c)
    case .none: pick(name: typed, exerciseId: nil)
    }
  }

  private func pick(_ c: ExerciseNameMatch.Candidate) {
    if case .workout(let key) = c.source, let e = inWorkout.first(where: { $0.key == key }) {
      pick(name: e.name, exerciseId: e.exerciseId, joining: e)
    } else {
      pick(name: c.name, exerciseId: c.exerciseId)
    }
  }

  private func pick(name: String, exerciseId: String?, joining: Existing? = nil) {
    // Chọn từ thư viện mà bài ấy đã có trong buổi: vẫn gộp.
    let joined = joining ?? inWorkout.first {
      ExerciseNameMatch.normalized($0.name) == ExerciseNameMatch.normalized(name)
    }
    if let joined {
      sets = 1
      rpe = joined.rpe
      rest = joined.rest
    } else {
      sets = min(6, max(1, lastSets(name) ?? 3))
      rpe = 8
      rest = 90
    }
    searchFocused = false
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      picked = Picked(name: joined?.name ?? name, exerciseId: joined?.exerciseId ?? exerciseId, joining: joined)
    }
  }

  // MARK: - Bước 2: set, RPE, nghỉ

  private func setup(_ p: Picked) -> some View {
    let room = WorkoutPlanning.maxSets - (p.joining?.sets ?? 0)
    return ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.lg) {
        HStack(spacing: DS.Spacing.sm) {
          ExerciseThumb(name: p.name, thumbnail: nil, linked: false, size: 48)
          VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: p.name)
              .font(DS.TextStyle.title2)
              .foregroundStyle(DS.Color.foreground.swiftUI)
            if let j = p.joining {
              Label(String(localized: "ws.add.joining \(CountText.sets(j.sets))"), systemImage: "plus.square.on.square")
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(WorkoutsHomeView.accent)
            }
          }
        }

        field(String(localized: "ws.add.sets")) {
          HStack(spacing: DS.Spacing.md) {
            stepButton("minus", disabled: sets <= 1) { sets -= 1 }
            Text(verbatim: "\(sets)")
              .font(.system(size: 34, weight: .bold, design: .rounded).monospacedDigit())
              .frame(minWidth: 56)
              .contentTransition(.numericText())
              .accessibilityLabel(Text(verbatim: CountText.sets(sets)))
            stepButton("plus", disabled: sets >= room) { sets += 1 }
          }
          .frame(maxWidth: .infinity)
        }

        field(String(localized: "ws.add.rpe")) {
          VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.xs) {
              chip(String(localized: "ws.add.rpe.skip"), selected: rpe == nil) { rpe = nil }
              ForEach(Self.rpeScale, id: \.self) { v in
                chip("\(v)", selected: rpe == v) { rpe = v }
              }
            }
            Text(verbatim: rpeHint)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }

        field(String(localized: "ws.add.rest")) {
          HStack(spacing: DS.Spacing.xs) {
            ForEach(Self.rests, id: \.self) { s in
              chip(RestTimer.label(seconds: s), selected: rest == s) { rest = s }
            }
          }
        }
      }
      .padding(DS.Spacing.card)
    }
    .safeAreaInset(edge: .bottom) {
      Button {
        Task { await confirm(p) }
      } label: {
        Text(p.joining == nil ? String(localized: "ws.add.confirm \(CountText.sets(sets))") : String(localized: "ws.add.confirmJoin \(CountText.sets(sets))"))
          .frame(maxWidth: .infinity, minHeight: 50)
      }
      .buttonStyle(.dsPill)
      .disabled(saving || room <= 0)
      .padding(.horizontal, DS.Spacing.card)
      .padding(.bottom, DS.Spacing.sm)
      .ascndBottomBar()
    }
  }

  private var rpeHint: String {
    guard let rpe else { return String(localized: "ws.add.rpe.skipHint") }
    return rpe >= 10 ? String(localized: "ws.add.rpe.max") : CountText.repsLeft(10 - rpe)
  }

  private func confirm(_ p: Picked) async {
    saving = true
    let ok = await onAdd(Choice(
      name: p.name, exerciseId: p.exerciseId, joining: p.joining?.key, sets: sets, rpe: rpe, rest: rest))
    saving = false
    if ok { dismiss() }
  }

  private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text(verbatim: title)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .textCase(.uppercase)
      content()
    }
  }

  private func stepButton(_ symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
    Button {
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { action() }
    } label: {
      Image(systemName: symbol)
        .font(.title3.weight(.semibold))
        .frame(width: 52, height: 52)
        .background(DS.Color.secondary.swiftUI, in: Circle())
        .foregroundStyle(DS.Color.foreground.swiftUI)
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .opacity(disabled ? 0.4 : 1)
    .accessibilityLabel(Text(symbol == "plus" ? "ws.add.sets.more" : "ws.add.sets.fewer"))
  }

  private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(verbatim: label)
        .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(selected ? WorkoutsHomeView.accent : DS.Color.secondary.swiftUI, in: Capsule())
        .foregroundStyle(selected ? Color.white : DS.Color.foreground.swiftUI)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
