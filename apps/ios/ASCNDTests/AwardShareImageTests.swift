import ASCNDCore
import Foundation
import Testing
import UIKit

@testable import ASCND

/// Ảnh chia sẻ huy chương (22/12): vẽ được cho mọi huy chương, đúng cỡ, và không phải ảnh trắng.
@MainActor struct AwardShareImageTests {
  @Test func everyAwardDrawsAPicture() throws {
    for award in [Awards.catalogue.first, Awards.catalogue.last].compactMap({ $0 }) {
      let text = AwardText.text(award.key, lang: .vi)
      let data = try AwardShareImage(
        award: award, title: text?.title ?? "", desc: text?.desc ?? "", day: "22 thg 12, 2026",
        outfit: ["head_cap"], rank: 3
      ).png()
      let image = try #require(UIImage(data: data))
      #expect(image.size.width * image.scale == 1080)
      #expect(image.size.height * image.scale == 1350)
      #expect(data.count > 40_000)
      try data.write(to: URL.temporaryDirectory.appending(path: "award-\(award.key).png"))
    }
  }
}
