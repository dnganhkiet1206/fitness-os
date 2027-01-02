import SwiftUI

/// Hàng viên xuống dòng tự do, căn giữa (`flexWrap: 'wrap'`,
/// `justifyContent: 'center'`): không viên nào bị mép màn cắt.
struct FlowRows: Layout {
  var spacing: CGFloat = 8
  /// `false`: hàng bám mép trái (`flexWrap` của RN, vd. chip đi chợ).
  var centered = true

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    let rows = Self.rows(subviews, width: width, spacing: spacing)
    let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
    let used = rows.map(\.width).max() ?? 0
    return CGSize(width: proposal.width ?? used, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    var y = bounds.minY
    for row in Self.rows(subviews, width: bounds.width, spacing: spacing) {
      var x = bounds.minX + (centered ? (bounds.width - row.width) / 2 : 0)
      for i in row.items {
        let size = subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let w = min(size.width, bounds.width)
        subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: size.height))
        x += w + spacing
      }
      y += row.height + spacing
    }
  }

  struct Row {
    var items: [Int] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
  }

  static func rows(_ subviews: Subviews, width: CGFloat, spacing: CGFloat) -> [Row] {
    var rows: [Row] = []
    var row = Row()
    for i in subviews.indices {
      let size = subviews[i].sizeThatFits(ProposedViewSize(width: width, height: nil))
      let w = min(size.width, width)
      let next = row.items.isEmpty ? w : row.width + spacing + w
      if !row.items.isEmpty, next > width {
        rows.append(row)
        row = Row()
      }
      row.width = row.items.isEmpty ? w : row.width + spacing + w
      row.height = max(row.height, size.height)
      row.items.append(i)
    }
    if !row.items.isEmpty { rows.append(row) }
    return rows
  }
}
