import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn ghi bữa ăn (#527 Phase 3 · 3.2) — `app/log-meal.tsx` trên `MealLogger`.
///
/// Như RN:
/// - hàng chọn bữa (sáu loại); vào từ thẻ bữa của nhật ký thì đúng bữa ấy, còn
///   lại "Bữa trưa"; ghi cho ngày đang xem ở nhật ký;
/// - ô tìm món (từ 2 ký tự, trễ 250 ms, 8 kết quả); "Thêm nhanh" = món ghi gần
///   đây; khung "Tự nhập món ăn" với tên + kcal / đạm / tinh bột / béo — ô ngoài
///   dải tô đỏ và khoá nút;
/// - danh sách món với khẩu phần 0,5–20 và nút bỏ; "Tổng dinh dưỡng";
/// - Lưu: luôn vào hàng đợi trên máy (gửi ngay khi có mạng), rồi đóng màn —
///   có mạng nói "Đã lưu bữa ăn!", mất mạng nói "Đã lưu — sẽ đồng bộ khi có mạng".
///
/// - "Ăn lại bữa này" (chỉ khi chưa có món): sáu bữa gần nhất khác nhau, chạm
///   là điền loại bữa + món + khẩu phần — xem lại rồi lưu;
/// - "Thêm nhanh" = món yêu thích (có sao) rồi món gần đây, tối đa 14;
/// - chạm vào một món đã thêm để sửa kcal / đạm / tinh bột / béo của MỘT khẩu
///   phần (cùng dải với món tự nhập).
///
/// Khác RN: chưa đánh / bỏ sao một món ở màn này. Mã vạch: nút cạnh ô tìm mở
/// `ScanBarcodeView`, món tìm được vào bữa (`consumePendingScan` của RN, không
/// cần kênh trung gian vì là cùng màn). AI (13/10): nút camera cạnh ô tìm mở
/// `ScanFoodView` (món xem lại rồi vào bữa); "Chưa biết ăn gì?" (`MealSuggestCard`)
/// gợi ý ba món cho bữa đang chọn, thêm thẳng vào bữa.
struct LogMealView: View {
  let userId: String
  var date: LocalDate?
  var mealType: String?
  /// Cách mở (`MealLogActions` của RN): ô tìm đã có con trỏ, hay mở sẵn phần
  /// "Món tự nhập".
  var start: Start = .plain
  /// Món có sẵn khi mở (14/10: "Thêm vào bữa" từ bài công thức Cộng đồng).
  var prefill: [MealLog.Food] = []
  /// Lưu `prefill` ngay khi mở (Kiệt 11/12: chụp món xong bấm "Thêm vào bữa" là lưu luôn) — màn chỉ
  /// hiện "Đã lưu" (đổi bữa được) rồi tự đóng.
  var saveAtOnce = false
  /// Chữ có sẵn trong ô tìm (18/10, "Kể cho Koa": món người dùng kể mà app chưa
  /// khớp chắc — tìm sẵn để người dùng chỉ việc chọn).
  var initialQuery = ""
  var onDone: () -> Void = {}

  enum Start: Hashable { case plain, search, manual, scan, photo }

  @FocusState private var searchFocused: Bool

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var logger: MealLogger?
  /// Đã lưu: hiện "Đã lưu vào Bữa phụ" + chọn bữa khác (không bắt buộc), tự đóng.
  @State private var savedText: String?

  /// Có món người dùng tự chọn mà chưa lưu (món điền sẵn thì không hỏi).
  private var dirty: Bool { savedText == nil && (logger?.items.count ?? 0) > prefill.count }
  @State private var autoClose: Task<Void, Never>?
  /// Tấm "đã lưu" đã hiện (cho chuyển động vào) và thanh đếm của nút OK.
  @State private var panelIn = false
  @State private var countdown: CGFloat = 1
  /// Bữa người dùng vừa chạm — CHƯA chốt; chỉ chốt khi bấm OK (Kiệt 22/10).
  @State private var picked: String?
  /// Đổi loại bữa không ghi được xuống máy: tấm ở lại và nói ra, thay vì đóng như đã xong (22/12).
  @State private var retypeFailed = false
  /// Tấm tự đóng sau chừng này nếu không chạm gì (Kiệt 22/10: chờ lâu hơn).
  static var autoCloseAfter: Double {
    #if DEBUG
      // Chế độ UI test: Maestro mất 6–8 s mỗi chạm khi thanh đếm ngược chạy (chờ giao
      // diện đứng yên) — 8 s thì màn tự đóng trước khi flow kịp chọn bữa (CI lượt 6).
      if UITestMode.isOn { return 60 }
    #endif
    return 8
  }
  @State private var query = ""
  @State private var customOpen = false
  @FocusState private var customNameFocused: Bool
  @State private var cName = ""
  @State private var cKcal = ""
  @State private var cProtein = ""
  @State private var cCarbs = ""
  @State private var cFat = ""
  /// Tinh bột / béo là phụ (V1: chỉ theo kcal + đạm) — ẩn tới khi người dùng mở.
  @State private var cMore = false
  /// "Lưu vào Thực phẩm của tôi" (Kiệt 14/12): món tự nhập vào luôn thư viện riêng.
  @State private var cSaveToMine = false
  @State private var cSaving = false
  @State private var cSaveError: String?
  /// "Thêm nhanh" gập còn `quickAddCollapsed` món (Kiệt 14/12: "nên thu gọn vài thẻ có thể bung ra đc").
  @State private var quickExpanded = false
  /// Chiều cao vùng cuộn của màn và đỉnh khối "Thêm nhanh" trong nội dung — để danh sách đã bung
  /// cao vừa đủ cho thẻ + nút AI lấp đúng màn, phần còn lại cuộn bên trong thẻ (Kiệt 14/12).
  @State private var viewportHeight: CGFloat = 0
  @State private var quickTop: CGFloat = 0
  private static let quickAddCollapsed = 4
  /// Ước lượng macro bằng AI trong "Tự nhập món" (Kiệt 14/12): đang chạy / lời dưới nút.
  @State private var cEstimating = false
  @State private var cEstimateNote: CustomEstimateNote?
  @State private var cEstimateWork: Task<Void, Never>?
  @State private var cEstimateOperation = RetryOperation<[String: JSONValue]>()

  @State private var error: String?
  @State private var editingId: String?
  @State private var draft = Draft()
  /// Món lúc mở khung sửa: số gõ vào áp NGAY lên khay (22/12). Trước đây chỉ áp khi bấm "Xong", nên
  /// sửa kcal rồi bấm thẳng "Lưu bữa" thì số sửa mất mà không báo.
  @State private var editBase: MealLog.Item?
  /// Máy quét mã vạch (`/scan-barcode`): mở từ nút cạnh ô tìm, hoặc ngay khi
  /// màn mở bằng `.scan` (nút mã vạch của tab — RN `nav.replace('/log-meal')`).
  @State private var scanning = false
  /// Toast Hoàn tác sau khi quét mã vạch vào khay (NUT-02): khớp sạch vẫn
  /// một chạm, nhưng luôn quay lại được trong vài giây.
  @State private var barcodeUndo: BarcodeUndo?
  @State private var barcodeUndoTask: Task<Void, Never>?

  struct BarcodeUndo: Equatable {
    let name: String
    let outcome: MealLogger.AddOutcome
  }
  /// Chụp ảnh món (AI): nút camera cạnh ô tìm, hoặc mở bằng `.photo`.
  @State private var photographing = false
  /// "Lưu thành bữa" (10/12): hộp đặt tên đang mở, tên đang gõ, tên đã lưu, đang ghi.
  @State private var comboNaming = false
  @State private var comboName = ""
  @State private var comboSaved: String?
  @State private var comboBusy = false

  /// Bốn ô của khung sửa một món (`draft` của RN).
  struct Draft: Equatable {
    var kcal = ""
    var protein = ""
    var carbs = ""
    var fat = ""
  }

  /// "Ghi bù · Chủ Nhật, 29/11" khi ghi cho một ngày đã qua; `nil` là hôm nay.
  private var pastDay: String? {
    let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
    guard let date, date < today else { return nil }
    let day = date.calendarDate.formatted(Date.FormatStyle().weekday(.wide).day().month(.defaultDigits).locale(.app))
    return String(localized: "diary.history.backfill") + " · " + day
  }

  var body: some View {
    NavigationStack {
      Group {
        if let logger {
          content(logger)
        } else {
          DSLoadingView()
        }
      }
      .ascndPage()
      .navigationTitle(String(localized: "logMeal.title"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        // đã lưu rồi thì không còn gì để huỷ: nút "Huỷ" ở đó khiến người dùng tưởng bỏ được bữa vừa ghi (23/12)
        if savedText == nil {
          ToolbarItem(placement: .cancellationAction) {
            Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: dirty) { dismiss() } }
          }
        }
        // Ghi bù (Kiệt 20/12): ngày đã qua thì tiêu đề nói rõ đang ghi cho ngày nào.
        if let past = pastDay {
          ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
              Text(String(localized: "logMeal.title")).font(DS.TextStyle.headline)
              Text(verbatim: past)
                .font(DS.TextStyle.caption)
                .foregroundStyle(MascotRoomView.signalColor(.meal))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
          }
        }
      }
    }
    .loadTask {
      guard logger == nil else { return }
      // Cách mở của `MealLogActions`: "Tìm món" đặt con trỏ vào ô tìm,
      // "Nhập tay" mở sẵn phần món tự nhập.
      switch start {
      case .manual: customOpen = true
      case .scan: scanning = true
      case .photo: photographing = true
      case .search, .plain: break
      }
      let l = services.makeMealLogger(userId: userId, date: date, mealType: mealType)
      logger = l
      l?.restoreHidden(Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? []))
      for f in prefill { l?.add(f) }
      if saveAtOnce, !prefill.isEmpty, let l { await save(l) }
      if !initialQuery.isEmpty { query = initialQuery }
      // Con trỏ chỉ vào được ô tìm khi ô đã có trên màn — tức là sau khi có
      // sổ (trước đó màn là vòng chờ, đặt tiêu điểm lúc ấy không làm gì).
      if start == .search {
        try? await Task.sleep(for: .milliseconds(350))
        searchFocused = true
      }
      await l?.loadRecents()
    }
    .task(id: query) {
      // `debounced`: tìm sau 250 ms đứng yên.
      try? await Task.sleep(for: .milliseconds(250))
      guard !Task.isCancelled else { return }
      await logger?.search(query)
    }
    .onDisappear {
      autoClose?.cancel()
      barcodeUndoTask?.cancel()
      logger?.close()
    }
    .keepsUnsaved(dirty)
    .fullScreenCover(isPresented: $scanning) {
      ScanBarcodeView { food in
        guard let logger else { return }
        let outcome = logger.addReversible(food.mealFood(id: UUID().uuidString.lowercased()))
        guard outcome != .refused else { return }
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          barcodeUndo = BarcodeUndo(name: food.foodName, outcome: outcome)
        }
        // VoiceOver: đọc to món vừa thêm + còn Hoàn tác, và giữ toast
        // lâu hơn để kịp vuốt tới nút.
        AccessibilityNotification.Announcement(
          String(localized: "scan.added \(food.foodName)") + ". " + String(localized: "scan.undo")
        ).post()
        barcodeUndoTask?.cancel()
        barcodeUndoTask = Task {
          try? await Task.sleep(for: .seconds(voiceOver ? 12 : 6))
          guard !Task.isCancelled else { return }
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
            barcodeUndo = nil
          }
        }
      }
    }
    .sheet(isPresented: $customOpen) {
      if let logger { customSheet(logger) }
    }
    .fullScreenCover(isPresented: $photographing) {
      ScanFoodView { foods in
        for f in foods { logger?.add(f) }
        // Chụp xong "Thêm vào bữa" là lưu luôn (Kiệt 11/12), cùng các món đã có trong khay.
        if let logger, !foods.isEmpty { Task { await save(logger) } }
      }
    }
    .alert(error ?? "", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button(String(localized: "common.ok"), role: .cancel) {}
    }
  }

  @ViewBuilder private func content(_ logger: MealLogger) -> some View {
    if let savedText {
      savedPanel(logger, text: savedText)
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    } else {
      form(logger)
    }
  }

  /// Sau khi lưu: dấu xong, bữa đã vào, sáu nút bữa để đổi nếu muốn. Không chạm gì
  /// thì tự đóng sau `autoCloseAfter` giây — nút OK có thanh thời gian chạy ngược
  /// (Kiệt 22/10). Dấu xong nảy vào, chữ và nút hiện dần.
  private func savedPanel(_ logger: MealLogger, text: String) -> some View {
    let accent = MascotRoomView.signalColor(.meal)
    return VStack(spacing: DS.Spacing.lg) {
      Spacer(minLength: 0)
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 56))
        .foregroundStyle(.white, DS.Color.readinessGreen.swiftUI)
        .symbolEffect(.bounce, value: panelIn)
        .scaleEffect(panelIn ? 1 : 0.4)
        .opacity(panelIn ? 1 : 0)
        .accessibilityHidden(true)
      VStack(spacing: 6) {
        Text(verbatim: text)
          .font(DS.TextStyle.title2)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(String(localized: "logMeal.savedInto \(DiaryView.mealName(picked ?? logger.mealType))"))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .multilineTextAlignment(.center)
      .opacity(panelIn ? 1 : 0)
      .offset(y: panelIn ? 0 : 12)
      VStack(spacing: DS.Spacing.sm) {
        Text("logMeal.changeMeal")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
          ForEach(MealDiary.order, id: \.self) { key in
            let on = key == (picked ?? logger.mealType)
            Button {
              // Chọn thì dừng đếm: tấm chờ người dùng bấm OK để chốt.
              autoClose?.cancel()
              withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) {
                picked = key
                countdown = 1
              }
            } label: {
              Label(DiaryView.mealName(key), systemImage: MealSlotGlyph.symbol(key))
                .choiceChip(on: on, tint: accent, ink: DS.Color.background.swiftUI, fills: true)
            }
            .buttonStyle(TodayPressStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("logMeal.pick.\(key)")
          }
        }
      }
      .opacity(panelIn ? 1 : 0)
      .offset(y: panelIn ? 0 : 20)
      Spacer(minLength: 0)
      if retypeFailed {
        Text("dp.failed")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
      // OK với thanh thời gian: phần sáng co dần về trái tới lúc tấm tự đóng.
      Button {
        guard let picked, picked != logger.mealType else { return finish() }
        Task {
          retypeFailed = !(await logger.retype(picked))
          if !retypeFailed { finish() }
        }
      } label: {
        Text(String(localized: "common.ok"))
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.background.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 52)
          .background {
            GeometryReader { g in
              ZStack(alignment: .leading) {
                Capsule().fill(DS.Color.foreground.swiftUI.opacity(0.55))
                Capsule().fill(DS.Color.foreground.swiftUI)
                  .frame(width: max(52, g.size.width * countdown))
              }
            }
          }
          .clipShape(Capsule())
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityIdentifier("logMeal.ok")
      .opacity(panelIn ? 1 : 0)
    }
    .padding(DS.Spacing.md)
    .onAppear {
      if reduceMotion {
        panelIn = true
      } else {
        withAnimation(DSMotion.animation(DSMotion.modal, reduceMotion: reduceMotion)) { panelIn = true }
      }
      withAnimation(.linear(duration: Self.autoCloseAfter)) { countdown = 0 }
    }
    .dsHaptic(.selection, trigger: picked)
  }

  private func finish() {
    autoClose?.cancel()
    onDone()
    dismiss()
  }

  private func form(_ logger: MealLogger) -> some View {
    VStack(spacing: 0) {
      // 10/12 (Kiệt: "thẻ tìm món ăn phải đc ghim lại"): ô tìm nằm ngoài vùng cuộn — luôn ở trên cùng.
      searchField
        .padding(.horizontal, DS.Spacing.md)
        .padding(.top, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.sm)
      ScrollView {
        // Vẽ lại 19/10 (chủ dự án): chọn bữa trước — việc đầu tiên; ô tìm; món
        // đã thêm hiện NGAY dưới ô tìm (trước nằm cuối trang, khuất sau nút
        // Lưu: thêm món mà không thấy gì đổi); rồi ăn lại / thêm nhanh / gợi ý.
        // 22/10 (Kiệt): KHÔNG hỏi bữa trước — bữa tự theo giờ (hay theo thẻ bữa đã
        // bấm); muốn thì đổi SAU khi lưu (`savedPanel`). Ghi bữa ≤ 3 chạm: thẻ Bữa →
        // "+" một món → Lưu.
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          if query.isEmpty, searchFocused, let memory = logger.memory, !memory.recent.isEmpty {
            recentSearches(memory)
          }
          // Mở bằng "Nhập" (thẻ Bữa ở Hôm nay): phần tự nhập món lên ngay dưới ô tìm,
          // không nằm khuất cuối trang (Kiệt 22/10).
          searchResults(logger)
          itemsSection(logger)
          let browsing = query.trimmingCharacters(in: .whitespaces).count < MealLog.searchMinLength
          // 14/12 (Kiệt): bỏ "Ăn lại bữa này" — tab Dinh dưỡng đã có "Ăn như hôm qua".
          if browsing, !logger.quickAdds.isEmpty { recents(logger) }
          // Gợi ý bữa cần edge function AI — ẩn khi chưa deploy. 14/12 (Kiệt): gọn thành MỘT nút;
          // bỏ hàng "Tự nhập món ăn" (thừa — icon bút trên thanh tìm mở cùng tấm).
          if browsing, services.isAIDeployed(.mealSuggest) {
            MealSuggestCard(logger: logger)
          }
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.top, DS.Spacing.xs)
        .padding(.bottom, DS.Spacing.md)
        .coordinateSpace(name: Self.contentSpace)
      }
      .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { viewportHeight = $0 }
      .scrollDismissesKeyboard(.interactively)
      saveBar(logger)
    }
    .overlay(alignment: .bottom) {
      if let undo = barcodeUndo {
        barcodeUndoToast(logger, undo)
          .padding(.horizontal, DS.Spacing.md)
          .padding(.bottom, 104)
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: barcodeUndo)
  }

  /// "Đã thêm {tên} · Hoàn tác" — một chạm quay lại đúng trạng thái khay
  /// trước khi quét (dòng gộp trả khẩu phần cũ, dòng mới bỏ hẳn).
  private func barcodeUndoToast(_ logger: MealLogger, _ undo: BarcodeUndo) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(MascotRoomView.signalColor(.meal))
        .accessibilityHidden(true)
      Text(verbatim: String(localized: "scan.added \(undo.name)"))
        .font(DS.TextStyle.footnote.weight(.medium))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .lineLimit(1)
      Spacer(minLength: DS.Spacing.xs)
      Button(String(localized: "scan.undo")) {
        barcodeUndoTask?.cancel()
        logger.undoAdd(undo.outcome)
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          barcodeUndo = nil
        }
      }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(MascotRoomView.signalColor(.meal))
      .frame(minHeight: 44)
      .buttonStyle(.plain)
      .accessibilityIdentifier("logMeal.barcodeUndo")
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.xs)
    .background(.regularMaterial, in: Capsule())
    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
  }

  private static let contentSpace = "logMeal.content"

  /// Chiều cao tối đa của danh sách "Thêm nhanh" khi bung: phần màn còn lại sau những gì ở trên
  /// khối, tiêu đề, nút "Thu gọn" và nút AI gợi ý (nếu có). Tối thiểu khoảng ba hàng.
  private func quickListMax(aiButton: Bool) -> CGFloat {
    let title: CGFloat = 28, toggle: CGFloat = 49, ai: CGFloat = aiButton ? 50 + DS.Spacing.md : 0
    let room = viewportHeight - quickTop - title - toggle - ai - DS.Spacing.md
    return max(room, 3 * 64)
  }

  /// "Lưu bữa" mang luôn tổng kcal, macro ngay trên (thiết kế lại 13/10) —
  /// thay thẻ "Tổng dinh dưỡng" nằm lệch trái giữa trang.
  private func saveBar(_ logger: MealLogger) -> some View {
    let t = logger.totals
    // Khung sửa còn số ngoài dải (đỏ) thì chưa lưu được: lưu lúc này sẽ ghi số cũ.
    let badEdit = editingId != nil
      && MealLog.customBad(kcal: draft.kcal, protein: draft.protein, carbs: draft.carbs, fat: draft.fat)
    let canSave = logger.canSave && !badEdit
    return VStack(spacing: 6) {
      if logger.items.isEmpty {
        // Nút tắt phải nói vì sao (19/10).
        Text(String(localized: "logMeal.noItems"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      } else if badEdit {
        Text(String(localized: "logMeal.custom.outOfRange"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      } else {
        Text(verbatim: DiaryView.macros(t.protein, t.carbs, t.fat))
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Button { Task { await save(logger) } } label: {
        HStack {
          Text(String(localized: "logMeal.save"))
          if !logger.items.isEmpty {
            Spacer()
            Text(verbatim: "\(DiaryView.whole(t.kcal)) kcal")
              .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
          }
        }
        .font(DS.TextStyle.headline)
        .foregroundStyle(DS.Color.background.swiftUI)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(Capsule().fill(DS.Color.foreground.swiftUI))
        .opacity(canSave ? 1 : 0.4)
      }
      .buttonStyle(TodayPressStyle())
      .disabled(!canSave)
      .accessibilityValue(Text(verbatim: logger.items.isEmpty ? "" : "\(DiaryView.whole(t.kcal)) kcal"))
      .accessibilityIdentifier("logMeal.save")
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, DS.Spacing.sm)
    .barBottomRoom()
    .ascndBottomBar()
  }

  // MARK: - Tìm

  private var searchField: some View {
    HStack(spacing: 10) {
      // 10/12 (Kiệt: "khi hiện lịch sử phải có nút back"): đang ở ô tìm thì kính lúp thành nút
      // quay lại — xoá chữ, cất bàn phím, về màn ghi bữa.
      if searchFocused {
        Button {
          query = ""
          searchFocused = false
        } label: {
          Image(systemName: "chevron.left")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(width: 32, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, -8)
        .accessibilityLabel(Text(String(localized: "common.back")))
        .accessibilityIdentifier("logMeal.search.back")
      } else {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(MascotRoomView.signalColor(.meal))
          .accessibilityHidden(true)
      }
      TextField(text: $query, prompt: Text(String(localized: "logMeal.search"))) {
        Text(String(localized: "logMeal.search"))
      }
      .accessibilityLabel(Text(String(localized: "logMeal.search")))
      .focused($searchFocused)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
      .submitLabel(.search)
      .onSubmit { logger?.memory?.recordSearch(query) }
      // Chụp ảnh / quét là cách tìm (RN đặt nút mã vạch cạnh ô tìm). Chụp ảnh cần AI.
      if services.isAIDeployed(.scanFood) {
        Button { photographing = true } label: {
          Image(systemName: "camera")
            .font(.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(minWidth: 40, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "sf.a11y")))
      }
      // Kiệt 14/12: "Tự nhập món" ngay trên thanh, cạnh chụp ảnh / quét mã.
      Button { customOpen = true } label: {
        Image(systemName: "square.and.pencil")
          .font(.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(minWidth: 40, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "logMeal.custom")))
      .accessibilityIdentifier("logMeal.search.custom")
      Button { scanning = true } label: {
        Image(systemName: "barcode.viewfinder")
          .font(.body.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "scan.a11y")))
    }
    .padding(.leading, 18)
    .padding(.trailing, 6)
    .frame(minHeight: 52)
    .background(Capsule().fill(.regularMaterial))
    .overlay(Capsule().strokeBorder(MascotRoomView.signalColor(.meal).opacity(0.55), lineWidth: 1.5))
  }

  /// Kết quả tìm (Kiệt 20/12, "UI tệ" + "tìm thông minh như YouTube"): chip gợi ý cụm tìm khi gõ, nhãn
  /// khi đang hiện kết quả sửa chính tả / gần giống, rồi MỘT thẻ: các món + hàng "Không thấy đúng món?"
  /// ở cuối thẻ (không còn thẻ rời).
  @ViewBuilder private func searchResults(_ logger: MealLogger) -> some View {
    if let results = logger.results {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        if !logger.suggestions.isEmpty { suggestionChips(logger.suggestions) }
        if logger.searchFailed {
          Text(String(localized: "async.error.generic"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .padding(.horizontal, DS.Spacing.xs)
        } else {
          if let note = resultsNote(logger, empty: results.isEmpty) {
            Text(verbatim: note)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, DS.Spacing.xs)
          }
          listCard {
            ForEach(Array(results.enumerated()), id: \.element.id) { i, food in
              if i > 0 { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
              // 14/12 (Kiệt, "như Apple Music"): vuốt phải để ghim món vào "Thêm nhanh".
              let pinned = logger.favorites.contains { FoodSearch.nameKey($0.name) == FoodSearch.nameKey(food.name) }
              SwipeRow(leading: pinned ? nil : pinAction(logger, food), trailing: nil) {
                foodRow(food) {
                  logger.add(food, searched: query)
                  query = ""
                }
              }
            }
            if !results.isEmpty { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
            notFoundRow
          }
          if !results.isEmpty {
            // Nguồn số liệu của database món (USDA đề nghị ghi nguồn; "≈" là món Việt ASCND tự tính).
            Text(String(localized: "logMeal.search.source"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, DS.Spacing.xs)
          }
        }
      }
    }
  }

  /// Dòng nhỏ trên thẻ kết quả: không ra món / đang hiện chữ đã sửa / đang hiện món gần giống.
  private func resultsNote(_ logger: MealLogger, empty: Bool) -> String? {
    if empty { return String(localized: "logMeal.noResults") }
    if let fixed = logger.correctedQuery { return String(localized: "logMeal.search.showingFor \(fixed)") }
    if logger.partialMatch { return String(localized: "logMeal.search.near") }
    return nil
  }

  /// Chip gợi ý khi gõ (như YouTube): chạm là tìm cụm ấy, con trỏ ở lại ô tìm để gõ tiếp.
  private func suggestionChips(_ items: [String]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DS.Spacing.xs) {
        ForEach(items, id: \.self) { s in
          Button {
            query = s + " "
            searchFocused = true
          } label: {
            HStack(spacing: 5) {
              Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .accessibilityHidden(true)
              Text(verbatim: s)
                .font(DS.TextStyle.body.weight(.medium))
                .foregroundStyle(DS.Color.foreground.swiftUI)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(DS.Color.secondary.swiftUI, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Color.border.swiftUI, lineWidth: 1))
            .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityHint(Text(String(localized: "logMeal.search.suggestion.a11y")))
        }
      }
      .padding(.horizontal, DS.Spacing.xs)
    }
    .scrollClipDisabled()
  }

  /// "Không thấy đúng món?" cuối kết quả tìm (Kiệt 20/12: tự nhập nằm ngay trong luồng tìm, ít thao
  /// tác, dùng lại cái có sẵn): một chạm mở tấm Tự nhập với tên là chữ vừa gõ; có AI thì chạy luôn
  /// "Phân tích bằng AI" để kcal / macro điền sẵn — người dùng chỉ việc xem rồi "Thêm vào bữa".
  @ViewBuilder private var notFoundRow: some View {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !text.isEmpty {
      let ai = services.isAIDeployed(.logParse) && AIFood.estimateBody(text: text, lang: AppServices.appLang) != nil
      Button {
        resetEstimate()
        cName = text
        customOpen = true
        if ai { estimateCustom() }
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          IconTile(ai ? "sparkles" : "square.and.pencil", tint: MascotRoomView.signalColor(.meal))
          VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "logMeal.notFound.title"))
              .font(DS.TextStyle.body.weight(.semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Text(ai ? String(localized: "logMeal.notFound.ai \(text)") : String(localized: "logMeal.notFound.manual \(text)"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(2)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("logMeal.notFound")
    }
  }

  /// Ô tìm trống và đang chạm: các lần tìm gần đây (chạm là tìm lại) + xoá lịch sử — như thư viện bài tập.
  private func recentSearches(_ memory: FoodSearchMemory) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack {
        sectionTitle(String(localized: "logMeal.search.recent"))
        Spacer()
        Button(String(localized: "logMeal.search.clearHistory")) { memory.clear() }
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: DS.Spacing.xs) {
          ForEach(memory.recent, id: \.self) { q in
            Button { query = q } label: {
              HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                  .accessibilityHidden(true)
                Text(verbatim: q).font(DS.TextStyle.footnote.weight(.medium))
              }
              .padding(.horizontal, 12)
              .frame(minHeight: 36)
              .background(Capsule().fill(.regularMaterial))
              .overlay(Capsule().strokeBorder(DS.Color.border.swiftUI, lineWidth: 1))
              .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(String(localized: "logMeal.search.a11y.recent \(q)")))
            .accessibilityIdentifier("logMeal.recentSearch")
          }
        }
      }
    }
  }

  private func recents(_ logger: MealLogger) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      sectionTitle(String(localized: "logMeal.quickAdd"))
      let all = logger.quickAdds
      let foldable = all.count > Self.quickAddCollapsed
      let shown = foldable && !quickExpanded ? Array(all.prefix(Self.quickAddCollapsed)) : all
      let rows = VStack(spacing: 0) {
        ForEach(Array(shown.enumerated()), id: \.element.id) { i, q in
          if i > 0 { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
          // 14/12 (Kiệt, "như Apple Music"): vuốt phải ghim (món gần đây), vuốt trái bỏ.
          SwipeRow(leading: q.favorite ? nil : pinAction(logger, q.food), trailing: removeAction(logger, q)) {
            foodRow(q.food, favorite: q.favorite) { logger.add(q.food) }
          }
        }
      }
      listCard {
        if foldable && quickExpanded {
          // Bung ra (Kiệt 14/12): thẻ cao vừa đủ để thẻ + nút AI lấp màn; danh sách cuộn bên trong.
          ScrollView { rows }
            .frame(maxHeight: quickListMax(aiButton: services.isAIDeployed(.mealSuggest)))
            .scrollBounceBehavior(.basedOnSize)
        } else {
          rows
        }
        if foldable {
          Divider().padding(.leading, DS.Spacing.md).opacity(0.6)
          Button {
            withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { quickExpanded.toggle() }
          } label: {
            HStack(spacing: DS.Spacing.xs) {
              Text(String(localized: quickExpanded ? "logMeal.quickAdd.less" : "logMeal.quickAdd.more"))
                .font(DS.TextStyle.body.weight(.semibold))
              Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(quickExpanded ? 180 : 0))
                .accessibilityHidden(true)
            }
            .foregroundStyle(DS.Color.metricOrangeGraphic.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("logMeal.quickAdd.toggle")
        }
      }
    }
    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.contentSpace)).minY }) { quickTop = $0 }
  }

  private func sectionTitle(_ text: String) -> some View {
    Text(verbatim: text)
      .groupTitle()
      .padding(.horizontal, DS.Spacing.xs)
  }

  /// Thẻ danh sách chung của màn (cùng kiểu thẻ với tab Dinh dưỡng).
  private func listCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(spacing: 0) { content() }
      .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
      .todayCard()
  }

  // MARK: - Ăn lại bữa này

  // MARK: - Vuốt thẻ (Kiệt 14/12)

  private var hiddenKey: String { "logMeal.quickHidden.\(userId)" }

  private func saveHidden(_ logger: MealLogger) {
    UserDefaults.standard.set(Array(logger.hiddenQuick).sorted(), forKey: hiddenKey)
  }

  private func pinAction(_ logger: MealLogger, _ food: MealLog.Food) -> SwipeAction {
    .init(
      title: String(localized: "logMeal.quick.pin"), short: String(localized: "logMeal.quick.pinShort"),
      systemImage: "star.fill", tint: DS.Color.metricOrangeGraphic.swiftUI
    ) {
      withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { logger.pinQuick(food) }
      saveHidden(logger)
      Task { await pinInLibrary(logger, food) }
    }
  }

  private func removeAction(_ logger: MealLogger, _ q: MealLog.QuickAdd) -> SwipeAction {
    .init(
      title: String(localized: "logMeal.quick.remove"), short: String(localized: "logMeal.quick.removeShort"),
      systemImage: "minus.circle.fill", tint: DS.Color.destructive.swiftUI
    ) {
      withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { logger.removeQuick(q) }
      saveHidden(logger)
      if q.favorite { Task { await unstarInLibrary(q.food) } }
    }
  }

  /// The library food behind a row: same id, else the same name (accents / case ignored).
  private func libraryFood(_ book: FoodLibraryBook, _ food: MealLog.Food) -> FoodLibrary.Food? {
    if let id = food.foodItemId, let f = book.mine.first(where: { $0.id == id }) { return f }
    return FoodMatch.duplicate(name: food.name, in: book.mine, name: \.name).flatMap { $0.identical ? $0.item : nil }
  }

  /// Ghim = món có sao trong "Thực phẩm của tôi". Món của database chưa có trong thư viện thì lưu
  /// vào thư viện (có sao) — việc này cần mạng; hỏng thì gỡ ghim và báo.
  private func pinInLibrary(_ logger: MealLogger, _ food: MealLog.Food) async {
    guard let book = services.makeFoodLibrary(userId: userId) else { return }
    defer { book.close() }
    await book.load()
    if let f = libraryFood(book, food) {
      if !book.shownFavorite(f, writer: services.stateWriter) {
        book.setFavorite(f, value: true, writer: services.stateWriter)
      }
      return
    }
    let form = MealLog.comboForm(name: food.name, items: [food.item(id: "pin")])
    switch await book.create(form, favorite: true, online: services.sync.online) {
    case .done: return
    case .onlineOnly:
      logger.unpinQuick(food)
      error = String(localized: "logMeal.custom.saveOffline")
    case .invalid, .nothingWritten, .failed:
      logger.unpinQuick(food)
      error = String(localized: "async.error.generic")
    }
  }

  private func unstarInLibrary(_ food: MealLog.Food) async {
    guard let book = services.makeFoodLibrary(userId: userId) else { return }
    defer { book.close() }
    await book.load()
    if let f = libraryFood(book, food), book.shownFavorite(f, writer: services.stateWriter) {
      book.setFavorite(f, value: false, writer: services.stateWriter)
    }
  }

  /// Một món để thêm: tên (sao nếu yêu thích), phần ăn + macro theo ngôn ngữ;
  /// kcal đậm bên phải ("≈" khi là ước tính); nút + tô màu bữa.
  private func foodRow(_ food: MealLog.Food, favorite: Bool = false, add: @escaping () -> Void) -> some View {
    let meal = MascotRoomView.signalColor(.meal)
    return Button(action: add) {
      HStack(spacing: DS.Spacing.sm) {
        VStack(alignment: .leading, spacing: 3) {
          // sao nằm trong dòng chữ, sau tên: đứng trước thì tên lệch khỏi hàng, đứng riêng thì chữ rất lớn bị cắt (23/12)
          (Text(verbatim: food.name)
            + (favorite
              ? Text(verbatim: "\u{00A0}") + Text(Image(systemName: "star.fill")).font(.caption)
                .foregroundStyle(DS.Color.metricOrange.swiftUI) : Text(verbatim: "")))
            .font(DS.TextStyle.body.weight(.medium))
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(
              Text(verbatim: favorite ? "\(food.name), \(String(localized: "logMeal.a11y.favorite"))" : food.name))
          Text(verbatim: Self.rowDetail(food))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .trailing, spacing: 0) {
          Text(verbatim: (food.isEstimate ? "≈" : "") + DiaryView.whole(food.kcal))
            .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
          Text(String(localized: "nc.kcal"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Image(systemName: "plus")
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 32, height: 32)
          .background(meal, in: Circle())
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, DS.Spacing.sm)
      .frame(minHeight: 60)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityHint(Text(String(localized: "logMeal.a11y.add")))
    .dsHaptic(.selection, trigger: logger?.items.count ?? 0)
  }

  // MARK: - Tự nhập

  /// "Thêm vào bữa". Bật "Lưu vào Thực phẩm của tôi" thì lưu thư viện TRƯỚC, ngay trong tấm:
  /// hỏng thì báo dưới công tắc và giữ tấm mở (tắt công tắc là thêm được ngay).
  private func addCustom(_ logger: MealLogger) {
    guard cSaveToMine else {
      finishCustom(logger)
      return
    }
    guard let item = MealLog.customItem(id: "preview", name: cName, kcal: cKcal, protein: cProtein, carbs: cCarbs, fat: cFat)
    else { return }
    let form = MealLog.comboForm(name: item.name, items: [item])
    cSaveError = nil
    cSaving = true
    Task {
      let problem = await saveCustomToMine(form)
      cSaving = false
      if let problem {
        cSaveError = problem
      } else if customOpen {
        // Đã bấm Huỷ trong lúc chờ mạng thì không thêm vào bữa nữa.
        finishCustom(logger)
      }
    }
  }

  private func finishCustom(_ logger: MealLogger) {
    guard logger.addCustom(name: cName, kcal: cKcal, protein: cProtein, carbs: cCarbs, fat: cFat) else { return }
    cName = ""
    cKcal = ""
    cProtein = ""
    cCarbs = ""
    cFat = ""
    cMore = false
    cSaveError = nil
    resetEstimate()
    customOpen = false
  }

  /// Lưu món tự nhập vào "Thực phẩm của tôi". Trả lời lỗi để hiện trong tấm; `nil` = xong.
  /// Đã có món cùng tên (bỏ dấu, hoa thường — như "Lưu thành bữa") thì coi như xong, không lưu bản hai.
  private func saveCustomToMine(_ form: FoodLibrary.Form) async -> String? {
    guard form.canSave, let book = services.makeFoodLibrary(userId: userId) else {
      return String(localized: "async.error.generic")
    }
    defer { book.close() }
    await book.load()
    if let same = FoodMatch.duplicate(name: form.name, in: book.mine, name: \.name), same.identical {
      AccessibilityNotification.Announcement(String(localized: "logMeal.custom.saveExists \(same.item.name)")).post()
      return nil
    }
    switch await book.create(form, online: services.sync.online) {
    case .done:
      AccessibilityNotification.Announcement(String(localized: "logMeal.custom.savedToMine \(form.name)")).post()
      return nil
    case .onlineOnly:
      return String(localized: "logMeal.custom.saveOffline")
    case .invalid, .nothingWritten, .failed:
      return String(localized: "async.error.generic")
    }
  }

  private func resetEstimate() {
    cEstimateWork?.cancel()
    cEstimating = false
    cEstimateNote = nil
  }

  /// "Phân tích bằng AI" (Kiệt 14/12): mô tả trong ô tên → `ai-log-parse` chế độ `estimate` →
  /// điền kcal / đạm / tinh bột / béo (người dùng vẫn sửa trước khi thêm). Mô tả chung chung
  /// thì AI trả `unclear` và tấm nói cần miêu tả kỹ hơn; số không đổi.
  private func estimateCustom() {
    guard let body = AIFood.estimateBody(text: cName, lang: AppServices.appLang) else { return }
    guard let edge = services.makeEdgeCaller() else {
      cEstimateNote = .failed(WeeklyReviewView.failureText(.notDeployed))
      return
    }
    cEstimateWork?.cancel()
    cEstimating = true
    cEstimateNote = nil
    cEstimateWork = Task {
      do throws(EdgeFunction.Failure) {
        let reply = try await edge.call(.logParse, body: body, operationID: cEstimateOperation.begin(body))
        cEstimateOperation.succeeded()
        guard !Task.isCancelled else { return }
        cEstimating = false
        switch AIFood.estimate(reply) {
        case .ok(let name, let portion, let kcal, let protein, let carbs, let fat):
          cName = name
          cKcal = String(Int(kcal))
          cProtein = String(Int(protein))
          cCarbs = String(Int(carbs))
          cFat = String(Int(fat))
          cMore = true
          cEstimateNote = .estimated(portion: portion)
        case .unclear:
          cEstimateNote = .unclear
        case .outdatedServer:
          cEstimateNote = .failed(String(localized: "logMeal.custom.ai.outdated"))
        }
      } catch {
        cEstimateOperation.failed(error)
        guard !Task.isCancelled else { return }
        cEstimating = false
        cEstimateNote = .failed(WeeklyReviewView.failureText(error))
      }
    }
  }

  /// Nút AI + lời dưới nó, trong cùng nhóm với ô tên.
  @ViewBuilder private var estimateRow: some View {
    let canAsk = AIFood.estimateBody(text: cName, lang: AppServices.appLang) != nil && !cEstimating
    Button(action: estimateCustom) {
      HStack(spacing: DS.Spacing.xs) {
        if cEstimating {
          ProgressView().controlSize(.small)
          Text(String(localized: "logMeal.custom.ai.working"))
        } else {
          Image(systemName: "sparkles").accessibilityHidden(true)
          Text(String(localized: "logMeal.custom.ai"))
        }
      }
      .modifier(FormActionLabel())
    }
    .buttonStyle(.plain)
    .disabled(!canAsk)
    .opacity(canAsk || cEstimating ? 1 : 0.45)
  }

  @ViewBuilder private var estimateFooter: some View {
    switch cEstimateNote {
    case .estimated(let portion?):
      Text(String(localized: "logMeal.custom.ai.done \(portion)"))
    case .estimated(nil):
      Text(String(localized: "logMeal.custom.ai.doneNoPortion"))
    case .unclear:
      Label(String(localized: "logMeal.custom.ai.unclear"), systemImage: "exclamationmark.circle")
        .foregroundStyle(DS.Color.metricOrangeGraphic.swiftUI)
    case .failed(let message):
      Text(verbatim: message).foregroundStyle(DS.Color.destructive.swiftUI)
    case nil:
      Text(String(localized: "logMeal.custom.ai.hint"))
    }
  }

  /// Tấm "Tự nhập món", cùng khung với các biểu mẫu khác (23/12): mô tả + nút AI trong một thẻ; kcal, đạm (V1 chỉ theo
  /// hai số này), tinh bột / béo sau "Thêm tinh bột, béo"; "Thêm vào bữa" ghim dưới đáy.
  func customSheet(_ logger: MealLogger) -> some View {
    let bad = MealLog.customBad(kcal: cKcal, protein: cProtein, carbs: cCarbs, fat: cFat)
    let ready = MealLog.customItem(id: "_", name: cName, kcal: cKcal, protein: cProtein, carbs: cCarbs, fat: cFat) != nil
    return NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            FormGroup {
              TextField(text: $cName, prompt: Text(String(localized: "logMeal.custom.namePlaceholder")), axis: .vertical) {
                Text(String(localized: "logMeal.custom.name"))
              }
              .accessibilityLabel(Text(String(localized: "logMeal.custom.name")))
              .autocorrectionDisabled()
              .font(DS.TextStyle.body)
              .lineLimit(1...3)
              .focused($customNameFocused)
              .padding(.horizontal, DS.Spacing.md)
              .padding(.vertical, 12)
              .frame(minHeight: 52)
              // Gõ lại mô tả thì lời "cần miêu tả kỹ hơn" / lỗi cũ không còn đúng nữa.
              .onChange(of: cName) {
                switch cEstimateNote {
                case .unclear, .failed: cEstimateNote = nil
                default: break
                }
              }
              FormDivider()
              estimateRow
            }
            estimateFooter
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, DS.Spacing.md)
              .animation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion), value: cEstimateNote)
          }
          FormGroup {
            numberRow("kcal", "kcal", $cKcal, bounds: MealLog.kcalBounds)
            FormDivider()
            numberRow(String(localized: "logMeal.protein"), "g", $cProtein, bounds: MealLog.macroBounds)
            FormDivider()
            if cMore {
              numberRow(String(localized: "logMeal.carbs"), "g", $cCarbs, bounds: MealLog.macroBounds)
              FormDivider()
              numberRow(String(localized: "logMeal.fat"), "g", $cFat, bounds: MealLog.macroBounds)
            } else {
              Button {
                withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { cMore = true }
              } label: {
                Label(String(localized: "logMeal.custom.more"), systemImage: "plus")
                  .modifier(FormActionLabel())
              }
              .buttonStyle(.plain)
            }
          }
          VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            FormGroup {
              Toggle(String(localized: "logMeal.custom.saveToMine"), isOn: $cSaveToMine)
                .accessibilityIdentifier("logMeal.custom.saveToMine")
                .onChange(of: cSaveToMine) { cSaveError = nil }
                .font(DS.TextStyle.body)
                .padding(.horizontal, DS.Spacing.md)
                .frame(minHeight: 52)
            }
            Text(String(localized: "logMeal.custom.saveToMine.hint"))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .padding(.horizontal, DS.Spacing.md)
          }
        }
        .padding(DS.Spacing.md)
      }
      .scrollDismissesKeyboard(.interactively)
      .ascndPage()
      .navigationTitle(Text(String(localized: "logMeal.custom")))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) {
            resetEstimate()
            customOpen = false
          }
        }
      }
      .formBar(error: cSaveError ?? (bad ? String(localized: "logMeal.custom.outOfRange") : nil)) {
        DSButton(String(localized: "logMeal.custom.add")) { addCustom(logger) }
          .disabled(!ready || cSaving)
      }
    }
    .onAppear { customNameFocused = cName.isEmpty }
    .pageSheet()
  }

  /// Bàn phím số tiếng Việt và tiếng Tây Ban Nha gõ dấu phẩy: "12,5" phải là 12.5, không phải số đỏ.
  private static func decimal(_ text: Binding<String>) -> Binding<String> {
    Binding(
      get: { NumberInput.display(text.wrappedValue, decimalSeparator: Locale.app.decimalSeparator ?? ".") },
      set: { text.wrappedValue = NumberInput.decimal($0) })
  }

  /// Hàng số chung của biểu mẫu; ngoài dải thì số đỏ.
  private func numberRow(_ label: String, _ unit: String, _ text: Binding<String>, bounds: ClosedRange<Double>) -> some View {
    FormNumberRow(
      label: label, text: Self.decimal(text), unit: unit, bad: MealLog.field(text.wrappedValue, bounds) == .bad,
      keyboard: .decimalPad)
  }

  private func numberField(_ label: String, _ text: Binding<String>, bounds: ClosedRange<Double>) -> some View {
    let bad = MealLog.field(text.wrappedValue, bounds) == .bad
    return VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
      TextField(text: Self.decimal(text), prompt: Text(verbatim: "0")) { Text(verbatim: label) }
        .accessibilityLabel(Text(verbatim: label))
        .keyboardType(.decimalPad)
        .padding(DS.Spacing.sm)
        .frame(minHeight: 44)
        .background(DS.Color.input.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(
          RoundedRectangle(cornerRadius: DS.Radius.sm)
            .stroke(bad ? DS.Color.destructive.swiftUI : .clear, lineWidth: 1.5))
    }
  }

  // MARK: - Các món

  /// Khay "Trong bữa này": các món đã thêm, ngay dưới ô tìm. Trống thì không
  /// hiện — dòng dưới nút Lưu đã nói cần làm gì.
  @ViewBuilder private func itemsSection(_ logger: MealLogger) -> some View {
    if !logger.items.isEmpty {
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        HStack {
          sectionTitle(String(localized: "logMeal.tray \(logger.items.count)"))
          Spacer()
          Text(verbatim: "\(DiaryView.whole(logger.totals.kcal)) kcal")
            .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(MascotRoomView.signalColor(.meal))
        }
        // 10/12 (Kiệt: "gọn dễ đọc dễ bấm và premium"): cùng thẻ trắng với "Thêm nhanh" —
        // trước là nền cam nhạt + viền cam, nặng mắt và lạc tông với phần còn lại của màn.
        listCard {
          ForEach(Array(logger.items.enumerated()), id: \.element.id) { i, it in
            if i > 0 { Divider().padding(.leading, DS.Spacing.md).opacity(0.6) }
            itemRow(logger, it)
          }
          comboFooter(logger)
        }
      }
      .transition(.opacity.combined(with: .move(edge: .top)))
      .alert(String(localized: "logMeal.combo.nameTitle"), isPresented: $comboNaming) {
        TextField(String(localized: "logMeal.combo.namePlaceholder"), text: $comboName)
          .autocorrectionDisabled()
        Button(String(localized: "common.cancel"), role: .cancel) {}
        Button(String(localized: "logMeal.combo.save")) { Task { await saveCombo(logger) } }
      } message: {
        Text(String(localized: "logMeal.combo.nameMessage"))
      }
    }
  }

  // MARK: - Lưu thành bữa

  /// Chân khay (Kiệt 10/12: "nếu như nhiều món thì đề xuất tạo thành meal"): từ
  /// `MealLog.comboMinItems` món, gợi ý lưu cả khay thành MỘT món có sao trong thư
  /// viện — lần sau thêm một chạm ở "Thêm nhanh". Lưu xong chân khay nói đã lưu.
  @ViewBuilder private func comboFooter(_ logger: MealLogger) -> some View {
    let accent = MascotRoomView.signalColor(.meal)
    if let saved = comboSaved {
      Divider().padding(.leading, DS.Spacing.md).opacity(0.6)
      Label {
        Text(verbatim: String(localized: "logMeal.combo.saved \(saved)"))
          .font(DS.TextStyle.footnote.weight(.medium))
          .foregroundStyle(DS.Color.foreground.swiftUI)
      } icon: {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(accent)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, DS.Spacing.xs)
      .background(accent.opacity(0.06))
      .transition(.opacity)
    } else if logger.items.count >= MealLog.comboMinItems {
      Divider().padding(.leading, DS.Spacing.md).opacity(0.6)
      Button {
        comboName = MealLog.comboName(logger.items)
        comboNaming = true
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: "square.stack.3d.up.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(accent)
            .frame(width: 34, height: 34)
            .background(accent.opacity(0.12), in: Circle())
          VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "logMeal.combo.title"))
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Text(String(localized: "logMeal.combo.hint"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: DS.Spacing.xs)
          Group {
            if comboBusy {
              ProgressView().controlSize(.small)
            } else {
              Text(String(localized: "logMeal.combo.save"))
            }
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(accent)
          .padding(.horizontal, DS.Spacing.md)
          .frame(minHeight: 36)
          .background(accent.opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, DS.Spacing.md)
        .padding(.vertical, DS.Spacing.sm)
        .background(accent.opacity(0.05))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(comboBusy)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(String(localized: "logMeal.combo.title")))
      .accessibilityHint(Text(String(localized: "logMeal.combo.hint")))
      .accessibilityAddTraits(.isButton)
      .transition(.opacity)
    }
  }

  /// Ghi khay thành một món có sao (`food_items`, chỉ khi có mạng — như thư viện món),
  /// rồi đọc lại "Thêm nhanh" để bữa vừa lưu hiện ngay.
  private func saveCombo(_ logger: MealLogger) async {
    let name = comboName.trimmingCharacters(in: .whitespacesAndNewlines)
    let form = MealLog.comboForm(name: name, items: logger.items)
    guard form.canSave else {
      error = String(localized: "logMeal.combo.invalid")
      return
    }
    guard let book = services.makeFoodLibrary(userId: userId) else {
      error = String(localized: "async.error.generic")
      return
    }
    comboBusy = true
    defer { comboBusy = false }
    // Chống trùng (Kiệt 10/12): đã có món / bữa cùng tên (bỏ dấu, hoa thường, dấu cách) thì không
    // lưu bản thứ hai — hai bữa khác món mà cùng tên sẽ lẫn nhau trong "Thêm nhanh".
    await book.load()
    if let same = FoodMatch.duplicate(name: name, in: book.mine, name: \.name), same.identical {
      book.close()
      error = String(localized: "logMeal.combo.exists \(same.item.name)")
      return
    }
    let outcome = await book.create(form, favorite: true, online: services.sync.online)
    book.close()
    switch outcome {
    case .done:
      withAnimation(reduceMotion ? nil : .snappy) { comboSaved = name }
      await logger.loadRecents()
    case .onlineOnly:
      error = String(localized: "logMeal.combo.offline")
    case .invalid:
      error = String(localized: "logMeal.combo.invalid")
    case .nothingWritten, .failed:
      error = String(localized: "async.error.generic")
    }
  }

  private func itemRow(_ logger: MealLogger, _ it: MealLog.Item) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      itemLine(logger, it)
      if editingId == it.id { editPanel(logger, it) }
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, DS.Spacing.sm)
    .padding(.vertical, DS.Spacing.sm)
    .contentShape(Rectangle())
    // Xoá còn ở đây (nhấn giữ) và ở nút "−" khi khẩu phần đã thấp nhất — bỏ nút × riêng.
    .contextMenu {
      Button(role: .destructive) { remove(logger, it) } label: {
        Label(String(localized: "logMeal.a11y.remove \(it.name)"), systemImage: "trash")
      }
    }
  }

  private func remove(_ logger: MealLogger, _ it: MealLog.Item) {
    if editingId == it.id { editingId = nil }
    logger.remove(it.id)
  }

  /// Chạm phần chữ để mở / đóng khung sửa macro của món (`openEdit`).
  private func toggleEdit(_ it: MealLog.Item) {
    if editingId == it.id {
      editingId = nil
      return
    }
    draft = Draft(
      kcal: MealLog.draftText(it.kcal), protein: MealLog.draftText(it.protein),
      carbs: MealLog.draftText(it.carbs), fat: MealLog.draftText(it.fat))
    editBase = it
    editingId = it.id
  }

  private func editPanel(_ logger: MealLogger, _ it: MealLog.Item) -> some View {
    let bad = MealLog.customBad(kcal: draft.kcal, protein: draft.protein, carbs: draft.carbs, fat: draft.fat)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        numberField("kcal", $draft.kcal, bounds: MealLog.kcalBounds)
        numberField(String(localized: "logMeal.protein") + " (g)", $draft.protein, bounds: MealLog.macroBounds)
      }
      HStack(spacing: DS.Spacing.sm) {
        numberField(String(localized: "logMeal.carbs") + " (g)", $draft.carbs, bounds: MealLog.macroBounds)
        numberField(String(localized: "logMeal.fat") + " (g)", $draft.fat, bounds: MealLog.macroBounds)
      }
      if bad {
        Text(String(localized: "logMeal.custom.outOfRange"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
      Button { editingId = nil } label: {
        Text(String(localized: "logMeal.edit.done"))
      }
      .buttonStyle(.wideSoft(MascotRoomView.signalColor(.meal)))
      .disabled(bad)
    }
    .padding(.vertical, DS.Spacing.sm)
    // hàng món chừa lề phải hẹp cho nút khẩu phần; khung sửa thì hai lề bằng nhau
    .padding(.trailing, DS.Spacing.md - DS.Spacing.sm)
    .onChange(of: draft) {
      guard editingId == it.id, let base = editBase, base.id == it.id else { return }
      logger.edit(it.id, kcal: draft.kcal, protein: draft.protein, carbs: draft.carbs, fat: draft.fat, from: base)
    }
  }

  private func itemLine(_ logger: MealLogger, _ it: MealLog.Item) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Button { toggleEdit(it) } label: {
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: it.name)
            .font(DS.TextStyle.body.weight(.medium))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          HStack(spacing: 6) {
            Text(verbatim: "\(DiaryView.whole(it.kcal * it.servings)) kcal")
              .font(DS.TextStyle.caption.weight(.semibold).monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
            Text(verbatim: DiaryView.macros(
              it.protein * it.servings, it.carbs * it.servings, it.fat * it.servings, missing: it.missing))
              .font(DS.TextStyle.caption.monospacedDigit())
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
              .minimumScaleFactor(0.8)
          }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityHint(Text(String(localized: "logMeal.a11y.edit")))
      .accessibilityValue(Text(editingId == it.id ? String(localized: "diary.a11y.expanded") : String(localized: "diary.a11y.collapsed")))
      stepper(logger, it)
    }
  }

  /// Viên nhộng khẩu phần (10/12, Kiệt: "gọn dễ đọc dễ bấm và premium"): nền xám nhạt, hai
  /// nút 44 pt; ở khẩu phần thấp nhất nút "−" thành thùng rác (xoá món) — như giỏ hàng quen
  /// thuộc, bớt nút × riêng. VoiceOver: số khẩu phần là ô chỉnh được; thùng rác là nút riêng.
  private func stepper(_ logger: MealLogger, _ it: MealLog.Item) -> some View {
    let lowest = MealDiary.step(it.servings, by: -1) == it.servings
    return HStack(spacing: 0) {
      if lowest {
        Button { remove(logger, it) } label: {
          Image(systemName: "trash")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "logMeal.a11y.remove \(it.name)")))
      } else {
        stepButton("minus", next: MealDiary.step(it.servings, by: -1), current: it.servings) {
          logger.setServings(it.id, $0)
        }
        .accessibilityHidden(true)
      }
      Text(verbatim: MealDiary.servingsText(it.servings))
        .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
        .frame(minWidth: 24)
        .accessibilityLabel(Text(String(localized: "diary.servings")))
        .accessibilityValue(Text(verbatim: MealDiary.servingsText(it.servings)))
        .accessibilityAdjustableAction { dir in
          logger.setServings(it.id, MealDiary.step(it.servings, by: dir == .increment ? 1 : -1))
        }
      stepButton("plus", next: MealDiary.step(it.servings, by: 1), current: it.servings) {
        logger.setServings(it.id, $0)
      }
      .accessibilityHidden(true)
    }
    .background(DS.Color.muted.swiftUI, in: Capsule())
  }

  private func stepButton(
    _ icon: String, next: Double, current: Double, set: @escaping (Double) -> Void
  ) -> some View {
    Button { set(next) } label: {
      Image(systemName: icon)
        .font(.footnote.weight(.bold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(next == current)
    .dsHaptic(.selection, trigger: current)
    .accessibilityLabel(Text(String(localized: icon.contains("minus") ? "a11y.decrease" : "a11y.increase")))
  }

  // MARK: - Lưu

  private func save(_ logger: MealLogger) async {
    switch await logger.save(online: services.sync.online) {
    case .queued(let online):
      let text = online ? String(localized: "logMeal.saved") : String(localized: "logMeal.queued")
      AccessibilityNotification.Announcement(text).post()
      // Bữa đã chọn sẵn từ thẻ bữa (nhật ký): người dùng đã chọn — đóng luôn.
      guard mealType == nil else {
        onDone()
        dismiss()
        return
      }
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { savedText = text }
      autoClose = Task {
        try? await Task.sleep(for: .seconds(Self.autoCloseAfter))
        guard !Task.isCancelled else { return }
        finish()
      }
    case .unavailable:
      break
    case .failed:
      error = String(localized: "async.error.generic")
      AccessibilityNotification.Announcement(String(localized: "async.error.generic")).post()
    }
  }
}

extension LogMealView {
  /// Dòng phụ của hàng món: phần ăn (nếu có) + macro — kcal đứng riêng bên phải.
  static func rowDetail(_ food: MealLog.Food) -> String {
    ([food.portion].compactMap { $0 } + [DiaryView.macros(food.protein, food.carbs, food.fat)]).joined(separator: " · ")
  }


}

/// Lời dưới nút "Phân tích bằng AI" của "Tự nhập món".
enum CustomEstimateNote: Equatable {
  case estimated(portion: String?)
  case unclear
  case failed(String)
}

/// A row that swipes like Apple Music: drag right for the leading action, left for the trailing
/// one; past the threshold it fires on release (with a tick when it arms). VoiceOver gets the same
/// actions as custom actions. Vertical scrolling is left alone (only a mostly-horizontal drag moves).
///
/// Hàng vuốt kiểu Apple Music (Kiệt 14/12): vuốt quá ngưỡng rồi thả là làm.
struct SwipeRow<Content: View>: View {
  typealias Action = SwipeAction

  let leading: Action?
  let trailing: Action?
  let content: Content

  init(leading: Action?, trailing: Action?, @ViewBuilder content: () -> Content) {
    self.leading = leading
    self.trailing = trailing
    self.content = content()
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var dx: CGFloat = 0
  private static var threshold: CGFloat { 88 }

  private var armed: Bool { abs(dx) >= Self.threshold }

  var body: some View {
    content
      .offset(x: dx)
      .background(alignment: .leading) {
        if dx > 0, let leading { label(leading, width: dx) }
      }
      .background(alignment: .trailing) {
        if dx < 0, let trailing { label(trailing, width: -dx) }
      }
      .clipped()
      .gesture(swipe)
      .dsHaptic(.selection, trigger: armed)
      .accessibilityActions {
        if let leading { Button(leading.title, action: leading.run) }
        if let trailing { Button(trailing.title, action: trailing.run) }
      }
  }

  private func label(_ a: Action, width: CGFloat) -> some View {
    VStack(spacing: 2) {
      Image(systemName: a.systemImage).font(.system(size: 17, weight: .semibold))
      if width > 64 { Text(verbatim: a.short).font(DS.TextStyle.caption.weight(.semibold)).lineLimit(1) }
    }
    .foregroundStyle(.white)
    .scaleEffect(armed ? 1.12 : 1)
    .frame(width: max(width, 0))
    .frame(maxHeight: .infinity)
    .background(a.tint.opacity(armed ? 1 : 0.75))
    .accessibilityHidden(true)
  }

  /// UIKit pan (`HorizontalSwipe`): starts only on a horizontal drag, and the row's button waits
  /// for it to fail — a swipe never also adds the food (14/12 simulator: SwiftUI drag + button did).
  private var swipe: HorizontalSwipe {
    HorizontalSwipe(
      onChanged: { t in
        var x = t
        if (x > 0 && leading == nil) || (x < 0 && trailing == nil) { x = 0 }
        // Quá ngưỡng thì kéo nặng tay dần (như danh sách của iOS).
        let limit = Self.threshold * 1.6
        if abs(x) > limit { x = (x > 0 ? 1 : -1) * (limit + (abs(x) - limit) * 0.25) }
        dx = x
      },
      onEnded: { _, _ in
        let fire = armed ? (dx > 0 ? leading : trailing) : nil
        withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { dx = 0 }
        fire?.run()
      })
  }
}

/// One swipe action of `SwipeRow`: full title for VoiceOver, short label under the icon.
struct SwipeAction {
  let title: String
  let short: String
  let systemImage: String
  let tint: Color
  let run: () -> Void
}

/// Hàng bấm nằm trong thẻ biểu mẫu ("Phân tích bằng AI", "Thêm tinh bột, béo"): chữ màu bữa, bấm được cả hàng.
private struct FormActionLabel: ViewModifier {
  func body(content: Content) -> some View {
    content
      .font(DS.TextStyle.body.weight(.semibold))
      .foregroundStyle(MascotRoomView.signalColor(.meal))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 48)
      .contentShape(Rectangle())
  }
}
