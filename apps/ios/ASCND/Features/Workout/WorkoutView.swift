// Màn tập — C sở hữu UI (#276).
//
// Presentation layer thuần trên `WorkoutSessionController`:
//  - CHỈ gọi: toggle(key), setWeightText, setRepsText, setRest, setRpe, finish().
//  - CHỈ đọc: plan.rows, progress, phase, canFinish, unsaved, performed(row).
//  - Không database/sync/outbox trong View. Không tính volume trong View.
//  - Tick bị từ chối khi `!WorkoutDay.isReady` — controller đã chặn, View chỉ
//    phản ánh (disabled + lý do).
//  - `unsaved != nil` phải hiện ra: màn không được nói "đã lưu" khi chưa bền.
//
// Gom set theo bài thành một thẻ (baseline `day-plan.tsx`); plank nhập `45s`
// ở ô reps — `RepEntry.parse` ở tầng domain lo, View chỉ truyền chữ.
import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

public struct WorkoutView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable var controller: WorkoutSessionController
  /// Key của set đang nghỉ sau khi tick — A8 (#272) nối `RestTimerController`
  /// vào đây. Nil thì không set nào hiện "đang nghỉ".
  var restingRowKey: String?
  /// Quãng nghỉ đang chạy — A8 nối `RestTimerController`. Nil thì không hiện thẻ nghỉ.
  var restTimer: RestTimer?
  var onAdjustRest: (Int) -> Void
  var onSkipRest: () -> Void
  /// Set kế của quãng nghỉ đổi khi đang nghỉ: màn khoá và lời báo hết nghỉ phải nói đúng bài ấy.
  var onRestTarget: (RestTarget?) -> Void
  var onSetRestPaused: (Bool) -> Void
  /// Mỗi giây khi màn nghỉ đang mở: đóng quãng nghỉ đã hết (`RestTimerController.settle`).
  var onSettleRest: () -> Void = {}
  /// Dòng kỷ lục của set vừa xong trên thẻ nghỉ.
  var restRecordNote: String?
  var onRestRecord: (String?) -> Void
  /// Trạng thái outbox — A8 nối `SyncWorker`. Mặc định `.ok` (không hiện).
  var outboxStatus: OutboxStatus
  /// Chốt / nối thêm qua tầng ứng dụng (`WorkoutFlow.finish` / `.append`):
  /// flow làm thêm việc mà controller không biết (ngày đã chốt ở chỗ khác vẫn
  /// là "đã tập"). `nil` = gọi thẳng controller (Preview, test).
  var onFinish: (@MainActor () async throws -> Void)?
  var onAppend: (@MainActor () async throws -> Void)?
  /// Mở lịch sử buổi tập. `nil` = không hiện nút (Preview, test).
  var onOpenHistory: (() -> Void)?
  /// Thu màn tập về trang gốc tab (lớp toàn màn hình, 14/10) — tiến độ giữ nguyên.
  var onClose: (() -> Void)?
  /// Ngày chưa tới (mở từ Kế hoạch tuần): "Đổi buổi khác". `nil` = không hiện.
  var onChangeWorkout: (() -> Void)?

  /// Dạng bảng (RN) thay cho "từng set một" — người dùng chọn ở menu ⋯, nhớ
  /// trên máy (#527, thiết kế lại 14/10).
  @AppStorage("ascnd.workout.tableLayout") private var tableLayout = false
  @AppStorage("ascnd.workout.keepAwake") private var keepAwake = true
  /// Bài người dùng chạm ở "Các bài trong buổi" — set kế tiếp lấy từ bài ấy.
  @State private var pinned: String?
  /// Tập hai người trên một máy (02/01/2027).
  @State private var duo = DuoWorkout()
  @State private var duoTexts = DuoTexts()
  /// Chữ đang gõ trong thẻ của bạn tập; `nil` = chưa đụng vào, hiện mức điền sẵn.
  private struct DuoTexts {
    var key = ""
    var kg: String?
    var reps: String?
  }
  @State private var duoTurnAt = Date.distantPast
  /// Đang sửa mức của bạn tập ở bài tập cùng lúc.
  @State private var duoEditing = false
  @State private var renamingPartner = false
  @State private var showsHandoff = false
  @Environment(BuddyBook.self) private var buddies: BuddyBook?
  @State private var partnerDraft = ""
  /// Màn nghỉ có Koa đã thu nhỏ (xem cả buổi); quãng nghỉ sau lại mở to.
  @State private var restMinimized = false
  /// Lúc mỗi quãng nghỉ (theo set vừa xong) mở màn Koa lần đầu.
  @State private var restBegan: [String: Date] = [:]
  /// Bài → set đầu tiên phá kỷ lục trong buổi: màn nghỉ sau đúng set ấy mở bằng cảnh mừng.
  @State private var recordScene: [String: String] = [:]
  @State private var restClocks = RestClockStore()

  @State private var weightTexts: [String: String] = [:]
  @State private var repsTexts: [String: String] = [:]
  @State private var finishMessage: String?
  /// Focus: weight → reps → done (#300).
  @FocusState private var focusedField: FieldFocus?
  /// Debounce ghi controller — tránh ghi mỗi phím gõ (#300).
  @State private var pendingWrites: [String: Task<Void, Never>] = [:]
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.dynamicTypeSize) private var typeSize
  /// Chiều cao trang, để hình của bài nhỏ lại trên máy thấp: nút "Xong set" luôn nằm trong màn.
  @State private var pageHeight: CGFloat = 800
  /// Đơn vị tạ của tài khoản (#527 1.9-B): ô tạ hiện và nhận số theo đơn vị
  /// này; controller đổi về kg (cùng đơn vị, `WorkoutFlow.setWeightUnit`).
  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale

  /// Ô nào đang focus.
  enum FieldFocus: Hashable {
    case weight(String)
    case reps(String)
    /// Tên của một bài thêm trong buổi (id bài).
    case name(String)
  }
  @State private var isFinishing = false
  /// Số hiệp còn chưa làm khi người dùng bấm kết thúc sớm: khác `nil` thì hỏi lại trước khi chốt buổi (Kiệt 01/12,
  /// tránh bấm nhầm). Đã xong hết thì chốt luôn, không hỏi.
  @State private var earlyFinishLeft: Int?
  /// Hàng đã nằm trong buổi đã chốt mà người dùng vừa bấm bỏ tích — chờ hỏi
  /// lại (RN `nRdUntickTitle`).
  @State private var untickTarget: PlannedSet?
  /// Lần gỡ gần nhất, còn trong cửa sổ hoàn tác 8 giây.
  @State private var removal: WorkoutSessionController.Removal?
  /// Tăng mỗi lần chốt / nối thêm thành công — kích phản hồi xúc giác.
  @State private var successTick = 0
  /// Luồng tập của phiên — mở màn ghi tay cho bài phát sinh sau khi đã ghi
  /// (`day-plan.tsx:2291`). `nil` (preview) = không có liên kết.
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  @Environment(AppServices.self) private var services: AppServices?
  /// Đã tắt mẹo buổi đầu trong lần mở này.
  @State private var guideHidden = false

  /// Mẹo của buổi đầu theo tiến độ (đợt 3, mock `koa-wave3-activation.html`).
  private var firstSessionTip: String? {
    guard !guideHidden, let uid = services?.session.session?.userId, StarterPlan.guideOn(uid) else { return nil }
    // Buổi đầu đã ghi tay (không qua màn này): không còn là "buổi đầu" nữa.
    if flow?.history?.entries.isEmpty == false { return nil }
    let total = controller.plan.rows.filter { !$0.warmup }.count
    let done = controller.progress.done.values.filter { $0 }.count
    if done == 0 { return String(localized: "guide.first.0") }
    if total > 0, done * 2 >= total { return String(localized: "guide.first.2") }
    return String(localized: "guide.first.1")
  }
  @State private var showsManualLog = false

  public init(
    controller: WorkoutSessionController,
    restingRowKey: String? = nil,
    restTimer: RestTimer? = nil,
    onAdjustRest: @escaping (Int) -> Void = { _ in },
    onSkipRest: @escaping () -> Void = {},
    onRestTarget: @escaping (RestTarget?) -> Void = { _ in },
    onSetRestPaused: @escaping (Bool) -> Void = { _ in },
    onSettleRest: @escaping () -> Void = {},
    restRecordNote: String? = nil,
    onRestRecord: @escaping (String?) -> Void = { _ in },
    outboxStatus: OutboxStatus = .ok,
    onFinish: (@MainActor () async throws -> Void)? = nil,
    onAppend: (@MainActor () async throws -> Void)? = nil,
    onOpenHistory: (() -> Void)? = nil,
    onClose: (() -> Void)? = nil,
    onChangeWorkout: (() -> Void)? = nil
  ) {
    self.controller = controller
    self.restingRowKey = restingRowKey
    self.restTimer = restTimer
    self.onAdjustRest = onAdjustRest
    self.onSkipRest = onSkipRest
    self.onRestTarget = onRestTarget
    self.onSetRestPaused = onSetRestPaused
    self.onSettleRest = onSettleRest
    self.restRecordNote = restRecordNote
    self.onRestRecord = onRestRecord
    self.outboxStatus = outboxStatus
    self.onFinish = onFinish
    self.onAppend = onAppend
    self.onOpenHistory = onOpenHistory
    self.onClose = onClose
    self.onChangeWorkout = onChangeWorkout
  }

  public var body: some View {
    workoutStack
      // Màn nghỉ Koa phủ kín buổi tập: ẩn phần bên dưới với VoiceOver, không thì vẫn chạm được nút bị che
      // (KOA-T47: bộ kiểm báo nút −15 / tạm dừng / Bỏ qua / Sửa của thẻ nghỉ bên dưới, 8–28 pt).
      .accessibilityHidden(showsRestScreen)
      .overlay { restScreen }
      .onChange(of: restTimer == nil) { _, none in if none { restMinimized = false } }
      // Đổi bài, thêm set, chọn bài khác giữa quãng nghỉ: trước 22/12 màn khoá vẫn ghi bài cũ tới hết giờ.
      .onChange(of: restNext, initial: true) { _, next in if let next { onRestTarget(next.target) } }
      // Đóng quãng nghỉ đã hết, mỗi giây, ở MỌI kiểu hiện nghỉ (Kiệt 15/12: thu nhỏ màn nghỉ Koa rồi
      // mở lại app thì dải "Nghỉ" đứng yên, không sang set kế — trước đây chỉ màn Koa phủ kín và thẻ
      // vòng tính giờ gọi `onSettleRest`, dải thu nhỏ và chế độ bảng thì không). Về tiền cảnh: đóng ngay.
      .task(id: restTimer) {
        guard restTimer != nil, !isPreview else { return }
        while !Task.isCancelled {
          onSettleRest()
          try? await Task.sleep(for: .seconds(1))
        }
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active, restTimer != nil { onSettleRest() }
      }
      .modifier(
        KeepAwake(
          active: keepAwake && !isPreview && !controller.isLogged && scenePhase == .active,
          token: [restTimer.map { Int($0.endsAt.millis) } ?? 0, controller.progress.done.values.count { $0 }]))
  }

  /// Ba thẻ số dưới Koa ở màn nghỉ: mức tạ (hay giây giữ), reps, so với lần trước (mức tạ tốt nhất buổi trước).
  private func restCards(_ row: PlannedSet) -> [KoaRestScreen.Card] {
    let p = controller.performed(row)
    var out: [KoaRestScreen.Card] = []
    if let secs = p.durationSec {
      out.append(.init(value: "\(secs)s", label: String(localized: "koa.rest.card.hold")))
    } else {
      if p.weightKg > 0 {
        out.append(.init(value: unit.localizedLoad(p.weightKg, locale: locale) ?? unit.load(p.weightKg),
                         label: String(localized: "koa.rest.card.load")))
      }
      out.append(.init(value: "\(p.reps)", label: String(localized: "koa.rest.card.reps")))
    }
    if p.weightKg > 0, let prev = flow?.insights?.history(for: row.exerciseName).last?.bestWeightKg, prev > 0 {
      let d = p.weightKg - prev
      let v = abs(d) < 0.01 ? "=" : (d > 0 ? "+" : "−") + (unit.localizedLoad(abs(d), locale: locale) ?? unit.load(abs(d)))
      out.append(.init(value: v, label: String(localized: "koa.rest.card.vsLast"), accent: d > 0.01))
    } else {
      let n = number(row)
      out.append(.init(value: "\(n.n)/\(n.of)", label: String(localized: "koa.rest.card.set")))
    }
    return out
  }

  /// "Koa ló lên" trong Cài đặt (mặc định bật). Tắt: không có màn nghỉ Koa, nghỉ giữa set dùng thẻ vòng tính giờ cũ
  /// (Kiệt 09/11).
  private var koaOn: Bool { services?.preferences.mascotCompanion ?? true }

  /// Màn nghỉ có Koa (07/11, Kiệt: thay đồng hồ nghỉ cũ). Chỉ ở màn từng set; dạng bảng giữ dải nghỉ gọn.
  private struct RestNext: Equatable {
    /// Quãng nghỉ mới thì gửi lại, kể cả khi set kế không đổi (tick lệch thứ tự).
    let rest: EpochMillis
    let target: RestTarget?
  }

  private var restNext: RestNext? {
    guard let restTimer, !isPreview else { return nil }
    let next = WorkoutFocus.next(controller.rows, controller.progress, pinned: pinned)
    return RestNext(
      rest: restTimer.endsAt,
      target: next.map {
        let n = number($0)
        return RestTarget(exerciseName: $0.exerciseName, setNumber: n.n, totalSets: n.of)
      })
  }

  private var showsRestScreen: Bool {
    koaOn && !duoOn && restTimer != nil && !restMinimized && !isPreview && !showsTable
      && (controller.phase == .active || controller.phase == .idle)
  }

  @ViewBuilder private var restScreen: some View {
    if showsRestScreen, let timer = restTimer {
      let next = WorkoutFocus.next(controller.rows, controller.progress, pinned: pinned)
      let last = WorkoutFocus.lastDone(controller.rows, controller.progress, before: next)
      KoaRestScreen(
        timer: timer,
        justDone: last.map { "\($0.exerciseName) · \(setText($0))" },
        next: next.map { nextLine($0) },
        record: restRecordNote,
        celebratesRecord: last.map { recordScene[WorkoutFocus.exerciseKey($0)] == $0.key } ?? false,
        subtitle: last.map { row in
          let n = number(row)
          return "\(row.exerciseName) · set \(n.n)/\(n.of)"
        },
        cards: last.map(restCards) ?? [],
        onAdjust: onAdjustRest, onSkip: onSkipRest, onSetPaused: onSetRestPaused, onSettle: onSettleRest,
        onMinimize: { withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { restMinimized = true } },
        onEditJustDone: last.flatMap { row in
          controller.canEdit(row.key)
            ? {
              Task {
                await flushWrites()
                editingGroup = EditTarget(group: WorkoutFocus.exerciseKey(row))
              }
            } : nil
        },
        startedAt: restBegan[last?.key ?? "rest"],
        onStarted: { restBegan[last?.key ?? "rest"] = $0 },
        clock: restClocks.box(last?.key ?? "rest")
      )
      // trần cỡ chữ phải đặt Ở NGOÀI: `@ScaledMetric` của màn nghỉ đọc môi trường của chỗ dựng (Devin #990)
      .dynamicTypeSize(...KoaRestScreen.maxType)
      .id(last?.key ?? "rest")
      .transition(.opacity)
    }
  }

  private var workoutStack: some View {
    PageStack {
      Group {
        switch controller.phase {
        case .loading:
          ProgressView(String(localized: "workout.loading"))
        case .idle, .active:
          sessionContent
        case .finished:
          // Như RN: buổi đã chốt VẪN là danh sách hàng — bỏ tích một hàng đã
          // ghi để gỡ nó (có hoàn tác), tích thêm hàng để nối vào buổi.
          // Bản trước thay cả màn bằng một ô "Đã chốt", nên hai việc ấy chỉ
          // làm được trong Lab.
          OwnStep { workoutContent }
        }
      }
      // kỷ lục ngay lúc tick: lên thẻ nghỉ và màn khoá
      .onChange(of: controller.liveRecord) { _, record in
        onRestRecord(record.map(RecordCelebrationView.line(unit: controller.weightUnit)))
        // Mỗi bài một lần mừng mỗi buổi (22/12, đề xuất 3.2); kỷ lục sau của cùng bài vẫn có nhãn.
        if let row = WorkoutFocus.lastDone(
          controller.rows, controller.progress,
          before: WorkoutFocus.next(controller.rows, controller.progress, pinned: pinned)) {
          let exercise = WorkoutFocus.exerciseKey(row)
          if record != nil, recordScene[exercise] == nil { recordScene[exercise] = row.key }
          // Sửa số gõ nhầm xong không còn là kỷ lục: lần sau lập kỷ lục thật vẫn được mừng.
          if record == nil, recordScene[exercise] == row.key { recordScene[exercise] = nil }
        }
      }
      // Buổi đầu (đợt 3): Koa hướng dẫn từng bước ở đầu màn.
      .safeAreaInset(edge: .top) {
        if !isPreview, !controller.isLogged, controller.phase != .loading, let tip = firstSessionTip {
          FirstSessionTip(text: tip) {
            if let uid = services?.session.session?.userId { StarterPlan.setGuide(false, userId: uid) }
            guideHidden = true
          }
          .padding(.horizontal, DS.Spacing.md)
          .padding(.bottom, DS.Spacing.xs)
        }
      }
      .onChange(of: controller.progress.done.values.filter { $0 }.count) { old, new in
        if old == 0, new > 0, firstSessionTip != nil { Telemetry.capture(.firstSessionStarted) }
      }
      // Nhắc ghi chú lần trước: trượt xuống, tự ẩn sau 30 giây (Kiệt 16/12).
      .overlay(alignment: .top) {
        if let reminder {
          NoteReminderBanner(
            exercise: reminder.exercise, notes: reminder.notes,
            onOpen: {
              noteTarget = NoteTarget(key: reminder.key, exercise: reminder.exercise, title: reminder.title)
              self.reminder = nil
            },
            onClose: { self.reminder = nil }
          )
          .padding(.horizontal, DS.Spacing.md)
          .padding(.top, DS.Spacing.xs)
          .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
      }
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: reminder)
      .task(id: reminder?.key) {
        guard reminder != nil else { return }
        try? await Task.sleep(for: .seconds(NoteReminderBanner.seconds))
        guard !Task.isCancelled else { return }
        reminder = nil
      }
      .sheet(item: $noteTarget) { target in
        SetNoteSheet(
          title: target.title,
          previous: flow?.performance.last(for: target.exercise)?.notes ?? [],
          initial: controller.progress.note[target.key] ?? ""
        ) { text in
          await flushWrites()
          return await controller.setNote(text, for: target.key)
        }
      }
      .navigationTitle(isPreview ? "" : controller.plan.templateName)
      .onAppear {
        services?.watch.setWorkoutVisible(true)
        services?.feedback.shakeGate.workoutAppeared()
      }
      .onDisappear {
        services?.watch.setWorkoutVisible(false)
        services?.feedback.shakeGate.workoutDisappeared()
      }
      .ascndPage()
      .sheet(isPresented: $addingExercise) {
        AddWorkoutExerciseSheet(
          inWorkout: WorkoutFocus.exercises(controller.rows, controller.progress).map { e in
            AddWorkoutExerciseSheet.Existing(
              key: e.key, name: e.name, exerciseId: e.rows.first?.exerciseId, sets: e.rows.count,
              rpe: e.rows.last?.plannedRpe ?? WorkoutPlanning.defaultRpe,
              rest: e.rows.last.map { WorkoutDay.restSeconds($0, controller.progress) } ?? WorkoutPlanning.defaultRest)
          },
          library: flow?.library,
          lastSets: { flow?.performance.last(for: $0)?.setCount }
        ) { choice in
          guard let key = await controller.addExercise(
            name: choice.name, exerciseId: choice.exerciseId, sets: choice.sets, targetRpe: choice.rpe,
            rest: choice.rest, joining: choice.joining)
          else { return false }
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { pinned = key }
          return true
        }
        .pageSheet()
      }
      .sheet(item: $rpeTarget) { target in
        RpeSheet(controller: controller, key: target.key)
          .fittedPageSheet()
      }
      .sheet(item: $editingGroup) { target in
        EditExerciseSetsSheet(controller: controller, group: target.group)
          .pageSheet([.medium, .large])
      }
      .sheet(item: $swapTarget) { target in
        if let original = swapOriginal(target.group) {
          SwapExerciseSheet(
            original: original,
            remaining: controller.remainingSets(group: target.group),
            doneCount: controller.rows.filter {
              WorkoutFocus.exerciseKey($0) == target.group && controller.progress.done[$0.key] == true
            }.count,
            library: flow?.library,
            inWorkoutNames: WorkoutFocus.exercises(controller.rows, controller.progress).map(\.name),
            inWorkoutIds: controller.rows.compactMap(\.exerciseId),
            usage: ExerciseFamiliarity.counts(
              ExerciseFamiliarity.usage(flow?.insights?.performances ?? [])),
            favorites: flow?.library.map { ExerciseFavoritesShared.book(for: $0.userId).ids } ?? [],
            last: { flow?.performance.last(for: $0) }
          ) { exercise, plan in
            guard let key = await controller.swapExercise(group: target.group, to: exercise, plan: plan)
            else { return false }
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
              pinned = key
              editingKey = nil
            }
            return true
          }
          .pageSheet()
        }
      }
      .sheet(isPresented: $reordering) {
        ExerciseOrderSheet(
          exercises: WorkoutFocus.exercises(controller.rows, controller.progress),
          canRemove: { controller.canRemoveExercise(group: $0) },
          remove: { key in
            Task {
              await flushWrites()
              await removeExercise(key)
            }
          }
        ) { keys in
          Task { await controller.reorderExercises(keys) }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
      // Một thanh "Xong" trên bàn phím cho cả màn — gắn trên từng ô reps thì
      // mỗi hàng góp một nút.
      .toolbar {
        // Là một trang của thẻ kế hoạch tuần thì đã có mũi tên về.
        if let onClose, !asPage {
          ToolbarItem(placement: .topBarLeading) {
            Button(action: onClose) {
              if isPreview {
                Text("common.close")
              } else {
                Image(systemName: "chevron.down")
                  .barIcon()
              }
            }
            .accessibilityLabel(Text(isPreview ? "common.close" : "workout.minimize"))
          }
        }
        if !isPreview, !showsTable {
          ToolbarItem(placement: .principal) { sessionTitle }
        }
        if !isPreview, !controller.isLogged || onOpenHistory != nil {
          ToolbarItem(placement: .topBarTrailing) {
            Menu {
              // Màn từng set (27/12): một nút ⋯ duy nhất. Mục của set đang tập ở trên, của cả buổi ở dưới.
              // Tập hai người thì đồng hồ nghỉ chạy cả khi tới lượt mình: vẫn phải đặt được superset, FST-7, RPE.
              if !showsTable, restTimer == nil || duoOn && duoOwedKey == nil, let row = WorkoutFocus.next(controller.rows, controller.progress, pinned: pinned) {
                focusMenu(row)
              }
              if !controller.isLogged, !controller.plan.rows.isEmpty {
                Button {
                  withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { tableLayout.toggle() }
                } label: {
                  Label(
                    String(localized: tableLayout ? "ws.layout.focus" : "ws.layout.table"),
                    systemImage: tableLayout ? "rectangle.portrait" : "list.bullet")
                }
              }
              // Kéo thả thứ tự bài như Apple Music (19/10); xoá bài khỏi buổi (16/12).
              if controller.canReorder, !WorkoutFocus.exercises(controller.rows, controller.progress).isEmpty {
                Button {
                  reordering = true
                } label: {
                  Label(String(localized: "ws.editList"), systemImage: "list.bullet.indent")
                }
              }
              if let buddies, buddies.sharesWithSomeone, !controller.isLogged, controller.plan.date == today {
                let hidden = buddies.privateSession == controller.key
                Button {
                  Task { try? await buddies.setPrivate(!hidden, BuddyStatus(controller), session: controller.key) }
                } label: {
                  Label(String(localized: "buddy.private"), systemImage: hidden ? "checkmark" : "eye.slash")
                }
                .accessibilityAddTraits(hidden ? .isSelected : [])
              }
              if !controller.isLogged {
                // Kiểu công tắc chung của app (`InkAccentSwitch`) không dùng được trong menu: mục này vỡ thành ba
                // dòng mờ, không bấm được (thấy 23/12). `.automatic` trả lại dấu ✓ của hệ thống.
                Toggle(isOn: $keepAwake) { Label("ws.keepAwake", systemImage: "sun.max") }.toggleStyle(.automatic)
              }
              if let onOpenHistory {
                Button(action: onOpenHistory) {
                  Label(String(localized: "history.title"), systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                }
              }
            } label: {
              Image(systemName: "ellipsis").barIcon()
            }
            .accessibilityLabel(Text("ws.more"))
          }
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button(String(localized: "workout.done")) {
            Task { await flushWrites() }
            focusedField = nil
          }
        }
      }
    }
    // Rời tiền cảnh (vào nền, bị kill sau đó): chữ đang chờ debounce phải
    // tới controller ngay, không đợi hết 0.6 s.
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await flushWrites() } }
    }
    // Cùng chỗ trên màn nhưng là buổi khác (sang ngày mới, kế hoạch đổi):
    // bộ đệm thuộc buổi cũ — bỏ, để ô đọc `progress` của buổi mới.
    .onChange(of: ObjectIdentifier(controller)) { _, _ in
      for task in pendingWrites.values { task.cancel() }
      pendingWrites.removeAll()
      weightTexts.removeAll()
      repsTexts.removeAll()
    }
    .alert(
      String(localized: "workout.finishError.title"),
      isPresented: Binding(
        get: { finishMessage != nil },
        set: { if !$0 { finishMessage = nil } }
      )
    ) {
      Button(String(localized: "workout.ok")) { finishMessage = nil }
    } message: {
      Text(finishMessage ?? "")
    }
    .alert(
      String(localized: "workout.untick.title"),
      isPresented: Binding(get: { untickTarget != nil }, set: { if !$0 { untickTarget = nil } }),
      presenting: untickTarget
    ) { row in
      Button(String(localized: "common.cancel"), role: .cancel) {}
      Button(String(localized: "workout.untick.confirm"), role: .destructive) {
        Task { await removeLogged(row) }
      }
    } message: { _ in
      Text(String(localized: "workout.untick.message"))
    }
    .alert(
      String(localized: "workout.finishEarly.title"),
      isPresented: Binding(get: { earlyFinishLeft != nil }, set: { if !$0 { earlyFinishLeft = nil } }),
      presenting: earlyFinishLeft
    ) { _ in
      Button(String(localized: "workout.finishEarly.keepGoing"), role: .cancel) {}
      Button(String(localized: "workout.finishEarly.confirm")) { Task { await doFinish() } }
    } message: { left in
      Text(left == 1 ? String(localized: "workout.finishEarly.message.one") : String(localized: "workout.finishEarly.message \(left)"))
    }
    // Chốt / nối thêm chỉ rung SAU khi thành công (`successTick` tăng sau
    // `doAppend`/`doFinish`) — rung `.success` cho trạng thái trung gian là sai.
    .dsHaptic(.workoutCompleted, trigger: successTick)
  }

  // MARK: - Nội dung buổi tập

  private var workoutContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if controller.unsaved != nil {
          unsavedBanner
        }
        if let removal {
          undoBar(removal)
        }
        SyncStrip(status: outboxStatus)
        if controller.rows.isEmpty {
          emptyView
          addExerciseButton
        } else {
          let exercises = WorkoutFocus.exercises(controller.rows, controller.progress)
          let next = WorkoutFocus.next(controller.rows, controller.progress, pinned: pinned)
          SessionProgressHeader(eyebrow: eyebrow, exercises: exercises, current: next.map(WorkoutFocus.exerciseKey), startedAt: clockStart)
            .padding(.horizontal, 4)
          if controller.isLogged, duo.isOn(controller.key), duo.doneSets > 0 { handoffButton }
          buddyStrip
          if let timer = restTimer {
            RestStrip(timer: timer, onAdjust: onAdjustRest, onSkip: onSkipRest, onSetPaused: onSetRestPaused)
              .transition(.move(edge: .top).combined(with: .opacity))
          }
          if duoOn {
            let owed = duo.owed(controller.rows, controller.progress)
            if let row = owed ?? next { duoBar(row, partnerUp: owed != nil) }
            if let owed { OwnStep { duoCard(owed) }.id("duo.\(duo.turns.count)") }
          }
          ForEach(exerciseGroups, id: \.key) { group in
            OwnStep { exerciseCard(group, next: next) }
          }
          addExerciseButton
          finishButton
            .padding(.top, DS.Spacing.sm)
        }
      }
      .padding(DS.Spacing.md)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: editingKey)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: controller.progress.done)
      // Thêm / bỏ bài, thêm set, đổi thứ tự bài và dải nghỉ hiện / ẩn (12/12, mượt như app
      // Claude): trước đây thẻ dưới nhảy một cái; nay trượt bằng lò xo `standard`.
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: controller.rows.map(\.key))
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: restTimer == nil)
    }
    .scrollDismissesKeyboard(.interactively)
  }

  // MARK: - Từng set một (#527, thiết kế lại 14/10)
  //
  // Mặc định: một thẻ lớn cho SET KẾ TIẾP (± thay bàn phím, "Xong set"), thẻ
  // nghỉ thay chỗ nó khi đang nghỉ, "Các bài trong buổi" để nhảy bài. Dạng
  // bảng của RN vẫn ở menu ⋯ và là dạng của buổi đã ghi (gỡ / nối thêm).

  private var today: LocalDate { flow?.today.today ?? LocalDate(SystemWallClock().nowMillis(), in: .current) }

  /// Ngày chưa tới mà chưa ghi: chỉ xem trước.
  @Environment(\.opensAsPage) private var asPage

  private var isPreview: Bool {
    controller.isFuture && !controller.isLogged && !controller.plan.rows.isEmpty
  }

  private var showsTable: Bool {
    !isPreview && (tableLayout || controller.isLogged || controller.rows.isEmpty)
  }

  private var sessionContent: some View {
    layoutContent
      .dsHaptic(.setCompleted, trigger: duo.doneSets)
      .sheet(isPresented: $showsHandoff) {
        HandoffSheet(
          partner: partnerName,
          handoff: BuddyHandoff(
            duo, rows: controller.rows, workout: controller.plan.templateName,
            at: controller.startedAt ?? SystemWallClock().nowMillis()))
      }
      .onAppear(perform: loadDuo)
      .onChange(of: duoOwedKey) { old, new in
        // Thẻ đổi người ngay dưới tay: người dùng VoiceOver cần nghe tới lượt ai.
        guard duoOn, old != new else { return }
        let turn = duo.name.isEmpty ? String(localized: "duo.turn.partner") : String(localized: "duo.turn \(duo.name)")
        AccessibilityNotification.Announcement(new == nil ? String(localized: "duo.turn.you") : turn).post()
      }
      .alert(String(localized: "duo.rename.title"), isPresented: $renamingPartner) {
        TextField(String(localized: "duo.partner"), text: $partnerDraft)
        Button(String(localized: "common.cancel"), role: .cancel) {}
        Button(String(localized: "common.save")) { updateDuo { $0.rename(partnerDraft) } }
      }
  }

  /// Bạn tập đang ở đâu so với mình. Chỉ ở buổi hôm nay đang tập; tập chung một máy thì nhường chỗ cho người bên cạnh.
  @ViewBuilder private var buddyStrip: some View {
    if let buddies, !duoOn, !controller.isLogged, controller.plan.date == today {
      BuddyStrip(book: buddies, mine: BuddyStatus(controller))
    }
  }

  @ViewBuilder private var layoutContent: some View {
    if isPreview {
      OwnStep { previewContent }
    } else if showsTable {
      OwnStep { workoutContent }
    } else {
      OwnStep { focusContent }
    }
  }

  /// Đồng hồ buổi chỉ hiện cho buổi HÔM NAY đang tập (buổi ngày cũ mở lại sau không có nghĩa "đang chạy").
  private var clockStart: EpochMillis? {
    guard controller.plan.date == today, case .active = controller.phase else { return nil }
    return controller.startedAt
  }

  private var eyebrow: String {
    let d = controller.plan.date
    return d == today
      ? String(localized: "wh.eyebrow \(WorkoutsHomeView.longWeekday(d))")
      : WorkoutsHomeView.longDay(d)
  }

  private var previewContent: some View {
    let rows = controller.plan.rows
    let p = controller.progress
    let d = controller.plan.date
    return ScrollView {
      WorkoutPreviewView(
        eyebrow: WorkoutsHomeView.longDay(d),
        name: controller.plan.templateName,
        meta: CountText.session(
          exercises: WorkoutFocus.exercises(rows, p).count, sets: rows.count, minutes: WorkoutFocus.minutes(rows, p)),
        lines: WorkoutFocus.preview(rows, p),
        opensOn: WorkoutsHomeView.longWeekday(d),
        onChange: onChangeWorkout)
      .padding(DS.Spacing.md)
    }
  }

  private var focusContent: some View {
    let rows = controller.rows
    let exercises = WorkoutFocus.exercises(rows, controller.progress)
    let next = WorkoutFocus.next(rows, controller.progress, pinned: pinned)
    let current = next.map(WorkoutFocus.exerciseKey)
    let doneCount = exercises.reduce(0) { $0 + $1.done }
    let workingTotal = exercises.reduce(0) { $0 + $1.total }
    return ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if controller.unsaved != nil { unsavedBanner }
        if let removal { undoBar(removal) }
        SyncStrip(status: outboxStatus)
        SessionProgressHeader(eyebrow: eyebrow, exercises: exercises, current: current, barsOnly: true)
          .padding(.horizontal, 4)
        buddyStrip

        let owed = duoOn ? duo.owed(rows, controller.progress) : nil
        if duoOn, let row = owed ?? next { duoBar(row, partnerUp: owed != nil) }
        if let owed {
          OwnStep { duoCard(owed) }
            .id("duo.\(duo.turns.count)")
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        } else if duoOn, duoEditing, let next {
          OwnStep { duoCard(next, editing: true) }
            .transition(.opacity)
        } else if let timer = restTimer, !duoOn {
          if koaOn {
            // Màn nghỉ có Koa phủ toàn màn (07/11, `KoaRestScreen`); thu nhỏ thì còn dải này, chạm để mở lại.
            RestStrip(timer: timer, onAdjust: onAdjustRest, onSkip: onSkipRest, onSetPaused: onSetRestPaused)
              .contentShape(Rectangle())
              .onTapGesture { restMinimized = false }
              .accessibilityAction(named: Text("koa.rest.expand")) { restMinimized = false }
              .transition(.blurReplace)
          } else {
            // "Koa ló lên" tắt: thẻ vòng tính giờ như trước 07/11 (quãng nghỉ hết giờ đóng ở `body`).
            FocusRestCard(
              timer: timer, next: next.map { nextLine($0) }, record: restRecordNote,
              onAdjust: onAdjustRest, onSkip: onSkipRest, onSetPaused: onSetRestPaused)
            .transition(.blurReplace)
          }
          if let last = WorkoutFocus.lastDone(rows, controller.progress, before: next) {
            justDone(last)
          }
        } else if let next {
          OwnStep { focusCard(next, exercises: exercises) }
            .id(next.key)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
        } else {
          allDoneCard
        }

        if exercises.count > 1 {
          ExerciseQueue(
            exercises: exercises, current: current,
            onPick: { key in
              withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { pinned = key }
            },
            onEdit: { key in
              Task {
                await flushWrites()
                editingGroup = EditTarget(group: key)
              }
            },
            canRemove: { controller.canRemoveExercise(group: $0) },
            onRemove: { confirmRemove($0) },
            canSwap: { !isPreview && controller.canSwapExercise(group: $0) },
            onSwap: { openSwap($0.key) })
        }
        addExerciseButton

        if next != nil, controller.canFinish {
          outlineButton(
            isFinishing ? String(localized: "workout.finishing") : String(localized: "ws.finishEarly \(doneCount) \(workingTotal)")
          ) { requestFinish() }
          .disabled(isFinishing)
          .accessibilityIdentifier("workout.finishEarly")
        }
      }
      .padding(DS.Spacing.md)
      .padding(.bottom, DS.Spacing.lg)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: next?.key)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: restTimer == nil)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: duo)
    }
    .scrollDismissesKeyboard(.interactively)
    // Cộng vùng an toàn dưới: bàn phím lên thì chiều cao này không đổi, hình của bài không co lại.
    .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { pageHeight = $0 }
    // Chạm vào số là bôi đen số cũ: gõ là thay luôn, không phải xoá (Kiệt 27/12: "cho nhập tay").
    .task(id: focusedField) {
      switch focusedField {
      case .weight, .reps:
        try? await Task.sleep(for: .milliseconds(80))
        guard !Task.isCancelled else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
      case .name, nil: break
      }
    }
    // Tick / bỏ tick đều đổi `doneCount` nên cùng rung một tiếng firm
    // (giữ hành vi cũ) — medium 0.7 theo bảng §3, không phải `.success`.
    .dsHaptic(.setCompleted, trigger: doneCount)
  }

  private func focusCard(_ row: PlannedSet, exercises: [WorkoutFocus.Exercise]) -> some View {
    let key = WorkoutFocus.exerciseKey(row)
    let index = exercises.firstIndex { $0.key == key } ?? 0
    let group = (key: key, name: row.exerciseName, rows: index < exercises.count ? exercises[index].rows : [row])
    let ready = WorkoutDay.isReady(row, controller.progress)
    let editable = controller.canEdit(row.key)
    // Gợi ý tạ cho ô trống: set trước của CHÍNH bài này hôm nay, không thì
    // mức tạ (ngoài, không gồm thân) của buổi gần nhất có bài.
    let previous = previousWeight(row, in: group.rows)
    let hint = previous ?? flow?.insights?.history(for: row.exerciseName).last?.bestWeightKg.map { unit.seed($0) } ?? ""
    let shape = DS.Spacing.card
    let together = duoTogether(row)
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 4) {
        focusBadges(row, key: key)
        focusTitle(row, group: group)
        if let members = controller.superset(of: key) {
          let others = members.filter { $0 != key }
            .compactMap { k in exercises.first { $0.key == k }?.name }
          Text(String(localized: "ws.superset.members \(others.formatted(.list(type: .and).locale(.app)))"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .focusHero(focusFigure(row, group: group), stacked: typeSize.isAccessibilitySize || row.adHoc != nil && row.exerciseId == nil)

      VStack(spacing: DS.Spacing.sm) {
        SetStrip(items: stripItems(group.rows, current: row.key), onEdit: isPreview ? nil : {
          Task {
            await flushWrites()
            editingGroup = EditTarget(group: key)
          }
        })
      }

      let weight = weightBinding(for: row)
      HStack(alignment: .top, spacing: DS.Spacing.lg) {
        FocusNumber(
          text: weight, unitLabel: unit.label,
          name: String(localized: "workout.weight.unit \(unit.label)"), editable: editable,
          keyboard: .decimalPad, placeholder: "0", focus: $focusedField, field: .weight(row.key), lead: true
        ) { WorkoutFocus.stepWeight($0, by: $1, unit: unit, hint: hint) }
        FocusNumber(
          text: repsBinding(for: row), unitLabel: String(localized: "ws.reps.unit"),
          name: String(localized: "workout.reps"), editable: editable,
          keyboard: .numbersAndPunctuation, placeholder: String(max(0, row.reps)), focus: $focusedField, field: .reps(row.key)
        ) { WorkoutFocus.stepReps($0, by: $1) }
        .frame(width: 124)
      }
      .fixedSize(horizontal: false, vertical: true)

      // Bạn tập vừa dùng thanh đòn: cần tháo / lắp gì để về mức của mình.
      if !platesBesideFigure, let change = duoPlatesForMe(row, text: weight.wrappedValue) { plateLine(change) }
      if together { partnerLine(row) }

      VStack(spacing: 0) {
        // Ô trống mà set trước hôm nay có tạ: một chạm để lấy lại mức ấy. Không điền ngầm — ô trống là bodyweight,
        // ghi 0 kg; chữ mờ "15" sẽ nói dối.
        if weight.wrappedValue.isEmpty, previous != nil, !hint.isEmpty, editable {
          Button {
            weight.wrappedValue = hint
          } label: {
            Label(
              String(localized: "ws.usePrevious \(NumberInput.display(hint, decimalSeparator: decimalSeparator)) \(unit.label)"),
              systemImage: "arrow.uturn.backward")
              .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
        if let flow, let insights = flow.insights {
          // "Lần trước" (Kiệt 17/12, giữ lại 27/12): chạm = điền tạ + rep của lần trước; phần trăm mở tiến bộ của bài.
          ExerciseProgressRow(
            insights: insights, today: flow.today, name: row.exerciseName,
            onUse: editable ? { kg, reps in fillFromLast(row, kg: kg, reps: reps) } : nil)
        }
      }

      if let drops = controller.progress.drops[row.key], !drops.isEmpty {
        DropSetRows(
          drops: drops, unitLabel: unit.label, editable: editable,
          onChange: { i, w, r in Task { await controller.updateDrop(i, of: row.key, weightText: w, repsText: r) } },
          onRemove: { i in Task { await controller.removeDrop(i, of: row.key) } })
      }

      VStack(spacing: 4) {
        Button {
          guard takeDuoTurn() else { return }
          Task {
            focusedField = nil
            await flushWrites()
            // Ghi cho bạn tập trước: nếu không, thẻ "tới lượt" nháy lên giữa hai bước.
            if together { finishPartner(row) }
            await controller.toggle(row.key)
            if together, controller.progress.done[row.key] != true { updateDuo { $0.undo() } }
            // "Hỏi RPE sau mỗi set" (mặc định tắt): mở màn RPE cho set vừa xong.
            if askRpeEachSet, controller.progress.done[row.key] == true { rpeTarget = RpeTarget(key: row.key) }
          }
        } label: {
          Text(String(localized: together ? "duo.done.both" : "ws.doneSet"))
        }
        .buttonStyle(.wideTinted(WorkoutsHomeView.accent))
        .disabled(!ready || !editable)
        .accessibilityLabel(Text(tickLabel(row, performed: controller.performed(row), done: false, ready: ready)))
        .accessibilityIdentifier("workout.doneSet")

        // Hai việc hay dùng ngay dưới nút chính; phần còn lại ở nút ⋯ trên thanh tiêu đề (`focusMenu`).
        let pair = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        pair {
          Menu {
            restItems(row)
          } label: {
            quietLabel(String(localized: "ws.rest.chip \(WorkoutDay.restSeconds(row, controller.progress))"), systemImage: "timer")
          }
          .accessibilityLabel(Text(String(localized: "workout.rest")))
          .accessibilityValue(Text(verbatim: "\(WorkoutDay.restSeconds(row, controller.progress)) s"))
          if group.rows.count < WorkoutPlanning.maxSets {
            Button {
              Task {
                await flushWrites()
                await controller.addSet(toGroup: key)
              }
            } label: {
              quietLabel(String(localized: "ws.addSet"), systemImage: "plus")
            }
            .buttonStyle(.plain)
            .disabled(!editable)
          }
          if !duoOn, editable {
            Button {
              updateDuo { $0.start(controller.key, rows: controller.rows, progress: controller.progress) }
            } label: {
              quietLabel(String(localized: "duo.start"), systemImage: "person.2")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("duo.start.a11y"))
            .accessibilityIdentifier("workout.duo")
          }
        }
      }
    }
    .padding(shape)
    .background(alignment: .top) {
      let figure = focusFigure(row, group: group)
      AmbientLight(reach: figure.height, warmth: figure.progress)
    }
    .studioCard(glow: false)
    .task(id: row.key) { remindNotes(row, group: key) }
  }

  // MARK: - Tập hai người

  private var duoOn: Bool { !controller.isLogged && duo.isOn(controller.key) }
  private var partnerName: String { duo.name.isEmpty ? String(localized: "duo.partner") : duo.name }
  private var duoOwedKey: String? { duoOn ? duo.owed(controller.rows, controller.progress)?.key : nil }
  static func duoStoreKey(_ userId: String) -> String { "ascnd.duo.\(userId)" }
  private var duoStoreKey: String? { services?.session.session.map { Self.duoStoreKey($0.userId) } }

  private func loadDuo() {
    duo = duoStoreKey.flatMap { UserDefaults.standard.data(forKey: $0) }
      .flatMap { try? JSONDecoder().decode(DuoWorkout.self, from: $0) } ?? DuoWorkout()
    // Buổi ghi xong thì giữ lượt của bạn tập để còn mở lại mã QR. Làm lại từ đầu trong cùng ngày: lượt cũ của bạn tập không còn đúng.
    guard duo.isOn(controller.key) else { return }
    if !controller.isLogged, !duo.turns.isEmpty, !controller.progress.done.values.contains(true) {
      updateDuo { $0.start(controller.key, rows: controller.rows, progress: controller.progress) }
    }
  }

  /// Hai nút "xong set" nằm đúng một chỗ: bấm đúp không được tính cho cả hai người.
  private func takeDuoTurn() -> Bool {
    guard duoOn else { return true }
    guard Date().timeIntervalSince(duoTurnAt) > 0.6 else { return false }
    duoTurnAt = Date()
    return true
  }

  private func updateDuo(_ change: (inout DuoWorkout) -> Void) {
    change(&duo)
    duoTexts = DuoTexts()
    if let key = duoStoreKey, let data = try? JSONEncoder().encode(duo) { UserDefaults.standard.set(data, forKey: key) }
  }

  private func duoTogether(_ row: PlannedSet) -> Bool { duoOn && duo.isTogether(row, equipment: equipment(row)) }

  /// Mức của chủ máy ở hàng này: chỗ bắt đầu khi bạn tập chưa có mức riêng.
  private func partnerLoad(_ row: PlannedSet) -> DuoWorkout.Load {
    duo.load(
      for: DuoWorkout.memoryKey(row, warmup: number(row).warmup),
      mine: DuoWorkout.Load(
        kg: controller.performed(row).weightKg,
        reps: controller.progress.repsText[row.key] ?? NumberInput.plannedReps(row.reps)))
  }

  private func finishPartner(_ row: PlannedSet) {
    let load = partnerLoad(row)
    updateDuo {
      $0.finish(WorkoutFocus.exerciseKey(row), load, memory: DuoWorkout.memoryKey(row, warmup: number(row).warmup))
    }
  }

  /// Tập cùng lúc: mức của bạn tập nằm gọn một dòng, chạm để sửa.
  private func partnerLine(_ row: PlannedSet) -> some View {
    let load = partnerLoad(row)
    return Button {
      focusedField = nil
      duoEditing = true
    } label: {
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: partnerName)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(verbatim: partnerLoadText(load))
          .fontWeight(.semibold)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Spacer(minLength: 0)
        Image(systemName: "pencil")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .font(DS.TextStyle.body.monospacedDigit())
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint(Text("ws.edit"))
    .accessibilityIdentifier("duo.partnerLine")
  }

  private func duoBar(_ row: PlannedSet, partnerUp: Bool) -> some View {
    let together = duoTogether(row)
    return DuoBar(
      partner: duo.name, up: partnerUp ? .partner : together ? .both : .me, rest: restTimer, canUndo: duo.canUndo,
      together: together, allTogether: duo.allTogether == true,
      onTogether: { on in
        duoEditing = false
        updateDuo { $0.setTogether(on, row) }
      },
      onAllTogether: { on in
        duoEditing = false
        updateDuo { $0.setAllTogether(on) }
      },
      onRename: {
        partnerDraft = duo.name
        renamingPartner = true
      },
      onUndo: { updateDuo { $0.undo() } }, onHandoff: duo.doneSets > 0 ? { showsHandoff = true } : nil,
      onStop: { updateDuo { $0.stop() } })
  }

  private func usesBarbell(_ row: PlannedSet) -> Bool { equipment(row) == .barbell }

  private func equipment(_ row: PlannedSet) -> Equipment? {
    let library = flow?.library?.exercises ?? []
    let found = library.first { $0.id == row.exerciseId } ?? library.first { $0.name == row.exerciseName }
    return Equipment.canonical(found?.equipment)
  }

  private func amount(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

  /// Bánh đang trên thanh đòn sau set của chủ máy; có drop set thì là lần hạ tạ cuối. `nil`: mức tạ không chia được
  /// bằng bánh có sẵn, nên không biết đang lắp gì và không đoán.
  private func platesOfMine(_ row: PlannedSet) -> [Double]? {
    let drop = controller.progress.drops[row.key]?.last.flatMap { amount($0.weightText) }
    return (drop ?? amount(controller.progress.weightText[row.key] ?? unit.seed(controller.performed(row).weightKg)))
      .flatMap { BarLoad.perSide($0, unit: unit) }
  }

  /// Chỉ nói khi bạn tập đã có lượt ở bài này (kể cả bỏ lượt: lúc ấy thanh đòn còn tạ của mình).
  private func duoPlatesForMe(_ row: PlannedSet, text: String) -> BarLoad.Change? {
    guard duoOn, !duoTogether(row), usesBarbell(row), let want = amount(text) else { return nil }
    let key = WorkoutFocus.exerciseKey(row)
    guard let done = rowsOfExercise(row).last(where: { controller.progress.done[$0.key] == true }) else { return nil }
    let mine = platesOfMine(done)
    guard let theirs = duo.last(key) else { return mine.flatMap { BarLoad.change(from: $0, to: want, unit: unit) } }
    guard let total = amount(unit.seed(theirs.kg)),
      let bar = mine.map({ BarLoad.change(from: $0, to: total, unit: unit)?.after }) ?? BarLoad.perSide(total, unit: unit)
    else { return nil }
    return BarLoad.change(from: bar, to: want, unit: unit)
  }

  /// Cột trái cạnh nhân vật đủ chỗ cho dòng tháo lắp; máy thấp hay chữ trợ năng thì nằm dưới các con số.
  private var platesBesideFigure: Bool { pageHeight >= 700 && !typeSize.isAccessibilitySize }

  private func plateLine(_ change: BarLoad.Change) -> some View {
    Label {
      Text(verbatim: change.text(unit))
        .contentTransition(.numericText())
        .minimumScaleFactor(0.8)
    } icon: {
      Image(systemName: change.isEmpty ? "checkmark" : "arrow.left.arrow.right")
        .foregroundStyle(WorkoutsHomeView.accent)
    }
    .font(DS.TextStyle.body.weight(.semibold))
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// Thẻ của bạn tập: cùng bố cục với thẻ của mình, chỉ một việc phải làm là "xong set".
  private func duoCard(_ row: PlannedSet, editing: Bool = false) -> some View {
    let key = WorkoutFocus.exerciseKey(row)
    let n = number(row)
    let memory = DuoWorkout.memoryKey(row, warmup: n.warmup)
    let load = partnerLoad(row)
    let kgText = (duoTexts.key == row.key ? duoTexts.kg : nil) ?? unit.seed(load.kg)
    let repsText = (duoTexts.key == row.key ? duoTexts.reps : nil) ?? load.reps
    let barbell = usesBarbell(row) && !editing && !duoTogether(row)
    let now = barbell ? platesOfMine(row) : nil
    let want = barbell ? amount(kgText) : nil
    let change = now.flatMap { now in want.flatMap { BarLoad.change(from: now, to: $0, unit: unit) } }
    // Cùng nhân vật, cùng cỡ, cùng đèn với thẻ của mình.
    let figure = focusFigure(row, group: (key: key, name: row.exerciseName, rows: rowsOfExercise(row)))
    let title = VStack(alignment: .leading, spacing: 4) {
        Text(
          editing ? partnerName
            : duo.name.isEmpty ? String(localized: "duo.turn.partner") : String(localized: "duo.turn \(duo.name)"))
          .font(DS.TextStyle.largeTitle)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(2)
          .minimumScaleFactor(0.7)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: "\(row.exerciseName) · " + (n.warmup ? String(localized: "ws.warmup") : "Set \(n.n)/\(n.of)"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      if change == nil {
        title.focusHero(figure, stacked: typeSize.isAccessibilitySize)
        // Không biết thanh đòn đang có gì thì chỉ nói mỗi bên cần bao nhiêu.
        if let want, let side = BarLoad.perSide(want, unit: unit).flatMap({ BarLoad.Change(loaded: $0).side(unit) }) {
          Text(verbatim: side).font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
        }
      } else {
        title
      }
      if let change {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
          BarbellEnd(from: now ?? [], change: change, height: pageHeight < 700 ? 120 : 158)
            .padding(.trailing, -DS.Spacing.card)
          VStack(alignment: .leading, spacing: 2) {
            plateLine(change)
            if let side = change.side(unit) {
              Text(verbatim: side)
                .font(DS.TextStyle.footnote.monospacedDigit())
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
        }
      }
      HStack(alignment: .top, spacing: DS.Spacing.lg) {
        FocusNumber(
          text: duoBinding(row, \.kg, kgText), unitLabel: unit.label,
          name: String(localized: "workout.weight.unit \(unit.label)"), editable: true, keyboard: .decimalPad,
          placeholder: "0", focus: $focusedField, field: .weight("duo"), lead: true
        ) { WorkoutFocus.stepWeight($0, by: $1, unit: unit) }
        FocusNumber(
          text: duoBinding(row, \.reps, repsText), unitLabel: String(localized: "ws.reps.unit"),
          name: String(localized: "workout.reps"), editable: true, keyboard: .numbersAndPunctuation,
          placeholder: String(max(0, row.reps)), focus: $focusedField, field: .reps("duo")
        ) { WorkoutFocus.stepReps($0, by: $1) }
        .frame(width: 124)
      }
      .fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 4) {
        Button {
          guard takeDuoTurn() else { return }
          focusedField = nil
          let new = DuoWorkout.Load(kg: unit.toKg(amount(kgText) ?? 0), reps: repsText)
          if editing { duoEditing = false }
          updateDuo { if editing { $0.remember(new, memory: memory) } else { $0.finish(key, new, memory: memory) } }
        } label: {
          Text(editing ? String(localized: "common.save") : duo.name.isEmpty ? String(localized: "duo.done.partner") : String(localized: "duo.done \(duo.name)"))
        }
        .buttonStyle(.wideTinted(WorkoutsHomeView.accent))
        .accessibilityIdentifier("duo.doneSet")
        if !editing {
          Button { if takeDuoTurn() { updateDuo { $0.skip(key) } } } label: {
            quietLabel(String(localized: "duo.skip"), systemImage: "forward.end")
          }
          .buttonStyle(.plain)
        }
      }
    }
    .padding(DS.Spacing.card)
    .background(alignment: .top) { AmbientLight(reach: figure.height, warmth: figure.progress) }
    .studioCard(glow: false)
  }

  private func duoBinding(_ row: PlannedSet, _ field: WritableKeyPath<DuoTexts, String?>, _ shown: String)
    -> Binding<String>
  {
    Binding(
      get: { NumberInput.display(shown, decimalSeparator: decimalSeparator) },
      set: { new in
        if duoTexts.key != row.key { duoTexts = DuoTexts(key: row.key) }
        duoTexts[keyPath: field] = field == \.kg ? filteredDecimal(new) : new
      })
  }

  private func quietLabel(_ text: String, systemImage: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: systemImage)
      Text(verbatim: text)
    }
    .font(DS.TextStyle.footnote.weight(.semibold))
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .lineLimit(1)
    .frame(maxWidth: .infinity, minHeight: 44)
    .contentShape(Rectangle())
  }

  /// Nhãn của set đang tập: khởi động, FST-7, ghi chú, superset. Không có gì thì không chiếm chỗ.
  @ViewBuilder private func focusBadges(_ row: PlannedSet, key: String) -> some View {
    let warm = controller.isWarmup(row.key)
    let note = !(controller.progress.note[row.key] ?? "").isEmpty
    let superset = controller.superset(of: key) != nil
    if warm || note || superset || controller.isFST7(key) {
      HStack(spacing: DS.Spacing.sm) {
        if warm {
          Text(String(localized: "ws.warmup"))
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Color.readinessYellow.swiftUI)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(DS.Color.readinessYellow.swiftUI.opacity(0.14), in: Capsule())
        }
        if controller.isFST7(key) { TechniqueBadge(text: "FST-7") }
        if superset { TechniqueBadge(text: String(localized: "ws.superset"), tint: DS.Color.metricRose.swiftUI) }
        if note {
          Button {
            noteTarget = NoteTarget(key: row.key, exercise: row.exerciseName, title: noteTitle(row))
          } label: {
            Image(systemName: "note.text")
              .font(DS.TextStyle.caption.weight(.semibold))
              .foregroundStyle(DS.Color.foreground.swiftUI)
          }
          .buttonStyle(TapTargetStyle(alignment: .leading))
          .accessibilityLabel(Text(String(localized: "ws.note.title")))
        }
      }
    }
  }

  /// Tên bài và dòng "Ngực · Tạ đòn · RPE 8". Bài gõ tay thì tên là ô sửa được như cũ.
  @ViewBuilder private func focusTitle(
    _ row: PlannedSet, group: (key: String, name: String, rows: [PlannedSet])
  ) -> some View {
    if let id = row.adHoc, row.exerciseId == nil || flow?.guides == nil {
      adHocHeader(id, name: group.name)
    } else {
      let lang = MuscleGroup.Language(locale: locale)
      let thumb = flow?.guides?.thumbnail(exerciseId: row.exerciseId, name: group.name, lang: lang)
      let title = VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: group.name)
          .font(DS.TextStyle.largeTitle)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .lineLimit(4)
          .minimumScaleFactor(0.7)
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: [thumb?.meta, "RPE \(rpeValue(row))"].compactMap { $0 }.joined(separator: " · "))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Spacer(minLength: DS.Spacing.sm)
        if platesBesideFigure, let change = duoPlatesForMe(row, text: weightBinding(for: row).wrappedValue) {
          plateLine(change)
          Spacer(minLength: DS.Spacing.sm)
        }
        techniqueButton(row, group: group, known: thumb != nil)
      }
      .loadTask(id: group.key) {
        if let library = flow?.library, !library.loaded { await library.load() }
      }
      if let guides = flow?.guides {
        title.modifier(guideSheets(group, first: row, guides: guides, lang: lang))
      } else {
        title
      }
    }
  }

  private func focusMuscles(_ row: PlannedSet) -> [MuscleGroup] {
    let library = flow?.library?.exercises ?? []
    let found = library.first { $0.id == row.exerciseId } ?? library.first { $0.name == row.exerciseName }
    return (found?.muscles ?? []).filter { $0 != .cardio }
  }

  /// Hình của bài: người đứng tạo dáng, sáng nhóm cơ của bài.
  private func focusFigure(
    _ row: PlannedSet, group: (key: String, name: String, rows: [PlannedSet])
  ) -> FocusArtView {
    let art = WorkoutArt.poseImage(muscles: focusMuscles(row))
    // Máy thấp thì hình nhỏ lại: nút "Xong set" luôn nằm trong màn.
    // Tập hai người: chỉ máy thấp mới nhường chỗ cho thanh "ai đang tập".
    let height: CGFloat = pageHeight < 700 ? (duoOn ? 128 : 168) : pageHeight < 800 ? 214 : 262
    let done = group.rows.filter { controller.progress.done[$0.key] == true }.count
    return FocusArtView(image: art, height: height, progress: Double(done) / Double(max(1, group.rows.count)))
  }

  /// Nút "Kỹ thuật" dưới tên bài: 3D trước; trong trình xem 3D có nút sách sang trang hướng dẫn đầy đủ.
  @ViewBuilder private func techniqueButton(
    _ row: PlannedSet, group: (key: String, name: String, rows: [PlannedSet]), known: Bool
  ) -> some View {
    let has3D = has3DDemo(group.name)
    if has3D || known {
      Button {
        let target = GuideTarget(key: group.key, exerciseId: row.exerciseId, name: group.name)
        if has3D { demoTarget = target } else { guideTarget = target }
      } label: {
        Text(String(localized: "ws.technique.open"))
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize()
          .padding(.horizontal, 14)
          .frame(minHeight: 36)
          .background(DS.Color.foreground.swiftUI.opacity(0.07), in: Capsule())
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(TodayPressStyle())
      .accessibilityLabel(Text(String(localized: "eg.open.a11y \(group.name)")))
      .accessibilityIdentifier("workout.demo3d")
    }
  }

  /// "80 kg × 5"; bài không tạ chỉ ghi "10 reps" (bài giữ thì "45s").
  private func partnerLoadText(_ load: DuoWorkout.Load) -> String {
    guard load.kg <= 0 else {
      return "\(NumberInput.display(unit.seed(load.kg), decimalSeparator: decimalSeparator)) \(unit.label) × \(load.reps)"
    }
    return Int(load.reps).map { String(localized: "xi.reps.other \($0)") } ?? load.reps
  }

  private func stripItems(_ rows: [PlannedSet], current: String) -> [SetStrip.Item] {
    rows.map { r in
      let n = number(r)
      let p = controller.performed(r)
      let reps = p.durationSec.map { "\($0)s" } ?? "\(p.reps)"
      let load = p.weightKg > 0
        ? NumberInput.display(unit.seed(p.weightKg), decimalSeparator: decimalSeparator) + " × " + reps
        : (p.durationSec == nil ? String(localized: "xi.reps.other \(p.reps)") : reps)
      return SetStrip.Item(
        id: r.key, value: load,
        title: n.warmup ? String(localized: "ws.strip.warmup") : String(localized: "ws.note.setN \(n.n)"),
        done: controller.progress.done[r.key] == true, current: r.key == current)
    }
  }

  /// Dưới tên buổi: đồng hồ và số set đã xong. Buổi của ngày khác thì ghi ngày, để không nhầm với hôm nay.
  private var sessionTitle: some View {
    let exercises = WorkoutFocus.exercises(controller.rows, controller.progress)
    let done = exercises.reduce(0) { $0 + $1.done }, total = exercises.reduce(0) { $0 + $1.total }
    return VStack(spacing: 1) {
      Text(verbatim: controller.plan.templateName)
        .font(.headline)
        .lineLimit(1)
      HStack(spacing: 6) {
        if let clockStart {
          WorkoutClock(startedAt: clockStart)
            .labelStyle(.titleOnly)  // trong thanh tiêu đề, nhãn mặc định chỉ còn biểu tượng
        } else if controller.plan.date != today {
          Text(verbatim: WorkoutsHomeView.longDay(controller.plan.date))
        }
        Text(String(localized: "ws.sets.progress \(done) \(total)"))
      }
      .font(DS.TextStyle.mono(.caption))
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .lineLimit(1)
    }
    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  /// Mục của set đang tập trong nút ⋯ trên thanh tiêu đề.
  @ViewBuilder private func focusMenu(_ row: PlannedSet) -> some View {
    let editable = controller.canEdit(row.key)
    Section {
      Button {
        Task {
          await flushWrites()
          rpeTarget = RpeTarget(key: row.key)
        }
      } label: {
        Label(String(localized: "ws.rpe.menu \(rpeValue(row))"), systemImage: "gauge.with.needle")
      }
      .disabled(!editable && !controller.canRemove(row.key))
      Group {
        techniqueItems(
          row, group: WorkoutFocus.exerciseKey(row), exercises: WorkoutFocus.exercises(controller.rows, controller.progress))
      }
      .disabled(!editable)
    }
  }

  @ViewBuilder private func restItems(_ row: PlannedSet) -> some View {
    ForEach([30, 60, 90, 120, 180, 300], id: \.self) { s in
      Button("\(s)s") {
        Task { await controller.setRest(s, for: row.key) }
      }
    }
  }

  private func noteTitle(_ row: PlannedSet) -> String {
    let n = number(row)
    let set = n.warmup ? String(localized: "ws.warmup") : String(localized: "ws.note.setN \(n.n)")
    return "\(row.exerciseName) · \(set)"
  }

  /// Set làm việc đầu của bài mà lần trước có ghi chú: hiện lời nhắc (một lần mỗi bài).
  private func remindNotes(_ row: PlannedSet, group: String) {
    guard !isPreview, !reminded.contains(group), controller.progress.done[row.key] != true else { return }
    let n = number(row)
    guard !n.warmup, n.n == 1 else { return }
    guard let notes = flow?.performance.last(for: row.exerciseName)?.notes, !notes.isEmpty else { return }
    reminded.insert(group)
    reminder = NoteReminder(key: row.key, exercise: row.exerciseName, notes: notes, title: noteTitle(row))
  }

  /// "+ Set" và menu ⋯ của set đang mở: khởi động, ghi chú, drop set, FST-7, superset.
  @ViewBuilder private func techniqueRow(
    _ row: PlannedSet, group: String, exercises: [WorkoutFocus.Exercise], editable: Bool, setCount: Int,
    swap: Bool
  ) -> some View {
    if setCount < WorkoutPlanning.maxSets {
      Button {
        Task {
          await flushWrites()
          await controller.addSet(toGroup: group)
        }
      } label: {
        chip(String(localized: "ws.addSet.short"), systemImage: "plus", on: false)
      }
      .buttonStyle(.plain)
      .disabled(!editable)
      .accessibilityLabel(Text(String(localized: "ws.addSet")))
    }
    // Thay bài (WRK-03): một chạm mở gợi ý, một chạm chọn — máy bận không
    // phải xoá + thêm từ đầu. Chỉ biểu tượng cho vừa hàng chip; chữ đầy đủ
    // ở menu ⋯ và VoiceOver.
    if swap, !isPreview, controller.canSwapExercise(group: group) {
      Button {
        openSwap(group)
      } label: {
        Image(systemName: "arrow.left.arrow.right")
          .font(.body.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
          .frame(width: 44, height: 36)
          .background(WorkoutsHomeView.accent.opacity(0.14), in: Capsule())
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "ws.swap.action \(row.exerciseName)")))
      .accessibilityIdentifier("workout.swapExercise")
    }
    Spacer(minLength: 0)
    Menu {
      techniqueItems(row, group: group, exercises: exercises)
    } label: {
      Image(systemName: "ellipsis")
        .font(.body.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(width: 44, height: 36)
        .background(DS.Color.secondary.swiftUI, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .disabled(!editable)
    .accessibilityLabel(Text(String(localized: "ws.more")))
  }

  /// Mục trong menu ⋯ của một set: thay bài, khởi động, ghi chú, drop set, FST-7, superset.
  @ViewBuilder private func techniqueItems(
    _ row: PlannedSet, group: String, exercises: [WorkoutFocus.Exercise]
  ) -> some View {
    let hasNote = !(controller.progress.note[row.key] ?? "").isEmpty
    let warm = controller.isWarmup(row.key)
    let drops = controller.progress.drops[row.key]?.count ?? 0
    let members = controller.superset(of: group)
    let partners = exercises.filter { $0.key != group && !(members?.contains($0.key) ?? false) }
    let fst7 = controller.isFST7(group)
    if !isPreview, controller.canSwapExercise(group: group) {
      Button {
        openSwap(group)
      } label: {
        Label(String(localized: "ws.swap.menu"), systemImage: "arrow.left.arrow.right")
      }
    }
    Button {
      Task { await controller.toggleWarmup(row.key) }
    } label: {
      Label(String(localized: "ws.warmup.mark"), systemImage: warm ? "checkmark" : "flame")
    }
    Button {
      noteTarget = NoteTarget(key: row.key, exercise: row.exerciseName, title: noteTitle(row))
    } label: {
      Label(
        String(localized: hasNote ? "ws.note.edit" : "ws.note.add"),
        systemImage: hasNote ? "note.text" : "square.and.pencil")
    }
    Section(String(localized: "ws.technique.section")) {
      Button {
        Task { await controller.addDrop(to: row.key) }
      } label: {
        // Dòng thứ hai của mục trong menu: lời giải thích chỉ nói về drop set, không phải cả nhóm.
        Text(String(localized: "ws.drop.add"))
        Text(String(localized: "ws.drop.hint"))
        Image(systemName: "arrow.turn.down.right")
      }
      .disabled(warm || drops >= SetTechniques.maxDrops)
      // Nút, không phải Toggle: Toggle trong Menu của iOS 26 hiện mờ như bị tắt (Kiệt 17/12).
      Button {
        Task { await controller.setFST7(!fst7, for: group) }
      } label: {
        Label(
          String(localized: fst7 ? "ws.fst7.off" : "ws.fst7.toggle"),
          systemImage: fst7 ? "xmark.circle" : "7.circle")
      }
      if !partners.isEmpty, (members?.count ?? 0) < SetTechniques.maxSupersetSize {
        Menu {
          ForEach(partners, id: \.key) { e in
            Button(e.name) { Task { await controller.makeSuperset(group, with: e.key) } }
          }
        } label: {
          Label(String(localized: "ws.superset.with"), systemImage: "link")
        }
      }
      if members != nil {
        Button(role: .destructive) {
          Task { await controller.leaveSuperset(group) }
        } label: {
          Label(String(localized: "ws.superset.leave"), systemImage: "xmark")
        }
      }
    }
  }

  /// Chạm dòng "Lần trước": điền tạ (theo đơn vị đang xem) và rep của set tốt nhất lần trước.
  private func fillFromLast(_ row: PlannedSet, kg: Double?, reps: Int?) {
    if let kg, kg > 0 { weightBinding(for: row).wrappedValue = unit.seed(kg) }
    if let reps, reps > 0 { repsBinding(for: row).wrappedValue = String(reps) }
  }

  private func chip(_ text: String, systemImage: String, on: Bool) -> some View {
    HStack(spacing: 5) {
      Image(systemName: systemImage)
      Text(verbatim: text)
    }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .fixedSize()
      .foregroundStyle(on ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI)
      .padding(.horizontal, DS.Spacing.sm)
      .frame(minHeight: 36)
      .background(on ? WorkoutsHomeView.accent.opacity(0.14) : DS.Color.secondary.swiftUI, in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }

  /// "15 kg × 10" / "45s" / "10 reps" — chữ đọc của một set.
  private func setText(_ row: PlannedSet) -> String {
    let p = controller.performed(row)
    let reps = p.durationSec.map { "\($0)s" } ?? "\(p.reps)"
    guard p.weightKg > 0 else { return p.durationSec == nil ? String(localized: "xi.reps.other \(p.reps)") : reps }
    return "\(unit.localizedLoad(p.weightKg, locale: locale) ?? unit.load(p.weightKg)) × \(reps)"
  }

  private func nextLine(_ row: PlannedSet) -> String {
    let n = number(row)
    let line = n.warmup
      ? String(localized: "ws.rest.nextWarmup \(row.exerciseName) \(n.n)")
      : String(localized: "ws.rest.nextLine \(row.exerciseName) \(n.n) \(n.of)")
    // FST-7: nghỉ ngắn để giãn cơ, uống nước (Hany Rambod).
    let cue = !n.warmup && controller.isFST7(WorkoutFocus.exerciseKey(row))
      ? " · " + String(localized: "ws.fst7.cue") : ""
    return line + " · " + setText(row) + cue
  }

  /// Set vừa xong, dưới thẻ nghỉ. "Sửa" mở bảng sửa set của bài (22/12): set vẫn tính là xong, giờ nghỉ vẫn chạy.
  /// Trước đó nó bỏ tích set và huỷ quãng nghỉ; quên tích lại là mất set.
  private func justDone(_ row: PlannedSet) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(WorkoutsHomeView.accent)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(String(localized: "ws.justDone"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(verbatim: "\(row.exerciseName) · \(setText(row))")
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .lineLimit(1)
      }
      Spacer(minLength: DS.Spacing.sm)
      if controller.canEdit(row.key) {
        Button(String(localized: "ws.edit")) {
          Task {
            await flushWrites()
            editingGroup = EditTarget(group: WorkoutFocus.exerciseKey(row))
          }
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(WorkoutsHomeView.accent)
        .buttonStyle(TapTargetStyle(alignment: .trailing))
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.sm)
    .todayCard()
  }

  private var allDoneCard: some View {
    VStack(spacing: DS.Spacing.md) {
      Image(systemName: "checkmark.seal.fill")
        .font(.system(size: 48))
        .foregroundStyle(WorkoutsHomeView.accent.gradient)
        .symbolEffect(.bounce, value: controller.progress.done.count)
        .accessibilityHidden(true)
      VStack(spacing: 4) {
        Text(String(localized: "ws.allDone.title"))
          .font(DS.TextStyle.title2)
        Text(String(localized: "ws.allDone.lead"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .multilineTextAlignment(.center)
      }
      if duoOn, duo.doneSets > 0 {
        DuoSummary(partner: partnerName, mine: controller.progress.done.values.count { $0 }, theirs: duo.doneSets)
        handoffButton
      }
      finishButton
    }
    .padding(DS.Spacing.card)
    .frame(maxWidth: .infinity)
    .todayCard()
  }

  /// Bạn tập quét để giữ phần của họ trên máy họ.
  private var handoffButton: some View {
    outlineButton(String(localized: "duo.handoff \(partnerName)")) { showsHandoff = true }
      .accessibilityIdentifier("duo.handoff")
  }

  private func accentButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(verbatim: title)
    }
    .buttonStyle(.wideTinted(WorkoutsHomeView.accent))
  }

  private func outlineButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Text(verbatim: title) }
      .buttonStyle(.wideOutline)
  }

  /// Gom set theo bài, giữ đúng thứ tự kế hoạch (baseline `day-plan.tsx`).
  private var exerciseGroups: [(key: String, name: String, rows: [PlannedSet])] {
    var order: [String] = []
    var groups: [String: [PlannedSet]] = [:]
    for row in controller.rows {
      let k = WorkoutFocus.exerciseKey(row)
      if groups[k] == nil { order.append(k) }
      groups[k, default: []].append(row)
    }
    return order.compactMap { k in
      guard let rows = groups[k], let first = rows.first else { return nil }
      return (k, first.exerciseName, rows)
    }
  }

  /// Sheet kéo thả thứ tự bài đang mở.
  @State private var reordering = false

  /// Bài đang mở hướng dẫn (`day-plan.tsx:1784`).
  @State private var guideTarget: GuideTarget?
  /// Bài đang mở thẳng trình xem 3D (một chạm, chỉ bản Debug).
  @State private var demoTarget: GuideTarget?

  /// Bài có minh hoạ 3D trong app (chỉ bản Debug).
  private func has3DDemo(_ name: String) -> Bool {
    #if DEBUG
      return ExerciseDemo3D.posterURL(for: name) != nil
    #else
      return false
    #endif
  }

  /// Lối vào hướng dẫn 3D (Kiệt 13/11 chọn mẫu A): dải kính mảnh dưới tên
  /// bài, một chạm là trình xem 3D chạy. Ảnh / tên bài vẫn mở trang hướng dẫn.
  private func demoEntry(_ open: @escaping () -> Void) -> some View {
    Button(action: open) {
      Label(String(localized: "ws.demo3d.short"), systemImage: "cube.transparent")
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, DS.Spacing.sm + 2)
        .frame(minHeight: 36)
        .background(DS.Color.secondary.swiftUI, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle())
    .fixedSize()
    .accessibilityLabel(Text(String(localized: "eg.demo3d.entry")))
    .accessibilityIdentifier("workout.demo3d")
  }

  // MARK: - Dạng bảng (phương án A, chủ dự án chọn 14/10)
  //
  // Mỗi bài một thẻ. Set đã xong / chưa tới là MỘT DÒNG chữ ("✓ 15 kg × 10 ·
  // RPE 7"); chỉ một set MỞ ra để nhập — set kế tiếp, hay set người dùng chạm.
  // Bài không chứa set kế tiếp thu thành một dòng tóm tắt, chạm để mở.

  /// Set đang mở để sửa (người dùng chạm). `nil` = set kế tiếp.
  @State private var editingKey: String?
  /// Bài người dùng mở tay (bài không chứa set kế tiếp mặc định thu gọn).
  @State private var openGroups: Set<String> = []

  private func exerciseCard(_ group: (key: String, name: String, rows: [PlannedSet]), next: PlannedSet?) -> some View {
    // Đếm set làm việc — khởi động không vào "x/y" (18/10).
    let work = group.rows.filter { !controller.isWarmup($0.key) }
    let done = work.filter { controller.progress.done[$0.key] == true }.count
    let holdsNext = next.map { WorkoutFocus.exerciseKey($0) == group.key } ?? false
    let editing = editingKey.flatMap { k in group.rows.first { $0.key == k } }
    let open = holdsNext || editing != nil || openGroups.contains(group.key) || controller.isLogged
    let editor = editing ?? (holdsNext && !controller.isLogged ? next : nil)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        // Thẻ thu gọn không có nút 3D (23/12): chen chung với "0/2" và mũi tên thì "Bench Press" bị ép xuống dòng.
        exerciseTitle(group, demo: open)
          .frame(maxWidth: .infinity, alignment: .leading)
          .layoutPriority(1)
        Text(verbatim: "\(done)/\(work.count)")
          .font(DS.TextStyle.mono(.footnote))
          .fixedSize()
          .foregroundStyle(done == work.count ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI)
        if !holdsNext, !controller.isLogged {
          Button {
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
              if openGroups.contains(group.key) { openGroups.remove(group.key) } else { openGroups.insert(group.key) }
            }
          } label: {
            Image(systemName: open ? "chevron.up" : "chevron.down")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .frame(minWidth: 44, minHeight: 44)
              .contentShape(Rectangle())
          }
          .accessibilityLabel(Text(open ? "ws.collapse" : "ws.expand"))
        }
      }
      // Kỹ thuật của bài ở dạng danh sách (17/12: trước chỉ có ở thẻ từng set).
      techniqueBadges(group.key)
      if open {
        // "Lần trước" — thứ đọc TRƯỚC khi làm một hiệp (`day-plan.tsx:1876`).
        if let flow, let insights = flow.insights {
          ExerciseProgressRow(insights: insights, today: flow.today, name: group.name)
        }
        VStack(spacing: 0) {
          ForEach(group.rows) { row in
            if row.key == editor?.key {
              setEditor(row, group: group)
                .padding(.vertical, DS.Spacing.xs)
                .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            } else {
              setLine(row)
            }
          }
        }
        // "+ Set" cho mọi bài (17/12: trước chỉ bài thêm tay); ô đang mở đã có chip "+ Set" riêng.
        if editor == nil, !controller.isLogged {
          addSetButton(group.key, count: group.rows.count)
        }
      } else {
        Text(verbatim: groupSummary(group.rows))
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .padding(DS.Spacing.card)
    .todayCard()
  }

  /// "3 × 12 · 12 kg · nghỉ 60s" cho bài đang thu gọn.
  private func groupSummary(_ rows: [PlannedSet]) -> String {
    guard let first = rows.first else { return "" }
    let p = controller.performed(first)
    var parts = ["\(rows.count) × \(p.durationSec.map { "\($0)s" } ?? "\(p.reps)")"]
    if p.weightKg > 0 { parts.append(unit.localizedLoad(p.weightKg, locale: locale) ?? unit.load(p.weightKg)) }
    parts.append(String(localized: "ws.preview.rest \(WorkoutDay.restSeconds(first, controller.progress))"))
    return parts.joined(separator: " · ")
  }

  /// Một set gọn: vòng tick + "15 kg × 10" + RPE. Chạm chữ để mở ô nhập.
  private func setLine(_ row: PlannedSet) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      setLineMain(row)
      // Lần hạ tạ của set (drop set) — thụt vào, chỉ đọc; sửa trong ô đang mở.
      if let drops = controller.progress.drops[row.key], !drops.isEmpty {
        ForEach(Array(drops.enumerated()), id: \.offset) { i, d in
          Text(verbatim: "↳ " + String(localized: "ws.drop.n \(i + 1)") + " · " + dropText(d))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .padding(.leading, 56)
            .padding(.bottom, 4)
        }
      }
    }
  }

  /// "40 kg × 8" của một lần hạ tạ (chữ người dùng gõ; trống thì "–").
  private func dropText(_ d: DropEntry) -> String {
    let w = d.weightText.isEmpty ? "–" : "\(d.weightText) \(unit.label)"
    let r = d.repsText.isEmpty ? "–" : d.repsText
    return "\(w) × \(r)"
  }

  private func setLineMain(_ row: PlannedSet) -> some View {
    let done = controller.progress.done[row.key] == true
    let ready = WorkoutDay.isReady(row, controller.progress)
    let performed = controller.performed(row)
    return HStack(spacing: 12) {
      Button {
        if controller.canRemove(row.key) {
          untickTarget = row
          return
        }
        Task {
          await flushWrites()
          await controller.toggle(row.key)
        }
      } label: {
        ZStack {
          Circle()
            .fill(done ? WorkoutsHomeView.accent : Color.clear)
          Circle()
            .strokeBorder(done ? WorkoutsHomeView.accent : DS.Color.mutedForeground.swiftUI.opacity(0.5), lineWidth: 1.5)
          if done {
            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
          } else {
            if controller.isWarmup(row.key) {
              // Set khởi động: ngọn lửa, không số (18/10) — như màn ghi tay.
              Image(systemName: "flame.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(DS.Color.metricRose.swiftUI)
            } else {
              Text(verbatim: "\(number(row).n)")
                .font(DS.TextStyle.mono(.caption))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
          }
        }
        .frame(width: 30, height: 30)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!ready && !done)
      .accessibilityLabel(Text(tickLabel(row, performed: performed, done: done, ready: ready)))
      .accessibilityAddTraits(done ? [.isButton, .isSelected] : .isButton)

      Button {
        guard controller.canEdit(row.key) else { return }
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { editingKey = row.key }
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          Text(verbatim: setText(row))
            .font(DS.TextStyle.body.monospacedDigit().weight(done ? .semibold : .regular))
            .foregroundStyle(done ? DS.Color.foreground.swiftUI : DS.Color.mutedForeground.swiftUI)
          if controller.isWarmup(row.key) {
            Text(String(localized: "ws.warmup"))
              .font(DS.TextStyle.caption.weight(.semibold))
              .foregroundStyle(DS.Color.readinessYellow.swiftUI)
          }
          if !(controller.progress.note[row.key] ?? "").isEmpty {
            Image(systemName: "note.text")
              .font(DS.TextStyle.caption.weight(.semibold))
              .foregroundStyle(WorkoutsHomeView.accent)
              .accessibilityLabel(Text(String(localized: "ws.note.title")))
          }
          Spacer(minLength: DS.Spacing.sm)
          Text(verbatim: "RPE \(rpeValue(row))")
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Text(rpeSourceText(row))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          if restingRowKey == row.key {
            Image(systemName: "hourglass").font(.caption).foregroundStyle(DS.Color.metricRose.swiftUI)
          }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(verbatim: setTitle(row, done: true)))
      .accessibilityValue(Text(verbatim: "\(setText(row)); RPE \(rpeValue(row)), \(rpeSourceText(row))"))
    }
  }

  /// Set đang mở: ± tạ / reps, nghỉ, RPE, "Xong set N" — cùng ô với thẻ set.
  private func setEditor(_ row: PlannedSet, group: (key: String, name: String, rows: [PlannedSet])) -> some View {
    let done = controller.progress.done[row.key] == true
    let ready = WorkoutDay.isReady(row, controller.progress)
    let editable = controller.canEdit(row.key)
    let previous = previousWeight(row, in: group.rows)
    let hint = previous ?? flow?.insights?.history(for: row.exerciseName).last?.bestWeightKg.map { unit.seed($0) } ?? ""
    let weight = weightBinding(for: row)
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack {
        Text(verbatim: setTitle(row, done: done))
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
        Spacer()
        if editingKey != nil {
          Button(String(localized: "workout.done")) {
            Task { await flushWrites() }
            focusedField = nil
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { editingKey = nil }
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
          .buttonStyle(TapTargetStyle(alignment: .trailing))
        }
      }
      HStack(spacing: DS.Spacing.sm) {
        FocusStepper(
          text: weight, unitLabel: unit.label,
          name: String(localized: "workout.weight.unit \(unit.label)"), editable: editable,
          keyboard: .decimalPad, placeholder: "0", focus: $focusedField, field: .weight(row.key), compact: true
        ) { WorkoutFocus.stepWeight($0, by: $1, unit: unit, hint: hint) }
        FocusStepper(
          text: repsBinding(for: row), unitLabel: String(localized: "ws.reps.unit"),
          name: String(localized: "workout.reps"), editable: editable,
          keyboard: .numbersAndPunctuation, placeholder: String(max(0, row.reps)), focus: $focusedField, field: .reps(row.key), compact: true
        ) { WorkoutFocus.stepReps($0, by: $1) }
      }
      if weight.wrappedValue.isEmpty, !hint.isEmpty, editable {
        Button {
          weight.wrappedValue = hint
        } label: {
          Label(
            previous != nil
              ? String(localized: "ws.usePrevious \(NumberInput.display(hint, decimalSeparator: decimalSeparator)) \(unit.label)")
              : String(localized: "ws.useLast \(NumberInput.display(hint, decimalSeparator: decimalSeparator)) \(unit.label)"),
            systemImage: "arrow.uturn.backward")
            .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(WorkoutsHomeView.accent)
            .frame(maxWidth: .infinity, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      if let drops = controller.progress.drops[row.key], !drops.isEmpty {
        DropSetRows(
          drops: drops, unitLabel: unit.label, editable: editable,
          onChange: { i, w, r in Task { await controller.updateDrop(i, of: row.key, weightText: w, repsText: r) } },
          onRemove: { i in Task { await controller.removeDrop(i, of: row.key) } })
      }
      // Như thẻ từng set (17/12): nghỉ · RPE · + Set · ⋯ (khởi động, ghi chú, drop set, FST-7, superset).
      OwnStep {
        metaRow { swap in
          restMenu(row)
          rpeMenu(row)
          techniqueRow(
            row, group: group.key, exercises: WorkoutFocus.exercises(controller.rows, controller.progress),
            editable: editable, setCount: group.rows.count,
            swap: swap)
        }
      }
      if !done {
        Button {
          Task {
            focusedField = nil
            await flushWrites()
            await controller.toggle(row.key)
            editingKey = nil
          }
        } label: {
          Label(doneLabel(row), systemImage: "checkmark")
        }
        .buttonStyle(.wideTinted(WorkoutsHomeView.accent))
        .disabled(!ready || !editable)
        .accessibilityLabel(Text(tickLabel(row, performed: controller.performed(row), done: false, ready: ready)))
      }
    }
    .padding(DS.Spacing.md)
    .background(WorkoutsHomeView.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
    .task(id: row.key) { remindNotes(row, group: group.key) }
  }

  /// Nhãn FST-7 / Superset + "cùng với …" của một bài (dạng danh sách).
  @ViewBuilder private func techniqueBadges(_ key: String) -> some View {
    let members = controller.superset(of: key)
    if controller.isFST7(key) || members != nil {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: DS.Spacing.xs) {
          if controller.isFST7(key) { TechniqueBadge(text: "FST-7") }
          if members != nil {
            TechniqueBadge(text: String(localized: "ws.superset"), tint: DS.Color.metricRose.swiftUI)
          }
        }
        if let members {
          let exercises = WorkoutFocus.exercises(controller.rows, controller.progress)
          let others = members.filter { $0 != key }.compactMap { k in exercises.first { $0.key == k }?.name }
          Text(String(localized: "ws.superset.members \(others.formatted(.list(type: .and).locale(.app)))"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
    }
  }

  /// Chạm tên bài để biết về bài ấy: tên + glyph ⓘ là MỘT control. Bài gõ
  /// tay không có lối này — tên chưa có trong thư viện thì không có hướng dẫn.
  /// Id lấy từ hàng đầu của khối; thiếu (template cũ) thì lõi lùi về tên.
  /// Đầu một bài: ẢNH của bài + tên + "Tay trước · Tạ đơn" (14/10, chủ dự
  /// án duyệt phương án A). Ảnh và tên cùng là MỘT nút mở hướng dẫn; dấu ▶
  /// khi bài có video. Bài thêm tay / không có hướng dẫn: chữ cái đầu, không
  /// bấm được — tên chưa có trong thư viện thì không có hướng dẫn.
  @ViewBuilder private func exerciseTitle(
    _ group: (key: String, name: String, rows: [PlannedSet]), demo: Bool = true
  ) -> some View {
    let first = group.rows.first
    let lang = MuscleGroup.Language(locale: locale)
    // Bài thêm hay bài thay chọn từ thư viện (có id) thì đầu thẻ như bài trong lịch: nhóm cơ, hướng dẫn, 3D. Trước 23/12
    // nó rơi vào ô gõ tên, đúng lúc người dùng đổi sang một bài lạ thì mất luôn lối xem cách tập.
    if let id = first?.adHoc, first?.exerciseId == nil || flow?.guides == nil {
      adHocHeader(id, name: group.name)
    } else if let guides = flow?.guides, let first {
      let thumb = guides.thumbnail(exerciseId: first.exerciseId, name: group.name, lang: lang)
      // Nút 3D nhỏ cạnh tên bài thay cho hàng "Xem kỹ thuật 3D" (Kiệt 17/12: gộp cho gọn).
      HStack(alignment: .center, spacing: DS.Spacing.sm) {
        Button {
          let target = GuideTarget(key: group.key, exerciseId: first.exerciseId, name: group.name)
          // Bài có 3D mà thư viện chưa có bước nào: trang hướng dẫn chỉ còn
          // "chưa có hướng dẫn" — mở thẳng 3D (Kiệt 13/11).
          if has3DDemo(group.name), thumb?.hasContent != true {
            demoTarget = target
          } else {
            guideTarget = target
          }
        } label: {
          HStack(spacing: DS.Spacing.sm) {
            ExerciseThumb(name: group.name, thumbnail: thumb, linked: true)
            VStack(alignment: .leading, spacing: 2) {
              Text(group.name)
                .font(DS.TextStyle.title2)
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .multilineTextAlignment(.leading)
              if let meta = thumb?.meta {
                Text(verbatim: meta)
                  .font(DS.TextStyle.caption)
                  .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                  .lineLimit(1)
              }
            }
          }
          .frame(minHeight: 44)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(String(localized: "eg.open.a11y \(group.name)")))
        .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        if demo, has3DDemo(group.name) {
          demoEntry { demoTarget = GuideTarget(key: group.key, exerciseId: first.exerciseId, name: group.name) }
        }
      }
      .modifier(guideSheets(group, first: first, guides: guides, lang: lang))
    } else {
      HStack(spacing: DS.Spacing.sm) {
        ExerciseThumb(name: group.name, thumbnail: nil, linked: false)
        Text(group.name)
          .font(DS.TextStyle.title2)
          .foregroundStyle(DS.Color.foreground.swiftUI)
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
    }
  }


  /// Trang hướng dẫn và trình xem 3D của một bài, dùng chung cho hai dạng màn.
  private func guideSheets(
    _ group: (key: String, name: String, rows: [PlannedSet]), first: PlannedSet, guides: ExerciseGuideBook,
    lang: MuscleGroup.Language
  ) -> some ViewModifier {
    GuideSheets(
      key: group.key, exerciseId: first.exerciseId, name: group.name, lang: lang, guides: guides, library: flow?.library,
      guideTarget: $guideTarget, demoTarget: $demoTarget)
  }

  // MARK: - Bài / set thêm trong buổi (#527, 14/10 — RN `nRdAddExercise` / `nRdAddSet`)

  /// Chữ tên bài thêm đang chờ debounce (như ô tạ / reps).
  @State private var nameTexts: [String: String] = [:]

  /// "+ Bài tập khác" mở sheet "Thêm bài" (Kiệt 15/12): chọn / gõ tên, rồi
  /// số set, RPE, nghỉ. Không còn bài trống phải gõ tên trên thẻ.
  @State private var addingExercise = false
  /// Set đang mở màn RPE.
  @State private var rpeTarget: RpeTarget?
  @AppStorage(RpeSheet.askEachSetKey) private var askRpeEachSet = false

  private struct RpeTarget: Identifiable {
    let key: String
    var id: String { key }
  }
  /// Set đang mở popup ghi chú (Kiệt 16/12).
  private struct NoteTarget: Identifiable {
    let key: String
    let exercise: String
    let title: String
    var id: String { key }
  }
  /// Lời nhắc ghi chú lần trước ở set đầu của bài.
  private struct NoteReminder: Equatable {
    let key: String
    let exercise: String
    let notes: [SetNote]
    let title: String
  }
  @State private var noteTarget: NoteTarget?
  @State private var reminder: NoteReminder?
  /// Bài đã nhắc trong lần mở màn này: nhắc một lần mỗi bài.
  @State private var reminded: Set<String> = []
  /// Bài đang mở sheet sửa set đã tập.
  @State private var editingGroup: EditTarget?

  private struct EditTarget: Identifiable {
    let group: String
    var id: String { group }
  }

  /// Bài đang mở sheet "Thay bài" (WRK-03).
  @State private var swapTarget: EditTarget?

  /// Mở sheet thay bài: ghi nốt chữ đang chờ debounce trước, để prescription
  /// mang sang gồm cả reps người dùng vừa gõ.
  private func openSwap(_ group: String) {
    Task {
      await flushWrites()
      swapTarget = EditTarget(group: group)
    }
  }

  /// Bài bị thay theo thư viện biết; không có hàng thư viện (bài gõ tay)
  /// thì chỉ tên + loại suy từ lịch sử, không bịa nhóm cơ/thiết bị.
  private func swapOriginal(_ group: String) -> ExerciseSwap.Original? {
    let groupRows = controller.rows.filter { WorkoutFocus.exerciseKey($0) == group }
    guard let first = groupRows.first else { return nil }
    let library = flow?.library?.exercises ?? []
    let match = first.exerciseId.flatMap { id in library.first { $0.id.lowercased() == id.lowercased() } }
      ?? library.first { PersonalRecords.exerciseKey($0.name) == PersonalRecords.exerciseKey(first.exerciseName) }
    if let match { return ExerciseSwap.Original(match) }
    return ExerciseSwap.Original(
      name: first.exerciseName, exerciseId: first.exerciseId, muscles: [], equipment: nil,
      kind: flow?.performance.last(for: first.exerciseName)?.kind)
  }

  @ViewBuilder private var addExerciseButton: some View {
    if !isPreview, controller.loaded {
      Button {
        Task {
          await flushWrites()
          addingExercise = true
        }
      } label: {
        Label(String(localized: "ws.addExercise"), systemImage: "plus")
      }
      .buttonStyle(.wideAdd(WorkoutsHomeView.accent))
    }
  }

  /// Hỏi trước khi xoá cả bài khỏi buổi (Kiệt 16/12). Hộp UIKit: màn tập có
  /// thể nằm trong sheet, nơi `.alert` của SwiftUI không gọi nút (`ConfirmAlert`).
  private func confirmRemove(_ ex: WorkoutFocus.Exercise) {
    ConfirmAlert.present(
      title: String(localized: "ws.removeFromSession.title \(ex.name)"),
      message: String(localized: "ws.removeFromSession.message"),
      confirm: String(localized: "ws.removeFromSession"),
      cancel: String(localized: "common.cancel")
    ) {
      Task {
        await flushWrites()
        await removeExercise(ex.key)
      }
    }
  }

  private func removeExercise(_ key: String) async {
    guard await controller.removeExercise(group: key) else { return }
    if pinned == key {
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { pinned = nil }
    }
  }

  /// "+ Thêm set" của một bài thêm (trần 20, `addSet`).
  @ViewBuilder private func addSetButton(_ group: String, count: Int) -> some View {
    if count < WorkoutPlanning.maxSets {
      Button {
        Task {
          await flushWrites()
          await controller.addSet(toGroup: group)
        }
      } label: {
        Label(String(localized: "ws.addSet"), systemImage: "plus")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(WorkoutsHomeView.accent)
          .frame(minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
  }

  /// Đầu một bài thêm: ô tên (chưa có tên thì chưa tick được — `rowReady`)
  /// + nút bỏ bài. Bài đã có set nằm trong buổi đã ghi: chỉ đọc.
  private func adHocHeader(_ id: String, name: String) -> some View {
    let locked = controller.adHocLocked(id)
    let binding = Binding<String>(
      get: { nameTexts[id] ?? controller.progress.extra.first { $0.id == id }?.name ?? name },
      set: { new in
        nameTexts[id] = new
        scheduleWrite(key: "n:\(id)") {
          await controller.renameExercise(id, to: new)
          if nameTexts[id] == new { nameTexts[id] = nil }
        }
      })
    return HStack(spacing: DS.Spacing.sm) {
      ExerciseThumb(name: binding.wrappedValue.isEmpty ? "+" : binding.wrappedValue, thumbnail: nil, linked: false)
      TextField(String(localized: "ws.exerciseName"), text: binding)
        .font(DS.TextStyle.title2)
        .textInputAutocapitalization(.words)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .focused($focusedField, equals: .name(id))
        .disabled(locked)
        .onSubmit { Task { await flushWrites() } }
        .accessibilityLabel(Text("ws.exerciseName"))
      if !locked {
        Button {
          Task {
            await flushWrites()
            await controller.removeExercise(id)
            if pinned == "x:\(id)" { pinned = nil }
          }
        } label: {
          Image(systemName: "trash")
            .font(.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("ws.removeExercise"))
      }
    }
  }

  /// Chip nghỉ của một hàng (dạng bảng và thẻ set).
  private func restMenu(_ row: PlannedSet) -> some View {
    Menu {
      restItems(row)
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "timer")
        Text(verbatim: "\(WorkoutDay.restSeconds(row, controller.progress))s")
      }
      .font(DS.TextStyle.footnote)
      .fixedSize()
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .padding(.horizontal, DS.Spacing.sm)
      .frame(minHeight: 36)
      .background(DS.Color.secondary.swiftUI, in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .accessibilityLabel(Text(String(localized: "workout.rest")))
  }

  private func rpeValue(_ row: PlannedSet) -> Int {
    controller.progress.rpe[row.key] ?? controller.progress.remotePlannedRpe[row.key]
      ?? controller.progress.remoteUnknownRpe[row.key] ?? WorkoutDay.targetRpe(row, controller.progress)
  }

  private func rpeSourceText(_ row: PlannedSet) -> String {
    if controller.progress.rpeActual[row.key] == true { return String(localized: "rpe.source.actual.short") }
    if controller.progress.remoteUnknownRpe[row.key] != nil
      || (controller.progress.rpe[row.key] != nil && controller.progress.rpeActual[row.key] != true) {
      return String(localized: "rpe.source.unknown.short")
    }
    return String(localized: "rpe.source.planned.short")
  }

  /// Chip RPE của một hàng.
  /// Chip RPE mở màn RPE (Kiệt 15/12): đặt mục tiêu trước khi tập, chấm thực
  /// tế sau khi tập, kể cả set đã nằm trong buổi đã lưu.
  private func rpeMenu(_ row: PlannedSet) -> some View {
    Button {
      Task {
        await flushWrites()
        rpeTarget = RpeTarget(key: row.key)
      }
    } label: {
      // Chỉ "RPE 7" (Kiệt 17/12: bớt chữ); mục tiêu / thực tế nằm trong màn RPE và VoiceOver.
      HStack(spacing: 4) {
        Text("RPE \(rpeValue(row))")
          .font(DS.TextStyle.footnote.monospacedDigit())
      }
      .fixedSize()
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .padding(.horizontal, DS.Spacing.sm)
      .frame(minHeight: 36)
      .background(DS.Color.secondary.swiftUI, in: Capsule())
      .frame(minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: "RPE \(rpeValue(row)), \(rpeSourceText(row))"))
    .disabled(!controller.canEdit(row.key) && !controller.canRemove(row.key))
  }


  /// Label nút tick: thông tin hàng + hành động (#276, #278).
  /// "Bench Press, hiệp 2 trên 3, 60 kg × 8, đã xong. Bỏ đánh dấu."
  private func tickLabel(
    _ row: PlannedSet, performed: PerformedSet, done: Bool, ready: Bool
  ) -> String {
    let summary = rowVoiceOver(row, performed: performed, done: done)
    let action = String(
      localized: done ? "workout.untick" : ready ? "workout.tick" : "workout.notReady"
    )
    return "\(summary). \(action)"
  }

  // MARK: - Số set (18/10: set khởi động đếm riêng)

  /// Hàng của bài chứa `row`, đúng thứ tự.
  private func rowsOfExercise(_ row: PlannedSet) -> [PlannedSet] {
    let k = WorkoutFocus.exerciseKey(row)
    return controller.rows.filter { WorkoutFocus.exerciseKey($0) == k }
  }

  /// Số của hàng trong bài: khởi động 1…w, set làm việc 1…n (bỏ qua khởi động).
  private func number(_ row: PlannedSet) -> (warmup: Bool, n: Int, of: Int) {
    let p = controller.progress
    let rows = rowsOfExercise(row)
    let warm = WorkoutDay.isWarmup(row, p)
    let same = rows.filter { WorkoutDay.isWarmup($0, p) == warm }
    let n = (same.firstIndex { $0.key == row.key } ?? 0) + 1
    return (warm, n, same.count)
  }

  private func eyebrow(_ row: PlannedSet, exercise: Int, of total: Int) -> String {
    let n = number(row)
    return n.warmup
      ? String(localized: "ws.focus.eyebrow.warmup \(exercise) \(total) \(n.n)")
      : String(localized: "ws.focus.eyebrow \(exercise) \(total) \(n.n) \(n.of)")
  }

  private func setTitle(_ row: PlannedSet, done: Bool) -> String {
    let n = number(row)
    switch (n.warmup, done) {
    case (true, true): return String(localized: "ws.editingWarmup \(n.n)")
    case (true, false): return String(localized: "ws.nextWarmup \(n.n)")
    case (false, true): return String(localized: "ws.editingSet \(n.n)")
    case (false, false): return String(localized: "ws.nextSet \(n.n)")
    }
  }

  private func doneLabel(_ row: PlannedSet) -> String {
    let n = number(row)
    return n.warmup ? String(localized: "ws.doneWarmupN \(n.n)") : String(localized: "ws.doneSetN \(n.n)")
  }

  /// Gợi ý tạ: set trước CÙNG LOẠI của bài này hôm nay — set làm việc đầu
  /// không lấy tạ nhẹ của set khởi động.
  private func previousWeight(_ row: PlannedSet, in rows: [PlannedSet]) -> String? {
    let p = controller.progress
    guard let i = rows.firstIndex(where: { $0.key == row.key }) else { return nil }
    let warm = WorkoutDay.isWarmup(row, p)
    return rows[..<i].last { WorkoutDay.isWarmup($0, p) == warm && !(p.weightText[$0.key] ?? "").isEmpty }
      .flatMap { p.weightText[$0.key] }
  }

  /// Hàng nghỉ · RPE · khởi động: ngang ở cỡ chữ thường; xếp dọc ở cỡ trợ năng (KOA-T43 soát AX3 20/11:
  /// ép ngang thì nút "Khởi động" bị bóp còn một chữ cái mỗi dòng).
  ///
  /// `content(true)` có nút Thay bài; hàng không đủ chỗ (iPhone nhỏ, "+ Serie") thì dùng `content(false)`:
  /// nút ấy vẫn còn trong menu ⋯, còn chữ của "+ Set" không bị cắt thành "+ …" (22/12).
  @ViewBuilder private func metaRow<Content: View>(@ViewBuilder _ content: (Bool) -> Content) -> some View {
    if typeSize.isAccessibilitySize {
      VStack(alignment: .leading, spacing: DS.Spacing.xs) { content(true) }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 6) { content(true) }
        HStack(spacing: 6) { content(false) }
      }
    }
  }

  /// Bật / tắt set khởi động của set đang mở.
  /// "Bench Press, hiệp 2 trên 3, 60 kg × 8, đã xong" (#276).
  private func rowVoiceOver(_ row: PlannedSet, performed: PerformedSet, done: Bool) -> String {
    String(
      format: String(localized: "workout.row.accessibility"),
      row.exerciseName, number(row).n, number(row).of,
      a11yLoad(performed.weightKg), performed.reps,
      String(localized: done ? "workout.row.done" : "workout.row.notDone")
    )
  }

  // MARK: - Binding ô nhập (phản hồi tức thì, ghi bền debounce)
  //
  // Nguồn sự thật là `controller.progress` (bền, đã nạp lại sau kill, đã qua
  // `NumberInput.decimal`). `weightTexts` / `repsTexts` CHỈ là bộ đệm của chữ
  // đang chờ debounce: có thì hiện nó, ghi xong thì bỏ. Bản trước chép
  // `progress` vào bộ đệm một lần ở `onAppear` — mà `WorkoutFlow` đưa buổi ra
  // TRƯỚC khi `load()` xong, và nạp lại buổi sau khi xoá từ lịch sử — nên ô
  // giữ số kế hoạch / số cũ trong khi controller (và lượt chốt) dùng số khác.

  /// Ghi debounce: huỷ lần ghi cũ, chờ 0.6s rồi mới gọi controller (#300).
  /// Gõ nhanh không spam controller; giá trị cuối cùng vẫn được ghi.
  private func scheduleWrite(key: String, write: @escaping () async -> Void) {
    pendingWrites[key]?.cancel()
    pendingWrites[key] = Task {
      try? await Task.sleep(nanoseconds: 600_000_000)
      guard !Task.isCancelled else { return }
      await write()
    }
  }

  /// Lọc chữ thập phân: chỉ số + một dấu chấm/phẩy (#300).
  /// Dấu thập phân của ngôn ngữ app ("," cho vi / es) — ô tạ hiện theo nó.
  private var decimalSeparator: String { locale.decimalSeparator ?? "." }

  private func filteredDecimal(_ text: String) -> String {
    var seenSeparator = false
    var result = ""
    for ch in text {
      if ch.isNumber {
        result.append(ch)
      } else if (ch == "." || ch == ",") && !seenSeparator {
        seenSeparator = true
        result.append(".")
      }
    }
    return result
  }

  /// Lọc số nguyên (reps): chỉ số.
  private func filteredInteger(_ text: String) -> String {
    text.filter(\.isNumber)
  }

  private func weightBinding(for row: PlannedSet) -> Binding<String> {
    Binding(
      get: {
        NumberInput.display(
          weightTexts[row.key] ?? controller.progress.weightText[row.key] ?? unit.seed(row.weightKg),
          decimalSeparator: decimalSeparator)
      },
      set: { new in
        let clean = filteredDecimal(new)
        weightTexts[row.key] = clean
        scheduleWrite(key: "w:\(row.key)") {
          await controller.setWeightText(clean, for: row.key)
          if weightTexts[row.key] == clean { weightTexts[row.key] = nil }
        }
      }
    )
  }

  private func repsBinding(for row: PlannedSet) -> Binding<String> {
    Binding(
      get: {
        repsTexts[row.key] ?? controller.progress.repsText[row.key]
          ?? NumberInput.plannedReps(row.reps)
      },
      set: { new in
        // Plank nhập "45s" ở ô reps — giữ chữ, `RepEntry.parse` ở domain lo.
        // Chỉ lọc khi là số thuần; chữ (như "45s") giữ nguyên.
        let clean = new.allSatisfy({ $0.isNumber }) ? filteredInteger(new) : new
        repsTexts[row.key] = clean
        scheduleWrite(key: "r:\(row.key)") {
          await controller.setRepsText(clean, for: row.key)
          if repsTexts[row.key] == clean { repsTexts[row.key] = nil }
        }
      }
    )
  }

  /// Flush tất cả ghi đang chờ, CHỜ tới khi controller nhận xong: gọi trước
  /// tick / finish, khi Done / hạ bàn phím, và khi rời tiền cảnh (#300).
  private func flushWrites() async {
    // Chỉ flush các field đang có ghi chờ — không ghi lại toàn bộ rows
    // (ghi lại hết sẽ spam controller và có thể ghi đè state đang bay).
    // Ghi xong thì bỏ bộ đệm: từ đó ô đọc `controller.progress`.
    let pendingKeys = Array(pendingWrites.keys)
    for task in pendingWrites.values {
      task.cancel()
    }
    pendingWrites.removeAll()
    for pkey in pendingKeys {
      if pkey.hasPrefix("w:") {
        let key = String(pkey.dropFirst(2))
        if let w = weightTexts[key] {
          await controller.setWeightText(w, for: key)
          if weightTexts[key] == w { weightTexts[key] = nil }
        }
      } else if pkey.hasPrefix("r:") {
        let key = String(pkey.dropFirst(2))
        if let r = repsTexts[key] {
          await controller.setRepsText(r, for: key)
          if repsTexts[key] == r { repsTexts[key] = nil }
        }
      } else if pkey.hasPrefix("n:") {
        let id = String(pkey.dropFirst(2))
        if let n = nameTexts[id] {
          await controller.renameExercise(id, to: n)
          if nameTexts[id] == n { nameTexts[id] = nil }
        }
      }
    }
  }

  // MARK: - Trạng thái rỗng / đang chốt / đã chốt

  private var emptyView: some View {
    DSEmptyState(
      systemImage: "dumbbell",
      title: String(localized: "workout.empty.title"),
      message: String(localized: "workout.empty.message")
    )
  }

  private var unsavedBanner: some View {
    HStack(spacing: DS.Spacing.sm) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(DS.Color.destructive.swiftUI)
      Text(String(localized: "workout.unsaved"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.foreground.swiftUI)
    }
    .padding(DS.Spacing.sm)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(DS.Color.destructive.swiftUI.opacity(0.12))
    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
    .accessibilityLabel(Text(String(localized: "workout.unsaved")))
  }

  /// Nút cuối danh sách — bốn trạng thái như RN (`day-plan.tsx` nút finish):
  /// nối thêm (có hàng mới sau khi chốt), đã ghi, ngày chưa tới, hoàn thành.
  @ViewBuilder private var finishButton: some View {
    if controller.isLogged, !controller.pendingRows.isEmpty {
      DSButton(String(localized: "workout.append"), style: .secondary, action: { Task { await doAppend() } })
        .disabled(!controller.canAppend || isFinishing)
    } else if controller.isLogged {
      // Không phải một nút tắt mang chữ cũ: nói điều đã xảy ra (RN nRdAlready).
      Label(String(localized: "workout.finishError.alreadyLogged"), systemImage: "checkmark.circle.fill")
        .font(DS.TextStyle.headline)
        .foregroundStyle(DS.Color.readinessGreen.swiftUI)
        .frame(maxWidth: .infinity, minHeight: 48)
      // Đã ghi mà còn bài PHÁT SINH: chỉ chỗ đi tiếp (`nRdExtra`) — luật
      // một-lần-lưu giữ nguyên, sổ ghi tay nhận buổi thứ hai.
      if let flow {
        Button(String(localized: "manualLog.extra")) { showsManualLog = true }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .buttonStyle(TapTargetStyle(wide: true))
          .foregroundStyle(.tint)
          .sheet(isPresented: $showsManualLog) { ManualLogView(flow: flow) }
      }
    } else {
      accentButton(
        isFinishing
          ? String(localized: "workout.finishing")
          : controller.isFuture
            ? String(localized: "workout.finishError.future")
            : String(localized: "workout.finish")
      ) { requestFinish() }
      .accessibilityIdentifier("workout.finish")
      .disabled(!controller.canFinish || isFinishing)
    }
  }

  /// "Đã gỡ hiệp khỏi buổi tập · Hoàn tác" trong 8 giây (RN `toast.undo`,
  /// cùng `ACTION_HIDE_MS`). Hết giờ thì tự biến mất.
  private func undoBar(_ r: WorkoutSessionController.Removal) -> some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let left = Int((r.expiresAt.date.timeIntervalSince(context.date)).rounded(.up))
      if left > 0 {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: "arrow.uturn.backward.circle")
            .accessibilityHidden(true)
          Text(String(localized: "workout.setRemoved"))
            .font(DS.TextStyle.footnote)
          Spacer(minLength: DS.Spacing.sm)
          Button(String(localized: "extra.undo.action")) {
            Task { await undoRemoval(r) }
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .frame(minHeight: 44)
        }
        .padding(.horizontal, DS.Spacing.sm)
        .background(DS.Color.secondary.swiftUI)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm))
      }
    }
  }

  private func removeLogged(_ row: PlannedSet) async {
    untickTarget = nil
    await flushWrites()
    do throws(WorkoutSessionController.RemoveRefusal) {
      removal = try await controller.removeLoggedSet(row.key)
      AccessibilityNotification.Announcement(String(localized: "workout.setRemoved")).post()
    } catch {
      finishMessage = Self.removeMessage(error)
    }
  }

  private func undoRemoval(_ r: WorkoutSessionController.Removal) async {
    do throws(WorkoutSessionController.RemoveRefusal) {
      try await controller.undo(r)
    } catch {
      finishMessage = Self.removeMessage(error)
    }
    removal = nil
  }

  /// Câu cho lý do không gỡ / hoàn tác được. `nil` = không báo: hết cửa sổ
  /// hoàn tác (dải đã biến mất), đang bận, hàng không còn trong buổi.
  static func removeMessage(_ refusal: WorkoutSessionController.RemoveRefusal) -> String? {
    switch refusal {
    case .loading, .inProgress, .notLogged, .expired:
      return nil
    case .loggedElsewhere:
      return String(localized: "workout.finishError.alreadyLogged")
    case .storage:
      return String(localized: "workout.finishError.generic")
    }
  }

  private func doAppend() async {
    isFinishing = true
    defer { isFinishing = false }
    await flushWrites()
    do {
      if let onAppend { try await onAppend() } else { _ = try await controller.append() }
      successTick += 1
      AccessibilityNotification.Announcement(String(localized: "workout.appended")).post()
    } catch let refusal as WorkoutSessionController.FinishRefusal {
      finishMessage = Self.refusalMessage(refusal)
    } catch {
      finishMessage = String(localized: "workout.finishError.generic")
    }
  }

  /// Chốt buổi; còn hiệp chưa làm thì hỏi lại trước (alert `workout.finishEarly.*`).
  private func requestFinish() {
    let exercises = WorkoutFocus.exercises(controller.rows, controller.progress)
    let left = exercises.reduce(0) { $0 + $1.total - $1.done }
    if left > 0 {
      earlyFinishLeft = left
    } else {
      Task { await doFinish() }
    }
  }

  private func doFinish() async {
    isFinishing = true
    defer { isFinishing = false }
    await flushWrites()
    do {
      if let onFinish { try await onFinish() } else { _ = try await controller.finish() }
      // RN: Haptics.success + "Đã ghi buổi tập" (nRdSaved).
      successTick += 1
      AccessibilityNotification.Announcement(String(localized: "workout.saved")).post()
    } catch let refusal as WorkoutSessionController.FinishRefusal {
      finishMessage = Self.refusalMessage(refusal)
    } catch {
      // Không lộ mô tả lỗi thô (tên kiểu, mã nội bộ) cho người dùng.
      finishMessage = String(localized: "workout.finishError.generic")
    }
  }

  /// Câu người đọc được cho lý do không chốt được — không bao giờ là
  /// `String(describing:)` của enum (#523 P2). `nil` = không báo gì: các trường
  /// hợp mà baseline tắt nút Chốt (`canFinish`) hoặc là lần bấm thứ hai.
  static func refusalMessage(_ refusal: WorkoutSessionController.FinishRefusal) -> String? {
    switch refusal {
    case .loading, .inProgress, .nothingDone, .nothingToAppend:
      return nil
    case .futureDay:
      return String(localized: "workout.finishError.future")  // nRdFuture
    case .alreadyLogged, .loggedElsewhere:
      return String(localized: "workout.finishError.alreadyLogged")  // nRdAlready
    case .storage:
      return String(localized: "workout.finishError.generic")  // errUnknown
    }
  }

  /// Mức tạ cho VoiceOver, kèm đơn vị của người dùng ("60 kg", "135 lb"); set
  /// không tạ đọc "không tạ" thay vì "0 kg" (#526, làm lại 28/10 — bản cũ còn
  /// đọc "kg" cả với tài khoản lb).
  private func a11yLoad(_ kg: Double) -> String {
    guard kg > 0 else { return String(localized: "xi.bodyweight").lowercased(with: locale) }
    return unit.localizedLoad(kg, locale: locale) ?? unit.load(kg)
  }
}

// MARK: - Preview (không cần A, không cần máy)

#if DEBUG
// Store tối thiểu cho Preview — `ASCNDTestSupport` không phải product nên
// app target không import được (lỗi của issue #276, A nhận).
private actor PreviewStore: WorkoutStore {
  var days: [String: DayState]
  var failSaves: Bool

  init(days: [String: DayState] = [:], failSaves: Bool = false) {
    self.days = days
    self.failSaves = failSaves
  }

  func loadDay(_ key: String) async throws -> DayState? { days[key] }

  func saveDay(_ key: String, _ state: DayState, userId: String) async throws {
    struct Failed: Error {}
    if failSaves { throw Failed() }
    days[key] = state
  }

  func commitFinish(_ key: String, _ state: DayState, _ entry: OutboxEntry) async throws -> Bool {
    days[key] = state
    return true
  }

  /// Xoá buổi từ lịch sử (#400, \`WorkoutStore.commitDelete\`): ngày đã chốt
  /// bằng buổi ấy thôi giữ set nào. Preview không có outbox thật.
  func commitDelete(sessionId: String, _ entry: OutboxEntry) async throws {
    for (k, s) in days where s.loggedSessionId == sessionId {
      var state = s
      state.loggedKeys = []
      // buổi đã xoá thì ngày về "chờ tập", không còn "đang tập dở" (12/11); số tạ / reps đã điền giữ lại
      state.progress.done = [:]
      state.progress.startedAt = nil
      days[k] = state
    }
  }
}

private struct WorkoutPreviewHost: View {
  enum Scenario { case idle, active, finished, unsaved, empty }

  let scenario: Scenario
  let restingRowKey: String?
  var showRestCard: Bool = false
  var outboxStatus: OutboxStatus = .ok
  @State private var controller: WorkoutSessionController?

  var body: some View {
    Group {
      if let controller {
        WorkoutView(
          controller: controller,
          restingRowKey: restingRowKey,
          restTimer: showRestCard
            ? RestTimer.start(seconds: 90, at: EpochMillis(Date().addingTimeInterval(-30)))
            : nil,
          outboxStatus: outboxStatus
        )
      } else {
        ProgressView()
      }
    }
    .task {
      controller = await WorkoutPreviewHost.make(scenario: scenario)
    }
  }

  static func make(scenario: Scenario) async -> WorkoutSessionController {
    let date = LocalDate("2026-10-05")!
    let rows: [PlannedSet]
    if scenario == .empty {
      rows = []
    } else {
      rows = [
        PlannedSet(key: "bp1", exerciseName: "Bench Press", ordinal: 1, of: 3,
                   weightKg: 60, reps: 8, plannedRest: 90),
        PlannedSet(key: "bp2", exerciseName: "Bench Press", ordinal: 2, of: 3,
                   weightKg: 60, reps: 8, plannedRest: 90),
        PlannedSet(key: "bp3", exerciseName: "Bench Press", ordinal: 3, of: 3,
                   weightKg: 60, reps: 8, plannedRest: 90),
        PlannedSet(key: "pl1", exerciseName: "Plank", ordinal: 1, of: 2,
                   weightKg: 0, reps: 0, plannedRest: 60),
        PlannedSet(key: "pl2", exerciseName: "Plank", ordinal: 2, of: 2,
                   weightKg: 0, reps: 0, plannedRest: 60),
      ]
    }
    let plan = WorkoutSessionController.Plan(
      date: date, templateId: "tpl-preview",
      templateName: "Ngực – Vai – Tay", rows: rows
    )
    let storeKey = DayProgressStore.key(date: date, templateId: "tpl-preview")
    let store: PreviewStore
    let controller: WorkoutSessionController

    switch scenario {
    case .idle:
      store = PreviewStore()
      controller = WorkoutSessionController(plan: plan, userId: "u1", store: store)
      await controller.load()
    case .active:
      // Tick sẵn 1 set để thấy trạng thái active.
      var progress = DayProgress()
      progress.done["bp1"] = true
      store = PreviewStore(days: [storeKey: DayState(progress: progress)])
      controller = WorkoutSessionController(plan: plan, userId: "u1", store: store)
      await controller.load()
    case .finished:
      store = PreviewStore(days: [
        storeKey: DayState(loggedSessionId: "session-preview")
      ])
      controller = WorkoutSessionController(plan: plan, userId: "u1", store: store)
      await controller.load()
    case .unsaved:
      // Lần ghi hỏng → unsaved hiện banner.
      store = PreviewStore(failSaves: true)
      controller = WorkoutSessionController(plan: plan, userId: "u1", store: store)
      await controller.load()
      _ = await controller.toggle("bp1")
    case .empty:
      store = PreviewStore()
      controller = WorkoutSessionController(plan: plan, userId: "u1", store: store)
      await controller.load()
    }
    return controller
  }
}

#Preview("idle — Light") {
  WorkoutPreviewHost(scenario: .idle, restingRowKey: nil)
    .preferredColorScheme(.light)
}
#Preview("idle — Dark") {
  WorkoutPreviewHost(scenario: .idle, restingRowKey: nil)
    .preferredColorScheme(.dark)
}
#Preview("active + resting — Light") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: "bp2")
    .preferredColorScheme(.light)
}
#Preview("active + resting — Dark") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: "bp2")
    .preferredColorScheme(.dark)
}
#Preview("finished") {
  WorkoutPreviewHost(scenario: .finished, restingRowKey: nil)
}
#Preview("unsaved") {
  WorkoutPreviewHost(scenario: .unsaved, restingRowKey: nil)
}
#Preview("Dynamic Type XXXL") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: nil)
    .dynamicTypeSize(.accessibility3)
}
#Preview("empty") {
  WorkoutPreviewHost(scenario: .empty, restingRowKey: nil)
}
#Preview("with RestCard") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: "bp2", showRestCard: true)
}
#Preview("sync pending") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: nil, outboxStatus: .pending(3))
}
#Preview("sync dead") {
  WorkoutPreviewHost(scenario: .active, restingRowKey: nil, outboxStatus: .dead(1))
}
#endif

/// Exercise guide sheet and 3D viewer of one exercise, shared by the set card and the table layout.
///
/// Trang hướng dẫn và trình xem 3D của một bài (`WorkoutView.guideSheets`).
private struct GuideSheets: ViewModifier {
  let key: String
  let exerciseId: String?
  let name: String
  let lang: MuscleGroup.Language
  let guides: ExerciseGuideBook
  let library: ExerciseLibrary?
  @Binding var guideTarget: GuideTarget?
  @Binding var demoTarget: GuideTarget?

  func body(content: Content) -> some View {
    content
      .task(id: key) { await guides.peek(exerciseId: exerciseId, name: name, lang: lang) }
      .sheet(item: Binding(
        get: { guideTarget?.key == key ? guideTarget : nil },
        set: { guideTarget = $0 }
      )) { t in
        ExerciseGuideView(guides: guides, library: library, exerciseId: t.exerciseId, name: t.name)
      }
      #if DEBUG
        .fullScreenCover(item: Binding(
          get: { demoTarget?.key == key ? demoTarget : nil },
          set: { demoTarget = $0 }
        )) { t in
          // Nút sách chỉ khi trang hướng dẫn có nội dung thật.
          let hasGuide = guides.thumbnail(exerciseId: t.exerciseId, name: t.name, lang: lang)?.hasContent == true
          ExerciseDemoScreen(name: t.name, onFullGuide: hasGuide ? {
            // Đóng 3D rồi mở trang hướng dẫn đầy đủ.
            demoTarget = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { guideTarget = t }
          } : nil)
        }
      #endif
  }
}

private struct GuideTarget: Identifiable {
  let key: String
  let exerciseId: String?
  let name: String
  var id: String { key }
}

/// Thứ tự bài trong buổi, kéo thả như hàng đợi Apple Music (19/10): tay nắm ≡
/// luôn hiện, kéo là đổi ngay; "Xong" đóng. Set trong một bài giữ thứ tự.
struct ExerciseOrderSheet: View {
  @State var exercises: [WorkoutFocus.Exercise]
  /// Xoá bài khỏi buổi ngay trong danh sách (Kiệt 16/12): nút ⊖ đỏ của chế độ
  /// sửa, rồi "Xoá". Bài có set đã lưu thì không có nút.
  let canRemove: (String) -> Bool
  let remove: (String) -> Void
  let commit: ([String]) -> Void
  @Environment(\.dismiss) private var dismiss

  init(
    exercises: [WorkoutFocus.Exercise], canRemove: @escaping (String) -> Bool = { _ in false },
    remove: @escaping (String) -> Void = { _ in }, commit: @escaping ([String]) -> Void
  ) {
    _exercises = State(initialValue: exercises)
    self.canRemove = canRemove
    self.remove = remove
    self.commit = commit
  }

  var body: some View {
    NavigationStack {
      PaperList {
        Section {
          ForEach(exercises) { ex in
            HStack(spacing: DS.Spacing.sm) {
              VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: ex.name.isEmpty ? String(localized: "manualLog.exercise") : ex.name)
                  .font(DS.TextStyle.body.weight(.semibold))
                  .lineLimit(2)
                Text(String(localized: "ws.sets.progress \(ex.done) \(ex.total)"))
                  .font(DS.TextStyle.caption.monospacedDigit())
                  .foregroundStyle(ex.isComplete ? DS.Color.metricRose.swiftUI : DS.Color.mutedForeground.swiftUI)
              }
              Spacer(minLength: 0)
              if ex.isComplete {
                Image(systemName: "checkmark.circle.fill")
                  .foregroundStyle(DS.Color.metricRose.swiftUI)
                  .accessibilityHidden(true)
              }
            }
            .frame(minHeight: 52)
            .deleteDisabled(!canRemove(ex.key))
          }
          .onMove { from, to in
            exercises.move(fromOffsets: from, toOffset: to)
            commit(exercises.map(\.key))
          }
          .onDelete { offsets in
            let keys = offsets.map { exercises[$0].key }
            exercises.remove(atOffsets: offsets)
            keys.forEach(remove)
          }
        } footer: {
          Text(String(localized: "ws.editList.hint")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      // Tay nắm luôn hiện, như hàng đợi của Apple Music.
      .environment(\.editMode, .constant(.active))
      .navigationTitle(Text("ws.editList"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button(String(localized: "wb.done")) { dismiss() }
        }
      }
    }
    .fittedPageSheet()
    .dsHaptic(.selection, trigger: exercises.map(\.key))
  }
}

/// Dải mẹo của Koa ở buổi đầu (đợt 3).
private struct FirstSessionTip: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let text: String
  let onHide: () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 10) {
      KoaSpotFigure(spot: .firstSession, size: 40)
        .frame(width: 44, height: 50)
        .accessibilityHidden(true)
      Text(verbatim: text)
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(text)
        .transition(.opacity)
      Button(action: onHide) {
        Image(systemName: "xmark").font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 32, height: 32)
      }
      .accessibilityLabel(Text("guide.first.hide"))
    }
    .padding(10)
    .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(DS.Color.metricOrangeGraphic.swiftUI.opacity(0.35)))
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: text)
  }
}
