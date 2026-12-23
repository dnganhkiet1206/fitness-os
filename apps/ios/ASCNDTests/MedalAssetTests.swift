import ASCNDCore
import Testing
import UIKit

@testable import ASCND

/// Every award and every rank has its struck picture in the app: a missing one would leave an empty hole on screen.
///
/// Mỗi huy chương và mỗi hạng đều có ảnh đúc trong app; thiếu ảnh thì màn hình để trống một chỗ mà không báo lỗi.
@MainActor
struct MedalAssetTests {
  @Test func everyAwardHasAPicture() {
    for award in Awards.catalogue {
      let name = KoaMedal.asset(award.key)
      #expect(name.flatMap { UIImage(named: $0) } != nil, "\(award.key)")
    }
    #expect(KoaMedal.asset("khong_co") == nil)
  }

  @Test func everyRankHasAPin() {
    for rank in MascotRules.ranks.indices {
      #expect(UIImage(named: KoaRankPin.asset(rank)) != nil, "\(rank)")
    }
    #expect(KoaRankPin.asset(99) == KoaRankPin.asset(MascotRules.ranks.count - 1))
  }

  /// The 3D view needs four files per medal, and a missing one would silently leave the flat picture.
  ///
  /// Màn 3D cần bốn tệp mỗi huy chương; thiếu một tệp là lặng lẽ chỉ còn ảnh phẳng.
  @Test func everyAwardHasASolid() throws {
    for award in Awards.catalogue {
      let solid = try Medal3DModel.solid(award.key)
      let front = solid.mesh(thickness: Medal3DModel.thickness).front
      #expect(front.indices.count > 3000, "\(award.key)")
      for part in ["color", "normal", "rough"] { #expect(try Medal3DModel.image("\(award.key)_\(part)").width >= 320) }
    }
  }
}
