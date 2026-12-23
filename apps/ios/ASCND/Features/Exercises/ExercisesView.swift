import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thư viện bài tập (#527 Phase 2) — `app/exercises.tsx` @ fac9ac2, trên
/// `ExerciseLibrary` (bản server ⊕ lệnh thêm / xoá chưa gửi, đi qua outbox).
///
/// RN behavior (giữ nguyên):
/// - gộp theo NHÃN nhóm cơ ("Ngực" cũ và "chest" mới chung một mục), tìm theo
///   tên với độ trễ 250 ms (P2-12);
/// - mở từ một ô nhóm cơ (`group`) thì chỉ hiện nhóm ấy, lọc theo khoá hình
///   cơ chứ không theo chữ;
/// - (22/12) builder mở thẳng `AddExerciseSheet`, không đi qua màn này nữa;
/// - form thêm: tên (bắt buộc), nhóm cơ (12 nhóm, bắt buộc, tự điền khi nhận ra tên), loại động
///   tác (mặc định CHƯA CHỌN, chạm lại để bỏ), dụng cụ (không bắt buộc);
/// - chỉ bài của mình mới có nút xoá, xoá hỏi lại trước;
/// - lỗi đọc ≠ thư viện trống (`LoadFailed`).
///
/// Native behavior: bản trên máy hiện ngay, kể cả offline, nên lỗi làm mới chỉ
/// chiếm màn khi chưa có bài nào để hiện (cùng luật với builder).
///
/// 15/11 (Kiệt): hàng là thẻ A (`ExerciseCard`: poster 3D khi có, nhóm cơ chính +
/// dụng cụ; không còn thẻ loại động tác); đang tìm thì một danh sách phẳng xếp
/// theo `ExerciseSearch.rank` (viết tắt, không dấu, lỗi gõ nhẹ, bài phổ biến
/// trước); chưa tìm thì bài phổ biến đứng đầu mỗi nhóm (không nhãn riêng); form thêm bài có hộp "Có phải
/// bạn muốn…?" (`ExerciseDuplicates`).
struct ExercisesView: View {
  let library: ExerciseLibrary
  /// Chỉ hiện một nhóm (ô nhóm cơ của tab Tập luyện, `muscle-grid.tsx:156`).
  var only: MuscleGroup?
  /// Lịch sử 90 ngày: số buổi đã tập mỗi bài — xếp bài quen thuộc lên trước và
  /// bộ lọc "Quen thuộc" (15/11). `nil` = không có lịch sử (Lab).
  var insights: InsightBook?
  /// Trang của từng bài (22/12): chạm bài chưa có 3D thì mở. `nil` = chỗ gọi không có (Lab).
  var guides: ExerciseGuideBook?

  @Environment(\.locale) private var locale
  /// Bộ lọc riêng của người dùng (Kiệt 15/11), cộng dồn với nhóm cơ.
  @State private var scope: ExerciseScope = .all
  @State private var search = ""
  /// Bài vừa thêm (hay vừa chọn trong tấm thêm bài): luôn hiện, kể cả khi bộ lọc dụng cụ hay nhóm cơ đang mở
  /// ẩn nó đi. Trước 22/12 thêm xong màn báo "không tìm thấy bài".
  @State private var justAdded: String?
  /// Nhóm đang lọc (chip); mở từ ô nhóm cơ thì chọn sẵn nhóm ấy.
  @State private var group: MuscleGroup?
  @State private var debounced = ""
  @State private var adding = false
  @State private var form = AddForm()
  @State private var pendingDelete: LibraryExercise?
  /// Sheet khai thiết bị của tôi (WRK-04).
  @State private var editingEquipment = false
  @State private var deleteFailed = false
  /// Bài đang mở trong trình xem 3D (Kiệt 15/11: chạm thẻ có 3D là xem 3D ngay).
  /// ~~Thẻ chưa có 3D chạm không làm gì — hướng dẫn chữ làm sau.~~ 22/12: mở trang của bài (`page`).
  @State private var demo: DemoTarget?
  @State private var page: LibraryExercise?
  /// Ô tìm đang được chạm (bàn phím lên): ô trống thì hiện gợi ý thay cho danh sách.
  @FocusState private var searchFocused: Bool
  /// Kết quả tìm / danh sách theo nhóm nhớ theo `listKey` (18/12): không tính lại khi chỉ gõ chữ chưa
  /// qua debounce, bật bàn phím, mở 3D hay hỏi xoá.
  @State private var searchMemo = ListMemo<ListKey, (found: [LibraryExercise], fixed: String?)>()
  @State private var flatMemo = ListMemo<ListKey, [LibraryExercise]>()
  @State private var groupedMemo = ListMemo<ListKey, [ExerciseCatalog.Section]>()

  private struct ListKey: Equatable {
    let query: String
    let group: MuscleGroup?
    let scope: ExerciseScope
    let lang: MuscleGroup.Language
    let library: LibrarySignature
    let favorites: Set<String>
    let equipment: EquipmentProfile
    let performances: Int
    let picks: [String: Int]
    let justAdded: String?
  }

  private var listKey: ListKey {
    ListKey(
      query: debounced, group: group, scope: scope, lang: lang, library: LibrarySignature(library.exercises),
      favorites: favorites.ids, equipment: equipmentBook.profile,
      performances: insights?.performances.count ?? 0,
      picks: debounced.isEmpty ? [:] : memory.picks(for: debounced), justAdded: justAdded)
  }

  init(
    library: ExerciseLibrary, only: MuscleGroup? = nil, insights: InsightBook? = nil, guides: ExerciseGuideBook? = nil
  ) {
    self.library = library
    self.only = only
    self.insights = insights
    self.guides = guides
    _group = State(initialValue: only)
  }

  private var lang: MuscleGroup.Language { MuscleGroup.Language(locale: locale) }
  /// Nhóm theo thứ tự ô nhóm cơ (Ngực, Lưng, Chân, Vai…) thay vì ABC của server
  /// ("Bụng" từng đứng đầu); nhóm không nhận ra xuống cuối.
  private var sections: [ExerciseCatalog.Section] {
    let raw = ExerciseCatalog.sections(
      equipmentBook.profile.visible(library.exercises, now: equipmentBook.now),
      query: debounced, muscle: group, lang: lang)
    func rank(_ s: ExerciseCatalog.Section) -> Int {
      s.exercises.first?.muscles.first.flatMap { MuscleGroup.tileOrder.firstIndex(of: $0) } ?? Int.max
    }
    return raw.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
  }
  /// Các nhóm, mỗi nhóm đã xếp Yêu thích → hay tập → phổ biến lên đầu (Kiệt 15/11, không nhãn riêng);
  /// nhớ theo `listKey`.
  private var groupedSections: [ExerciseCatalog.Section] {
    groupedMemo.value(for: listKey) {
      let counts = usageCounts
      let favs = favorites.ids
      return sections.map {
        ExerciseCatalog.Section(
          title: $0.title,
          exercises: ExerciseSearch.personalFirst(
            equipmentBook.profile.preferredFirst($0.exercises), usage: counts, favorites: favs))
      }
    }
  }
  /// Profile thiết bị của tài khoản (WRK-04) — lọc cứng mọi danh sách chọn bài ở màn này.
  private var equipmentBook: EquipmentProfileBook { EquipmentProfileShared.book(for: library.userId) }
  private var inGroupAll: [LibraryExercise] {
    library.exercises.filter { e in group.map { e.muscles.contains($0) } ?? true }
  }
  private var inGroup: [LibraryExercise] {
    equipmentBook.profile.visible(inGroupAll, now: equipmentBook.now)
  }
  /// Đang tìm: một danh sách phẳng xếp theo độ khớp + độ phổ biến
  /// (`ExerciseSearch.rank`, 15/11) — gộp theo nhóm sẽ đẩy bài khớp nhất xuống
  /// dưới một nhóm khác.
  private func rank(_ q: String, usage counts: [String: Int]) -> [LibraryExercise] {
    ExerciseSearch.rank(scoped, query: q, usage: counts, favorites: favorites.ids, picks: memory.picks(for: q))
  }
  /// Kết quả tìm của một lần dựng: xếp hạng MỘT lần (03/12, soát hiệu năng — trước đây `results` được
  /// tính lại 2–3 lần mỗi lần dựng, mỗi lần duyệt ~900 bài). Không ra bài nào thì dùng chữ đã sửa chính
  /// tả ("Có phải bạn muốn…", 29/11) — màn tự tìm theo nó.
  private func searchResults(usage counts: [String: Int]) -> (found: [LibraryExercise], fixed: String?) {
    let direct = rank(debounced, usage: counts)
    guard direct.isEmpty, let fixed = ExerciseSearch.correction(debounced, in: scoped) else { return (direct, nil) }
    return (rank(fixed, usage: counts), fixed)
  }
  private var favorites: ExerciseFavorites { ExerciseFavoritesShared.book(for: library.userId) }
  /// Lịch sử tìm + bài đã chọn sau tìm (29/11) — trên máy, theo tài khoản.
  private var memory: ExerciseSearchMemory { ExerciseSearchMemoryShared.book(for: library.userId) }
  private var usage: [String: ExerciseUsage] { ExerciseFamiliarity.usage(insights?.performances ?? []) }
  private var usageCounts: [String: Int] { ExerciseFamiliarity.counts(usage) }
  /// Bài trong nhóm đang chọn, qua bộ lọc Yêu thích / Quen thuộc.
  /// Trước lọc thiết bị — để banner đếm được bài bị ẩn trong đúng phạm vi đang xem.
  private var scopedAll: [LibraryExercise] {
    switch scope {
    case .all: inGroupAll
    case .favorites: favorites.filter(inGroupAll)
    case .familiar: ExerciseFamiliarity.familiar(inGroupAll, usage: usage)
    }
  }
  private var scoped: [LibraryExercise] {
    let shown = equipmentBook.profile.visible(scopedAll, now: equipmentBook.now)
    guard scope == .all, let justAdded, !shown.contains(where: { $0.id == justAdded }),
      let added = library.exercises.first(where: { $0.id == justAdded })
    else { return shown }
    return shown + [added]
  }
  /// Ứng viên cho banner giải thích: đang tìm thì chỉ bài khớp chữ tìm.
  private var bannerCandidates: [LibraryExercise] {
    let all = scopedAll.filter { $0.id != justAdded }
    return debounced.isEmpty ? all : ExerciseCatalog.filter(all, query: debounced)
  }

  var body: some View {
    // Ô tìm + chip ĐỨNG TRÊN danh sách, không phủ lên nó: bản trước để chúng trong
    // `safeAreaInset` trong suốt, danh sách cuộn lọt xuống dưới và chữ / ảnh 3D đè lên ô tìm
    // (Kiệt 29/11). `.searchable` của iOS 26 nằm ở đáy màn và bị thanh tab của app che
    // (18/10), nên vẫn là ô tự vẽ.
    VStack(spacing: 0) {
      searchField.inColumn()
      groupChips
      EquipmentHiddenBanner(book: equipmentBook, candidates: bannerCandidates, lang: lang)
        .padding(.horizontal, DS.Spacing.md)
        .inColumn()
      content
        // Kéo-để-tải-lại CHỈ gắn vào danh sách (Kiệt 13/12, ảnh chụp): gắn ở cả trang thì môi trường
        // `refresh` lan xuống hàng chip cuộn ngang, vòng xoay hiện TRONG hàng chip, đẩy chip xuống và
        // cắt mất nửa dưới.
        .refreshable { await library.refresh() }
        .frame(maxHeight: .infinity)
        // Mép trên mờ dần 12 pt: hàng cuộn lên tan vào giấy thay vì bị cắt ngang dưới chip.
        .mask {
          VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
            Color.black
          }
          .ignoresSafeArea(edges: .bottom)
        }
    }
      .navigationTitle(Text("ex.title"))
      // Gọn (Kiệt 29/11 "làm mục tìm kiếm cho gọn lại"): tiêu đề nhỏ trên thanh, nhường chỗ cho danh sách.
      .navigationBarTitleDisplayMode(.inline)
      .ascndPage()
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            adding.toggle()
          } label: {
            Label(String(localized: "ex.add"), systemImage: "plus")
          }
        }
      }
      .task(id: search) {
        // Debounce như RN: lọc + gộp ~200 hàng mỗi phím là thừa.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        debounced = search.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      .loadTask {
        if !library.loaded { await library.load() }
      }
      .sheet(isPresented: $editingEquipment) {
        EquipmentProfileSheet(book: equipmentBook) { editingEquipment = false }
      }
      .sheet(isPresented: $adding) {
        AddExerciseSheet(
          library: library, form: $form, close: { adding = false }, useExisting: reveal, created: reveal)
      }
      .alert(
        pendingDelete.map { String(localized: "ex.delete.confirm \($0.name)") } ?? "",
        isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
        presenting: pendingDelete
      ) { e in
        Button(String(localized: "ex.delete"), role: .destructive) {
          Task { await delete(e) }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      }
      .alert(String(localized: "workout.finishError.generic"), isPresented: $deleteFailed) {
        Button(String(localized: "workout.ok")) {}
      }
      .sheet(item: $page) { e in
        if let guides {
          ExerciseGuideView(guides: guides, library: library, exerciseId: e.id, name: e.name, insights: insights)
        }
      }
      .dsHaptic(.button, trigger: page?.id) { _, new in new != nil }
      // Rung nhẹ ngay khi chạm thẻ 3D (chỉ lúc mở, không lúc đóng).
      .dsHaptic(.button, trigger: demo?.name) { _, new in new != nil }
      #if DEBUG
        .fullScreenCover(item: $demo) { t in
          ExerciseDemo3DView(name: t.name)
        }
      #endif
  }

  /// Đóng tấm thêm bài và đưa thẳng tới bài ấy, dù là bài vừa thêm hay bài có sẵn người dùng chọn lại.
  private func reveal(_ e: LibraryExercise) {
    adding = false
    form = AddForm()
    justAdded = e.id
    scope = .all
    search = e.primaryName
  }

  private var scopeHint: String? {
    switch scope {
    case .all: nil
    case .favorites: String(localized: "ex.favorites.empty")
    case .familiar: String(localized: "ex.familiar.empty")
    }
  }

  struct DemoTarget: Identifiable {
    let name: String
    var id: String { name }
  }

  /// Viên tìm như ô lọc món (`FoodListView`): tên vi / en / es, gõ không dấu cũng ra.
  private var searchField: some View {
    HStack(spacing: 10) {
      // 10/12 (Kiệt: "khi hiện lịch sử phải có nút back"): đang ở ô tìm (trang gợi ý / lịch sử
      // hay kết quả) thì kính lúp thành nút quay lại — xoá chữ, cất bàn phím, về thư viện.
      if searchFocused {
        Button {
          search = ""
          searchFocused = false
        } label: {
          Image(systemName: "chevron.left")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 32, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, -8)
        .accessibilityLabel(Text(String(localized: "common.back")))
        .accessibilityIdentifier("ex.search.back")
      } else {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(MascotRoomView.signalColor(.workout))
          .accessibilityHidden(true)
      }
      TextField(text: $search, prompt: Text(String(localized: "ex.search"))) {
        Text(String(localized: "ex.search"))
      }
      .accessibilityLabel(Text(String(localized: "ex.search")))
      .autocorrectionDisabled()
      .textInputAutocapitalization(.never)
      .submitLabel(.search)
      .focused($searchFocused)
      .onSubmit { memory.recordSearch(search) }
      .accessibilityIdentifier("ex.search")
      if !search.isEmpty {
        Button { search = "" } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "community.search.clear")))
      }
    }
    .padding(.leading, 18)
    .padding(.trailing, search.isEmpty ? 18 : 4)
    .frame(minHeight: 44)
    .background(Capsule().fill(.regularMaterial))
    .overlay(Capsule().strokeBorder(MascotRoomView.signalColor(.workout).opacity(0.55), lineWidth: 1.5))
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, DS.Spacing.xs)
    .padding(.bottom, 6)
  }

  /// Lọc theo nhóm cơ — danh sách ~900 bài, cuộn tìm theo mục là quá dài.
  private var groupChips: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DS.Spacing.xs) {
        chip(String(localized: "wb.all"), on: group == nil && scope == .all) {
          group = nil
          scope = .all
        }
        EquipmentFilterChip(book: equipmentBook) { editingEquipment = true }
        chip(String(localized: "ex.filter.favorites"), icon: "star.fill", on: scope == .favorites) {
          scope = scope == .favorites ? .all : .favorites
        }
        if insights != nil {
          chip(String(localized: "ex.filter.familiar"), icon: "clock.arrow.circlepath", on: scope == .familiar) {
            scope = scope == .familiar ? .all : .familiar
          }
        }
        ForEach(MuscleGroup.allCases, id: \.self) { g in
          chip(g.label(lang), on: group == g) { group = group == g ? nil : g }
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.bottom, DS.Spacing.xs)
    }
  }

  /// Chip đang chọn: nền màu Tập luyện, chữ trắng; chưa chọn: nền kính + viền.
  private func chip(
    _ title: String, icon: String? = nil, on: Bool, action: @escaping () -> Void
  ) -> some View {
    let rose = MascotRoomView.signalColor(.workout)
    return Button(action: action) {
      Label {
        Text(verbatim: title)
      } icon: {
        if let icon { Image(systemName: icon).imageScale(.small) }
      }
        .labelStyle(ChipLabelStyle())
        .font(DS.TextStyle.footnote.weight(on ? .bold : .medium))
        .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
        .padding(.horizontal, 14)
        .frame(minHeight: 34)
        .background(Capsule().fill(on ? AnyShapeStyle(rose) : AnyShapeStyle(.regularMaterial)))
        .overlay(Capsule().strokeBorder(on ? Color.clear : DS.Color.border.swiftUI, lineWidth: 1))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
  }

  @ViewBuilder private var content: some View {
    if !library.loaded, library.exercises.isEmpty, library.failure == nil {
      DSLoadingView()
    } else if library.exercises.isEmpty, library.failure != nil {
      // Lỗi đọc ≠ thư viện trống: "không có bài nào" sẽ là một câu về tài khoản.
      DSErrorView(message: String(localized: "history.loadFailed")) {
        Task { await library.refresh() }
      }
    } else if searchFocused, search.isEmpty, scope == .all {
      // Vừa chạm vào ô tìm (như YouTube / Instagram, 29/11): tìm gần đây, bài hay tập, nổi bật.
      suggestions
    } else if scope != .all || !debounced.isEmpty {
      // Yêu thích / Quen thuộc / đang tìm: một danh sách phẳng.
      let key = listKey
      let searched = debounced.isEmpty ? nil : searchMemo.value(for: key) { searchResults(usage: usageCounts) }
      let fixed = searched?.fixed
      let found = searched?.found
        ?? flatMemo.value(for: key) {
          scope == .familiar ? scoped : ExerciseSearch.personalFirst(scoped, usage: usageCounts)
        }
      if found.isEmpty {
        DSEmptyState(
          systemImage: scope == .favorites ? "star" : "dumbbell", title: String(localized: "ex.empty"),
          message: debounced.isEmpty ? scopeHint : nil)
      } else {
        List {
          if let fixed {
            Section {
              Label {
                Text(String(localized: "ex.search.showingFor \(fixed)"))
              } icon: {
                Image(systemName: "wand.and.stars")
              }
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .accessibilityIdentifier("ex.search.corrected")
            }
          }
          ForEach(found) { e in row(e, query: fixed ?? debounced) }
        }
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
      }
    } else if groupedSections.isEmpty {
      DSEmptyState(
        // Đang tìm: "không tìm thấy" là đủ — câu đồng bộ từ web chỉ đúng khi thư viện trống.
        systemImage: "dumbbell", title: String(localized: "ex.empty"),
        message: debounced.isEmpty && group == nil ? String(localized: "ex.empty.hint") : nil)
    } else {
      List {
        ForEach(groupedSections) { section in
          Section {
            ForEach(section.exercises) { e in
              row(e)
            }
          } header: {
            Text(verbatim: section.title)
          }
        }
      }
      // 10/12: các nhóm (thường một hai bài) sát nhau hơn — bớt khoảng trống giữa thẻ.
      .listSectionSpacing(.compact)
    }
  }

  /// Gợi ý khi ô tìm trống và đang được chạm: tìm gần đây (xoá được), bài mình hay tập,
  /// bài nổi bật. Chạm một lần tìm cũ là tìm lại ngay.
  private var suggestions: some View {
    let mine = Array(ExerciseFamiliarity.familiar(inGroup, usage: usage).prefix(5))
    let mineKeys = Set(mine.map { PersonalRecords.exerciseKey($0.name) })
    let popular = ExerciseSearch.popular(inGroup, limit: 8, usage: usageCounts)
      .filter { !mineKeys.contains(PersonalRecords.exerciseKey($0.name)) }
      .prefix(6)
    return List {
      if !memory.recent.isEmpty {
        Section {
          ForEach(memory.recent, id: \.self) { q in
            suggestionLine(q, icon: "clock.arrow.circlepath")
            .swipeActions {
              Button(role: .destructive) {
                memory.removeRecent(q)
              } label: {
                Label(String(localized: "ex.delete"), systemImage: "trash")
              }
              .tint(DS.Color.destructive.swiftUI)  // iOS 26: không đặt thì nút vuốt theo màu nhấn chung (xám)
            }
          }
        } header: {
          HStack {
            Text(String(localized: "ex.search.recent"))
            Spacer()
            Button(String(localized: "ex.search.clearHistory")) { memory.clear() }
              .font(DS.TextStyle.footnote)
              .textCase(nil)
          }
        }
      }
      if !mine.isEmpty {
        Section {
          ForEach(mine) { e in suggestionLine(e.displayName, icon: "figure.strengthtraining.traditional") }
        } header: {
          Text(String(localized: "ex.search.yours"))
        }
      }
      if !popular.isEmpty {
        Section {
          ForEach(Array(popular)) { e in suggestionLine(e.displayName, icon: "chart.line.uptrend.xyaxis") }
        } header: {
          Text(String(localized: "ex.search.trending"))
        }
      }
    }
    .environment(\.defaultMinListRowHeight, 40)
    .scrollDismissesKeyboard(.interactively)
  }

  /// Một dòng gợi ý gọn (như gợi ý tìm của YouTube): biểu tượng nhỏ + chữ; chạm là tìm chữ ấy.
  private func suggestionLine(_ text: String, icon: String) -> some View {
    Button {
      search = text
      debounced = text
      memory.recordSearch(text)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: icon)
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 20)
        Text(verbatim: text)
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: "arrow.up.left")
          .font(.caption.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.7))
      }
      .frame(minHeight: 40)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  /// Thẻ A (Kiệt duyệt 15/11): poster 3D khi có, nhóm cơ chính + dụng cụ.
  /// `query`: chữ đang tìm — chạm thẻ thì ghi "tìm chữ này, chọn bài này" để lần sau bài lên đầu.
  private func row(_ e: LibraryExercise, query: String? = nil) -> some View {
    let own = e.userId?.lowercased() == library.userId.lowercased()
    let has3D = ExercisePoster.image(for: e.name) != nil
    // 10/12 (Kiệt: "các bài 3D có thể bấm vào xem được"): thẻ là NÚT, lún nhẹ + rung ngay khi chạm.
    // 22/12: mọi thẻ đều mở được, bài chưa có 3D thì mở trang của bài.
    let open: (() -> Void)? =
      has3D || guides != nil
      ? {
        if let query, !query.isEmpty { memory.recordPick(query: query, exerciseName: e.name) }
        if has3D { demo = DemoTarget(name: e.name) } else { page = e }
      } : nil
    return ExerciseCard(exercise: e, lang: lang, onTap: open) {
      FavoriteStarButton(exercise: e, favorites: favorites)
      // Chỉ bài của mình mới xoá được (bài mẫu là của chung).
      if own {
        Button {
          pendingDelete = e
        } label: {
          Image(systemName: "trash")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(String(localized: "ex.delete.a11y \(e.name)")))
      }
    }
  }

  private func delete(_ e: LibraryExercise) async {
    do throws(ExerciseLibrary.Refusal) {
      try await library.delete(id: e.id)
    } catch {
      deleteFailed = true
    }
  }
}

/// Nội dung form thêm bài; giữ ở màn mẹ để đóng sheet rồi mở lại không mất chữ.
struct AddForm: Equatable {
  var name = ""
  /// `nil` = chưa ai chọn. Trước 22/12 Ngực được chọn sẵn, nên bài nào app không nhận ra cũng thành bài ngực và
  /// tô sai bản đồ cơ.
  var group: ExerciseCatalog.PickGroup?
  var kind: ExerciseKind?
  var equipment = ""
  /// Một id cho cả lần thêm: bấm Thêm lại không thành hai bài.
  var id: String?
}

/// Form thêm bài — một sheet, không chen vào trang (`FormSheet`): mở form
/// không đẩy thư viện đang xem xuống.
struct AddExerciseSheet: View {
  let library: ExerciseLibrary
  @Binding var form: AddForm
  let close: () -> Void
  /// "Dùng bài này" trong hộp chống trùng.
  var useExisting: (LibraryExercise) -> Void = { _ in }
  /// Bài vừa thêm xong (builder chọn luôn vào buổi).
  var created: (LibraryExercise) -> Void = { _ in }

  @State private var saving = false
  @State private var failure: String?
  @State private var duplicates: [ExerciseDuplicates.Match] = []
  @FocusState private var nameFocused: Bool
  @FocusState private var gearFocused: Bool
  /// Đang tự gõ dụng cụ ("Khác…").
  @State private var customGear = false
  /// Nhận diện bài từ tên (Kiệt 10/12): chỉ tự điền ô người dùng CHƯA tự chọn.
  @State private var detected: ExerciseGuess.Result?
  @State private var groupTouched = false
  /// Bấm Thêm mà chưa có nhóm cơ: nhắc ngay dưới hàng chip.
  @State private var needsGroup = false
  @State private var kindTouched = false
  @State private var gearTouched = false
  @Environment(\.locale) private var locale
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var canSave: Bool { !form.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !saving }

  /// Bài có sẵn CHẮC CHẮN cùng tên (chỉ khác hoa / thường, dấu, dấu cách, tiếng vi / en / es).
  private var existing: LibraryExercise? { duplicates.first(where: \.identical)?.exercise }

  private var primaryTitle: String {
    if let existing { return String(localized: "ex.dup.use \(existing.primaryName)") }
    return saving ? String(localized: "wb.saving") : String(localized: "ex.add.button")
  }

  /// 10/12 (Kiệt: "phần này UI chưa đạt"): bỏ `Form` xám (chip xám trong thẻ trắng, hàng chip cuộn ngang bị
  /// cắt "Chân trước", bốn dòng chú thích) → các khối gọn trên giấy: nhãn nhỏ, chip XUỐNG DÒNG thấy hết,
  /// chip đang chọn tô màu Tập luyện; dụng cụ là chip chọn nhanh (năm khoá `Equipment`) + "Khác…" tự gõ.
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
          block("ex.name") {
            TextField(text: $form.name) { Text("ex.name.placeholder") }
              .focused($nameFocused)
              // Tên bài thường là tiếng Anh: bàn phím tiếng Việt tự sửa "Squat" thành
              // "Sửa" khi rời ô (thấy trên simulator 15/11).
              .autocorrectionDisabled()
              .submitLabel(.done)
              .onSubmit { Task { await save() } }
              .font(DS.TextStyle.body.weight(.semibold))
              .padding(.horizontal, 20)
              .frame(minHeight: 52)
              .background(field)
            if let detected, !detected.isEmpty {
              detectedLine(detected)
                .transition(.opacity)
            }
          }

          if !duplicates.isEmpty {
            duplicateBox
          }

          block("ex.group", hint: needsGroup ? "ex.group.needed" : "ex.group.hint", warn: needsGroup) {
            chips(ExerciseCatalog.PickGroup.allCases, selected: { form.group == $0 }, title: Self.groupName) {
              form.group = $0
              groupTouched = true
              needsGroup = false
            }
          }

          block("ex.kind", hint: "ex.kind.hint") {
            // Chạm lại loại đang chọn là bỏ chọn: "chưa ai nói" vẫn quay về được.
            chips(ExerciseKind.allCases, selected: { form.kind == $0 }, title: Self.kindName) { k in
              form.kind = form.kind == k ? nil : k
              kindTouched = true
            }
          }

          block("ex.gear") {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
              chips(gearChoices, selected: { gearChoice == $0 }, title: gearTitle) { pickGear($0) }
              if customGear {
                TextField(text: $form.equipment) { Text(String(localized: "ex.gear.otherPlaceholder")) }
                  .autocorrectionDisabled()
                  .focused($gearFocused)
                  .submitLabel(.done)
                  .onSubmit { Task { await save() } }
                  .padding(.horizontal, 20)
                  .frame(minHeight: 48)
                  .background(field)
              }
            }
          }

          if let failure {
            Text(verbatim: failure)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
          }
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.xl)
      }
      .scrollDismissesKeyboard(.interactively)
      .navigationTitle(Text("ex.add.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { close() }
        }
      }
      .safeAreaInset(edge: .bottom) {
        DSButton(primaryTitle, style: .primary) {
          // Đã có bài này (Kiệt 10/12): dùng bài có sẵn, không lưu bài thứ hai.
          if let existing { useExisting(existing); return }
          // Chưa có tên: chạm là đưa con trỏ về ô Tên (thay cho nút bị khoá không phản hồi).
          if canSave { Task { await save() } } else if !saving { nameFocused = true }
        }
        // Chưa có tên: nút mực mờ (vẫn đọc được chữ) thay cho nút xám chữ trắng gần như vô hình.
        .opacity(canSave ? 1 : 0.35)
        .accessibilityLabel(Text(primaryTitle))
        .padding(.horizontal, DS.Spacing.md)
        .padding(.top, DS.Spacing.sm)
        .padding(.bottom, DS.Spacing.xs)
      }
      .onAppear {
        nameFocused = true
        customGear = !form.equipment.isEmpty && Equipment.canonical(form.equipment) == nil
      }
      // Dừng gõ 0,3 giây rồi so với thư viện (mock 3, Kiệt duyệt 15/11).
      .task(id: DupKey(name: form.name, group: form.group, gear: form.equipment)) {
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        // Chạy nền: ~900 bài × tên vi / en / es.
        let (name, group, gear, list) = (form.name, form.group?.stored ?? "", form.equipment, library.exercises)
        let found = await Task.detached(priority: .userInitiated) {
          ExerciseDuplicates.candidates(name: name, muscleGroup: group, equipment: gear, in: list)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { duplicates = found }
      }
      // Dừng gõ 0,25 giây rồi đoán nhóm cơ / loại / dụng cụ từ tên (luật trên máy, không AI).
      .task(id: form.name) {
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        applyGuess(ExerciseGuess.guess(form.name))
      }
      .onChange(of: failure) { _, message in
        if let message { AccessibilityNotification.Announcement(message).post() }
      }
    }
    .presentationDetents([.large])
  }

  private struct DupKey: Hashable {
    let name: String
    let group: ExerciseCatalog.PickGroup?
    let gear: String
  }

  /// "Có phải bạn muốn bài này?" — tối đa 3 bài có sẵn gần giống, thẻ A; chạm
  /// một thẻ hay nút chính là dùng bài có sẵn, "Vẫn tạo bài mới" thì tạo.
  private var duplicateBox: some View {
    let rose = MascotRoomView.signalColor(.workout)
    let lang = MuscleGroup.Language(locale: locale)
    let same = existing
    // Trùng chắc chắn: chỉ hiện bài đó, nút chính ở đáy đã là "Dùng …", không có "Vẫn tạo bài mới".
    let shown = same.map { s in duplicates.filter { $0.exercise.id == s.id } } ?? duplicates
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text(same == nil ? "ex.dup.title" : "ex.dup.same")
        .font(DS.TextStyle.headline)
        .accessibilityAddTraits(.isHeader)
      ForEach(shown, id: \.exercise.id) { m in
        Button {
          useExisting(m.exercise)
        } label: {
          ExerciseCard(exercise: m.exercise, lang: lang)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      if same == nil, let first = duplicates.first {
        Button {
          useExisting(first.exercise)
        } label: {
          Text(String(localized: "ex.dup.use \(first.exercise.primaryName)"))
            .font(DS.TextStyle.footnote.weight(.bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, DS.Spacing.md)
            .frame(minHeight: 44)
            .background(Capsule().fill(rose))
        }
        .buttonStyle(.plain)
        Button {
          Task { await save() }
        } label: {
          Text("ex.dup.createAnyway")
            .font(DS.TextStyle.footnote.weight(.bold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .padding(.horizontal, DS.Spacing.md)
            .frame(minHeight: 44)
            .background(Capsule().strokeBorder(DS.Color.border.swiftUI, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
      }
      Text(same == nil ? "ex.dup.why" : "ex.dup.sameWhy")
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(DS.Spacing.md)
    .background(
      RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DS.Color.card.swiftUI))
    .overlay(
      RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(rose.opacity(0.45), lineWidth: 1.5))
  }

  /// Một khối của form: nhãn nhỏ, nội dung, một dòng gợi ý (nếu có).
  private func block<Content: View>(
    _ title: LocalizedStringKey, hint: LocalizedStringKey? = nil, warn: Bool = false, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      Text(title)
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityAddTraits(.isHeader)
      content()
      if let hint {
        Text(hint)
          .font(DS.TextStyle.caption)
          .foregroundStyle(warn ? DS.Color.destructive.swiftUI : DS.Color.mutedForeground.swiftUI.opacity(0.85))
      }
    }
  }

  /// Nền ô nhập: viên thuốc trắng ngà, viền mảnh (Kiệt 10/12: "bo tròn lại cho đẹp"), cùng dáng chip.
  private var field: some View {
    Capsule()
      .fill(DS.Color.card.swiftUI)
      .overlay(Capsule().strokeBorder(DS.Color.border.swiftUI, lineWidth: 1))
  }

  // MARK: Nhận diện bài tập

  /// Điền những ô người dùng chưa tự chọn. Không nhận ra gì thì giữ nguyên form.
  private func applyGuess(_ g: ExerciseGuess.Result) {
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
      detected = g.isEmpty ? nil : g
      guard !g.isEmpty else { return }
      if !groupTouched, let group = g.group {
        form.group = group
        needsGroup = false
      }
      if !kindTouched { form.kind = g.kind }
      if !gearTouched, !customGear { form.equipment = g.equipment?.rawValue ?? "" }
    }
  }

  /// "✨ Đã nhận diện: Ngực · Nhiều khớp · Tạ đơn".
  private func detectedLine(_ g: ExerciseGuess.Result) -> some View {
    let lang = MuscleGroup.Language(locale: locale)
    // "Không tạ" vừa là loại vừa là dụng cụ: chỉ ghi một lần.
    var parts: [String] = []
    for p in [g.group.map(Self.groupName), g.kind.map(Self.kindName), g.equipment?.label(lang)] {
      if let p, !parts.contains(p) { parts.append(p) }
    }
    return Label {
      Text(String(localized: "ex.guess.detected \(parts.joined(separator: " · "))"))
    } icon: {
      Image(systemName: "sparkles")
    }
    .font(DS.TextStyle.caption.weight(.semibold))
    .foregroundStyle(MascotRoomView.signalColor(.workout))
    .padding(.leading, 6)
    .accessibilityElement(children: .combine)
  }

  /// Chip xuống dòng (`FlowRows`): thấy hết lựa chọn, không cuộn ngang. Chọn: nền màu Tập luyện, chữ trắng.
  private func chips<T: Hashable>(
    _ all: [T], selected: @escaping (T) -> Bool, title: @escaping (T) -> String, pick: @escaping (T) -> Void
  ) -> some View {
    let rose = MascotRoomView.signalColor(.workout)
    return FlowRows(spacing: 8, centered: false) {
      ForEach(all, id: \.self) { item in
        let on = selected(item)
        Button {
          pick(item)
        } label: {
          Text(verbatim: title(item))
            .font(.subheadline.weight(on ? .semibold : .regular))
            .foregroundStyle(on ? Color.white : DS.Color.foreground.swiftUI)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(on ? AnyShapeStyle(rose) : AnyShapeStyle(DS.Color.card.swiftUI)))
            .overlay(Capsule().strokeBorder(on ? Color.clear : DS.Color.border.swiftUI, lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
      }
    }
    .dsHaptic(.selection, trigger: form)
  }

  // MARK: Dụng cụ — chip chọn nhanh

  /// `nil` = "Khác…" (tự gõ).
  private var gearChoices: [Equipment?] { Equipment.allCases.map { $0 } + [nil] }
  private var gearChoice: Equipment?? {
    if customGear { return .some(nil) }
    return Equipment.canonical(form.equipment).map { .some($0) }
  }
  private func gearTitle(_ e: Equipment?) -> String {
    e?.label(MuscleGroup.Language(locale: locale)) ?? String(localized: "ex.gear.other")
  }
  /// Chạm lại chip đang chọn là bỏ chọn (dụng cụ không bắt buộc).
  private func pickGear(_ e: Equipment?) {
    gearTouched = true
    if let e {
      customGear = false
      form.equipment = Equipment.canonical(form.equipment) == e ? "" : e.rawValue
    } else {
      customGear.toggle()
      form.equipment = ""
      gearFocused = customGear
    }
  }

  private func save() async {
    guard canSave else { return }
    // Lưu trước khi lượt đoán 0,25 giây xong: đoán ngay ở đây, không bắt chọn thứ app đã biết.
    if form.group == nil { applyGuess(ExerciseGuess.guess(form.name)) }
    guard form.group != nil else {
      needsGroup = true
      nameFocused = false
      AccessibilityNotification.Announcement(String(localized: "ex.group.needed")).post()
      return
    }
    // Bấm Lưu (hay Return) trước khi lượt tra 0,3 giây xong: tra lại ngay, trùng chắc chắn thì dùng bài có sẵn.
    let (name, group, gear, list) = (form.name, form.group?.stored ?? "", form.equipment, library.exercises)
    let same = await Task.detached(priority: .userInitiated) {
      ExerciseDuplicates.candidates(name: name, muscleGroup: group, equipment: gear, in: list, limit: 1)
    }.value.first(where: \.identical)
    if let same {
      useExisting(same.exercise)
      return
    }
    let id = form.id ?? library.newExerciseId()
    form.id = id
    saving = true
    defer { saving = false }
    failure = nil
    do throws(ExerciseLibrary.Refusal) {
      let made = try await library.create(
        id: id, name: form.name, muscleGroup: group, equipment: form.equipment, kind: form.kind)
      form = AddForm()
      created(made)
      close()
    } catch {
      failure = String(localized: "workout.finishError.generic")
    }
  }

  static func groupName(_ g: ExerciseCatalog.PickGroup) -> String {
    switch g {
    case .chest: String(localized: "muscle.chest")
    case .back: String(localized: "muscle.back")
    case .shoulders: String(localized: "muscle.shoulders")
    case .biceps: String(localized: "muscle.biceps")
    case .triceps: String(localized: "muscle.triceps")
    case .quads: String(localized: "muscle.quads")
    case .hamstrings: String(localized: "muscle.hamstrings")
    case .glutes: String(localized: "muscle.glutes")
    case .calves: String(localized: "muscle.calves")
    case .abs: String(localized: "muscle.abs")
    case .fullBody: String(localized: "muscle.fullBody")
    case .cardio: String(localized: "muscle.cardio")
    }
  }

  static func kindName(_ k: ExerciseKind) -> String {
    switch k {
    case .compound: String(localized: "ex.kind.compound")
    case .isolation: String(localized: "ex.kind.isolation")
    case .bodyweight: String(localized: "ex.kind.bodyweight")
    case .timed: String(localized: "ex.kind.timed")
    }
  }
}
