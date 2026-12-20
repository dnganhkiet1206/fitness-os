import ASCNDCore
import Foundation
import Testing

/// Cài đặt app (#426) — `use-app-settings.tsx`, `use-volume-unit.ts`,
/// `use-mascot.tsx`, `query-client.ts:216` @ fac9ac2.

private final class Memory: KeyValueStore, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: String] = [:]
  init(_ v: [String: String] = [:]) { values = v }
  func string(forKey key: String) -> String? { lock.withLock { values[key] } }
  func set(_ value: String, forKey key: String) { lock.withLock { values[key] = value } }
  func remove(_ key: String) { _ = lock.withLock { values.removeValue(forKey: key) } }
  var keys: Set<String> { lock.withLock { Set(values.keys) } }
}

@MainActor
struct AppPreferencesTests {
  /// Máy mới: theo máy cho ngôn ngữ / theme, đơn vị nước theo vùng, linh vật bật.
  @Test func defaults() {
    let vi = AppPreferences(store: Memory(), deviceLocale: "vi-VN")
    #expect(vi.lang == .vi && vi.volumeUnit == .ml)
    #expect(vi.mascotEnabled && vi.mascotCompanion && vi.mascotSelected == "koa")
    #expect(AppPreferences(store: Memory(), deviceLocale: "es_MX").lang == .es)
    #expect(AppPreferences(store: Memory(), deviceLocale: "fr-FR").lang == .en)
    #expect(AppPreferences(store: Memory(), deviceLocale: "en_US").volumeUnit == .oz)
    #expect(AppPreferences(store: Memory(), deviceLocale: "my-MM").volumeUnit == .oz)
    #expect(AppPreferences(store: Memory(), deviceLocale: "en").volumeUnit == .ml)
  }

  /// Theo máy mà máy không nói: TỐI (mặc định của app), không phải sáng.
  @Test func themeResolution() {
    let p = AppPreferences(store: Memory(), deviceLocale: "vi")
    #expect(p.themeName(systemIsLight: nil) == .dark)
    #expect(p.themeName(systemIsLight: true) == .light)
    p.setTheme(.dark)
    #expect(p.themeName(systemIsLight: true) == .dark)
    p.setTheme(.light)
    #expect(p.themeName(systemIsLight: false) == .light)
  }

  /// Lưu đúng tên khoá + giá trị của RN; mở lại đọc ra đúng.
  @Test func persistsWithRNKeys() {
    let store = Memory()
    let p = AppPreferences(store: store, deviceLocale: "vi")
    p.setTheme(.light)
    p.setVolumeUnit(.oz)
    p.setMascotEnabled(false)
    p.selectMascot("blaze")
    #expect(store.string(forKey: "ascnd_theme") == "light")
    #expect(store.string(forKey: "ascnd-volume-unit") == "oz" && store.string(forKey: "ascnd_mascot_enabled") == "0")
    let again = AppPreferences(store: store, deviceLocale: "vi")
    #expect(again.lang == .vi && again.theme == .light && again.volumeUnit == .oz)
    #expect(!again.mascotEnabled && again.mascotCompanion && again.mascotSelected == "blaze")
  }

  /// Giá trị lạ đã lưu (bản build khác, gõ tay) = như chưa lưu.
  @Test func junkFallsBackToDefaults() {
    let store = Memory([
      "ascnd_lang": "fr", "ascnd_theme": "sepia", "ascnd-volume-unit": "cup",
      "ascnd_mascot_enabled": "yes", "ascnd_mascot_selected": "",
    ])
    let p = AppPreferences(store: store, deviceLocale: "vi-VN")
    #expect(p.lang == .vi && p.theme == .system && p.volumeUnit == .ml)
    #expect(!p.mascotEnabled, "khác \"1\" là tắt, như RN (`e === '1'`)")
    #expect(p.mascotSelected == "koa")
  }

  /// Vùng của đơn vị nước: thẻ BCP-47 (RN) và định danh iOS, kể cả từ khoá `@`.
  @Test func volumeRegionFromIOSIdentifiers() {
    for (locale, unit) in [
      ("en-US", AppPreferences.VolumeUnit.oz), ("en_US", .oz), ("en_US@calendar=gregorian", .oz), ("my_MM", .oz),
      ("en-LR", .oz), ("vi_VN@numbers=latn", .ml), ("en_GB", .ml), ("zh-Hant_TW", .ml), ("en", .ml), ("", .ml),
    ] {
      #expect(AppPreferences.deviceVolumeUnit(locale) == unit, "\(locale)")
    }
  }

  /// Mặc định chiều cao / cân nặng theo cùng vùng với nước (20/12): tài
  /// khoản Mỹ mới không phải tự đổi toggle trong onboarding.
  @Test func deviceUnitsFollowTheVolumeRegion() {
    for locale in ["en-US", "en_US", "en_US@calendar=gregorian", "my_MM", "en-LR"] {
      let u = AppPreferences.deviceUnits(locale)
      #expect(u.height == "in" && u.weight == "lbs", "\(locale)")
    }
    for locale in ["vi_VN@numbers=latn", "en_GB", "zh-Hant_TW", "en", ""] {
      let u = AppPreferences.deviceUnits(locale)
      #expect(u.height == "cm" && u.weight == "kg", "\(locale)")
    }
  }

  /// Linh vật đã lưu (#458): chỉ id có thật trong `MASCOTS`; thiếu, rỗng,
  /// lạ, sai hoa thường, có khoảng trắng → `koa` (như `getMascot` của RN).
  @Test func storedMascotMustBeAKnownId() {
    for (stored, expected) in [
      (nil, "koa"), ("", "koa"), ("nova", "nova"), ("drago", "drago"), ("pip", "koa"), ("KOA", "koa"),
      ("Blaze", "koa"), (" titan", "koa"), ("swift\n", "koa"), ("{\"id\":\"nova\"}", "koa"), ("koa\u{0}", "koa"),
    ] as [(String?, String)] {
      let store = Memory(stored.map { ["ascnd_mascot_selected": $0] } ?? [:])
      #expect(AppPreferences(store: store, deviceLocale: "vi").mascotSelected == expected, "\(stored.debugDescription)")
    }
    #expect(AppPreferences.mascotIds == ["koa", "blaze", "swift", "titan", "drago", "nova"])
  }

  /// Chọn linh vật lạ: từ chối, không đổi trạng thái, không ghi gì.
  @Test func selectingAnUnknownMascotIsRefused() {
    let store = Memory()
    let p = AppPreferences(store: store, deviceLocale: "vi")
    #expect(p.selectMascot("titan"))
    for junk in ["", "pip", "TITAN", " nova"] {
      #expect(!p.selectMascot(junk), "\(junk.debugDescription)")
    }
    #expect(p.mascotSelected == "titan" && store.string(forKey: "ascnd_mascot_selected") == "titan")
    // Đã lưu một id lạ (bản cũ): đọc ra koa; chọn lại id thật thì ghi đè.
    let legacy = Memory(["ascnd_mascot_selected": "pip"])
    let q = AppPreferences(store: legacy, deviceLocale: "vi")
    #expect(q.mascotSelected == "koa")
    q.clearUserScoped()
    #expect(q.mascotSelected == "koa" && legacy.string(forKey: "ascnd_mascot_selected") == nil)
  }

  /// Đăng xuất: khoá theo tài khoản xoá VÀ trạng thái về mặc định; khoá theo
  /// máy (ngôn ngữ, theme, đơn vị nước, khoá app) giữ nguyên.
  @Test func signOutClearsOnlyAccountScoped() {
    let store = Memory(["ascnd_app_lock": "1"])
    let p = AppPreferences(store: store, deviceLocale: "vi")
    p.setTheme(.light)
    p.setVolumeUnit(.oz)
    p.setMascotEnabled(false)
    p.setMascotCompanion(false)
    p.selectMascot("blaze")
    p.clearUserScoped()
    #expect(p.mascotEnabled && p.mascotCompanion && p.mascotSelected == "koa")
    #expect(p.theme == .light && p.volumeUnit == .oz)
    #expect(store.keys == ["ascnd_theme", "ascnd-volume-unit", "ascnd_app_lock"])
    #expect(Set(AppPreferences.deviceKeys).isDisjoint(with: AppPreferences.userKeys))
  }

  @Test func userDefaultsRoundTrip() throws {
    let suite = "ascnd-tests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = UserDefaultsStore(defaults)
    AppPreferences(store: store, deviceLocale: "vi").setTheme(.dark)
    #expect(AppPreferences(store: store, deviceLocale: "vi").theme == .dark)
  }

  /// Ngôn ngữ theo iPhone (23/10): lựa chọn cũ lưu trong app bị bỏ, không ghi đè máy.
  @Test func languageFollowsTheIPhone() {
    let store = Memory(["ascnd_lang": "es"])
    let p = AppPreferences(store: store, deviceLocale: "vi-VN")
    #expect(p.lang == .vi && store.string(forKey: "ascnd_lang") == nil)
    #expect(AppPreferences(store: Memory(), deviceLocale: "en_VN").lang == .en)
  }

  /// AI viết theo thứ tiếng màn đang hiện, không theo `Locale.current` (24/10):
  /// máy tiếng Pháp mà app hiện tiếng Việt → vi; vùng vẫn quyết đơn vị nước.
  @Test func languageFollowsTheShownLocalization() {
    let p = AppPreferences(store: Memory(), deviceLocale: "fr_US", shownLanguage: "vi")
    #expect(p.lang == .vi)
    #expect(p.volumeUnit == .oz)
    #expect(AppPreferences(store: Memory(), deviceLocale: "vi_VN", shownLanguage: "en").lang == .en)
  }
}
