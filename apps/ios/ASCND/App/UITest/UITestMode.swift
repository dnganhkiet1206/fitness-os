#if DEBUG
  import ASCNDBackend
  import ASCNDCore
  import Foundation

  /// Chế độ UI test (UI test a11y, kiểm trên simulator; E2E Maestro đã bỏ 03/12) — CHỈ bản Debug; bản Release
  /// không biên dịch file này (cổng `tools/native-uitest-mode.mjs`).
  ///
  /// Bật bằng launch argument `-uiTestFakeBackend` (hoặc biến môi trường
  /// `ASCND_UI_TEST=1`). Khi bật, `AppServices`:
  /// - nói chuyện với máy chủ GIẢ trong app (`FakeSupabaseProtocol`), dữ liệu từ
  ///   `UITestSeed` — không có tài khoản, không có server, không ra mạng;
  /// - đã đăng nhập sẵn bằng phiên giả (`UITestAuth`), không đụng Keychain;
  /// - dùng database trong bộ nhớ: mỗi lần mở app là dữ liệu mẫu sạch;
  /// - coi mạng luôn dùng được, không dò AI, không đồng bộ Health, không đo lường.
  /// Request lọt tới `*.supabase.co` bị chặn, đếm và ghi vào `Documents/uitest-blocked.log`.
  enum UITestMode {
    static let isOn: Bool = {
      let info = ProcessInfo.processInfo
      // `-uiTestFakeBackend` (simctl), `uiTestFakeBackend true` / `-uiTestFakeBackend true`
      // (Maestro `launchApp.arguments` — dạng tuỳ phiên bản), hoặc khoá UserDefaults của
      // app (workflow CI ghi bằng `simctl spawn … defaults write`).
      return info.arguments.contains { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == "uiTestFakeBackend" }
        || UserDefaults.standard.bool(forKey: "uiTestFakeBackend") || info.environment["ASCND_UI_TEST"] == "1"
    }()

    /// Tên miền `.invalid` (RFC 2606): không bao giờ phân giải được ra mạng thật.
    static let host = "ui-test.ascnd.invalid"
    static let userId = "e2e00000-0000-4000-8000-000000000001"
    static let email = "e2e@ui-test.invalid"

    /// Công tắc mất mạng (audit vòng 5, kiểm offline → online): có tệp
    /// `Documents/uitest-offline` trong container của app thì máy chủ giả trả
    /// `notConnectedToInternet` và phép dò báo không tới được; xoá tệp là có mạng lại.
    /// Bật / tắt từ máy Mac: `touch` / `rm` trên `simctl get_app_container … data`.
    static var offline: Bool {
      guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return false }
      return FileManager.default.fileExists(atPath: dir.appendingPathComponent("uitest-offline").path)
    }

    /// Ảnh tiến trình của bản dùng thử: tệp thứ `index` (theo tên) trong `Documents/uitest-photos`, để xem các trang ảnh
    /// với ảnh thật trên máy ảo. Kho ảnh giả không có ảnh nào.
    static func photo(at index: Int) -> Data? {
      guard isOn, let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("uitest-photos"),
        let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(), index < files.count
      else { return nil }
      return try? Data(contentsOf: dir.appendingPathComponent(files[index]))
    }

    /// Mạng treo: có tệp `Documents/uitest-stall` thì máy chủ giả nhận yêu cầu mà không bao giờ trả lời (wifi phòng
    /// gym yếu). Yêu cầu tự hết giờ theo `StallRecovery.requestTimeout`.
    static var stalled: Bool {
      guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return false }
      return FileManager.default.fileExists(atPath: dir.appendingPathComponent("uitest-stall").path)
    }

    /// Chỉ lượt dò AI không tới được (KOA-T08): tệp `Documents/uitest-ai-offline` — app vẫn
    /// tải dữ liệu bình thường, riêng lối vào AI hiện giữ chỗ "chưa kết nối".
    static var aiOffline: Bool {
      guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return false }
      return FileManager.default.fileExists(atPath: dir.appendingPathComponent("uitest-ai-offline").path)
    }

    /// `-uiTestStrength`: 12 tuần tập với tạ nặng dần (`UITestSeed`).
    static var strength: Bool {
      ProcessInfo.processInfo.arguments.contains {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == "uiTestStrength"
      }
    }

    /// `-uiTestTierUp`: tài khoản giả sát mốc bậc (100 Gains), một buổi nữa là lên Gym Rat II (`UITestSeed`).
    static var tierUp: Bool {
      ProcessInfo.processInfo.arguments.contains {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == "uiTestTierUp"
      }
    }

    /// `-uiTestDayHour 16.5`: giờ giả (0…24) cho thứ tự thẻ "Hôm nay của bạn" (`DayTileOrder`),
    /// để chụp các mốc giờ trên simulator mà không đổi đồng hồ máy.
    static var dayHour: Double? {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(where: { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == "uiTestDayHour" }),
        i + 1 < args.count, let h = Double(args[i + 1]), (0..<24).contains(h)
      else { return nil }
      return h
    }

    /// `-uiTestLatency 900`: mọi câu trả lời về chậm chừng ấy mili giây (22/12). Máy chủ giả trả lời ngay nên lỗi chỉ gặp
    /// ở mạng chậm (rời trang lúc đang đọc, chạm nhanh sau khi mở app) không bao giờ hiện trên simulator.
    static let latency: TimeInterval = {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(where: { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == "uiTestLatency" }),
        i + 1 < args.count, let ms = Double(args[i + 1]), ms > 0
      else { return 0 }
      return ms / 1000
    }()

    /// Cờ kịch bản (24/11, kiểm NOT RUN của audit Koa trên simulator): đúng tên, bỏ dấu `-` đầu.
    static func flag(_ name: String) -> Bool {
      ProcessInfo.processInfo.arguments.contains { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) == name }
    }

    /// `-uiTestLongBreak`: mọi buổi tập lùi 30 ngày, coi như nghỉ dài (KOA-T04: thẻ tuần nhẹ → buổi nhẹ giảm tạ).
    static var longBreak: Bool { flag("uiTestLongBreak") }

    /// `-uiTestAskAI`: màn hỏi gửi dữ liệu cho AI hiện như với người dùng thật. Mặc định bộ kiểm coi như đã đồng ý,
    /// vì máy chủ giả không gửi gì đi.
    static var askAI: Bool { flag("uiTestAskAI") }

    /// `-uiTestNewAccount`: tài khoản vừa làm quen xong, chưa ghi gì (chỉ có hồ sơ và thư viện bài tập): xem màn
    /// trống mà người dùng nào cũng gặp đầu tiên.
    static var newAccount: Bool { flag("uiTestNewAccount") }

    /// `-uiTestPauseWalk`: Tạm nghỉ 3 và 2 ngày trước, hôm qua chỉ đi bộ (Apple Health) (KOA-T20: đích tuần trừ ngày Tạm nghỉ, ngày chỉ đi bộ không tính).
    static var pauseWalk: Bool { flag("uiTestPauseWalk") }

    /// `-uiTestOnBreak`: đang tạm nghỉ từ hôm kia, còn 3 ngày. Kèm `-uiTestNewAccount` là tạm nghỉ khi chưa có lịch tuần.
    static var seedPause: [String: Data] {
      guard isOn, flag("uiTestOnBreak") else { return [:] }
      let today = LocalDate(SystemWallClock().nowMillis(), in: .current)
      let pause = KoaPause(from: today.adding(days: -2), days: 5)
      return (try? JSONEncoder().encode(pause)).map { [userId: $0] } ?? [:]
    }

    /// `-uiTestSlowGains`: lịch sử Gains về chậm 45 s (KOA-T57: mở phòng Koa trước khi Gains về thì cửa
    /// hàng không được khoá như hạng 0).
    static var slowGains: Bool { flag("uiTestSlowGains") }

    /// Ảnh UX: `-uiTestDark` / `-uiTestLight` ép sáng tối cho lần mở này. Không có
    /// cờ thì trả về "theo máy", để flow khác không kế thừa theme của lần chụp.
    static func applyScreenshotTheme() {
      guard isOn else { return }
      let args = ProcessInfo.processInfo.arguments.map {
        $0.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
      }
      let theme = if args.contains("uiTestDark") {
        "dark"
      } else if args.contains("uiTestLight") {
        "light"
      } else {
        "system"
      }
      // Cùng khoá với `AppPreferences.themeKey`. Không đọc property đó: class là
      // MainActor, hàm này chạy lúc khởi động trước khi có actor.
      UserDefaults.standard.set(theme, forKey: "ascnd_theme")
    }

    /// Client Supabase trỏ vào máy chủ giả. Gọi một lần, khi `isOn`.
    static func makeBackend() -> Backend {
      URLProtocol.registerClass(FakeSupabaseProtocol.self)
      FakeSupabaseStore.shared.reset(UITestSeed.tables(now: Date(), calendar: .current))
      // Dữ liệu mẫu dựng lại mỗi lần mở, nhưng mốc insight / cờ "đã tắt" nằm trong
      // UserDefaults và insight mẫu ngày nào cũng cùng giờ — mốc của lần chạy trước
      // (nước đã 16 oz) làm câu "chưa ghi nước" không ẩn sau lần uống (audit vòng 5).
      for key in ["ascnd-insight-base.\(userId)", "ascnd-insight-dismissed.\(userId)", "ascnd.duo.\(userId)"] {
        UserDefaults.standard.removeObject(forKey: key)
      }
      let config = URLSessionConfiguration.ephemeral
      config.protocolClasses = [FakeSupabaseProtocol.self]
      let backendConfig: BackendConfig
      do {
        backendConfig = try BackendConfig(urlString: "https://\(host)", anonKey: "ui-test-anon-key")
      } catch {
        fatalError("Cấu hình UI test không hợp lệ: \(error)")
      }
      let backend = Backend(config: backendConfig, session: StallRecovery.makeSession(configuration: config))
      // Phiên của client (token cho edge function) — trong bộ nhớ, từ máy chủ giả.
      Task { _ = try? await backend.client.auth.signIn(email: email, password: "ui-test") }
      return backend
    }

    /// JWT không ký (máy chủ giả không kiểm) — supabase-swift chỉ đọc `exp`.
    static func accessToken(expiresAt: TimeInterval) -> String {
      func b64(_ s: String) -> String {
        Data(s.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
          .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
      }
      let payload = #"{"sub":"\#(userId)","role":"authenticated","exp":\#(Int(expiresAt))}"#
      return b64(#"{"alg":"none","typ":"JWT"}"#) + "." + b64(payload) + ".ui-test"
    }
  }

  /// Phiên giả: đã đăng nhập ngay từ đầu, đăng xuất thì về màn đăng nhập.
  final class UITestAuth: AuthAPI, @unchecked Sendable {
    private let lock = NSLock()
    /// `-uiTestSignedOut`: mở thẳng màn đăng nhập để soi giao diện.
    private var signedIn = !ProcessInfo.processInfo.arguments.contains("-uiTestSignedOut")
    private var continuations: [AsyncStream<(AuthEvent, AuthSession?)>.Continuation] = []
    private let session = AuthSession(userId: UITestMode.userId, email: UITestMode.email)

    func currentSession() async throws -> AuthSession? { lock.withLock { signedIn ? session : nil } }

    func stateChanges() -> AsyncStream<(AuthEvent, AuthSession?)> {
      AsyncStream { c in lock.withLock { continuations.append(c) } }
    }

    func signUp(email: String, password: String, name: String) async throws { emit(.signedIn) }
    func signIn(email: String, password: String) async throws { emit(.signedIn) }
    func signInWithApple(identityToken: String, rawNonce: String) async throws { emit(.signedIn) }
    func signInWithGoogle() async throws { emit(.signedIn) }
    func resetPassword(email: String) async throws {}
    func updatePassword(_ password: String) async throws {}
    func signOut() async throws { emit(.signedOut) }

    private func emit(_ event: AuthEvent) {
      let (listeners, value) = lock.withLock { () -> ([AsyncStream<(AuthEvent, AuthSession?)>.Continuation], AuthSession?) in
        signedIn = event == .signedIn
        return (continuations, signedIn ? session : nil)
      }
      for c in listeners { c.yield((event, value)) }
    }
  }

  /// Mạng "có internet" — dải Offline không hiện ngẫu nhiên trong test — trừ khi bật
  /// công tắc `UITestMode.offline`.
  @MainActor
  final class UITestReachabilityProber: ReachabilityProber {
    private final class Probe: ReachabilityProbe {
      func cancel() {}
    }

    func start(_ config: ReachabilityConfig, _ done: @escaping @MainActor (Int?) -> Void) -> any ReachabilityProbe {
      Task { @MainActor in done(UITestMode.offline ? nil : 204) }
      return Probe()
    }
  }
#endif
