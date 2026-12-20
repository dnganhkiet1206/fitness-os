public import Foundation
public import Observation

/// On-device key-value store (`UserDefaults` in native).
///
/// Kho khoá-giá trị trên máy (AsyncStorage của RN; `UserDefaults` ở native).
public protocol KeyValueStore: Sendable {
  func string(forKey key: String) -> String?
  func set(_ value: String, forKey key: String)
  func remove(_ key: String)
}

/// `UserDefaults` as a `KeyValueStore` (thread-safe per Apple's documentation).
///
/// `UserDefaults` làm `KeyValueStore`. `UserDefaults` an toàn đa luồng
/// (tài liệu của Apple), nên bọc `@unchecked Sendable` là đúng nghĩa.
public final class UserDefaultsStore: KeyValueStore, @unchecked Sendable {
  private let defaults: UserDefaults

  public init(_ defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  public func string(forKey key: String) -> String? { defaults.string(forKey: key) }
  public func set(_ value: String, forKey key: String) { defaults.set(value, forKey: key) }
  public func remove(_ key: String) { defaults.removeObject(forKey: key) }
}

/// App settings: language, theme, water unit per device; mascot settings per account.
///
/// Cài đặt của app (#426) — `use-app-settings.tsx`, `use-volume-unit.ts`,
/// `use-mascot.tsx`, danh sách khoá của `query-client.ts:216` @ fac9ac2.
///
/// RN behavior (giữ nguyên, kể cả TÊN KHOÁ):
/// - THEO MÁY — đăng xuất giữ lại (cho mượn máy đăng nhập một lần không được
///   làm chủ máy nhận lại máy ở tiếng Anh / kg / theme khác):
///   `ascnd_lang` (`system | vi | en | es`, mặc định `system` → theo ngôn ngữ
///   máy: vi / es / còn lại en), `ascnd_theme` (`system | light | dark`; theo
///   máy mà máy không nói → TỐI, mặc định của app), `ascnd-volume-unit`
///   (`ml | oz`; mặc định oz ở US / LR / MM);
/// - THEO TÀI KHOẢN — đăng xuất xoá, và trạng thái trong bộ nhớ về mặc định:
///   linh vật bật (`ascnd_mascot_enabled`, "1"/"0", mặc định bật), linh vật
///   đồng hành (`ascnd_mascot_companion`, mặc định bật), linh vật đã chọn
///   (`ascnd_mascot_selected`, mặc định `koa`);
/// - giá trị lạ đã lưu không bao giờ ném: ngôn ngữ / theme / đơn vị / linh vật
///   lạ = như chưa lưu (mặc định); cờ linh vật lưu khác "1" là TẮT, như RN
///   (`e != null ? e === '1' : true`).
/// Đơn vị cân / chiều cao KHÔNG ở đây: chúng là cột hồ sơ (`useUnits`, #425).
/// Khoá ứng dụng (`ascnd_app_lock`) KHÔNG port ở đây: ngữ nghĩa bảo mật của nó
/// trên iOS (Face ID, lúc khoá) chưa được chốt — xem PR.
@MainActor @Observable
public final class AppPreferences {
  public enum Lang: String, Sendable, Hashable { case vi, en, es }
  public enum Theme: String, Sendable, Hashable, CaseIterable { case system, light, dark }
  public enum VolumeUnit: String, Sendable, Hashable, CaseIterable { case ml, oz }

  public static let langKey = "ascnd_lang"
  public static let themeKey = "ascnd_theme"
  public static let volumeUnitKey = "ascnd-volume-unit"
  public static let mascotEnabledKey = "ascnd_mascot_enabled"
  public static let mascotCompanionKey = "ascnd_mascot_companion"
  public static let mascotSelectedKey = "ascnd_mascot_selected"
  public static let defaultMascot = "koa"
  /// Linh vật có thật — `MASCOTS` của `lib/mascots.ts` @ fac9ac2, đúng thứ tự.
  /// Id ngoài danh sách (bản cũ, tệp hỏng, gõ tay) là `koa`: RN lưu nguyên
  /// chuỗi nhưng `getMascot` trả `MASCOTS[0]` cho id lạ (#458).
  public static let mascotIds = ["koa", "blaze", "swift", "titan", "drago", "nova"]

  /// Khoá theo máy: đăng xuất KHÔNG xoá (`DEVICE_KEYS`).
  public static let deviceKeys = [langKey, volumeUnitKey, "ascnd_app_lock", themeKey]
  /// Khoá theo tài khoản mà cài đặt này giữ: đăng xuất xoá (`USER_KEYS`).
  public static let userKeys = [mascotEnabledKey, mascotCompanionKey, mascotSelectedKey]

  public private(set) var theme: Theme
  public private(set) var volumeUnit: VolumeUnit
  public private(set) var mascotEnabled: Bool
  public private(set) var mascotCompanion: Bool
  public private(set) var mascotSelected: String

  @ObservationIgnored private let store: any KeyValueStore
  @ObservationIgnored private let deviceLocale: String
  @ObservationIgnored private let shownLanguage: String?

  /// - Parameters:
  ///   - deviceLocale: định danh locale của máy (`vi-VN`, `en_US`…).
  ///   - shownLanguage: ngôn ngữ iOS đang hiện chữ của app
  ///     (`Bundle.main.preferredLocalizations.first`). Có thì `lang` theo nó: AI
  ///     viết đúng thứ tiếng của màn, kể cả khi `Locale.current` khác (máy tiếng
  ///     Pháp mà app hiện tiếng Việt, ngôn ngữ riêng cho app — 24/10).
  public init(store: any KeyValueStore, deviceLocale: String = Locale.current.identifier, shownLanguage: String? = nil) {
    self.store = store
    self.deviceLocale = deviceLocale
    self.shownLanguage = shownLanguage
    // Ngôn ngữ theo iPhone (Kiệt 23/10: bỏ chọn ngôn ngữ trong app — chọn ở Cài đặt →
    // ASCND → Ngôn ngữ). Lựa chọn cũ lưu trong app bỏ đi.
    store.remove(Self.langKey)
    theme = store.string(forKey: Self.themeKey).flatMap(Theme.init(rawValue:)) ?? .system
    volumeUnit = store.string(forKey: Self.volumeUnitKey).flatMap(VolumeUnit.init(rawValue:))
      ?? Self.deviceVolumeUnit(deviceLocale)
    (mascotEnabled, mascotCompanion, mascotSelected) = Self.readMascot(store)
  }

  // MARK: - Đọc

  /// `deviceDefaultLang`.
  public static func deviceLang(_ locale: String) -> Lang {
    let lower = locale.lowercased()
    if lower.hasPrefix("vi") { return .vi }
    if lower.hasPrefix("es") { return .es }
    return .en
  }

  /// Vùng của locale (`en-US`, `en_US`). Định danh của iOS có thể mang từ
  /// khoá sau `@` (`en_US@calendar=…`) mà thẻ BCP-47 của `Intl` bên RN không
  /// có — bỏ trước khi tách.
  static func deviceRegion(_ locale: String) -> String {
    let tag = locale.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    let parts = tag.split(whereSeparator: { $0 == "-" || $0 == "_" })
    return parts.count > 1 ? parts[1].uppercased() : ""
  }

  /// `deviceDefault` của đơn vị nước: US/LR/MM là oz, còn lại ml.
  public static func deviceVolumeUnit(_ locale: String) -> VolumeUnit {
    ["US", "LR", "MM"].contains(deviceRegion(locale)) ? .oz : .ml
  }

  /// Đơn vị chiều cao / cân nặng mặc định của máy, cùng vùng với nước:
  /// US/LR/MM là in/lbs, còn lại cm/kg. Chỉ là mặc định cho tài khoản chưa
  /// có đơn vị trong hồ sơ — hồ sơ đã có vẫn thắng (onboarding 20/12).
  public static func deviceUnits(_ locale: String) -> (height: String, weight: String) {
    ["US", "LR", "MM"].contains(deviceRegion(locale)) ? ("in", "lbs") : ("cm", "kg")
  }

  /// Ngôn ngữ app = ngôn ngữ iPhone dành cho app (Cài đặt → ASCND → Ngôn ngữ, hoặc
  /// ngôn ngữ máy); ngoài vi / es là en.
  public var lang: Lang { Self.deviceLang(shownLanguage ?? deviceLocale) }

  public enum ThemeName: String, Sendable, Hashable { case light, dark }

  /// Bảng màu thật sự vẽ. Theo máy mà máy không nói (`nil`) là TỐI.
  public func themeName(systemIsLight: Bool?) -> ThemeName {
    switch theme {
    case .light: .light
    case .dark: .dark
    case .system: systemIsLight == true ? .light : .dark
    }
  }

  // MARK: - Ghi


  public func setTheme(_ t: Theme) {
    theme = t
    store.set(t.rawValue, forKey: Self.themeKey)
  }

  public func setVolumeUnit(_ u: VolumeUnit) {
    volumeUnit = u
    store.set(u.rawValue, forKey: Self.volumeUnitKey)
  }

  public func setMascotEnabled(_ on: Bool) {
    mascotEnabled = on
    store.set(on ? "1" : "0", forKey: Self.mascotEnabledKey)
  }

  public func setMascotCompanion(_ on: Bool) {
    mascotCompanion = on
    store.set(on ? "1" : "0", forKey: Self.mascotCompanionKey)
  }

  /// Chọn linh vật. Id lạ bị từ chối (`false`): không đổi gì, không lưu gì.
  @discardableResult
  public func selectMascot(_ id: String) -> Bool {
    guard Self.mascotIds.contains(id) else { return false }
    mascotSelected = id
    store.set(id, forKey: Self.mascotSelectedKey)
    return true
  }

  /// Id đã lưu → linh vật dùng được: khớp đúng (phân biệt hoa thường, không
  /// cắt khoảng trắng — như `getMascot`), không thì mặc định.
  public static func mascotId(_ stored: String?) -> String {
    stored.flatMap { mascotIds.contains($0) ? $0 : nil } ?? defaultMascot
  }

  /// Phiên kết thúc (`clearUserScopedStorage` + `onUserScopedReset`): xoá khoá
  /// theo tài khoản VÀ đưa trạng thái trong bộ nhớ về mặc định — không thì
  /// người sau thấy lựa chọn của người trước cho tới khi app khởi động lại.
  /// Khoá theo máy giữ nguyên.
  public func clearUserScoped() {
    for key in Self.userKeys { store.remove(key) }
    (mascotEnabled, mascotCompanion, mascotSelected) = Self.readMascot(store)
  }

  private static func readMascot(_ store: any KeyValueStore) -> (Bool, Bool, String) {
    let e = store.string(forKey: mascotEnabledKey)
    let c = store.string(forKey: mascotCompanionKey)
    let s = store.string(forKey: mascotSelectedKey)
    return (e.map { $0 == "1" } ?? true, c.map { $0 == "1" } ?? true, mascotId(s))
  }
}
