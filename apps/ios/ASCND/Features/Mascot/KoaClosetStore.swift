import ASCNDCore
import Foundation
import Observation

/// Reads and writes `KoaCloset` for one account on this phone.
///
/// Món đang để dành xu và các bộ tự phối, theo tài khoản, lưu trên máy.
@MainActor @Observable
final class KoaClosetStore {
  private(set) var closet: KoaCloset
  @ObservationIgnored private let key: String

  init(userId: String) {
    key = "ascnd-koa-closet.\(userId)"
    closet = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(KoaCloset.self, from: $0) } ?? KoaCloset()
  }

  func change(_ edit: (inout KoaCloset) -> Void) {
    edit(&closet)
    if let data = try? JSONEncoder().encode(closet) { UserDefaults.standard.set(data, forKey: key) }
  }
}
