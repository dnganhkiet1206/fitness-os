import SwiftUI
import Testing

/// `noPullRefresh()` chỉ chạy khi SwiftUI còn cho ghi khoá `refresh`: bản iOS nào chặn thì bài này báo ngay.
@Suite struct NoPullRefreshTests {
  @Test func refreshCanBeCleared() {
    #expect(\EnvironmentValues.refresh as? WritableKeyPath<EnvironmentValues, RefreshAction?> != nil)
  }
}
