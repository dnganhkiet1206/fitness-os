import ASCNDCore
import Foundation

/// A public page of the ASCND website (`apps/site`), opened in the person's browser.
///
/// The address comes from `ASCND_SITE_HOST` in `Config/Backend.xcconfig`. These pages exist only on the website, so the
/// key must never be empty; `SiteLinkTests` fails when it is.
///
/// Trang trên web của ASCND, mở bằng trình duyệt (Kiệt 01/01/2027: đổi mật khẩu, chính sách, giấy phép, trợ giúp chỉ còn
/// trên web, app không giữ bản riêng).
enum SiteLink: String, CaseIterable {
  case password = "reset-password"
  case privacy
  case terms
  case licenses
  case aiData = "ai-data"
  case help

  @MainActor var url: URL? { url(host: Self.host, lang: AppServices.appLang) }

  /// English sits at the root; the other languages have their own folder.
  func url(host: String?, lang: String) -> URL? {
    guard let host else { return nil }
    let folder = ["vi", "es"].contains(lang) ? "/\(lang)" : ""
    return URL(string: "\(host)\(folder)/\(rawValue)/")
  }

  /// `nil` when the key is missing, empty or was never filled in by the xcconfig.
  static func host(from value: String?) -> String? {
    guard let value, let url = URL(string: value), url.scheme == "https", url.host()?.contains(".") == true else { return nil }
    return value.hasSuffix("/") ? String(value.dropLast()) : value
  }

  private static let host: String? = {
    #if DEBUG
      // Thử với web chạy trên máy: `-site.url http://localhost:4321`.
      if let local = UserDefaults.standard.string(forKey: "site.url"), local.hasPrefix("http://localhost") { return local }
    #endif
    return host(from: Bundle.main.object(forInfoDictionaryKey: "ASCNDSiteURL") as? String)
  }()
}
