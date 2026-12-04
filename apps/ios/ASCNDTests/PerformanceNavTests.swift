import ASCNDCore
import Foundation
import Testing

@testable import ASCND

/// Tab Performance (Kiệt 03/12): mặc định mở Tập luyện; ⇄ đổi thứ tự một chạm, nhớ theo tài khoản,
/// không đổi trang đang xem.
@MainActor
@Suite struct PerformanceNavTests {
  private func fresh() -> String {
    let id = "test-\(UUID().uuidString)"
    UserDefaults.standard.removeObject(forKey: "performance.first.\(id)")
    return id
  }

  @Test func defaultsToWorkoutsFirst() {
    let nav = PerformanceNav()
    nav.load(userId: fresh())
    #expect(nav.order == [.workouts, .nutrition])
    #expect(nav.page == .workouts)
  }

  @Test func swapKeepsCurrentPageAndIsRememberedPerAccount() {
    let a = fresh()
    let b = fresh()
    let nav = PerformanceNav()
    nav.load(userId: a)
    nav.swap()
    #expect(nav.order == [.nutrition, .workouts])
    #expect(nav.page == .workouts)

    // Lần mở sau của cùng tài khoản: mở trang đứng đầu.
    let again = PerformanceNav()
    again.load(userId: a)
    #expect(again.order == [.nutrition, .workouts])
    #expect(again.page == .nutrition)

    // Tài khoản khác không bị ảnh hưởng.
    let other = PerformanceNav()
    other.load(userId: b)
    #expect(other.order == [.workouts, .nutrition])
    UserDefaults.standard.removeObject(forKey: "performance.first.\(a)")
  }

  @Test func deepLinkTabsMapToPages() {
    #expect(PerformancePage(.workouts) == .workouts)
    #expect(PerformancePage(.nutrition) == .nutrition)
    #expect(PerformancePage(.today) == nil)
    #expect(AppTab(.nutrition) == .performance)
    #expect(AppTab(.workouts) == .performance)
  }
}
