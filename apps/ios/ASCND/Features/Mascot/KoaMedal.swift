import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// A medal struck in metal. The picture is made by `tools/koa-medals` (height map, then a Blender render) and shipped as
/// `medal_<award key>`; the silhouette is free, so it sits inside a square box. A locked medal is the same strike in
/// dull unpolished grey: the shape is a promise of what is coming.
///
/// Huy chương đúc kim loại (Kiệt 22–23/12): chất trung cổ châu Âu, vài cái mang hoa văn Việt Nam, mỗi cái một dáng, nét
/// mặt Koa không trùng nhau. Muốn đổi hình thì sửa `tools/koa-medals/medals.py` rồi đúc lại, đừng vẽ thêm ở đây.
struct KoaMedal: View {
  let key: String
  let earned: Bool
  @Environment(\.colorScheme) private var scheme

  init(award: Awards.Def, earned: Bool) {
    self.init(key: award.key, earned: earned)
  }

  init(key: String, earned: Bool) {
    self.key = key
    self.earned = earned
  }

  static func asset(_ key: String) -> String? {
    Awards.catalogue.contains { $0.key == key } ? "medal_\(key)" : nil
  }

  var body: some View {
    Group {
      if let asset = Self.asset(key) {
        Image(asset).resizable().interpolation(.high).scaledToFit()
      } else {
        // Huy chương máy chủ có mà bản app này chưa biết.
        Image(systemName: "medal.fill").resizable().scaledToFit().padding(12)
          .foregroundStyle(DS.Color.readinessYellow.swiftUI)
      }
    }
    .saturation(earned ? 1 : 0)
    .contrast(earned ? 1 : 0.55)
    .brightness(earned ? 0 : (scheme == .dark ? -0.08 : 0.18))
    .opacity(earned ? 1 : 0.7)
    .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.22), radius: earned ? 3 : 0, y: earned ? 2 : 0)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .aspectRatio(1, contentMode: .fit)
    .accessibilityHidden(true)
  }
}

/// The rank on Today's compact header: a struck shield with a barbell that gains plates, and a gem in the rank's colour.
///
/// Ghim hạng ở đầu trang Hôm nay (dạng gọn), thay hình Koa để màn chỉ có một Koa ở thẻ ảnh.
struct KoaRankPin: View {
  let tier: KoaGains.Tier

  static func asset(_ rank: Int) -> String {
    "rank_\(MascotRules.ranks[max(0, min(rank, MascotRules.ranks.count - 1))].key)"
  }

  var body: some View {
    Image(Self.asset(tier.rank)).resizable().interpolation(.high).scaledToFit()
      .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1.5)
      .accessibilityHidden(true)
  }
}
