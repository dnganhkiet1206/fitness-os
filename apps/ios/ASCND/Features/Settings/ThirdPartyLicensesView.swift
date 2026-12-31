import ASCNDDesignSystem
import SwiftUI

/// Third-party notices bundled with the app (`third-party-notices.json`, written by
/// `apps/ios/tools/third-party-notices/gen.mjs` from each library's own LICENSE / NOTICE files).
/// MIT, BSD and Apache-2.0 require the notice to ship with the binary; the gate fails when a
/// linked package has no entry.
///
/// Giấy phép bên thứ ba đi kèm app. Văn bản giấy phép giữ nguyên tiếng Anh (bản gốc có giá trị pháp lý);
/// chỉ chữ của app được dịch.
struct ThirdPartyNotices: Decodable {
  struct Library: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let url: String
    let license: String
    let text: String
  }

  struct Credit: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let url: String
    let license: String
    /// Key in Localizable.xcstrings: what the app uses it for.
    let usage: String
  }

  let libraries: [Library]
  let copied: [Library]
  let credits: [Credit]

  /// `nil` only when the bundled file is missing or broken (a packaging error).
  static func load() -> ThirdPartyNotices? {
    guard let url = Bundle.main.url(forResource: "third-party-notices", withExtension: "json"),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return try? JSONDecoder().decode(ThirdPartyNotices.self, from: data)
  }
}

struct ThirdPartyLicensesView: View {
  /// Read once when the page opens.
  private let notices = ThirdPartyNotices.load()

  var body: some View {
    List {
      if let notices {
        Section {
          Text(String(localized: "licenses.intro"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        Section(String(localized: "licenses.section.libraries")) {
          ForEach(notices.libraries) { row($0) }
        }
        Section(String(localized: "licenses.section.copied")) {
          ForEach(notices.copied) { row($0) }
        }
        Section(String(localized: "licenses.section.credits")) {
          ForEach(notices.credits) { credit($0) }
        }
      } else {
        Text(String(localized: "licenses.unavailable"))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .scrollContentBackground(.hidden)
    .ascndPage()
    .navigationTitle(String(localized: "settings.licenses"))
    .navigationBarTitleDisplayMode(.inline)
  }

  private func row(_ lib: ThirdPartyNotices.Library) -> some View {
    NavigationLink {
      LicenseTextView(library: lib)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: lib.name)
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Text(verbatim: lib.license)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityElement(children: .combine)
    }
  }

  private func credit(_ c: ThirdPartyNotices.Credit) -> some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      Text(verbatim: c.name)
        .foregroundStyle(DS.Color.foreground.swiftUI)
      Text(String(localized: String.LocalizationValue(c.usage)))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(spacing: DS.Spacing.sm) {
        Text(verbatim: c.license)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if let url = URL(string: c.url) {
          Link(String(localized: "licenses.website"), destination: url)
            .font(DS.TextStyle.footnote)
        }
      }
    }
    .padding(.vertical, 2)
  }
}

/// One library's full licence text, selectable so it can be copied.
private struct LicenseTextView: View {
  let library: ThirdPartyNotices.Library

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: DS.Spacing.md) {
        if let url = URL(string: library.url) {
          Link(destination: url) {
            Text(verbatim: library.url)
              .font(DS.TextStyle.footnote)
              .multilineTextAlignment(.leading)
          }
        }
        Text(verbatim: library.text)
          .font(.system(.footnote, design: .monospaced))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(DS.Spacing.md)
    }
    .ascndPage()
    .navigationTitle(Text(verbatim: library.name))
    .navigationBarTitleDisplayMode(.inline)
  }
}
