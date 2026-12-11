import ASCNDCore
import ASCNDDesignSystem
// AVCaptureSession chưa `Sendable` trong SDK; bật / tắt trên hàng nền là cách Apple khuyên.
@preconcurrency import AVFoundation
import PhotosUI
import SwiftUI

/// Chụp ảnh món (#527, chủ dự án bật 13/10) — `app/scan-food.tsx` @ fac9ac2 trên
/// edge function `scan-food`: chụp một tấm, AI trả các món (một khẩu phần mỗi
/// món), món vào bữa đang ghi.
///
/// Như RN: hai chế độ Món ăn / Nhãn dinh dưỡng; JPEG chất lượng 0,5; món kcal 0
/// bị bỏ; lỗi của hàm theo `AI_FAILURE_KEY`.
///
/// Khác RN (tốt hơn, NATIVE_IMPROVEMENTS):
/// - chọn ảnh từ THƯ VIỆN (ảnh chụp lúc ăn, ghi sau) — RN chỉ có camera;
/// - XEM LẠI trước khi thêm: bỏ chọn món AI nhận sai, sửa tên / kcal / macro,
///   chỉnh phần ăn ½–2 — RN thêm thẳng mọi món AI thấy;
/// - ảnh được thu nhỏ (cạnh dài 1600 px) trước khi gửi: nhanh hơn, không chạm
///   trần 4 triệu ký tự của hàm.
///
/// 05/12 (Kiệt: "cải thiện tính năng chụp ảnh nhận diện món ăn bằng AI"):
/// - thẻ tổng kcal + đạm / tinh bột / béo của các món đang chọn;
/// - mỗi món ghi phần AI thấy ("1 bát · 200 g"), nút phần ăn ghi số gam;
/// - món AI không chắc (`confidence == .low`) có nhãn "Kiểm lại";
/// - "Chưa đúng? Nói thêm cho AI": gửi lại CÙNG ảnh kèm lời người dùng sửa.
struct ScanFoodView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Các món người dùng giữ — nơi gọi thêm vào bữa rồi đóng màn.
  let onAdd: ([MealLog.Food]) -> Void

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
  @State private var mode: AIFood.ScanMode = .food
  @State private var phase: Phase = .capture
  /// Khoá theo gói, chốt lúc mở màn (05/12): lượt vừa dùng không khoá giữa chừng.
  @State private var lockedAtOpen: Bool?
  @State private var picked: PhotosPickerItem?
  @State private var shutter = CameraShutter()
  @State private var rows: [Row] = []
  @State private var editing: String?
  @State private var work: Task<Void, Never>?
  /// Số lần bấm "Thêm" thành công — trigger rung `.success` (xem `bottomBar`).
  /// Trước rung theo `kept.count`, tức là cả lúc mới chọn món để xem.
  @State private var addedTick = 0
  /// Lời người dùng sửa cho AI ("cơm gạo lứt, nửa bát"), gửi kèm khi phân tích lại.
  @State private var note = ""
  @FocusState private var noteFocused: Bool
  /// Ô "Nói thêm cho AI" đang mở (gọn: mặc định chỉ một dòng mời).
  @State private var noteOpen = false

  enum Phase: Equatable {
    case capture
    case analyzing(UIImage)
    case review(UIImage)
    case failed(UIImage, String)
  }

  /// Một món trong danh sách xem lại: số của AI (một khẩu phần) + phần ăn.
  struct Row: Identifiable, Equatable {
    var item: AIFood.ScannedItem
    var keep = true
    var portion = 1.0
    var id: String { item.id }
    var kcal: Double { (item.kcal * portion).rounded() }
    /// Số gam theo phần ăn đang chọn; nil khi AI không ước lượng.
    var grams: Double? { item.servingG > 0 ? (item.servingG * portion).rounded() : nil }

    func food() -> MealLog.Food {
      func p(_ x: Double) -> Double { (x * portion).rounded() }
      return MealLog.Food(
        id: item.id, foodItemId: nil, name: item.name, kcal: p(item.kcal), protein: p(item.protein),
        carbs: p(item.carbs), fat: p(item.fat), fiber: p(item.fiber))
    }
  }

  /// Máy có camera sau (simulator: không).
  private static let hasCamera =
    AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil

  private var cameraUsable: Bool { Self.hasCamera && permission == .authorized }

  private var locked: Bool {
    if let lockedAtOpen { return lockedAtOpen }
    if case .locked = PlanAccess.shared.access(.scanFood) { return true }
    return false
  }

  var body: some View {
    if locked {
      LockedFeatureView(feature: .scanFood, freeTitle: String(localized: "locked.free.scanFood")) { dismiss() }
        .onAppear { lockedAtOpen = true }
    } else {
      scanner.onAppear { if lockedAtOpen == nil { lockedAtOpen = false } }
    }
  }

  private var scanner: some View {
    NavigationStack {
      Group {
        switch phase {
        case .capture: capture
        case .analyzing(let img): analyzing(img)
        case .review(let img): review(img)
        case .failed(let img, let message): failed(img, message)
        }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { dismiss() } label: {
            Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
          }
          .accessibilityLabel(Text(String(localized: "common.close")))
        }
      }
      .navigationTitle(Text(String(localized: "sf.title")))
      .navigationBarTitleDisplayMode(.inline)
      .toolbarColorScheme(phase == .capture ? .dark : nil, for: .navigationBar)
    }
    .task {
      if Self.hasCamera, permission == .notDetermined {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        permission = granted ? .authorized : .denied
      }
    }
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task {
        if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
          analyze(img)
        }
      }
    }
    .onDisappear { work?.cancel() }
  }

  // MARK: - Chụp

  private var capture: some View {
    ZStack {
      Color.black.ignoresSafeArea()
      if cameraUsable {
        CameraPreview(shutter: shutter).ignoresSafeArea()
        RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
          .strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, dash: mode == .label ? [8, 6] : []))
          .aspectRatio(mode == .label ? 0.72 : 1, contentMode: .fit)
          .padding(.horizontal, 36)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      } else {
        noCamera
      }
    }
    .safeAreaInset(edge: .top) { modePicker }
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: DS.Spacing.sm) {
        if cameraUsable, mode == .food { spotChip }
        captureBar
      }
    }
    .onChange(of: mode, initial: true) { _, m in shutter.foodMode = m == .food }
  }

  /// Nhận diện trên máy khi ngắm (Kiệt 11/12): đã thấy món / chưa thấy; trước khung đầu tiên thì nhắc
  /// chạm để lấy nét. Chỉ ở chế độ chụp món.
  private var spotChip: some View {
    let spot = shutter.spot
    let (icon, text, tint): (String, String, Color) =
      switch spot?.food {
      case true?: ("checkmark.circle.fill", String(localized: "sf.spot.food"), DS.Color.readinessGreen.swiftUI)
      case false?: ("viewfinder", String(localized: "sf.spot.none"), .white)
      case nil: ("hand.tap", String(localized: "sf.spot.tap"), .white)
      }
    return HStack(spacing: 6) {
      Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
      Text(text)
    }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 12)
      .padding(.vertical, 7)
      .background(.black.opacity(0.55), in: Capsule())
      .overlay(Capsule().strokeBorder(spot?.food == true ? tint.opacity(0.9) : .clear, lineWidth: 1.5))
      .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: spot?.food)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.updatesFrequently)
  }

  private var modePicker: some View {
    VStack(spacing: DS.Spacing.sm) {
      HStack(spacing: 4) {
        ForEach(AIFood.ScanMode.allCases, id: \.self) { m in
          let on = mode == m
          Button { mode = m } label: {
            Text(m == .food ? String(localized: "sf.mode.food") : String(localized: "sf.mode.label"))
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(on ? .black : .white)
              .padding(.horizontal, DS.Spacing.md)
              .frame(minHeight: 36)
              .background(on ? Color.white : .clear, in: Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(on ? .isSelected : [])
        }
      }
      .padding(4)
      .background(.black.opacity(0.45), in: Capsule())
      Text(mode == .food ? String(localized: "sf.hint.food") : String(localized: "sf.hint.label"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(.white.opacity(0.85))
        .multilineTextAlignment(.center)
        .padding(.horizontal, DS.Spacing.lg)
    }
    .padding(.top, DS.Spacing.sm)
    .dsHaptic(.selection, trigger: mode)
  }

  private var captureBar: some View {
    HStack {
      PhotosPicker(selection: $picked, matching: .images) {
        VStack(spacing: 4) {
          Image(systemName: "photo.on.rectangle")
            .font(.system(size: 20, weight: .semibold))
            .frame(width: 52, height: 52)
            .background(.white.opacity(0.16), in: Circle())
          Text(String(localized: "sf.library")).font(DS.TextStyle.caption)
        }
        .foregroundStyle(.white)
      }
      .frame(maxWidth: .infinity)
      Button {
        Task { if let img = await shutter.take() { analyze(img) } }
      } label: {
        ZStack {
          Circle().fill(.white).frame(width: 66, height: 66)
          Circle().strokeBorder(.white.opacity(0.6), lineWidth: 3).frame(width: 80, height: 80)
        }
      }
      .buttonStyle(TodayPressStyle())
      .disabled(!cameraUsable)
      .opacity(cameraUsable ? 1 : 0.35)
      .accessibilityLabel(Text(String(localized: "sf.shutter")))
      Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.md)
    .background(.black.opacity(0.55))
  }

  /// Không dùng được camera: chưa / không cấp quyền, hoặc máy không có camera
  /// (simulator) — vẫn chọn được ảnh từ thư viện.
  private var noCamera: some View {
    VStack(spacing: DS.Spacing.md) {
      Image(systemName: "camera.viewfinder")
        .font(.system(size: 44, weight: .light))
        .foregroundStyle(.white.opacity(0.8))
        .accessibilityHidden(true)
      if Self.hasCamera {
        Text(String(localized: "scan.permission.title"))
          .font(DS.TextStyle.title)
          .foregroundStyle(.white)
        Text(String(localized: "sf.permission.hint"))
          .font(DS.TextStyle.body)
          .foregroundStyle(.white.opacity(0.75))
          .multilineTextAlignment(.center)
        Button {
          if permission == .notDetermined {
            Task {
              let granted = await AVCaptureDevice.requestAccess(for: .video)
              permission = granted ? .authorized : .denied
            }
          } else if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
          }
        } label: {
          Text(permission == .notDetermined
            ? String(localized: "scan.permission.allow") : String(localized: "scan.permission.settings"))
            .font(DS.TextStyle.headline)
            .foregroundStyle(.black)
            .padding(.horizontal, DS.Spacing.xl)
            .frame(minHeight: 48)
            .background(.white, in: Capsule())
        }
      } else {
        Text(String(localized: "sf.noCamera"))
          .font(DS.TextStyle.body)
          .foregroundStyle(.white.opacity(0.75))
          .multilineTextAlignment(.center)
      }
    }
    .padding(DS.Spacing.lg)
  }

  // MARK: - Đang nhận diện

  /// Làm lại 05/12 (Kiệt: "sửa lại UI UX", bỏ tên "ASCND Intelligence"): trước đây ký hiệu + chữ
  /// "ASCND Intelligence" to nằm đè giữa ảnh và nửa dưới màn trống. Nay ảnh lớn có vệt quét chạy
  /// từ trên xuống (đang đọc ảnh), dòng trạng thái kèm ký hiệu nhỏ ngay dưới, cả khối nằm giữa màn.
  private func analyzing(_ img: UIImage) -> some View {
    VStack(spacing: DS.Spacing.lg) {
      Spacer(minLength: 0)
      photo(img, height: 380)
        .overlay { ScanSweep(reduceMotion: reduceMotion) }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
      VStack(spacing: 6) {
        HStack(spacing: 8) {
          IntelligenceOrb(size: 20)
          Text(mode == .food ? String(localized: "sf.analyzing") : String(localized: "sf.analyzing.label"))
            .font(DS.TextStyle.headline)
        }
        Text(String(localized: "sf.analyzing.hint"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .multilineTextAlignment(.center)
      }
      Spacer(minLength: 0)
      Spacer(minLength: 0)
    }
    .padding(DS.Spacing.md)
    .ascndPage()
    .accessibilityElement(children: .combine)
  }

  private func photo(_ img: UIImage, height: CGFloat) -> some View {
    // Ảnh lấp khung qua overlay: ảnh ngang + scaledToFill không còn đẩy bề rộng ra quá màn (05/12).
    Color.clear
      .frame(maxWidth: .infinity)
      .frame(height: height)
      .overlay { Image(uiImage: img).resizable().scaledToFill() }
      .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
      .accessibilityHidden(true)
  }

  // MARK: - Xem lại

  private func review(_ img: UIImage) -> some View {
    let kept = rows.filter(\.keep)
    let total = kept.reduce(0) { $0 + $1.kcal }
    return VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.lg) {
          header(img, kept)
          if rows.isEmpty {
            emptyResult(img)
          } else {
            VStack(alignment: .leading, spacing: 2) {
              HStack(alignment: .firstTextBaseline) {
                Text(String(localized: "sf.review.title"))
                  .font(DS.TextStyle.headline)
                  .accessibilityAddTraits(.isHeader)
                Spacer(minLength: DS.Spacing.sm)
                IntelligenceBadge(size: 12)
              }
              Text(String(localized: "sf.review.hint"))
                .font(DS.TextStyle.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, -DS.Spacing.sm)
            VStack(spacing: 0) {
              ForEach($rows) { $row in
                if row.id != rows.first?.id { Divider().padding(.leading, 58).opacity(0.6) }
                rowView($row)
              }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
            .todayCard()
          }
          // Không có món: "Nói cho AI" đã là một hàng trong danh sách lối thoát, chỉ hiện ô nhập khi mở.
          if !rows.isEmpty || noteOpen || !note.isEmpty { correction(img) }
        }
        .padding(DS.Spacing.md)
      }
      .scrollDismissesKeyboard(.interactively)
      .statusBarScrim()
      bottomBar(kept: kept, total: total)
    }
    .ascndPage()
  }

  /// Không nhận ra món — hướng A (Kiệt 11/12): lời nhắn nằm trên ảnh (xem `header`), dưới ảnh chỉ còn
  /// một danh sách lối thoát: đọc nhãn dinh dưỡng với CÙNG ảnh (chỉ khi đang chụp món) và nói cho AI
  /// đây là gì (mở ô nhập). Chụp lại là nút chính ở đáy.
  private func emptyResult(_ img: UIImage) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text(String(localized: "sf.empty.next"))
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        if mode == .food {
          emptyAction(
            icon: "barcode.viewfinder", title: String(localized: "sf.empty.tryLabel"),
            subtitle: String(localized: "sf.empty.tryLabel.sub"), id: "sf.empty.tryLabel"
          ) {
            mode = .label
            analyze(img)
          }
          Divider().padding(.leading, 60).opacity(0.6)
        }
        emptyAction(
          icon: "text.bubble", title: String(localized: "sf.empty.tell"),
          subtitle: String(localized: "sf.empty.tell.sub"), id: "sf.note.open"
        ) {
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { noteOpen = true }
          noteFocused = true
        }
      }
      .todayCard()
    }
  }

  private func emptyAction(
    icon: String, title: String, subtitle: String, id: String, action: @escaping () -> Void
  ) -> some View {
    let meal = MascotRoomView.signalColor(.meal)
    return Button(action: action) {
      HStack(spacing: DS.Spacing.md) {
        Image(systemName: icon)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(meal)
          .frame(width: 36, height: 36)
          .background(meal.opacity(0.14), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(DS.TextStyle.headline).foregroundStyle(DS.Color.foreground.swiftUI)
          Text(subtitle).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 64)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .accessibilityIdentifier(id)
  }

  /// Lớp trên ảnh khi không nhận ra món: khung nét đứt (AI đã tìm trong khung mà không thấy), chân
  /// ảnh tối dần với nhãn "Chưa thấy món ăn", tiêu đề và gợi ý — đọc được trên mọi ảnh.
  private var emptyOverlay: some View {
    ZStack(alignment: .bottomLeading) {
      RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
        .strokeBorder(.white.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
        .padding(.horizontal, 44)
        .padding(.top, 40)
        .padding(.bottom, 150)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6) {
        Label(String(localized: "sf.empty.badge"), systemImage: "eye.slash")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(.white.opacity(0.18), in: Capsule())
        Text(String(localized: "sf.empty.title"))
          .font(DS.TextStyle.title2)
          .accessibilityAddTraits(.isHeader)
        Text(mode == .food ? String(localized: "sf.empty.hint") : String(localized: "sf.empty.hint.label"))
          .font(DS.TextStyle.footnote)
          .opacity(0.85)
          .fixedSize(horizontal: false, vertical: true)
      }
      .foregroundStyle(.white)
      .padding(DS.Spacing.md)
      .padding(.top, DS.Spacing.xl * 2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        LinearGradient(
          stops: [
            .init(color: .black.opacity(0), location: 0),
            .init(color: .black.opacity(0.55), location: 0.4),
            .init(color: .black.opacity(0.85), location: 1),
          ],
          startPoint: .top, endPoint: .bottom)
      )
      .accessibilityElement(children: .combine)
    }
  }

  /// Ảnh món + tổng của các món đang chọn đè ở chân ảnh (05/12, Kiệt: "đẹp sạch gọn hơn"):
  /// thay thẻ tổng riêng, để màn bớt một khối.
  private func header(_ img: UIImage, _ kept: [Row]) -> some View {
    let foods = kept.map { $0.food() }
    let kcal = foods.reduce(0) { $0 + $1.kcal }
    let p = foods.reduce(0) { $0 + $1.protein }
    let c = foods.reduce(0) { $0 + $1.carbs }
    let f = foods.reduce(0) { $0 + $1.fat }
    // Ảnh đủ lớn để nhìn ra món đã chụp (Kiệt 11/12): không có món thì bằng lúc đang phân tích (380).
    return photo(img, height: rows.isEmpty ? 380 : 340)
      .overlay { if rows.isEmpty { emptyOverlay } }
      .overlay(alignment: .bottomLeading) {
        if !rows.isEmpty {
          VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "sf.summary.title"))
              .font(DS.TextStyle.caption)
              .opacity(0.85)
            (Text(verbatim: DiaryView.whole(kcal)).font(DS.TextStyle.number(30, .title).weight(.bold))
              + Text(verbatim: " ") + Text(String(localized: "nc.kcal")).font(DS.TextStyle.footnote))
              .contentTransition(.numericText())
            Text(verbatim: DiaryView.macros(p, c, f))
              .font(DS.TextStyle.footnote.monospacedDigit())
              .opacity(0.9)
          }
          .foregroundStyle(.white)
          .padding(DS.Spacing.md)
          .padding(.top, DS.Spacing.xl * 2)
          .frame(maxWidth: .infinity, alignment: .leading)
          // Kiệt 05/12: "lớp phủ mạnh hơn xíu nữa" — dải tối cao hơn, đậm hơn để chữ trắng đọc rõ trên mọi ảnh.
          .background(
            LinearGradient(
              stops: [
                .init(color: .black.opacity(0), location: 0),
                .init(color: .black.opacity(0.5), location: 0.4),
                .init(color: .black.opacity(0.82), location: 1),
              ],
              startPoint: .top, endPoint: .bottom)
          )
          .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
          .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: kcal)
          .accessibilityElement(children: .combine)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
  }

  /// "Chưa đúng? Nói thêm cho AI": gửi lại cùng ảnh kèm lời sửa của người dùng.
  /// Gọn: mặc định một dòng mời; chạm mới mở ô nhập có nút gửi ở trong.
  @ViewBuilder private func correction(_ img: UIImage) -> some View {
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    if !noteOpen, note.isEmpty {
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { noteOpen = true }
        noteFocused = true
      } label: {
        HStack(spacing: DS.Spacing.sm) {
          Image(systemName: "text.bubble").accessibilityHidden(true)
          Text(String(localized: "sf.note.title"))
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .font(DS.TextStyle.body.weight(.semibold))
        .foregroundStyle(MascotRoomView.signalColor(.meal))
        .padding(.horizontal, DS.Spacing.md)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("sf.note.open")
    } else {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Text(String(localized: "sf.note.title"))
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        HStack(alignment: .bottom, spacing: DS.Spacing.xs) {
          TextField(text: $note, axis: .vertical) { Text(String(localized: "sf.note.placeholder")) }
            .lineLimit(1...3)
            .focused($noteFocused)
            .submitLabel(.send)
            .onSubmit { if !text.isEmpty { analyze(img, note: text) } }
            .padding(.vertical, 10)
            .padding(.leading, DS.Spacing.sm)
            .onChange(of: note) { _, v in
              if v.count > AIFood.maxNoteChars { note = String(v.prefix(AIFood.maxNoteChars)) }
            }
            .accessibilityIdentifier("sf.note")
          Button {
            noteFocused = false
            analyze(img, note: text)
          } label: {
            Image(systemName: "arrow.up.circle.fill")
              .font(.system(size: 30))
              .foregroundStyle(text.isEmpty ? DS.Color.mutedForeground.swiftUI.opacity(0.5) : MascotRoomView.signalColor(.meal))
              .frame(width: 44, height: 44)
          }
          .buttonStyle(.plain)
          .disabled(text.isEmpty)
          .accessibilityLabel(Text(String(localized: "sf.reanalyze")))
          .accessibilityIdentifier("sf.reanalyze")
        }
        .background(DS.Color.input.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
      }
      .padding(DS.Spacing.md)
      .todayCard()
    }
  }

  private func rowView(_ row: Binding<Row>) -> some View {
    let r = row.wrappedValue
    let open = editing == r.id
    return VStack(spacing: 0) {
      HStack(spacing: DS.Spacing.sm) {
        Button { row.keep.wrappedValue.toggle() } label: {
          Image(systemName: r.keep ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .foregroundStyle(r.keep ? MascotRoomView.signalColor(.meal) : DS.Color.mutedForeground.swiftUI)
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: r.item.name))
        .accessibilityValue(Text(r.keep ? String(localized: "sf.a11y.kept") : String(localized: "sf.a11y.skipped")))
        .dsHaptic(.selection, trigger: r.keep)
        Button {
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { editing = open ? nil : r.id }
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              HStack(spacing: 6) {
                Text(verbatim: r.item.name)
                  .font(DS.TextStyle.body)
                  .lineLimit(2)
                  .strikethrough(!r.keep)
                if r.item.confidence == .low { checkBadge }
              }
              // Hai dòng (05/12 gọn lại): tên, rồi phần ăn; đạm / bột / béo xem trong bảng sửa
              // và tổng trên ảnh. AI không ghi phần ăn thì dòng hai là đạm / bột / béo.
              let f = r.food()
              Text(verbatim: amountText(r) ?? DiaryView.macros(f.protein, f.carbs, f.fat))
                .font(DS.TextStyle.caption.monospacedDigit())
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .lineLimit(1)
            }
            Spacer(minLength: DS.Spacing.sm)
            Text(verbatim: "\(DiaryView.whole(r.kcal))")
              .font(DS.TextStyle.number(17, .body).weight(.semibold))
            + Text(verbatim: " ") + Text(String(localized: "nc.kcal")).font(DS.TextStyle.caption)
            Image(systemName: "chevron.down")
              .font(.caption.weight(.semibold))
              .rotationEffect(.degrees(open ? 180 : 0))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .accessibilityHidden(true)
          }
          .padding(.vertical, DS.Spacing.sm)
          .contentShape(Rectangle())
          .frame(minHeight: 56)
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(String(localized: "sf.a11y.edit")))
      }
      .padding(.leading, 6)
      .padding(.trailing, DS.Spacing.md)
      .opacity(r.keep ? 1 : 0.55)
      if open { editPanel(row) }
    }
  }

  /// "1 bát · 200 g" (phần AI thấy + số gam theo phần ăn); "×1½" khi đã đổi phần ăn.
  private func amountText(_ r: Row) -> String? {
    var parts: [String] = []
    if r.portion != 1 {
      parts.append("×" + Self.portionLabel(r.portion))
    } else if let desc = r.item.portion {
      parts.append(desc)
    }
    if let g = r.grams { parts.append(DiaryView.whole(g) + " g") }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }

  /// Nhãn nhỏ cho món AI không chắc: người dùng nên xem lại số.
  private var checkBadge: some View {
    Text(String(localized: "sf.check"))
      .font(DS.TextStyle.caption.weight(.semibold))
      .foregroundStyle(DS.Color.metricOrange.swiftUI)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(DS.Color.metricOrange.swiftUI.opacity(0.14), in: Capsule())
      .accessibilityLabel(Text(String(localized: "sf.a11y.lowConfidence")))
  }

  static let portions: [Double] = [0.5, 1, 1.5, 2]

  static func portionLabel(_ p: Double) -> String {
    switch p {
    case 0.5: "½"
    case 1.5: "1½"
    default: DiaryView.whole(p)
    }
  }

  /// Sửa món AI nhận: tên, số của MỘT khẩu phần, phần ăn.
  private func editPanel(_ row: Binding<Row>) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if amountText(row.wrappedValue) != nil {
        let f = row.wrappedValue.food()
        Text(verbatim: DiaryView.macros(f.protein, f.carbs, f.fat))
          .font(DS.TextStyle.caption.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      TextField(text: row.item.name) { Text(String(localized: "logMeal.custom.name")) }
        .padding(DS.Spacing.sm)
        .frame(minHeight: 44)
        .background(DS.Color.input.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
      HStack(spacing: DS.Spacing.sm) {
        numberField(String(localized: "nc.kcal"), row.item.kcal)
        numberField(String(localized: "logMeal.protein") + " (g)", row.item.protein)
      }
      HStack(spacing: DS.Spacing.sm) {
        numberField(String(localized: "logMeal.carbs") + " (g)", row.item.carbs)
        numberField(String(localized: "logMeal.fat") + " (g)", row.item.fat)
      }
      Text(String(localized: "sf.portion"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(spacing: DS.Spacing.xs) {
        ForEach(Self.portions, id: \.self) { p in
          let on = row.wrappedValue.portion == p
          let g = row.wrappedValue.item.servingG
          Button { row.portion.wrappedValue = p } label: {
            VStack(spacing: 0) {
              Text(verbatim: "×" + Self.portionLabel(p))
                .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
              if g > 0 {
                Text(verbatim: DiaryView.whole((g * p).rounded()) + " g")
                  .font(DS.TextStyle.caption.monospacedDigit())
                  .opacity(0.8)
              }
            }
            .foregroundStyle(on ? .white : DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: g > 0 ? 44 : 40)
            .background(on ? MascotRoomView.signalColor(.meal) : DS.Color.muted.swiftUI, in: Capsule())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(on ? .isSelected : [])
        }
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.bottom, DS.Spacing.md)
    .padding(.leading, 42)
  }

  private func numberField(_ label: String, _ value: Binding<Double>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
      TextField(value: value, format: .number.precision(.fractionLength(0...1))) { Text(verbatim: label) }
        .keyboardType(.decimalPad)
        .padding(DS.Spacing.sm)
        .frame(minHeight: 44)
        .background(DS.Color.input.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
    }
  }

  private func bottomBar(kept: [Row], total: Double) -> some View {
    VStack(spacing: DS.Spacing.sm) {
      if !rows.isEmpty {
        Button {
          addedTick += 1
          onAdd(kept.map { $0.food() })
          // nhiệm vụ khám phá "ghi bữa bằng camera" (#527 phần 4)
          services.exploreDone(.mealcam)
          dismiss()
        } label: {
          Text(String(localized: "sf.add \(DiaryView.whole(total))"))
            .font(DS.TextStyle.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(MascotRoomView.signalColor(.meal), in: Capsule())
        }
        .buttonStyle(TodayPressStyle())
        .disabled(kept.isEmpty)
        .opacity(kept.isEmpty ? 0.4 : 1)
        // `.success` chỉ khi bấm "Thêm" xong (món đã vào bữa) — không rung
        // khi mới chọn/bỏ chọn món ở danh sách xem lại. Không có sự kiện
        // đặt tên cho "thêm món đã quét" trong bảng §3 nên dùng dạng chọn-rung.
        .dsHaptic(trigger: addedTick) { _, _ in .success }
      }
      if rows.isEmpty {
        // Không có món nào để thêm: Chụp lại là việc chính, nên là nút đặc (trước: chữ trơn trên thanh trống).
        Button { retake() } label: {
          Label(String(localized: "sf.retake"), systemImage: "camera.fill")
            .font(DS.TextStyle.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(MascotRoomView.signalColor(.meal), in: Capsule())
        }
        .buttonStyle(TodayPressStyle())
      } else {
        Button(String(localized: "sf.retake")) { retake() }
          .font(DS.TextStyle.headline)
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .frame(maxWidth: .infinity, minHeight: 44)
      }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, DS.Spacing.sm)
    .background(.bar)
  }

  // MARK: - Lỗi

  private func failed(_ img: UIImage, _ message: String) -> some View {
    VStack(spacing: DS.Spacing.md) {
      photo(img, height: 340)
      Image(systemName: "exclamationmark.triangle")
        .font(.title)
        .foregroundStyle(DS.Color.destructive.swiftUI)
        .accessibilityHidden(true)
      Text(message)
        .font(DS.TextStyle.body)
        .multilineTextAlignment(.center)
      HStack(spacing: DS.Spacing.sm) {
        Button(String(localized: "sf.retake")) { retake() }
          .font(DS.TextStyle.headline)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(DS.Color.muted.swiftUI, in: Capsule())
        Button(String(localized: "common.retry")) { analyze(img) }
          .font(DS.TextStyle.headline)
          .foregroundStyle(.white)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(MascotRoomView.signalColor(.meal), in: Capsule())
      }
      .buttonStyle(.plain)
      Spacer()
    }
    .padding(DS.Spacing.md)
    .ascndPage()
  }

  // MARK: - Gửi

  private func retake() {
    work?.cancel()
    rows = []
    editing = nil
    note = ""
    noteOpen = false
    phase = .capture
  }

  /// Gửi ảnh cho `scan-food`; `note` là lời sửa khi phân tích lại cùng ảnh.
  private func analyze(_ img: UIImage, note: String? = nil) {
    work?.cancel()
    phase = .analyzing(img)
    let mode = mode
    let lang = AppServices.appLang
    let edge = services.makeEdgeCaller()
    work = Task {
      guard let edge else {
        phase = .failed(img, WeeklyReviewView.failureText(.notDeployed))
        return
      }
      guard let b64 = await Self.encode(img) else {
        phase = .failed(img, String(localized: "sf.error.image"))
        return
      }
      do throws(EdgeFunction.Failure) {
        let body = try await edge.call(.scanFood, body: AIFood.scanBody(imageBase64: b64, lang: lang, mode: mode, note: note), operationID: UUID())
        guard !Task.isCancelled else { return }
        rows = AIFood.scannedItems(body).map { Row(item: $0) }
        editing = nil
        phase = .review(img)
        PlanAccess.shared.recordUse(.scanFood)
      } catch {
        guard !Task.isCancelled else { return }
        phase = .failed(img, WeeklyReviewView.failureText(error))
      }
    }
  }

  /// JPEG 0,5 (như RN) của ảnh thu nhỏ — cạnh dài 1600 px, rồi nhỏ dần tới khi
  /// vừa trần `AIFood.maxImageChars` của hàm.
  nonisolated static func encode(_ img: UIImage) async -> String? {
    await Task.detached(priority: .userInitiated) {
      var side: CGFloat = 1600
      while side >= 400 {
        if let data = resized(img, longSide: side).jpegData(compressionQuality: 0.5) {
          let b64 = data.base64EncodedString()
          if b64.count <= AIFood.maxImageChars { return b64 }
        }
        side *= 0.7
      }
      return nil
    }.value
  }

  nonisolated static func resized(_ img: UIImage, longSide: CGFloat) -> UIImage {
    let w = img.size.width
    let h = img.size.height
    let scale = min(1, longSide / max(w, h, 1))
    let size = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      img.draw(in: CGRect(origin: .zero, size: size))
    }
  }
}

// MARK: - Camera

/// Nút chụp nối với phiên camera đang chạy, kèm kết quả nhận diện món trên máy (`FoodSpotter`).
@MainActor @Observable final class CameraShutter {
  @ObservationIgnored fileprivate weak var camera: CameraController? {
    didSet { camera?.spotting = foodMode }
  }
  /// Khung hình gần nhất có giống đồ ăn không (nil: chưa có khung nào / không ở chế độ chụp món).
  var spot: FoodSpot?
  /// Chế độ chụp món: bật nhận diện, tự lấy nét vào món, cắt ảnh quanh món khi chụp. Nhãn dinh dưỡng: tắt.
  @ObservationIgnored var foodMode = true {
    didSet {
      camera?.spotting = foodMode
      if !foodMode { spot = nil }
    }
  }
  func take() async -> UIImage? { await camera?.capture(crop: foodMode) }
}

private struct CameraPreview: UIViewControllerRepresentable {
  let shutter: CameraShutter

  func makeUIViewController(context: Context) -> CameraController {
    let vc = CameraController()
    let shutter = shutter
    vc.onSpot = { spot in shutter.spot = shutter.foodMode ? spot : nil }
    shutter.camera = vc
    return vc
  }

  func updateUIViewController(_ vc: CameraController, context: Context) { shutter.camera = vc }
}

/// Camera sau, chụp ảnh tĩnh (`AVCapturePhotoOutput`). Chế độ chụp món (11/12, Kiệt): khung hình
/// xem trước qua `FoodSpotter` (Vision, trên máy) — khung góc cam bám theo món, tự lấy nét vào món;
/// chạm vào đâu thì lấy nét / đo sáng ở đó (ô vàng như app Camera); ảnh chụp được cắt quanh món.
final class CameraController: UIViewController, AVCapturePhotoCaptureDelegate {
  private let session = AVCaptureSession()
  private let output = AVCapturePhotoOutput()
  private let frames = AVCaptureVideoDataOutput()
  private var preview: AVCaptureVideoPreviewLayer?
  private var device: AVCaptureDevice?
  private var pending: CheckedContinuation<UIImage?, Never>?
  private var spotter: FoodSpotter?
  /// Khung góc quanh món đang thấy.
  private let brackets = CAShapeLayer()
  /// Ô lấy nét khi chạm.
  private let focusSquare = UIView(frame: CGRect(x: 0, y: 0, width: 76, height: 76))
  /// Lần chạm lấy nét gần nhất: trong 5 s sau đó không tự lấy nét theo món (người dùng đã chọn).
  private var tappedAt = Date.distantPast
  private var autoFocusedAt = Date.distantPast
  private var lastAutoPoint: CGPoint?
  var onSpot: ((FoodSpot) -> Void)?
  var spotting = true {
    didSet { if !spotting { brackets.opacity = 0 } }
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    session.sessionPreset = .photo
    guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
      let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input), session.canAddOutput(output)
    else { return }
    self.device = device
    session.addInput(input)
    session.addOutput(output)
    let spotter = FoodSpotter { [weak self] spot in self?.handle(spot) }
    frames.alwaysDiscardsLateVideoFrames = true
    frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    frames.setSampleBufferDelegate(spotter, queue: spotter.queue)
    if session.canAddOutput(frames) { session.addOutput(frames) }
    self.spotter = spotter
    let layer = AVCaptureVideoPreviewLayer(session: session)
    layer.videoGravity = .resizeAspectFill
    view.layer.addSublayer(layer)
    preview = layer

    brackets.strokeColor = UIColor(red: 1, green: 0.58, blue: 0.16, alpha: 1).cgColor
    brackets.fillColor = UIColor.clear.cgColor
    brackets.lineWidth = 4
    brackets.lineCap = .round
    brackets.opacity = 0
    view.layer.addSublayer(brackets)

    focusSquare.layer.borderColor = UIColor.systemYellow.cgColor
    focusSquare.layer.borderWidth = 1.5
    focusSquare.alpha = 0
    focusSquare.isUserInteractionEnabled = false
    view.addSubview(focusSquare)
    view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    view.isAccessibilityElement = false
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    preview?.frame = view.bounds
    brackets.frame = view.bounds
  }

  // MARK: Nhận diện + lấy nét

  private func handle(_ spot: FoodSpot) {
    guard spotting else { return }
    onSpot?(spot)
    guard spot.food, let box = spot.box, let preview else {
      fade(brackets, to: 0)
      return
    }
    let rect = preview.layerRectConverted(fromMetadataOutputRect: box).insetBy(dx: -10, dy: -10)
      .intersection(view.bounds.insetBy(dx: 12, dy: 12))
    guard rect.width > 40, rect.height > 40 else { return fade(brackets, to: 0) }
    let path = Self.cornerPath(rect)
    CATransaction.begin()
    CATransaction.setAnimationDuration(UIAccessibility.isReduceMotionEnabled ? 0 : 0.25)
    CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
    brackets.path = path
    brackets.opacity = 1
    CATransaction.commit()

    // Tự lấy nét vào giữa món: không trong 5 s sau một lần chạm, tối đa mỗi 1,5 s, chỉ khi món dời chỗ.
    let center = CGPoint(x: box.midX, y: box.midY)
    let now = Date()
    let moved = lastAutoPoint.map { hypot($0.x - center.x, $0.y - center.y) > 0.08 } ?? true
    if now.timeIntervalSince(tappedAt) > 5, now.timeIntervalSince(autoFocusedAt) > 1.5, moved {
      autoFocusedAt = now
      lastAutoPoint = center
      focus(at: center)
    }
  }

  @objc private func tapped(_ g: UITapGestureRecognizer) {
    guard let preview else { return }
    let p = g.location(in: view)
    tappedAt = Date()
    focus(at: preview.captureDevicePointConverted(fromLayerPoint: p))
    showFocusSquare(at: p)
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }

  /// Lấy nét + đo sáng một lần ở điểm (toạ độ thiết bị 0…1); cảnh đổi nhiều thì về lấy nét liên tục.
  private func focus(at point: CGPoint) {
    guard let device else { return }
    DispatchQueue.global(qos: .userInitiated).async {
      guard (try? device.lockForConfiguration()) != nil else { return }
      if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
        device.focusPointOfInterest = point
        device.focusMode = .autoFocus
      }
      if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
        device.exposurePointOfInterest = point
        device.exposureMode = .autoExpose
      }
      device.isSubjectAreaChangeMonitoringEnabled = true
      device.unlockForConfiguration()
    }
  }

  private func showFocusSquare(at p: CGPoint) {
    focusSquare.layer.removeAllAnimations()
    focusSquare.center = p
    focusSquare.alpha = 1
    let reduce = UIAccessibility.isReduceMotionEnabled
    focusSquare.transform = reduce ? .identity : CGAffineTransform(scaleX: 1.4, y: 1.4)
    UIView.animate(withDuration: reduce ? 0 : 0.25, delay: 0, options: .curveEaseOut) {
      self.focusSquare.transform = .identity
    }
    UIView.animate(withDuration: 0.3, delay: 1.2, options: []) { self.focusSquare.alpha = 0 }
  }

  private func fade(_ layer: CALayer, to opacity: Float) {
    CATransaction.begin()
    CATransaction.setAnimationDuration(UIAccessibility.isReduceMotionEnabled ? 0 : 0.2)
    layer.opacity = opacity
    CATransaction.commit()
  }

  /// Bốn góc chữ L của một khung (như khung ngắm), cạnh góc 22 pt.
  private static func cornerPath(_ r: CGRect) -> CGPath {
    let l = min(22, r.width / 3, r.height / 3)
    let path = UIBezierPath()
    for (corner, dx, dy) in [
      (CGPoint(x: r.minX, y: r.minY), l, l), (CGPoint(x: r.maxX, y: r.minY), -l, l),
      (CGPoint(x: r.minX, y: r.maxY), l, -l), (CGPoint(x: r.maxX, y: r.maxY), -l, -l),
    ] {
      path.move(to: CGPoint(x: corner.x + dx, y: corner.y))
      path.addLine(to: corner)
      path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy))
    }
    return path.cgPath
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    let session = session
    DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    let session = session
    DispatchQueue.global(qos: .userInitiated).async { session.stopRunning() }
  }

  /// `crop`: chế độ chụp món — cắt ảnh quanh món (Vision, trên máy) trước khi trả về.
  func capture(crop: Bool) async -> UIImage? {
    guard pending == nil, session.isRunning else { return nil }
    let image: UIImage? = await withCheckedContinuation { c in
      pending = c
      output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
    }
    guard crop, let image else { return image }
    return await Task.detached(priority: .userInitiated) { FoodSpotter.cropToFood(image) }.value
  }

  nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
    let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
    Task { @MainActor in
      pending?.resume(returning: image)
      pending = nil
    }
  }
}

/// Vệt sáng quét từ trên xuống ảnh món đang được đọc (05/12): một dải trắng mờ + vạch sáng mảnh,
/// 1,8 s một lượt, lặp lại. Giảm chuyển động: chỉ một lớp tối nhẹ, không chạy.
private struct ScanSweep: View {
  let reduceMotion: Bool

  var body: some View {
    GeometryReader { geo in
      let h = geo.size.height
      ZStack(alignment: .top) {
        Color.black.opacity(0.18)
        if !reduceMotion {
          TimelineView(.animation(paused: reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
            let y = -60 + (h + 60) * t
            VStack(spacing: 0) {
              LinearGradient(colors: [.white.opacity(0), .white.opacity(0.28)], startPoint: .top, endPoint: .bottom)
                .frame(height: 60)
              Rectangle().fill(.white.opacity(0.9)).frame(height: 2)
            }
            .offset(y: y)
            .blendMode(.plusLighter)
          }
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
