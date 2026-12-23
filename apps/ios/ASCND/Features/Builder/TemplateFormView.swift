import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Builder buổi tập (#527 Phase 2) — `app/workout-builder.tsx` +
/// `components/ascnd/workout-set-sheet.tsx` @ fac9ac2. Luật ở
/// `TemplateDraft`; ghi qua `PlanEditor.create` (một id cho cả lần mở — bấm
/// Lưu lại không thành hai buổi, TW-5a).
///
/// RN behavior (giữ nguyên):
/// - bước 1 chọn bài: tìm theo tên, lọc theo nhóm cơ (lọc tại chỗ, không rời
///   builder), chạm để thêm / bỏ; "Tiếp" tắt khi chưa chọn bài nào;
/// - bước 2: tên gợi ý từ nhóm cơ (gõ thì tên gõ thắng), tóm tắt bài / set /
///   phút, loại gợi ý (chọn đè được), danh sách bài — chạm để sửa số;
/// - sửa một bài: set 1…20, rep 1…100, tạ theo đơn vị (bước 2.5 kg / 5 lb),
///   nghỉ 0…600 giây (bước 15), gắng sức 5…10; đưa lên / xuống; bỏ khỏi buổi;
/// - nút trái: bước 1 đóng, bước 2 quay lại bước 1 (không vứt buổi đang dựng).
///
/// - tìm trượt / cuối danh sách: "Tạo “…”" mở thư viện bài tập với form thêm
///   bài mang sẵn chữ đã tìm (`openLibrary`).
///
/// Chưa có (ghi ở #527): hình nhóm cơ (`MuscleArt`), toast "Đã thêm vào Plan".
struct TemplateFormView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let flow: WorkoutFlow
  /// Mở từ một ngày của Plan: lưu xong gán luôn vào ngày ấy (0 = Thứ Hai).
  var scheduleOn: Int?
  /// Đúng ngày đang xem: ngày ấy đã đổi riêng (nghỉ, dời buổi) thì buổi mới cũng vào ngày ấy.
  var date: LocalDate?
  /// Buổi đã lưu đang sửa (22/12); `nil` = dựng buổi mới. Mở thẳng bước xem lại.
  let original: WorkoutTemplate?

  init(flow: WorkoutFlow, scheduleOn: Int? = nil, date: LocalDate? = nil, editing original: WorkoutTemplate? = nil) {
    self.flow = flow
    self.scheduleOn = scheduleOn
    self.date = date
    self.original = original
    if let original {
      _draft = State(initialValue: TemplateDraft(editing: original))
      _step = State(initialValue: 2)
    }
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.weightUnit) private var unit
  @State private var draft = TemplateDraft()
  @State private var step = 1
  @State private var search = ""
  @State private var group: MuscleGroup?
  /// Bộ lọc Yêu thích / Quen thuộc (Kiệt 15/11), cộng dồn với nhóm cơ.
  @State private var scope: ExerciseScope = .all
  @State private var editing: Int?
  @State private var templateId: String?
  @State private var saving = false
  @State private var failure: String?
  /// Form thêm bài, mang theo chữ đang tìm.
  @State private var creating = false
  /// Bài tạo trong lượt dựng này: không bị lọc thiết bị ẩn đi.
  @State private var createdIds: Set<String> = []
  @State private var newExercise = AddForm()
  /// Lưu sẽ trùng một buổi đã có (Kiệt 14/12) — hỏi trước khi lưu.
  @State private var duplicate: PendingDuplicate?
  /// Sheet khai thiết bị của tôi (WRK-04).
  @State private var editingEquipment = false

  var body: some View {
    NavigationStack {
      Group {
        if step == 1 { pickStep } else { reviewStep }
      }
      .navigationTitle(Text(title))
      .ascndPage()
      .alert(
        duplicate.map(duplicateTitle) ?? "",
        isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
        presenting: duplicate
      ) { d in
        switch d.found {
        case .sameExercises:
          Button(String(localized: "wb.dup.saveAnyway")) { Task { await save(name: d.name, kind: d.kind) } }
        case .sameName(_, let free):
          Button(String(localized: "wb.dup.saveAs \(free)")) { Task { await save(name: free, kind: d.kind) } }
          Button(String(localized: "wb.dup.saveAnyway")) { Task { await save(name: d.name, kind: d.kind) } }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      } message: { d in
        switch d.found {
        case .sameExercises: Text("wb.dup.same.message")
        case .sameName: Text("wb.dup.name.message")
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          // Dựng mới: chọn bài → xem lại. Sửa: xem lại trước, chọn bài là trang con của nó.
          if step == (original == nil ? 1 : 2) {
            Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: dirty) { dismiss() } }
          } else {
            Button {
              step = original == nil ? 1 : 2
            } label: {
              Label(String(localized: original == nil ? "wb.step.pick" : "wb.step.review"), systemImage: "chevron.left")
            }
          }
        }
        ToolbarItem(placement: .principal) {
          VStack(spacing: 0) {
            Text(title).font(DS.TextStyle.headline)
            Text(String(localized: step == 1 ? "wb.step.pick" : "wb.step.review"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .accessibilityElement(children: .combine)
        }
      }
      .sheet(isPresented: $editingEquipment) {
        if let library = flow.library {
          EquipmentProfileSheet(book: EquipmentProfileShared.book(for: library.userId)) {
            editingEquipment = false
          }
        }
      }
      .sheet(item: Binding(get: { editing.map(EditTarget.init) }, set: { editing = $0?.index })) { target in
        setSheet(target.index)
      }
      // Thẳng vào form (22/12): trước đi qua Thư viện, nên Huỷ hay Lưu đều rơi vào Thư viện, phải tự lùi rồi tự
      // tìm bài vừa tạo để chọn.
      .sheet(isPresented: $creating) {
        if let library = flow.library {
          AddExerciseSheet(library: library, form: $newExercise, close: { creating = false }, useExisting: pick, created: { e in
            createdIds.insert(e.id)
            pick(e)
          })
        }
      }
    }
    .keepsUnsaved(dirty)
    .loadTask {
      if templateId == nil { templateId = flow.plan?.newTemplateId() }
      if let library = flow.library, !library.loaded { await library.load() }
    }
    // Nút Lưu tắt khi đang lưu và dòng lỗi hiện ở cuối danh sách: VoiceOver
    // phải được nói, không thì focus kẹt trên nút đã tắt (#466).
    .onChange(of: saving) { _, now in
      if now { announceForVoiceOver(String(localized: "wb.saving")) }
    }
    .onChange(of: failure) { _, message in
      if let message { announceForVoiceOver(message) }
    }
  }

  private var title: String { String(localized: original == nil ? "wb.title" : "wb.edit.title") }

  private var dirty: Bool {
    original.map { draft != TemplateDraft(editing: $0) } ?? !draft.items.isEmpty
  }

  /// Buổi hôm nay đang tập dở bằng chính mẫu này: nói trước là hôm nay không đổi.
  private var editingRunningWorkout: Bool {
    guard let original, let s = flow.session, s.phase == .active else { return false }
    return s.plan.templateId == original.id
  }

  private func announceForVoiceOver(_ message: String) {
    AccessibilityNotification.Announcement(message).post()
  }

  // MARK: - Bước 1: chọn bài
  //
  // Vẽ lại 18/10 (chủ dự án: "vẽ lại mục tạo buổi tập và sheet"): ô tìm + chip
  // nhóm cơ ghim trên đầu (`.searchable` của iOS 26 nằm ở đáy, đè nút Tiếp);
  // mỗi bài một hàng có thẻ thiết bị; bài đã chọn mang SỐ THỨ TỰ trong buổi;
  // đáy màn: số bài đã chọn + Tiếp.

  static let rose = DS.Color.metricRose.swiftUI
  @State private var pickMemo = PickMemo()
  private var lang: MuscleGroup.Language { MuscleGroup.Language(locale: .app) }

  private var pickStep: some View {
    let library = flow.library
    // Chưa gõ: yêu thích → hay tập → phổ biến đứng đầu, không nhãn riêng (Kiệt 15/11).
    let favorites = library.map { ExerciseFavoritesShared.book(for: $0.userId) }
    // Kiệt 14/12 ("lag kinh khủng"): lọc + xếp ~900 bài chỉ khi chữ tìm / nhóm / bộ lọc / dữ liệu
    // đổi — không lọc lại mỗi lần chạm chọn bài.
    let performances = flow.insights?.performances ?? []
    let exercises = library?.exercises ?? []
    // WRK-04: profile thiết bị lọc cứng danh sách ứng viên; bài ĐÃ chọn trong
    // draft không bị đụng (bước review vẫn thấy / bỏ được) — chỉ không gợi ý thêm. Bài vừa TẠO luôn hiện
    // (22/12): người dùng tự khai thiết bị của nó, ẩn đi thì tưởng lưu hỏng.
    let equipmentBook = library.map { EquipmentProfileShared.book(for: $0.userId) }
    let key = PickMemo.Key(
      search: search, group: group, scope: scope, exercises: exercises.count,
      firstId: exercises.first?.id, lastId: exercises.last?.id,
      favorites: favorites?.ids ?? [], performances: performances.count,
      equipment: equipmentBook?.profile ?? EquipmentProfile(), created: createdIds)
    let picked = pickMemo.value(for: key) {
      let usage = ExerciseFamiliarity.usage(performances)
      let all = TemplateDraft.visible(
        exercises, group: group, search: search, usage: ExerciseFamiliarity.counts(usage),
        favorites: favorites?.ids ?? [], personal: true)
      let scoped: [LibraryExercise] = switch scope {
      case .all: all
      case .favorites: favorites?.filter(all) ?? []
      case .familiar:
        search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          ? ExerciseFamiliarity.familiar(all, usage: usage) : all.filter { usage[PersonalRecords.exerciseKey($0.name)] != nil }
      }
      guard let equipmentBook else { return (visible: scoped, candidates: scoped) }
      let hidden = Set(equipmentBook.profile.hidden(scoped, now: equipmentBook.now).map(\.id)).subtracting(createdIds)
      var visible = scoped.filter { !hidden.contains($0.id) }
      if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        visible = equipmentBook.profile.preferredFirst(visible)
      }
      return (visible: visible, candidates: scoped)
    }
    let visible = picked.visible
    return ScrollView {
      if let equipmentBook {
        EquipmentHiddenBanner(book: equipmentBook, candidates: picked.candidates, lang: lang)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, DS.Spacing.md)
      }
      LazyVStack(alignment: .leading, spacing: 0) {
        if visible.isEmpty {
          emptyPick(library)
            .padding(DS.Spacing.md)
        } else {
          ForEach(visible) { ex in
            pickRow(ex)
            if ex.id != visible.last?.id {
              Divider().padding(.leading, DS.Spacing.md)
            }
          }
        }
      }
      .dsCard(radius: DS.Radius.lg)
      .padding(.horizontal, DS.Spacing.md)
      if !visible.isEmpty, library != nil {
        createButton(String(localized: "wb.createExercise"))
          .padding(.horizontal, DS.Spacing.md)
          .padding(.top, DS.Spacing.sm)
      }
      Color.clear.frame(height: DS.Spacing.lg)
    }
    .scrollDismissesKeyboard(.interactively)
    .safeAreaInset(edge: .top, spacing: 0) {
      VStack(spacing: DS.Spacing.xs) {
        searchField
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: DS.Spacing.xs) {
            chip(String(localized: "wb.all"), on: group == nil && scope == .all) {
              group = nil
              scope = .all
            }
            if let equipmentBook {
              EquipmentFilterChip(book: equipmentBook) { editingEquipment = true }
            }
            chip(String(localized: "ex.filter.favorites"), icon: "star.fill", on: scope == .favorites) {
              scope = scope == .favorites ? .all : .favorites
            }
            if flow.insights != nil {
              chip(String(localized: "ex.filter.familiar"), icon: "clock.arrow.circlepath", on: scope == .familiar) {
                scope = scope == .familiar ? .all : .familiar
              }
            }
            ForEach(MuscleGroup.allCases, id: \.self) { g in
              chip(Self.muscleName(g), on: group == g) { group = group == g ? nil : g }
            }
          }
          .padding(.horizontal, DS.Spacing.md)
        }
      }
      .padding(.vertical, DS.Spacing.sm)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: DS.Spacing.xs) {
        Text(draft.items.isEmpty ? String(localized: "wb.pickHint") : String(localized: "wb.selected \(draft.items.count)"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .multilineTextAlignment(.center)
        DSButton(String(localized: "wb.next"), style: .primary) { step = 2 }
          .disabled(draft.items.isEmpty)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.top, DS.Spacing.sm)
      .padding(.bottom, DS.Spacing.xs)
      .ascndBottomBar()
    }
    .dsHaptic(.selection, trigger: draft.items.count)
  }

  private var searchField: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Self.rose)
        .accessibilityHidden(true)
      TextField(text: $search, prompt: Text(String(localized: "wb.search"))) {
        Text(String(localized: "wb.search"))
      }
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .submitLabel(.search)
      if !search.isEmpty {
        Button { search = "" } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "community.search.clear")))
      }
    }
    .padding(.leading, 18)
    .padding(.trailing, search.isEmpty ? 18 : 4)
    .frame(minHeight: 52)
    .background(Capsule().fill(.regularMaterial))
    .overlay(Capsule().strokeBorder(Self.rose.opacity(0.55), lineWidth: 1.5))
    .padding(.horizontal, DS.Spacing.md)
  }

  /// Một bài: thẻ A (15/11) — poster 3D khi có, nhóm cơ chính + thiết bị;
  /// đã chọn → vòng tô màu mang số thứ tự trong buổi.
  private func pickRow(_ ex: LibraryExercise) -> some View {
    let order = draft.items.firstIndex { $0.exerciseId == ex.id }.map { $0 + 1 }
    return Button {
      draft.toggle(id: ex.id, name: ex.name)
    } label: {
      ExerciseCard(exercise: ex, lang: lang) {
        ZStack {
          Circle()
            .fill(order != nil ? Self.rose : Color.clear)
          Circle()
            .strokeBorder(order != nil ? Self.rose : DS.Color.controlOutline.swiftUI, lineWidth: 1.5)
          if let order {
            Text(verbatim: "\(order)")
              .font(DS.TextStyle.footnote.weight(.bold).monospacedDigit())
              .foregroundStyle(.white)
          }
        }
        .frame(width: Glyph.badge, height: Glyph.badge)
        .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, DS.Spacing.sm)
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(order != nil ? [.isButton, .isSelected] : .isButton)
  }

  @ViewBuilder private func emptyPick(_ library: ExerciseLibrary?) -> some View {
    let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
    if let library, !library.loaded {
      ProgressView().frame(maxWidth: .infinity, minHeight: 88)
    } else if let library, library.exercises.isEmpty, library.failure != nil {
      // Lỗi đọc ≠ thư viện trống (`LoadFailed`).
      DSErrorView(message: String(localized: "history.loadFailed")) {
        Task { await library.refresh() }
      }
    } else {
      VStack(spacing: DS.Spacing.sm) {
        Text(
          !q.isEmpty
            ? String(localized: "wb.noMatch \(q)")
            : (library?.exercises.isEmpty ?? true) ? String(localized: "wb.libraryEmpty") : String(localized: "wb.noExercises")
        )
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 60)
        // Ngõ cụt thành lối đi: chữ đã tìm là tên của bài mới.
        if library != nil {
          createButton(q.isEmpty ? String(localized: "wb.createExercise") : String(localized: "wb.createNamed \(q)"))
        }
      }
    }
  }

  /// Bài vừa tạo, hay bài có sẵn trong "Có phải bạn muốn…?": chọn vào buổi rồi về builder.
  private func pick(_ e: LibraryExercise) {
    if !draft.contains(e.id) { draft.toggle(id: e.id, name: e.name) }
    search = ""
    newExercise = AddForm()
    creating = false
  }

  private func createButton(_ title: String) -> some View {
    Button {
      let typed = search.trimmingCharacters(in: .whitespacesAndNewlines)
      // Mở lại form đang dở thì giữ nguyên; chữ tìm mới thì bắt đầu bài mới.
      if !typed.isEmpty, typed != newExercise.name { newExercise = AddForm(name: typed) }
      creating = true
    } label: {
      Label(title, systemImage: "plus")
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(Self.rose)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(
          RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            .strokeBorder(Self.rose.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// Chip chọn: đang chọn tô màu Tập luyện, chữ trắng; chưa chọn kính + viền.
  private func chip(_ title: String, icon: String? = nil, on: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Label {
        Text(verbatim: title)
      } icon: {
        if let icon { Image(systemName: icon).imageScale(.small) }
      }
        .labelStyle(ChipLabelStyle())
        .font(DS.TextStyle.footnote.weight(on ? .bold : .medium))
        .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .frame(minHeight: 40)
        .background(Capsule().fill(on ? AnyShapeStyle(Self.rose) : AnyShapeStyle(.regularMaterial)))
        .overlay(Capsule().strokeBorder(on ? Color.clear : DS.Color.border.swiftUI, lineWidth: 1))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  // MARK: - Bước 2: tên, loại, các bài

  private var reviewStep: some View {
    let ranked = draft.ranking { id in flow.library?.exercise(id: id)?.muscleGroup }
    let suggested = suggestedName(ranked)
    let kind = draft.type(ranked: ranked)
    // List (không phải ScrollView) để kéo thả thứ tự bài như Apple Music
    // (19/10): nhấn giữ một thẻ rồi kéo; mọi hàng khác là "hàng trơn".
    return List {
      Group {
        if editingRunningWorkout {
          Label(String(localized: "wb.edit.inProgress"), systemImage: "figure.strengthtraining.traditional")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .padding(.horizontal, DS.Spacing.xs)
        }
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
          TextField(
            String(localized: "wb.name.placeholder"),
            text: Binding(
              get: { draft.nameTouched ? draft.name : suggested },
              set: { draft.nameTouched = true; draft.name = $0 }))
            .autocorrectionDisabled()
            .font(DS.TextStyle.title2)
            .padding(.horizontal, DS.Spacing.md)
            .frame(minHeight: 56)
            .dsCard(radius: DS.Radius.lg)
          if original == nil {
            Text(String(localized: "wb.name.hint"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, DS.Spacing.xs)
          }
        }
        // Tóm tắt nổi bật: bài · set · phút.
        HStack(spacing: DS.Spacing.sm) {
          stat(exerciseCount, systemImage: "dumbbell.fill")
          stat(setCount, systemImage: "square.stack.3d.up.fill")
          stat(String(localized: "wb.minutes \(draft.estimatedMinutes)"), systemImage: "clock.fill")
        }
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
          sectionTitle(String(localized: "wb.type"))
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Spacing.xs) {
              ForEach(TemplateDraft.Kind.allCases, id: \.self) { k in
                chip(Self.kindName(k), on: kind == k) { draft.pickedType = k }
              }
            }
          }
        }
        HStack {
          sectionTitle(String(localized: "wb.added"))
          Spacer()
          if draft.items.count > 1 {
            Text(String(localized: "wb.dragHint"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .padding(.top, DS.Spacing.xs)
      }
      .plainRow()
      ForEach(Array(draft.items.enumerated()), id: \.element.rowId) { i, e in
        exerciseCard(i, e)
          // Kéo thả không dùng được với VoiceOver: hai hành động thay cho nó (22/12).
          .accessibilityActions {
            if i > 0 { Button(String(localized: "wb.moveUp")) { move(i, to: i - 1) } }
            if i < draft.items.count - 1 { Button(String(localized: "wb.moveDown")) { move(i, to: i + 2) } }
          }
          .plainRow(vertical: DS.Spacing.xs)
      }
      .onMove { from, to in
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { draft.move(fromOffsets: from, toOffset: to) }
      }
      Button {
        step = 1
      } label: {
        Label(String(localized: "wb.addMore"), systemImage: "plus")
          .font(DS.TextStyle.body.weight(.semibold))
          .foregroundStyle(Self.rose)
          .frame(maxWidth: .infinity, minHeight: 52)
          .background(
            RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
              .strokeBorder(Self.rose.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .plainRow()
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .dsHaptic(.selection, trigger: draft.items.map(\.exerciseId))
    .scrollDismissesKeyboard(.interactively)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: DS.Spacing.xs) {
        if let failure {
          Text(verbatim: failure)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        DSButton(saving ? String(localized: "wb.saving") : saveLabel, style: .primary) {
          let name = draft.finalName(suggested: suggested)
          if let dup = TemplateDraft.duplicate(name: name, exercises: draft.items, in: others), original == nil || changedIdentity(name) {
            duplicate = PendingDuplicate(kind: kind, name: name, found: dup)
          } else {
            Task { await save(name: name, kind: kind) }
          }
        }
        .disabled(draft.items.isEmpty || saving || flow.plan == nil || (original != nil && !dirty))
        .accessibilityLabel(Text(saveLabel))
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.top, DS.Spacing.sm)
      .padding(.bottom, DS.Spacing.xs)
      .ascndBottomBar()
    }
  }

  private var saveLabel: String { String(localized: original == nil ? "wb.save" : "wb.edit.save") }

  /// Các buổi khác để so trùng: không so với chính nó.
  private var others: [WorkoutTemplate] {
    (flow.today.library?.templates ?? []).filter { $0.id != original?.id }
  }

  /// Sửa số set hay tạ của một buổi vốn đã trùng thì không hỏi lại; chỉ hỏi khi tên hay danh sách bài vừa đổi.
  private func changedIdentity(_ name: String) -> Bool {
    guard let original else { return true }
    return TemplateDraft.nameKey(name) != TemplateDraft.nameKey(original.name)
      || TemplateDraft.exerciseKeys(draft.items) != TemplateDraft.exerciseKeys(original.exercises)
  }

  private func move(_ from: Int, to: Int) {
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      draft.move(fromOffsets: IndexSet(integer: from), toOffset: to)
    }
  }

  private func sectionTitle(_ text: String) -> some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote.weight(.semibold))
      .textCase(.uppercase)
      .tracking(0.5)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .padding(.horizontal, DS.Spacing.xs)
  }

  private func stat(_ text: String, systemImage: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: systemImage)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Self.rose)
        .accessibilityHidden(true)
      Text(verbatim: text)
        .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, minHeight: 40)
    .background(Self.rose.opacity(0.10), in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
  }

  /// Một bài trong buổi: số thứ tự, tên, công thức "2 khởi động + 3 × 10 · 20 kg",
  /// dòng nghỉ · RPE; chạm để sửa.
  private func exerciseCard(_ i: Int, _ e: TemplateExercise) -> some View {
    Button {
      editing = i
    } label: {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: "\(i + 1)")
          .font(DS.TextStyle.footnote.weight(.bold).monospacedDigit())
          .foregroundStyle(Self.rose)
          .frame(width: Glyph.order, height: Glyph.order)
          .background(Self.rose.opacity(0.12), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: displayName(e))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(2)
          Text(verbatim: prescription(e))
            .font(DS.TextStyle.footnote.monospacedDigit())
            .foregroundStyle(DS.Color.foreground.swiftUI.opacity(0.8))
          Text(verbatim: String(localized: "wb.restEffort \(RestTimer.label(seconds: e.restSeconds)) \(e.rpe)"))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Tay nắm như Apple Music: nhấn giữ thẻ rồi kéo để đổi thứ tự.
        Image(systemName: "line.3.horizontal")
          .font(.body.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 28)
          .accessibilityHidden(true)
      }
      .padding(DS.Spacing.md)
      .dsCard(radius: DS.Radius.lg)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// Tên theo ngôn ngữ app khi bài có trong thư viện; không thì tên đã lưu.
  private func displayName(_ e: TemplateExercise) -> String {
    e.exerciseId.flatMap { flow.library?.exercise(id: $0)?.displayName } ?? e.exerciseName
  }

  // MARK: - Sửa một bài

  @ViewBuilder private func setSheet(_ index: Int) -> some View {
    if draft.items.indices.contains(index) {
      let e = draft.items[index]
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: DS.Spacing.md) {
            VStack(alignment: .leading, spacing: 2) {
              Text(String(localized: "wb.exerciseOf \(index + 1) \(draft.items.count)"))
                .font(DS.TextStyle.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.5)
                .foregroundStyle(Self.rose)
              Text(verbatim: displayName(e))
                .font(DS.TextStyle.title2)
            }
            .accessibilityElement(children: .combine)

            VStack(spacing: 0) {
              counter(String(localized: "wb.sets"), value: "\(e.sets)",
                      minus: e.sets > 1, plus: e.sets < 20) { draft.patch(index, sets: e.sets + $0) }
              Divider()
              counter(String(localized: "wb.reps"), value: "\(e.reps)",
                      minus: e.reps > 1, plus: e.reps < 100) { draft.patch(index, reps: e.reps + $0) }
              Divider()
              counter(
                String(localized: "wb.load \(unit.label)"), value: Units.text(unit.display(e.weightKg)),
                hint: e.weightKg > 0 ? nil : String(localized: "wb.bodyweight"), minus: e.weightKg > 0, plus: true
              ) { draft.patch(index, weightKg: TemplateDraft.stepLoad(e.weightKg, unit: unit, up: $0 > 0)) }
              Divider()
              counter(String(localized: "wb.rest"), value: RestTimer.label(seconds: e.restSeconds),
                      minus: e.restSeconds > 0, plus: e.restSeconds < 600) {
                draft.patch(index, restSeconds: min(600, max(0, e.restSeconds + 15 * $0)))
              }
            }
            .padding(.horizontal, DS.Spacing.md)
            .dsCard(radius: DS.Radius.lg)

            // Khởi động: thẻ riêng, ngọn lửa — ghi lại nhưng không tính.
            counter(
              String(localized: "wb.warmupSets"), value: "\(e.warmupSets)",
              hint: String(localized: "wb.warmupSets.hint"), icon: "flame.fill",
              minus: e.warmupSets > 0, plus: e.warmupSets < WorkoutPlanning.maxWarmupSets
            ) { draft.patch(index, warmupSets: e.warmupSets + $0) }
              .padding(.horizontal, DS.Spacing.md)
              .dsCard(radius: DS.Radius.lg)

            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
              Text(String(localized: "wb.effort"))
                .font(DS.TextStyle.headline)
              EffortPicker(values: 5...10, value: e.rpe) { draft.patch(index, rpe: $0) }
              // RPE là khoảng cách tới thất bại, không phải mức đau (18/10).
              Label {
                Text(String(localized: "wb.effort.hint"))
              } icon: {
                Image(systemName: "info.circle")
              }
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Spacing.md)
            .dsCard(radius: DS.Radius.lg)

            Button(role: .destructive) {
              draft.remove(at: index)
              editing = nil
            } label: {
              Label(String(localized: "wb.remove"), systemImage: "trash")
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.destructive.swiftUI)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
          .padding(DS.Spacing.md)
        }
        .ascndPage()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button(String(localized: "wb.done")) { editing = nil }
          }
        }
      }
      .presentationDetents([.large])
    }
  }

  /// Một hàng đếm: nhãn (+ chú thích) bên trái, − số + bên phải.
  private func counter(
    _ label: String, value: String, hint: String? = nil, icon: String? = nil, minus: Bool, plus: Bool,
    step: @escaping (Int) -> Void
  ) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      if let icon {
        Image(systemName: icon)
          .foregroundStyle(Self.rose)
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: label).font(DS.TextStyle.body)
        if let hint {
          Text(verbatim: hint)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      roundButton("minus", label: "\(label) −", value: value, enabled: minus) { step(-1) }
      Text(verbatim: value)
        .font(DS.TextStyle.headline.monospacedDigit())
        .frame(minWidth: 52)
        .multilineTextAlignment(.center)
        .contentTransition(.numericText())
        .accessibilityHidden(true)
      roundButton("plus", label: "\(label) +", value: value, enabled: plus) { step(1) }
    }
    .frame(minHeight: 60)
    .accessibilityElement(children: .contain)
  }

  /// `value`: VoiceOver đọc số mới ngay sau mỗi lần chạm (22/12).
  private func roundButton(_ symbol: String, label: String, value: String, enabled: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(enabled ? Self.rose : DS.Color.mutedForeground.swiftUI.opacity(0.4))
        .frame(width: Glyph.round, height: Glyph.round)
        .background(Self.rose.opacity(enabled ? 0.12 : 0.05), in: Circle())
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
    .accessibilityLabel(Text(verbatim: label))
    .accessibilityValue(Text(verbatim: value))
  }

  // MARK: - Chữ

  private func suggestedName(_ ranked: [MuscleGroup]) -> String {
    switch TemplateDraft.nameShape(itemCount: draft.items.count, ranked: ranked) {
    case .none: ""
    case .title: String(localized: "wb.title")
    case .fullBody: Self.kindName(.fullBody)
    case .one(let g): String(localized: "wb.name.one \(Self.muscleName(g))")
    case .two(let a, let b): String(localized: "wb.name.two \(Self.muscleName(a)) \(Self.muscleName(b))")
    }
  }

  /// `nWbSummary` có số nhiều (`{n:exercise|exercises}`): khoá một / nhiều
  /// riêng, như `history.month.sessions.*` — xcstrings không dùng biến thể.
  private var exerciseCount: String {
    CountText.exercises(draft.items.count)
  }

  private var setCount: String {
    CountText.sets(draft.totalSets)
  }

  private func prescription(_ e: TemplateExercise) -> String {
    var base = "\(e.sets) × \(e.reps)"
    // "🔥2 + 3 × 10": số set khởi động đứng trước, để thấy ngay đã đặt.
    if e.warmupSets > 0 { base = String(localized: "wb.withWarmups \(e.warmupSets) \(base)") }
    guard let load = unit.localizedLoad(e.weightKg) else { return base }
    return "\(base) · \(load)"
  }

  static func muscleName(_ g: MuscleGroup) -> String {
    switch g {
    case .chest: String(localized: "muscle.chest")
    case .back: String(localized: "muscle.back")
    case .shoulders: String(localized: "muscle.shoulders")
    case .biceps: String(localized: "muscle.biceps")
    case .triceps: String(localized: "muscle.triceps")
    case .abs: String(localized: "muscle.abs")
    case .legs: String(localized: "muscle.legs")
    case .glutes: String(localized: "muscle.glutes")
    case .calves: String(localized: "muscle.calves")
    case .cardio: String(localized: "muscle.cardio")
    }
  }

  static func kindName(_ k: TemplateDraft.Kind) -> String {
    switch k {
    case .push: String(localized: "wb.type.push")
    case .pull: String(localized: "wb.type.pull")
    case .legs: String(localized: "wb.type.legs")
    case .upper: String(localized: "wb.type.upper")
    case .lower: String(localized: "wb.type.lower")
    case .fullBody: String(localized: "wb.type.fullBody")
    case .strength: String(localized: "wb.type.strength")
    case .hypertrophy: String(localized: "wb.type.hypertrophy")
    case .cardio: String(localized: "wb.type.cardio")
    case .custom: String(localized: "wb.type.custom")
    }
  }

  // MARK: - Lưu

  struct PendingDuplicate {
    let kind: TemplateDraft.Kind
    let name: String
    let found: TemplateDraft.Duplicate
  }

  private func duplicateTitle(_ d: PendingDuplicate) -> String {
    switch d.found {
    case .sameExercises(let t): String(localized: "wb.dup.same.title \(t.name)")
    case .sameName(let t, _): String(localized: "wb.dup.name.title \(t.name)")
    }
  }

  private func save(name: String, kind: TemplateDraft.Kind) async {
    guard let plan = flow.plan, !saving else { return }
    saving = true
    defer { saving = false }
    failure = nil
    do throws(PlanEditor.Refusal) {
      if let original {
        // Loại không có trong các chip (buổi chép từ cộng đồng) giữ nguyên khi người dùng không chọn loại khác.
        try await plan.update(
          templateId: original.id, name: name, type: draft.pickedType?.rawValue ?? original.type, exercises: draft.items)
        announceForVoiceOver(String(localized: "wb.edit.saved"))
      } else {
        guard let id = templateId else { return }
        try await plan.create(id: id, name: name, type: kind.rawValue, exercises: draft.items, scheduleOn: scheduleOn, date: date)
        announceForVoiceOver(String(localized: "wb.saved"))
      }
      dismiss()
    } catch {
      failure = String(localized: "workout.finishError.generic")
    }
  }
}

private extension View {
  /// Hàng List không nền, không kẻ, lề như trang thường.
  func plainRow(vertical: CGFloat = DS.Spacing.sm) -> some View {
    listRowBackground(Color.clear)
      .listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets(top: vertical, leading: DS.Spacing.md, bottom: vertical, trailing: DS.Spacing.md))
  }
}

/// Cỡ HÌNH vẽ (không phải vùng chạm): mỗi hình nằm trong một hàng / nút ≥44pt
/// (hàng chọn bài 56pt, thẻ bài, nút − / + có `.frame(width: 44, height: 44)`).
private enum Glyph {
  static let badge: CGFloat = 30
  static let order: CGFloat = 32
  static let round: CGFloat = 36
}

private extension TemplateExercise {
  /// Buổi cũ có thể có bài không mang id thư viện: hàng nhận theo tên.
  var rowId: String { exerciseId ?? "n:" + exerciseName }
}

private struct EditTarget: Identifiable {
  let index: Int
  var id: Int { index }
}

/// Remembers the last filtered exercise list of the picker; recomputes only when its inputs change.
///
/// Nhớ danh sách bài đã lọc của bước chọn bài; chỉ tính lại khi đầu vào đổi (Kiệt 14/12: lag).
@MainActor
final class PickMemo {
  struct Key: Equatable {
    let search: String
    let group: MuscleGroup?
    let scope: ExerciseScope
    let exercises: Int
    let firstId: String?
    let lastId: String?
    let favorites: Set<String>
    let performances: Int
    let equipment: EquipmentProfile
    let created: Set<String>
  }

  private var key: Key?
  private var cached: (visible: [LibraryExercise], candidates: [LibraryExercise]) = ([], [])

  func value(
    for key: Key, _ make: () -> (visible: [LibraryExercise], candidates: [LibraryExercise])
  ) -> (visible: [LibraryExercise], candidates: [LibraryExercise]) {
    if key == self.key { return cached }
    cached = make()
    self.key = key
    return cached
  }
}
