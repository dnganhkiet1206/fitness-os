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

  /// 22/12: link hay "Bắt đầu buổi tập" đòi một trang trước khi tab nạp lần đầu thì trang ấy được giữ.
  @Test func pageAskedForBeforeTheFirstLoadIsKept() {
    let a = fresh()
    let nav = PerformanceNav()
    nav.select(.nutrition)
    nav.load(userId: a)
    #expect(nav.page == .nutrition)
    #expect(nav.order == [.workouts, .nutrition], "thứ tự hai nút không đổi")
    nav.swap()

    let workout = PerformanceNav()
    workout.select(.workouts)
    workout.load(userId: a)
    #expect(workout.page == .workouts, "Bắt đầu tập thắng trang đứng đầu đã lưu")
    #expect(workout.order == [.nutrition, .workouts])
    UserDefaults.standard.removeObject(forKey: "performance.first.\(a)")
  }
}
