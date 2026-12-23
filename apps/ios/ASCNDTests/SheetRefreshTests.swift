import SwiftUI
import Testing

@testable import ASCND

@Suite struct SheetRefreshTests {
  @Test @MainActor func aSheetCanDropTheRefreshOfThePageBehindIt() throws {
    let key = try #require(SheetRefresh.key)
    var values = EnvironmentValues()
    values[keyPath: key] = nil
    #expect(values.refresh == nil)
  }
}
