import ASCNDCore
import ASCNDDesignSystem
import AVFoundation
import SwiftUI
import VisionKit

/// Quét mã vạch (#527) — `app/scan-barcode.tsx` @ fac9ac2: camera đọc mã
/// (EAN-13 / EAN-8 / UPC / Code 128), tra Open Food Facts (`BarcodeLookup`),
/// tìm thấy thì trả món về màn Ghi bữa; không thấy thì báo và quét tiếp sau
/// 1,6 s, lời báo ở lại tới lần quét sau (22/12). Rời màn giữa lúc tra thì kết quả về muộn bị bỏ (`useOperation`).
///
/// Như RN: chưa cấp quyền → lời xin quyền + "Cho phép Camera"; đã từ chối →
/// "Mở Cài đặt" (xin lại không hiện hộp thoại nào).
///
/// Khác RN: luôn có ô NHẬP MÃ bằng tay — mã mờ / máy không có camera
/// (simulator) vẫn tra được; RN chỉ có camera.
struct ScanBarcodeView: View {
  /// Món tìm được — nơi gọi thêm vào bữa rồi đóng màn.
  let onFound: (BarcodeLookup.Food) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  /// Nhiệm vụ khám phá "quét mã vạch" (#527 phần 4).
  @Environment(AppServices.self) private var services: AppServices?
  @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
  @State private var status: Status = .scanning
  /// Số lần tìm thấy món — trigger rung `.success` (xem `found(_:)`).
  /// Trước rung theo `status == .lookingUp`, tức là lúc mới BẮT ĐẦU tra,
  /// dù tra có thể thành `.notFound`.
  @State private var foundTick = 0
  @State private var manual = ""
  @State private var lookup: Task<Void, Never>?
  /// Vừa báo lỗi: camera nghỉ 1,6 s để không tra dồn cùng một mã.
  @State private var resting = false
  /// Mã vừa tra hỏng, cho nút "Thử lại": camera chỉ báo một mã khi nó MỚI vào khung, nên giữ yên máy sau khi mất
  /// mạng thì không có gì tra lại.
  @State private var failed: (code: String, symbology: BarcodeLookup.Symbology?)?
  @FocusState private var manualFocused: Bool
  /// Món khớp chưa chắc chờ một chạm xác nhận (NUT-02); khớp sạch không qua đây.
  @State private var pending: Pending?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  struct Pending: Identifiable {
    let id = UUID()
    let food: BarcodeLookup.Food
    let code: String
  }

  enum Status: Equatable {
    case scanning, lookingUp, notFound, invalidCode, networkError, rateLimited(Int?), serverError
  }

  private var cameraUsable: Bool {
    DataScannerViewController.isSupported && permission == .authorized
  }

  var body: some View {
    NavigationStack {
      ZStack {
        Color.black.ignoresSafeArea()
        if cameraUsable {
          BarcodeScanner(active: status != .lookingUp && !resting && pending == nil) { code, symbology in found(code, symbology: symbology) }
            .ignoresSafeArea()
          frameOverlay
        } else {
          noCamera
        }
      }
      .safeAreaInset(edge: .bottom) { manualEntry }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { dismiss() } label: {
            Image(systemName: "xmark").barIcon()
          }
          .accessibilityLabel(Text(String(localized: "common.close")))
        }
      }
      .navigationTitle(Text(String(localized: "scan.title")))
      .navigationBarTitleDisplayMode(.inline)
      .toolbarColorScheme(.dark, for: .navigationBar)
    }
    .task {
      // Máy không quét được (simulator, máy cũ): không xin quyền camera vô ích.
      if DataScannerViewController.isSupported, permission == .notDetermined {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        permission = granted ? .authorized : .denied
      }
    }
    .onDisappear { lookup?.cancel() }
    .sheet(item: $pending) { pending in
      // Cao vừa nội dung như mọi tấm ngắn: nửa màn của máy nhỏ không đủ chỗ cho hai nút.
      confirmSheet(pending).mediumSheet()
    }
    // `.success` chỉ khi tìm thấy món thật (không có sự kiện đặt tên cho
    // "quét trúng" trong bảng §3 nên dùng dạng chọn-rung với `.success`).
    .dsHaptic(trigger: foundTick) { _, _ in .success }
  }

  // MARK: - Camera

  private var frameOverlay: some View {
    VStack(spacing: DS.Spacing.md) {
      RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous)
        .strokeBorder(.white.opacity(0.85), lineWidth: 2)
        .frame(width: 260, height: 160)
        .allowsHitTesting(false)
      HStack(spacing: DS.Spacing.sm) {
        if status == .lookingUp { ProgressView().tint(.white) }
        Text(statusText)
          .font(DS.TextStyle.body)
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 6)
      .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
      .accessibilityElement(children: .combine)
      .allowsHitTesting(false)
      retryButton
    }
    .padding(.horizontal, DS.Spacing.lg)
  }

  /// Chỉ khi thử lại có thể ra kết quả khác: mất mạng, máy chủ hỏng, tra quá nhiều.
  @ViewBuilder private var retryButton: some View {
    if let failed, canRetry {
      Button(String(localized: "common.retry")) { found(failed.code, symbology: failed.symbology) }
        .font(DS.TextStyle.headline)
        .foregroundStyle(.black)
        .padding(.horizontal, DS.Spacing.xl)
        .frame(minHeight: 48)
        .background(.white, in: Capsule())
    }
  }

  private var canRetry: Bool {
    switch status {
    case .networkError, .rateLimited, .serverError: true
    case .scanning, .lookingUp, .notFound, .invalidCode: false
    }
  }

  private var statusText: String {
    switch status {
    case .scanning: String(localized: "scan.point")
    case .lookingUp: String(localized: "scan.lookingUp")
    case .notFound: String(localized: "scan.notFound")
    case .invalidCode: String(localized: "scan.invalidCode")
    case .networkError: String(localized: "scan.networkError")
    case .rateLimited(let seconds):
      seconds.map { String(format: String(localized: "scan.rateLimited.retry"), $0) }
        ?? String(localized: "scan.rateLimited")
    case .serverError: String(localized: "scan.serverError")
    }
  }

  /// Không dùng được camera: chưa / không cấp quyền, hoặc máy không quét được.
  private var noCamera: some View {
    VStack(spacing: DS.Spacing.md) {
      Image(systemName: "barcode.viewfinder")
        .font(.system(size: 44, weight: .light))
        .foregroundStyle(.white.opacity(0.8))
        .accessibilityHidden(true)
      if DataScannerViewController.isSupported && permission != .authorized {
        Text(String(localized: "scan.permission.title"))
          .font(DS.TextStyle.title)
          .foregroundStyle(.white)
        Text(String(localized: "scan.permission.hint"))
          .font(DS.TextStyle.body)
          .foregroundStyle(.white.opacity(0.75))
          .multilineTextAlignment(.center)
        // Đã từ chối: xin lại không hiện hộp thoại nào — mở Cài đặt.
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
        Text(String(localized: "scan.noCamera"))
          .font(DS.TextStyle.body)
          .foregroundStyle(.white.opacity(0.75))
          .multilineTextAlignment(.center)
        if status != .scanning {
          Text(statusText)
            .font(DS.TextStyle.body)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
          retryButton
        }
      }
    }
    .padding(DS.Spacing.lg)
  }

  // MARK: - Nhập tay

  private var manualEntry: some View {
    HStack(spacing: DS.Spacing.sm) {
      // chữ gợi phải sáng: trang luôn nền đen, còn màu mặc định theo chế độ sáng của app là xám đậm (23/12)
      TextField(
        "", text: $manual,
        prompt: Text(String(localized: "scan.manual.placeholder")).foregroundStyle(.white.opacity(0.65)))
        .accessibilityLabel(Text(String(localized: "scan.manual.placeholder")))
        .keyboardType(.numberPad)
        .focused($manualFocused)
        .font(DS.TextStyle.body.monospacedDigit())
        .padding(.horizontal, DS.Spacing.md)
        .frame(minHeight: 48)
        .background(.white.opacity(0.14), in: Capsule())
        .foregroundStyle(.white)
        .submitLabel(.search)
        .onSubmit { submitManual() }
      Button(String(localized: "scan.manual.go")) { submitManual() }
        .font(DS.TextStyle.headline)
        .foregroundStyle(.black)
        .padding(.horizontal, DS.Spacing.md)
        .frame(minHeight: 48)
        .background(.white, in: Capsule())
        .disabled(Self.cleaned(manual).isEmpty || status == .lookingUp)
        .opacity(Self.cleaned(manual).isEmpty ? 0.5 : 1)
    }
    .padding(DS.Spacing.md)
    .background(.black.opacity(0.6))
  }

  static func cleaned(_ s: String) -> String { s.filter(\.isNumber) }

  private func submitManual() {
    let code = Self.cleaned(manual)
    guard !code.isEmpty else { return }
    manualFocused = false
    found(code)
  }

  // MARK: - Tra

  private func found(_ raw: String, symbology: BarcodeLookup.Symbology? = nil) {
    guard status != .lookingUp, pending == nil else { return }
    // Huỷ lượt tra / lượt nghỉ cũ trước khi ghi đè `lookup`, để nó không mở
    // lại camera giữa lượt tra mới.
    lookup?.cancel()
    lookup = nil
    // Sai số kiểm / sai độ dài: dừng tại đây, không tra thành sản phẩm
    // khác rồi vào khay như khớp chắc (NUT-02). UPC-E mở rộng thành UPC-A.
    guard let code = BarcodeLookup.normalizedCode(raw, symbology: symbology) else {
      lookup = Task { await report(.invalidCode) }
      return
    }
    resting = false
    status = .lookingUp
    let lang = AppServices.appLang
    lookup = Task {
      var result = await Self.lookup(code, lang: lang)
      // USDA branded fallback (R2): only when Open Food Facts has no product.
      // A valid OFF record is never replaced; any failure keeps notFound.
      // Core đọc trả lời: thiếu giữ thiếu, không `?? 0` / `?? 100` (NUT-02).
      if result == .notFound, let edge = services?.makeEdgeCaller(),
        let body = try? await edge.call(.foodLookup, body: ["barcode": .string(code)], operationID: UUID()),
        let food = BarcodeLookup.usdaFood(body)
      {
        result = .found(food)
      }
      guard !Task.isCancelled else { return }
      if case .found(let food) = result {
        foundTick += 1
        // Khớp sạch (tên + brand + khẩu phần của nhãn + đủ số): vào khay
        // ngay, Hoàn tác ở màn Ghi bữa. Chưa chắc: một chạm xác nhận,
        // hiện đúng những gì bản ghi có — flavor/size không giả vờ chắc.
        if BarcodeLookup.confirmationReasons(food, code: code).isEmpty {
          accept(food)
        } else {
          status = .scanning
          pending = Pending(food: food, code: code)
        }
      } else {
        // A dead network is not "product not found": saying so sends the
        // person re-scanning a product that may well exist.
        let shown: Status = switch result {
        case .networkError: .networkError
        case .rateLimited(let s): .rateLimited(s)
        case .serverError: .serverError
        default: .notFound
        }
        failed = (raw, symbology)
        await report(shown)
      }
    }
  }

  /// Hiện lời báo và ĐỂ NÓ Ở LẠI (22/12; trước đây mất sau 1,6 s, chưa kịp đọc), camera quét tiếp sau 1,6 s.
  /// Lượt tra mới (nhập tay trong lúc chờ) đã huỷ việc này nên không bị cắt ngang.
  private func report(_ shown: Status) async {
    status = shown
    resting = true
    AccessibilityNotification.Announcement(statusText).post()
    try? await Task.sleep(for: .milliseconds(1600))
    guard !Task.isCancelled else { return }
    resting = false
  }

  private func accept(_ food: BarcodeLookup.Food) {
    pending = nil
    onFound(food)
    services?.exploreDone(.barcode)
    dismiss()
  }

  /// Tấm xác nhận một chạm cho khớp chưa chắc: tên + brand + khẩu phần
  /// đúng như bản ghi, số thiếu hiện "—", nguồn ghi rõ. Thêm = vào khay
  /// (vẫn Hoàn tác được); Quét lại = bỏ, camera chạy tiếp.
  private func confirmSheet(_ pending: Pending) -> some View {
    let food = pending.food
    return VStack(alignment: .leading, spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 4) {
        Text(String(localized: "scan.confirm.title"))
          .font(DS.TextStyle.caption.weight(.semibold))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(verbatim: food.foodName)
          .font(DS.TextStyle.title2)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(verbatim: brandLine(food))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        Text(verbatim: servingLine(food))
          .font(DS.TextStyle.body)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      HStack(spacing: DS.Spacing.sm) {
        nutrientCell(String(localized: "nc.kcal"), DiaryView.whole(food.kcal))
        nutrientCell(String(localized: "logMeal.protein"), value(food.proteinG, missing: food.missing.contains(.protein)))
        nutrientCell(String(localized: "logMeal.carbs"), value(food.carbsG, missing: food.missing.contains(.carbs)))
        nutrientCell(String(localized: "logMeal.fat"), value(food.fatG, missing: food.missing.contains(.fat)))
        nutrientCell(String(localized: "scan.confirm.fiber"), value(food.fiberG, missing: food.missing.contains(.fiber)))
      }
      Text(String(localized: food.origin == .usdaBranded ? "scan.confirm.source.usda" : "scan.confirm.source.off"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Spacer(minLength: 0)
      Button {
        accept(food)
      } label: {
        Text(String(localized: "scan.confirm.add"))
      }
      .buttonStyle(.wideTinted(MascotRoomView.signalColor(.meal)))
      Button(String(localized: "scan.confirm.rescan")) {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) {
          self.pending = nil
        }
      }
      .font(DS.TextStyle.headline)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .buttonStyle(TapTargetStyle(wide: true))
    }
    .padding(DS.Spacing.lg)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func brandLine(_ food: BarcodeLookup.Food) -> String {
    if let brand = food.brand, !brand.isEmpty { return brand }
    return String(localized: "scan.confirm.noBrand")
  }

  /// Khẩu phần đúng như bản ghi biết: câu của nhãn, hoặc gam của nhãn,
  /// hoặc nói thẳng là số trên 100 g / một khẩu phần chưa rõ trọng lượng.
  private func servingLine(_ food: BarcodeLookup.Food) -> String {
    if let portion = food.portion, !portion.isEmpty {
      // Câu khẩu phần đã mang trọng lượng/thể tích ("250 ml", "1 bar
      // (40 g)") thì hiện nguyên câu — không lặp "· 250 g", không gán
      // gam cho ml.
      let lower = portion.lowercased()
      let hasUnit = [" ml", " g", " kg", " oz", "(ml", "(g"].contains { lower.contains($0) }
        || lower.hasSuffix("ml") || lower.hasSuffix("g")
      if hasUnit || !food.servingKnown || food.servingG <= 0 { return portion }
      return portion + " · " + DiaryView.whole(food.servingG) + " g"
    }
    if food.servingKnown, food.servingG > 0 {
      return DiaryView.whole(food.servingG) + " g"
    }
    if food.servingG > 0 {
      return String(
        localized: food.per100Unit == "ml" ? "scan.confirm.per100ml" : "scan.confirm.per100")
    }
    return String(localized: "scan.confirm.servingUnknown")
  }

  private func value(_ v: Double, missing: Bool) -> String {
    missing ? "—" : DiaryView.whole(v) + " g"
  }

  private func nutrientCell(_ label: String, _ value: String) -> some View {
    VStack(spacing: 2) {
      Text(verbatim: value)
        .font(DS.TextStyle.headline.monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
      Text(verbatim: label)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
    }
    .frame(maxWidth: .infinity, minHeight: 52)
    .background(SheetSurface.inset, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
    .accessibilityElement(children: .combine)
  }

  enum Lookup: Equatable {
    case found(BarcodeLookup.Food)
    case notFound
    case networkError
    case rateLimited(Int?)
    case serverError
  }

  /// Tra Open Food Facts. Lỗi mạng / máy chủ 5xx tách khỏi "không có sản
  /// phẩm" (audit 16/12/2026); HTTP 404 và JSON không có sản phẩm là
  /// không tìm thấy.
  static func lookup(_ code: String, lang: String) async -> Lookup {
    guard let url = BarcodeLookup.url(code) else { return .notFound }
    do {
      let (data, response) = try await URLSession.shared.data(from: url)
      let http = response as? HTTPURLResponse
      let status = http?.statusCode ?? 0
      switch BarcodeLookup.classify(status: status, retryAfter: http?.value(forHTTPHeaderField: "Retry-After")) {
      case .notFound: return .notFound
      case .rateLimited(let s): return .rateLimited(s)
      case .serverError: return .serverError
      case .networkError: return .networkError
      case .ok: break
      }
      let body = try? JSONDecoder().decode(JSONValue.self, from: data)
      // Thiếu khẩu phần → 100 g, không phải cả gói (khác RN).
      guard let food = BarcodeLookup.parse(
        body, ok: (200..<300).contains(status), code: code, lang: lang, packageAsServing: false)
      else { return .notFound }
      return .found(food)
    } catch {
      return .networkError
    }
  }
}

/// `CameraView` + `onBarcodeScanned` của RN trên VisionKit. Chỉ báo mã khi
/// `active` (đang tra / vừa báo không thấy thì bỏ qua — `lockedRef`).
private struct BarcodeScanner: UIViewControllerRepresentable {
  let active: Bool
  let onCode: (String, BarcodeLookup.Symbology?) -> Void

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let vc = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
      qualityLevel: .balanced, recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
      isHighlightingEnabled: true)
    vc.delegate = context.coordinator
    return vc
  }

  func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
    context.coordinator.parent = self
    if !vc.isScanning { try? vc.startScanning() }
  }

  static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) {
    vc.stopScanning()
  }

  func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    var parent: BarcodeScanner
    init(parent: BarcodeScanner) { self.parent = parent }

    func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
      guard parent.active else { return }
      for item in items {
        if case .barcode(let b) = item, let code = b.payloadStringValue, !code.isEmpty {
          // Symbology quyết định cách đọc mã 8 số (EAN-8 hay UPC-E) và
          // kiểm số kiểm đúng loại (NUT-02).
          let symbology: BarcodeLookup.Symbology? = switch b.observation.symbology {
          case .ean13: .ean13
          case .ean8: .ean8
          case .upce: .upcE
          case .code128: .code128
          default: nil
          }
          parent.onCode(code, symbology)
          return
        }
      }
    }
  }
}
