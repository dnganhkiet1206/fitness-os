import SwiftUI

struct PushesByItem: View {
  @State private var opened: Int?
  var body: some View {
    Text(verbatim: "a").navigationDestination(item: $opened) { Text(verbatim: "\($0)") }
  }
}
