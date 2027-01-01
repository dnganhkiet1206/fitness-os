import Testing

@testable import ASCND

@Suite struct SiteLinkTests {
  @Test func eachLanguageOpensItsOwnPage() {
    let host = "https://example.com/app"
    #expect(SiteLink.privacy.url(host: host, lang: "en")?.absoluteString == "https://example.com/app/privacy/")
    #expect(SiteLink.password.url(host: host, lang: "vi")?.absoluteString == "https://example.com/app/vi/reset-password/")
    #expect(SiteLink.licenses.url(host: host, lang: "es")?.absoluteString == "https://example.com/app/es/licenses/")
  }

  /// Các trang này chỉ còn trên web, nên app đóng gói mà thiếu địa chỉ là mất hẳn chính sách.
  @Test @MainActor func theAppHasAnAddress() {
    for link in SiteLink.allCases { #expect(link.url != nil, "\(link)") }
  }

  @Test(arguments: [nil, "", "https://", "https://$(ASCND_SITE_HOST)", "http://example.com"] as [String?])
  func noAddressMeansNoLink(_ value: String?) {
    #expect(SiteLink.host(from: value) == nil)
    #expect(SiteLink.terms.url(host: SiteLink.host(from: value), lang: "vi") == nil)
  }

  @Test func addressIsRead() {
    #expect(SiteLink.host(from: "https://example.com/") == "https://example.com")
  }
}
