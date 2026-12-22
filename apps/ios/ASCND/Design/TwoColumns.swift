import SwiftUI

/// Equal cells in two columns, wrapping onto new rows. Used in place of a single `HStack` of choices when the text size
/// is one of the accessibility sizes and a row of three or four would cut the words.
///
/// Hai cột bằng nhau, hết chỗ thì xuống hàng: thay cho một hàng 3–4 lựa chọn khi chữ rất lớn.
struct TwoColumns: Layout {
  var spacing: CGFloat = 8

  private func rows(_ subviews: Subviews, _ width: CGFloat) -> [CGFloat] {
    stride(from: 0, to: subviews.count, by: 2).map { i in
      subviews[i..<min(i + 2, subviews.count)].map { $0.sizeThatFits(.init(width: width, height: nil)).height }.max() ?? 0
    }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
    let heights = rows(subviews, (width - spacing) / 2)
    return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let cell = (bounds.width - spacing) / 2
    var y = bounds.minY
    for (r, height) in rows(subviews, cell).enumerated() {
      for c in 0..<2 where r * 2 + c < subviews.count {
        subviews[r * 2 + c].place(
          at: CGPoint(x: bounds.minX + CGFloat(c) * (cell + spacing), y: y),
          proposal: .init(width: cell, height: height))
      }
      y += height + spacing
    }
  }
}
