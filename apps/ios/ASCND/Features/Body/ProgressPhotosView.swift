import ASCNDCore
import AVFoundation
import ImageIO
import ASCNDDesignSystem
import PhotosUI
import SwiftUI
import UIKit

/// Ảnh tiến trình (#527) — `app/progress-photos.tsx` @ fac9ac2 trên
/// `ProgressPhotosBook`.
///
/// Như RN: lưới hai cột mới → cũ (tư thế · ngày · nút xoá 44 pt, nhấn giữ cũng
/// xoá); đọc lỗi khác trống (thử lại), trống mời thêm ảnh; thêm ảnh = chọn tư
/// thế (trước / nghiêng / sau) rồi chụp bằng camera trước, JPEG ≤ 1920 px chất
/// lượng 0.6; xoá hỏi lại; chế độ so sánh: chọn hai ảnh → tấm so sánh (cũ bên
/// trái, cân + vòng eo gần nhất không sau ngày ảnh, hiệu ±0.1); kéo để đọc lại.
///
/// Khác RN: thêm "Chọn từ thư viện ảnh" (`PhotosPicker`, không cần quyền) cạnh
/// camera; cân trên tấm so sánh theo đơn vị của tài khoản; quyền camera do hệ
/// thống hỏi (bị từ chối thì báo + mở Cài đặt).
struct ProgressPhotosView: View {
  /// Nhiệm vụ khám phá "ảnh tiến bộ đầu tiên" (#527 phần 4).
  @Environment(AppServices.self) private var services: AppServices?
  let book: ProgressPhotosBook

  @Environment(\.weightUnit) private var unit
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  /// Sức mạnh cạnh ảnh (23/12): cùng bản phân tích bài tập của phiên.
  @Environment(WorkoutFlow.self) private var flow: WorkoutFlow?
  /// Vòng eo trên tấm so sánh theo `units_height`, như màn Số đo.
  private var lengthUnit: MeasurementLog.LengthUnit {
    .init(profile: profile?.profile?.unitsHeight)
  }
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var comparing = false
  @State private var selected: [String] = []
  @State private var adding = false
  @State private var confirm: ProgressPhotos.Photo?
  @State private var notice: String?
  @State private var pair: Pair?
  /// Đo cơ thể bằng AI (04/11): nhãn "~18 %" trên ảnh và thẻ xu hướng.
  @State private var checks: BodyChecksBook?
  /// "Ghi vào Số đo" từ một kết quả đo (09/11): mở màn ghi số đo, điền sẵn % mỡ.
  @State private var logging: LogBodyFat?
  @State private var logNext: LogBodyFat?
  /// Ảnh đang mở ở màn chi tiết (05/12).
  @State private var detail: ProgressPhotos.Photo?
  /// Thẻ khoá khi gói không có "Đo AI" (05/12; chỉ có hiệu lực khi khoá bật).
  @State private var lockedBodyCheck = false

  struct LogBodyFat: Identifiable {
    let result: BodyCheck.Result
    var id: String { result.photoId }
  }

  struct Pair: Identifiable {
    let before: ProgressPhotos.Photo
    let after: ProgressPhotos.Photo
    var id: String { before.id + after.id }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        // Lỗi tải/xoá phải thấy cả khi chưa có ảnh nào (ảnh đầu tiên tải
        // hỏng) hay lúc đọc lỗi — trước đây `notice` chỉ hiện ở nhánh có ảnh.
        // Ảnh tải hỏng đã có thẻ riêng: lý do nằm ngay trong thẻ ấy (23/12), không đứng thành một dòng đỏ lặp lại ở trên.
        if let notice, book.phase != .loading, book.pending == nil {
          Text(verbatim: notice)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        if let p = book.pending { pendingCard(p) }
        switch book.phase {
        case .loading:
          DSLoadingView()
        case .failed:
          DSErrorView(message: String(localized: "photos.loadfailed")) { Task { await book.load() } }
        case .ready where book.photos.isEmpty:
          KoaEmptyCard(
            spot: .photos, title: String(localized: "photos.empty"),
            actionTitle: String(localized: "photos.add"), action: { adding = true })
        case .ready:
          if comparing {
            Text("photos.compare.hint")
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          // Đang chọn hai ảnh thì biểu đồ tránh chỗ: trên iPhone nhỏ nó đẩy hết ảnh xuống dưới màn (23/12).
          if let trend = checks?.trend, !comparing { trendCard(trend) }
          if let insights = flow?.insights, !comparing { GymStrengthRow(insights: insights, today: book.today) }
          CollectionGrid {
            ForEach(book.photos) { cell($0) }
          }
        }
      }
      .padding(DS.Spacing.md)
    }
    .mainPage()
    .navigationTitle(Text("photos.title"))
    .navigationBarTitleDisplayMode(.large)
    .ascndPage(column: false)
    .toolbar {
      if book.photos.count > 1 {
        ToolbarItem(placement: .topBarTrailing) {
          Button {
            withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
              comparing.toggle()
              selected = []
            }
          } label: {
            Image(systemName: comparing ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
              .barIcon()
          }
          .accessibilityLabel(Text("photos.compare"))
          .accessibilityAddTraits(comparing ? .isSelected : [])
        }
      }
      ToolbarItem(placement: .topBarTrailing) {
        Button {
          adding = true
        } label: {
          if book.uploading {
            ProgressView()
          } else {
            Image(systemName: "plus").barIcon()
          }
        }
        .disabled(book.uploading)
        .accessibilityLabel(Text("photos.add"))
      }
    }
    .loadTask { if case .loading = book.phase { await book.load() } }
    .loadTask { if let insights = flow?.insights, !insights.loaded { await insights.load() } }
    .loadTask {
      if checks == nil { checks = services?.makeBodyChecks(userId: book.userId) }
      await checks?.load()
    }
    .loadTask(id: [book.photos.count, checks?.results.count ?? 0]) { await screenOldEstimates() }
    .refreshable { await book.load() }
    .card(isPresented: $adding) {
      AddProgressPhotoSheet(today: book.today) { jpeg, pose, date in
        adding = false
        Task { report(await book.upload(jpeg: jpeg, pose: pose, date: date)) }
      }
    }
    .card(item: $pair) { CompareSheet(book: book, pair: $0, checks: checks, insights: flow?.insights, unit: unit, lengthUnit: lengthUnit) }
    .card(item: $detail, onDismiss: {
      // Trang ảnh trượt đi hẳn rồi mới mở màn ghi: hai trang đổi chỗ cùng lúc thì ngăn xếp bỏ mất một.
      logging = logNext
      logNext = nil
    }) { p in
      PhotoDetailSheet(
        book: book, photo: p, pose: poseName(p.pose), checks: checks,
        measure: { await measure(p) },
        log: { r in
          logNext = LogBodyFat(result: r)
          detail = nil
        },
        delete: { await delete(p) })
    }
    .card(isPresented: $lockedBodyCheck) { LockedFeatureView(feature: .bodyCheck) }
    .card(item: $logging) { item in
      let userId = book.userId
      LogMeasurementView(
        makeLogger: { services?.makeMeasurementLogger(userId: userId) },
        prefill: .init(
          date: item.result.date?.calendarDate ?? Date(),
          fields: [.bodyFat: BodyCheck.measurementText(item.result)],
          note: String(localized: "photos.ai.log.note \(BodyCheck.range(item.result))")))
    }
    .alert(
      Text("photos.delete.title"), isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
      presenting: confirm
    ) { p in
      Button("common.cancel", role: .cancel) {}
      Button("photos.delete.confirm", role: .destructive) { Task { await delete(p) } }
    }
    .dsHaptic(.selection, trigger: selected)
  }

  // MARK: - Ô ảnh

  /// Ô ảnh (làm lại 05/12, Kiệt: "sửa lại UI UX"): tư thế + ngày nằm trên ảnh (dải tối ở đáy), chỉ hiện
  /// nhãn "~14%" khi đã ước tính. Chạm mở màn chi tiết — nơi ước tính, ghi vào Số đo và xoá. Hàng
  /// tư thế · ngày · thùng rác dưới ảnh đã bỏ: nút xoá nằm sát lưới dễ chạm nhầm; xoá vẫn có ở
  /// màn chi tiết, nhấn giữ (menu) và VoiceOver.
  private func cell(_ p: ProgressPhotos.Photo) -> some View {
    let isOn = selected.contains(p.id)
    let when = Self.when(p)
    let result = checks?.result(for: p.id)
    return Color.clear
      .aspectRatio(0.8, contentMode: .fit)
      .overlay { ProgressPhotoImage(book: book, photo: p) }
      .overlay(alignment: .bottomLeading) {
        VStack(alignment: .leading, spacing: 0) {
          Text(verbatim: poseName(p.pose)).font(DS.TextStyle.footnote.weight(.semibold))
          Text(verbatim: when).font(DS.TextStyle.caption).opacity(0.8)
        }
        .foregroundStyle(.white)
        .padding(DS.Spacing.sm)
        .padding(.top, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        // dải tối cao theo chữ: cao cố định thì chữ phóng to nằm thẳng trên ảnh sáng
        .background(LinearGradient(colors: [.black.opacity(0), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
      }
      .overlay(alignment: .topLeading) {
        if let result, !comparing {
          Label {
            Text(verbatim: BodyCheck.label(result)).monospacedDigit()
          } icon: {
            Image(systemName: "drop.halffull")
          }
          .font(DS.TextStyle.caption.weight(.semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 8)
          .frame(minHeight: 26)
          .background(.black.opacity(0.5), in: Capsule())
          .padding(DS.Spacing.xs)
        }
      }
      .overlay(alignment: .topTrailing) {
        if comparing {
          Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isOn ? DS.Color.primary.swiftUI : .white)
            .shadow(color: .black.opacity(0.4), radius: 3)
            .padding(DS.Spacing.xs)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
      .overlay {
        if isOn {
          RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
            .strokeBorder(DS.Color.primary.swiftUI, lineWidth: 3)
        }
      }
      .contentShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
      .onTapGesture { if comparing { toggle(p) } else { detail = p } }
      .contextMenu {
        if !comparing {
          Button(role: .destructive) { confirm = p } label: { Label("photos.delete.action", systemImage: "trash") }
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: "\(poseName(p.pose)) \(when)"))
      .accessibilityValue(Text(verbatim: result.map { String(localized: "photos.ai.result \(BodyCheck.range($0))") } ?? ""))
      .accessibilityAddTraits(comparing ? (isOn ? [.isButton, .isSelected] : .isButton) : [.isButton, .isImage])
      .accessibilityAction { if comparing { toggle(p) } else { detail = p } }
      .accessibilityAction(named: Text("photos.delete.action")) { if !comparing { confirm = p } }
  }

  static func when(_ p: ProgressPhotos.Photo) -> String { p.date.map(day) ?? "" }

  static func day(_ d: LocalDate) -> String {
    d.calendarDate.formatted(.dateTime.day().month(.abbreviated).year().locale(.app))
  }

  // MARK: - Đo cơ thể bằng AI (04/11)

  /// Thẻ xu hướng: mỡ cơ thể ước tính theo các lần đo, đường nhỏ + thay đổi từ lần đầu.
  private func trendCard(_ t: BodyCheck.Trend) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(alignment: .firstTextBaseline) {
        Text("photos.ai.trend").font(DS.TextStyle.footnote.weight(.semibold))
        Spacer()
        Text(verbatim: (t.change > 0 ? "+" : t.change < 0 ? "−" : "±")
          + abs(t.change).formatted(.number.precision(.fractionLength(1)).locale(.app)) + " " + String(localized: "photos.ai.points"))
          .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
          .foregroundStyle(t.change <= 0 ? DS.Color.readinessGreen.swiftUI : DS.Color.mutedForeground.swiftUI)
      }
      BodyTrendChart(
        points: t.points.enumerated().map { i, p in BodyTrendChart.Point(id: i, date: p.date.calendarDate, value: p.pct) },
        estimate: true, showsEveryPoint: true, height: 96)
      .accessibilityHidden(true)
      Text("photos.ai.disclaimer").font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(DS.Spacing.card)
    .dsCard()
    .accessibilityElement(children: .combine)
  }

  /// Cỡ ảnh cho bộ nhận diện trên máy: đúng ảnh của lưới, đã có sẵn trong bộ nhớ.
  private static let screenPixels = 800

  /// Ảnh đã ước tính từ trước khi có luật 23/12: máy xem lại, ảnh không đạt thì giấu con số (lưới, biểu đồ, so sánh).
  private func screenOldEstimates() async {
    guard let checks else { return }
    for p in book.photos where checks.result(for: p.id) != nil {
      guard !Task.isCancelled else { return }
      if let image = await ProgressPhotoImages.shared.image(p, in: book, pixels: Self.screenPixels),
        let why = await BodyPhotoScreener.rejection(image)
      {
        checks.hide(p.id, why)
      }
    }
  }

  /// Tải đúng ảnh ấy rồi gửi đi đo, kèm giới tính / cao / cân của hồ sơ làm gợi ý.
  /// `nil` = đo xong (kết quả vào `checks`); chuỗi = lý do chưa đo được, màn chi tiết hiện tại chỗ.
  private func measure(_ p: ProgressPhotos.Photo) async -> String? {
    // Gói không có "Đo AI" (chỉ khi khoá bật): đóng màn chi tiết rồi mở thẻ khoá — hai sheet
    // không mở chồng cùng lúc được nên chờ sheet chi tiết đóng xong.
    if case .locked = PlanAccess.shared.access(.bodyCheck) {
      detail = nil
      try? await Task.sleep(for: .milliseconds(450))
      lockedBodyCheck = true
      return nil
    }
    guard await services?.aiConsent.ask() ?? false else { return nil }
    guard let checks, let data = await ProgressPhotoImages.shared.data(p, in: book) else {
      return String(localized: "photos.ai.failed")
    }
    // Sai rõ ràng thì máy nói ngay, không gửi đi và không mất lượt.
    if let image = await ProgressPhotoImages.shared.image(p, in: book, pixels: Self.screenPixels),
      let why = await BodyPhotoScreener.rejection(image)
    {
      checks.hide(p.id, why)
      return nil
    }
    var profile: Profile?
    if let services {
      let pb = services.makeProfileBook(userId: book.userId)
      await pb.loadCached()
      profile = pb.profile
    }
    // Ngôn ngữ của app, không phải vùng của máy: ghi chú của lần đo hiện ngay trên màn này.
    let lang = services?.preferences.lang.rawValue ?? "vi"
    switch await checks.measure(
      photoId: p.id, jpeg: data, lang: lang, sex: profile?.sex, heightCm: profile?.heightCm, weightKg: profile?.weightKg)
    {
    case .measured:
      PlanAccess.shared.recordUse(.bodyCheck)
      return nil
    case .rejected(let why):
      PlanAccess.shared.recordUse(.bodyCheck)
      checks.hide(p.id, why)
      return nil
    case .failed(let f): return WeeklyReviewView.failureText(f)
    }
  }

  private func poseName(_ pose: String) -> String {
    switch pose {
    case "side": String(localized: "photos.pose.side")
    case "back": String(localized: "photos.pose.back")
    default: String(localized: "photos.pose.front")
    }
  }

  private func toggle(_ p: ProgressPhotos.Photo) {
    if let i = selected.firstIndex(of: p.id) {
      selected.remove(at: i)
      return
    }
    selected.append(p.id)
    if selected.count > 2 { selected.removeFirst() }
    if selected.count == 2 {
      let byId = Dictionary(uniqueKeysWithValues: book.photos.map { ($0.id, $0) })
      if let a = byId[selected[0]], let b = byId[selected[1]] {
        let (before, after) = ProgressPhotos.ordered(a, b)
        pair = Pair(before: before, after: after)
      }
    }
  }

  // MARK: - Việc

  /// Ảnh đang tải lên, hay tải hỏng và chờ thử lại — thấy được ảnh nào, chụp lại không cần.
  private func pendingCard(_ p: ProgressPhotosBook.Pending) -> some View {
    HStack(spacing: DS.Spacing.md) {
      if let image = UIImage(data: p.jpeg) {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .frame(width: 56, height: 70)
          .clipShape(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
          .accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(String(localized: book.uploading ? "photos.uploading" : "photos.pending")).font(DS.TextStyle.body.weight(.semibold))
        Text(verbatim: "\(poseName(p.pose.rawValue)) · \(Self.day(p.date))")
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if let notice, !book.uploading {
          Text(verbatim: notice)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        if !book.uploading {
          HStack(spacing: DS.Spacing.lg) {
            Button(String(localized: "onboarding.gate.retry")) {
              notice = nil
              Task { report(await book.retryPending()) }
            }
            .foregroundStyle(DS.Color.primary.swiftUI)
            Button(String(localized: "photos.pending.drop")) {
              ConfirmAlert.present(
                title: String(localized: "photos.pending.drop.title"), message: String(localized: "photos.pending.drop.body"),
                confirm: String(localized: "photos.pending.drop"), cancel: String(localized: "common.cancel")
              ) {
                book.dropPending()
                notice = nil
              }
            }
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .buttonStyle(TapTargetStyle())
        }
      }
      Spacer(minLength: 0)
      if book.uploading { ProgressView() }
    }
    .padding(DS.Spacing.md)
    .dsCard()
  }

  private func report(_ outcome: ProgressPhotosBook.Outcome) {
    switch outcome {
    case .done:
      notice = nil
      services?.exploreDone(.photo)
    case .busy: notice = nil
    case .nothingWritten: notice = String(localized: "photos.error.generic")
    case .failed(let f): notice = Self.message(f)
    }
  }

  private func delete(_ p: ProgressPhotos.Photo) async {
    switch await book.delete(p) {
    case .done, .busy: notice = nil
    case .nothingWritten: notice = String(localized: "photos.error.nothingwritten")
    case .failed(let f): notice = Self.message(f)
    }
  }

  static func message(_ f: ProgressPhotosFailure) -> String {
    switch f {
    case .offline: String(localized: "photos.error.offline")
    case .tooLarge: String(localized: "photos.error.toolarge")
    case .server: String(localized: "photos.error.generic")
    }
  }
}

// MARK: - Thêm ảnh

/// Chọn tư thế rồi chụp (camera trước) hoặc chọn từ thư viện; ảnh nén về JPEG
/// cạnh ≤ 1920 px, chất lượng 0.6 (`photo-size.ts`).
///
/// 22/12: ảnh từ thư viện qua một bước xem lại — thấy ảnh, tư thế, "Ngày chụp" (đọc trong ảnh, sửa được) rồi mới
/// tải lên. Ảnh chụp ngay thì là hôm nay, đi thẳng.
private struct AddProgressPhotoSheet: View {
  let today: LocalDate
  let onPicked: (Data, ProgressPhotos.Pose, LocalDate?) -> Void

  private struct Review {
    let jpeg: Data
    let image: UIImage
    /// Ảnh có ghi ngày chụp; không có thì nhắc chọn.
    let dated: Bool
  }
  @State private var review: Review?
  /// Ảnh vừa chọn không ước tính được % mỡ: nói trước khi lưu, vẫn cho lưu.
  @State private var refused: BodyCheck.Rejection?
  @State private var date = Date()

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var pose: ProgressPhotos.Pose = .front
  @State private var camera = false
  @State private var item: PhotosPickerItem?
  @State private var denied = false
  /// Ảnh iCloud chưa có trên máy: tải mất vài giây, tải hỏng thì nói ra (22/12; trước màn hình đứng im).
  @State private var loading = false
  @State private var loadFailed = false

  var body: some View {
    PageStack {
      PaperForm {
        Picker(selection: $pose) {
          Text("photos.pose.front").tag(ProgressPhotos.Pose.front)
          Text("photos.pose.side").tag(ProgressPhotos.Pose.side)
          Text("photos.pose.back").tag(ProgressPhotos.Pose.back)
        } label: {
          Text("photos.pose")
        }
        .pickerStyle(.segmented)
        if let review { reviewRows(review) }
        Section {
          if review == nil, UIImagePickerController.isSourceTypeAvailable(.camera) {
            Button {
              Task { await openCamera() }
            } label: {
              Label("photos.take", systemImage: "camera")
            }
          }
          PhotosPicker(selection: $item, matching: .images) {
            HStack {
              Label(review == nil ? "photos.library" : "photos.library.other", systemImage: "photo.on.rectangle")
              if loading {
                Spacer()
                ProgressView()
              }
            }
          }
          .disabled(loading)
        } footer: {
          if review == nil { Text("photos.add.tip").foregroundStyle(DS.Color.mutedForeground.swiftUI) }
        }
        if loadFailed {
          Text("photos.load.failed").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.destructive.swiftUI)
        }
        if denied {
          Section {
            Text("photos.camera.denied").font(DS.TextStyle.footnote)
            Button("photos.camera.settings") {
              if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
          }
        }
      }
      .navigationTitle(Text("photos.add"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .cardClose(String(localized: "common.cancel")) { dismiss() }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if let review {
          DSButton(String(localized: "common.save")) { onPicked(review.jpeg, pose, LocalDate(calendarDate: date)) }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.top, DS.Spacing.sm)
            .barBottomRoom()
            .ascndBottomBar()
        }
      }
      .onChange(of: item) { _, new in
        guard let new else { return }
        loading = true
        loadFailed = false
        Task {
          let data = try? await new.loadTransferable(type: Data.self)
          loading = false
          // Bỏ chọn để chọn lại đúng ảnh ấy vẫn được tính là một lần chọn mới.
          item = nil
          if let data, let image = UIImage(data: data), let jpeg = Self.jpeg(image) {
            let taken = ProgressPhotos.captureDate(exif: Self.exifDate(data), today: today)
            date = (taken ?? today).calendarDate
            refused = nil
            review = Review(jpeg: jpeg, image: image, dated: taken != nil)
            refused = await BodyPhotoScreener.rejection(image)
          } else {
            loadFailed = true
          }
        }
      }
      .fullScreenCover(isPresented: $camera) {
        CameraPicker { image in
          camera = false
          if let image, let jpeg = Self.jpeg(image) { onPicked(jpeg, pose, nil) }
        }
        .ignoresSafeArea()
      }
    }
    // Lúc đầu chỉ có ba lựa chọn: tấm cao vừa chúng (23/12: trước mở hết màn, trống hơn nửa); có ảnh thì tự cao lên.
    .fittedPageSheet()
  }

  @ViewBuilder private func reviewRows(_ review: Review) -> some View {
    // Trên ảnh, không ở dưới: máy nhỏ thì nút "Lưu" che mất và người dùng lưu mà không thấy (23/12).
    if let refused {
      Label {
        Text("photos.reject.keep \(BodyPhotoRules.reason(refused))").fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "info.circle").foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .font(DS.TextStyle.footnote)
    }
    Section {
      Image(uiImage: review.image)
        .resizable()
        .scaledToFit()
        .frame(maxWidth: .infinity, maxHeight: 280)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        .accessibilityHidden(true)
      DatePicker("photos.date", selection: $date, in: ...today.calendarDate, displayedComponents: .date)
        // Ô ngày của hệ thống không xuống dòng: chữ lớn nhất thì nó rộng hơn màn và đẩy cả trang tràn ngang.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    } footer: {
      Text(LocalizedStringKey(review.dated ? "photos.date.fromPhoto" : "photos.date.unknown")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  /// `DateTimeOriginal` trong ảnh gốc — đọc từ chính tệp đã chọn, không cần quyền Ảnh.
  static func exifDate(_ data: Data) -> String? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any]
    else { return nil }
    return exif[kCGImagePropertyExifDateTimeOriginal] as? String
  }

  private func openCamera() async {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized: camera = true
    case .notDetermined:
      if await AVCaptureDevice.requestAccess(for: .video) { camera = true } else { denied = true }
    default: denied = true
    }
  }

  /// Cạnh dài ≤ 1920 px, JPEG 0.6; còn quá 5 MiB thì hạ chất lượng một lần.
  static func jpeg(_ image: UIImage) -> Data? {
    let size = image.size
    let scale = min(1, ProgressPhotos.maxEdge / max(size.width, size.height, 1))
    let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    if let data = resized.jpegData(compressionQuality: ProgressPhotos.jpegQuality), data.count <= ProgressPhotos.maxBytes {
      return data
    }
    return resized.jpegData(compressionQuality: 0.4)
  }
}

/// Camera trước của hệ thống (`UIImagePickerController`).
private struct CameraPicker: UIViewControllerRepresentable {
  let done: (UIImage?) -> Void

  func makeUIViewController(context: Context) -> UIImagePickerController {
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    if UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
    picker.delegate = context.coordinator
    return picker
  }

  func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

  func makeCoordinator() -> Coordinator { Coordinator(done: done) }

  final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let done: (UIImage?) -> Void
    init(done: @escaping (UIImage?) -> Void) { self.done = done }

    func imagePickerController(
      _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      done(info[.originalImage] as? UIImage)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
  }
}

// MARK: - So sánh

private struct CompareSheet: View {
  let book: ProgressPhotosBook
  let pair: ProgressPhotosView.Pair
  let checks: BodyChecksBook?
  let insights: InsightBook?
  let unit: WeightUnit
  let lengthUnit: MeasurementLog.LengthUnit

  @Environment(\.dismiss) private var dismiss
  @State private var result: ProgressPhotos.Comparison?
  /// Sức mạnh lúc chụp từng ảnh (23/12): các bài có số ở cả hai ảnh đứng trước.
  @State private var strength: [GymStrength.Pair] = []

  var body: some View {
    PageStack {
      ScrollView {
        VStack(spacing: DS.Spacing.md) {
          HStack(spacing: DS.Spacing.sm) {
            column(pair.before)
            column(pair.after)
          }
          if !rows.isEmpty { table(rows) }
          if !strength.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
              Text("strength.title").groupTitle()
              table(strengthRows)
              Text("strength.compare.note")
                .font(DS.TextStyle.caption)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .padding(.horizontal, DS.Spacing.sm)
            }
          }
        }
        .padding(DS.Spacing.md)
      }
      .navigationTitle(Text("photos.compare"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .cardClose(String(localized: "photos.close")) { dismiss() }
      .loadTask { result = await book.comparison(pair.before, pair.after) }
      .loadTask { await readStrength() }
    }
    .fittedPageSheet()
  }

  private func column(_ p: ProgressPhotos.Photo) -> some View {
    VStack(spacing: DS.Spacing.xs) {
      Color.clear
        .aspectRatio(0.75, contentMode: .fit)
        .overlay { ProgressPhotoImage(book: book, photo: p) }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.md))
        .accessibilityHidden(true)
      if let d = p.date {
        Text(d.calendarDate, format: .dateTime.day().month(.abbreviated).year().locale(.app))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .frame(maxWidth: .infinity)
  }

  private func readStrength() async {
    guard let insights, let before = pair.before.date, let after = pair.after.date,
      let all = await insights.performances(since: before.adding(days: -GymStrength.freshDays))
    else { return }
    strength = GymStrength.pairs(all, before: before, after: after)
  }

  private var strengthRows: [Row] {
    strength.map { p in
      func shown(_ kg: Double) -> Double { unit.convert(kg).rounded() }
      var change: String?
      if let a = p.before, let b = p.after { change = WeightTrendCard.signed(shown(b) - shown(a)) + " " + unit.label }
      return Row(
        id: p.key, label: p.name, before: p.before.map { GymStrengthText.weight($0, unit) },
        after: p.after.map { GymStrengthText.weight($0, unit) }, change: change)
    }
  }

  private func table(_ rows: [Row]) -> some View {
    VStack(spacing: 0) {
      ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
        if i > 0 { RowDivider() }
        row(r)
      }
    }
    .dsCard()
  }

  private struct Row: Identifiable {
    let id: String
    let label: String
    let before: String?
    let after: String?
    let change: String?
  }

  /// Chỉ những số có ở ít nhất một ảnh. Mức thay đổi là hiệu của hai số ĐANG HIỆN.
  private var rows: [Row] {
    func make(_ id: String, _ label: String, _ a: Double?, _ b: Double?, _ unit: String, approx: Bool = false) -> Row? {
      guard a != nil || b != nil else { return nil }
      func shown(_ x: Double) -> Double { (x * 10).rounded(.toNearestOrEven) / 10 }
      func text(_ x: Double) -> String { (approx ? "~" : "") + WeightTrendCard.number(x) + unit }
      var change: String?
      if let a, let b { change = WeightTrendCard.signed(shown(b) - shown(a)) + (approx ? " " + String(localized: "photos.ai.points") : unit) }
      return Row(id: id, label: label, before: a.map(text), after: b.map(text), change: change)
    }
    func length(_ cm: Double?) -> Double? { cm.map { lengthUnit == .inches ? $0 / Units.cmPerIn : $0 } }
    // Mỡ ước tính từ ảnh chỉ đáng tin đến phần trăm, như nhãn "~19%" trên ảnh.
    func fat(_ p: ProgressPhotos.Photo) -> Double? { checks?.result(for: p.id).map { $0.pct.rounded() } }
    return [
      make(
        "weight", String(localized: "photos.compare.weight"), result?.weightBefore.map { unit.convert($0) },
        result?.weightAfter.map { unit.convert($0) }, " " + unit.label),
      make(
        "waist", String(localized: "photos.compare.waist"), length(result?.waistBefore), length(result?.waistAfter),
        " " + lengthUnit.label),
      make("fat", String(localized: "photos.ai.trend"), fat(pair.before), fat(pair.after), "%", approx: true),
    ].compactMap { $0 }
  }

  /// Số nằm thẳng dưới ảnh của nó, tên và mức thay đổi ở giữa (23/12: trước là "— → 75.9kg (—)" trên một dòng).
  private func row(_ r: Row) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      value(r.before)
      VStack(spacing: 2) {
        Text(verbatim: r.label).font(DS.TextStyle.caption).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if let change = r.change {
          Text(verbatim: change).font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        }
      }
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      value(r.after)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 12)
    .accessibilityElement(children: .combine)
  }

  private func value(_ text: String?) -> some View {
    Text(verbatim: text ?? String(localized: "metric.note.noData"))
      .font(text == nil ? DS.TextStyle.footnote : DS.TextStyle.body.weight(.semibold).monospacedDigit())
      .foregroundStyle(text == nil ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
  }
}

// MARK: - Chi tiết một ảnh

/// Màn chi tiết một ảnh (05/12, thay hộp thoại chữ "Estimated body fat… Confidence… OK"): ảnh lớn,
/// thẻ ước tính % mỡ (khoảng to, độ tin bằng vạch + chữ, ghi chú của lần đo, lời nhắc "ước tính, không
/// phải số đo"), nút chính "Ghi vào Số đo"; chưa ước tính thì một nút "Ước tính % mỡ" và lỗi hiện tại chỗ.
/// Xoá ở cuối, hỏi lại trước khi xoá.
private struct PhotoDetailSheet: View {
  let book: ProgressPhotosBook
  let photo: ProgressPhotos.Photo
  let pose: String
  let checks: BodyChecksBook?
  let measure: () async -> String?
  let log: (BodyCheck.Result) -> Void
  let delete: () async -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var problem: String?
  @State private var confirmDelete = false

  private var result: BodyCheck.Result? { checks?.result(for: photo.id) }
  /// Từ lúc bấm: tải ảnh gốc, máy xem ảnh, rồi mới tới lượt AI.
  @State private var working = false
  private var busy: Bool { working || checks?.measuring.contains(photo.id.lowercased()) == true }

  var body: some View {
    PageStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          // Khung 4:5 cố định: ảnh đang tải / hỏng vẫn giữ chỗ, không làm màn nhảy.
          Color.clear
            .aspectRatio(0.8, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: 440)
            .overlay { ProgressPhotoImage(book: book, photo: photo, pixels: 1920, fit: true, retry: true) }
            .background(DS.Color.secondary.swiftUI)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
          if checks != nil { estimate }
          Button(role: .destructive) {
            confirmDelete = true
          } label: {
            Label("photos.delete.action", systemImage: "trash")
          }
          .buttonStyle(.wideRemove)
        }
        .padding(DS.Spacing.md)
      }
      .ascndPage()
      .navigationTitle(Text(verbatim: "\(pose) · \(ProgressPhotosView.when(photo))"))
      .navigationBarTitleDisplayMode(.inline)
      .cardClose(String(localized: "common.close")) { dismiss() }
      .alert(Text("photos.delete.title"), isPresented: $confirmDelete) {
        Button("common.cancel", role: .cancel) {}
        Button("photos.delete.confirm", role: .destructive) {
          Task {
            await delete()
            dismiss()
          }
        }
      }
    }
  }

  private func run() {
    problem = nil
    working = true
    Task {
      problem = await measure()
      working = false
    }
  }

  /// Nói ngay cạnh nút gửi, mỗi lần: ảnh cơ thể riêng tư hơn mọi thứ khác app gửi (27/12).
  private var sentNote: some View {
    Text("photos.ai.google")
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var estimate: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack {
        Text("photos.ai.trend")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Spacer()
        IntelligenceBadge(size: 12)
      }
      if let r = result {
        Text(verbatim: BodyCheck.range(r))
          .font(DS.TextStyle.number(40, .largeTitle).weight(.bold))
          .accessibilityLabel(Text("photos.ai.result \(BodyCheck.range(r))"))
        confidence(r.confidence)
        if !r.note.isEmpty {
          Label {
            Text(verbatim: r.note).fixedSize(horizontal: false, vertical: true)
          } icon: {
            Image(systemName: "lightbulb").foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .font(DS.TextStyle.body)
        }
        Text("photos.ai.disclaimer")
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        Button {
          log(r)
        } label: {
          Text("photos.ai.log")
        }
        .buttonStyle(.wideFilled)
        if let problem {
          Text(verbatim: problem).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.destructive.swiftUI)
        }
        Button(action: run) {
          HStack(spacing: 8) {
            if busy { ProgressView() }
            Text(busy ? "photos.ai.measuring" : "photos.ai.again")
          }
        }
        .buttonStyle(.wideOutline)
        .disabled(busy)
        sentNote
      } else {
        let refused = checks?.hidden[photo.id.lowercased()]
        if let refused {
          Text("photos.reject.title").font(DS.TextStyle.title2)
          Text(verbatim: BodyPhotoRules.reason(refused))
            .font(DS.TextStyle.body)
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Text("photos.ai.intro")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        BodyPhotoRules(broken: refused).padding(.vertical, DS.Spacing.xs)
        if let problem {
          Label(problem, systemImage: "exclamationmark.circle")
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        }
        // Ảnh đã bị từ chối thì không mời bấm lại: cùng ảnh ấy vẫn ra cùng câu trả lời, mà mỗi lần tốn một lượt.
        if refused == nil {
          Button(action: run) {
            HStack(spacing: 8) {
              if busy { ProgressView().tint(DS.Color.primaryForeground.swiftUI) }
              Text(busy ? "photos.ai.measuring" : "photos.ai.measure")
            }
          }
          .buttonStyle(.wideFilled)
          .disabled(busy)
          sentNote
        }
      }
    }
    .padding(DS.Spacing.card)
    .dsCard()
  }

  /// Ba vạch như cột sóng + chữ "Độ tin: vừa" — độ tin không chỉ nói bằng chữ.
  private func confidence(_ c: BodyCheck.Confidence) -> some View {
    let level = c == .high ? 3 : c == .medium ? 2 : 1
    let text: String =
      switch c {
      case .high: String(localized: "photos.ai.conf.high")
      case .medium: String(localized: "photos.ai.conf.medium")
      case .low: String(localized: "photos.ai.conf.low")
      }
    return HStack(spacing: 8) {
      HStack(alignment: .bottom, spacing: 3) {
        ForEach(1...3, id: \.self) { i in
          RoundedRectangle(cornerRadius: 1.5)
            .fill(i <= level ? DS.Color.foreground.swiftUI : DS.Color.ringTrack.swiftUI)
            .frame(width: 5, height: CGFloat(5 + i * 4))
        }
      }
      .accessibilityHidden(true)
      Text(verbatim: text).font(DS.TextStyle.footnote)
    }
  }
}
