import Testing

@testable import ASCNDCore

/// The city outside the studio window: everything the app animates stays inside the window it belongs to.
///
/// Thành phố ngoài cửa sổ phòng tập (24/12/2026).
@Suite("WindowCity")
struct WindowCityTests {
  @Test("đèn tắt bật, thang máy và đèn báo nằm trong ô cửa, ở mọi ô", arguments: 0..<6)
  func lifeStaysInTheWindow(variant: Int) {
    let arch = StudioTall.arch, life = StudioTall.cityLife(variant: variant)
    #expect(life.windows.allSatisfy { $0.x > arch.x && $0.x + $0.w < arch.x + arch.w && $0.y > arch.y && $0.y + $0.h < 118 })
    #expect(life.beacons.allSatisfy { $0.x > arch.x && $0.x < arch.x + arch.w && $0.y > arch.y })
    #expect(life.windows.isEmpty == (life.lift == nil))
  }

  @Test("mỗi ô thêm có một toà tháp, không chép y ô chính")
  func extraWindowsDiffer() {
    let c = RoomLook.theme(StudioScene.Options())
    let kids = WindowCity.scene(light: false, theme: c, bays: [222, 444]).dropFirst().map(\.kids)
    #expect(kids.count == 3 && kids[0] != kids[1] && kids[1] != kids[2])
  }
}
