import ASCNDDesignSystem
import SwiftUI

/// Thẻ cuối trang Hôm nay (27/12, Kiệt duyệt mock): cân nặng, rồi các dòng một hàng dẫn sang màn riêng.
/// Trước là ô cân nặng rời và mục "Thêm về hôm nay". Dòng chưa có số thì không có mặt.
struct TodayMore: View {
  struct Row: Identifiable {
    let id: String
    let title: String
    /// Số đo bên phải; `nil` = dòng không có số (tổng kết tuần).
    let value: String?
    /// Màu kết luận của số đo (hàng Tải tập luyện: vùng tải, Kiệt 20/12); `nil` = chữ xám như cũ.
    var tint: Color? = nil
    let action: () -> Void
  }

  /// Đã cân hôm nay thì hiện số và dấu xong, chưa thì nút +.
  struct WeighIn {
    let detail: String
    let done: Bool
    let action: () -> Void
  }

  var weighIn: WeighIn?
  let rows: [Row]
  /// Nguồn của chuyển cảnh zoom sang màn chi tiết (id = `Row.id`).
  let zoom: Namespace.ID
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    VStack(spacing: 0) {
      if let weighIn { weightRow(weighIn) }
      ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
        if i > 0 || weighIn != nil { RowDivider() }
        Button(action: row.action) {
          HStack(spacing: DS.Spacing.sm) {
            // Tiêu đề theo `.body` (17 ở cỡ mặc định) để lớn cùng số đo Menlo;
            // cỡ chữ trợ năng thì số đo xuống dưới tiêu đề thay vì chen ngang.
            (typeSize.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
              : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))) {
              Text(verbatim: row.title)
                .font(.body)
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .frame(maxWidth: .infinity, alignment: .leading)
              if let value = row.value {
                HStack(spacing: 6) {
                  if let tint = row.tint {
                    Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
                  }
                  Text(verbatim: value)
                    .font(row.tint == nil ? DS.TextStyle.number(15, .body) : DS.TextStyle.body.weight(.semibold))
                    .foregroundStyle(row.tint ?? DS.Color.mutedForeground.swiftUI)
                    .lineLimit(1)
                }
              }
            }
            Image(systemName: "chevron.right")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.mutedForeground.swiftUI.opacity(0.7))
              .accessibilityHidden(true)
          }
          .padding(.horizontal, DS.Spacing.md)
          .frame(minHeight: 56)
          .contentShape(Rectangle())
        }
        .buttonStyle(TodayPressStyle(scale: 0.98))
        .matchedTransitionSource(id: row.id, in: zoom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: row.title))
        .accessibilityValue(Text(verbatim: row.value ?? ""))
        .accessibilityAddTraits(.isButton)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    .todayCard()
    // `matchedTransitionSource` giữ ảnh của dòng qua lần đổi sáng / tối
    // (chủ dự án 20/10: "bị giữ màu cũ") — dựng lại thẻ khi giao diện đổi.
    .id(scheme)
  }

  /// Ô ghi cân (Kiệt 03/12), nay là hàng đầu của thẻ. Chạm mở màn ghi cân.
  private func weightRow(_ w: WeighIn) -> some View {
    Button(action: w.action) {
      HStack(spacing: DS.Spacing.sm) {
        // Chữ lớn (AX): tên và chi tiết xếp hai dòng; cùng hàng thì chi tiết bị cắt "…".
        (typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
          : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))) {
          Text("today.todo.weight")
            .font(.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, alignment: .leading)
          Text(verbatim: w.detail)
            .font(DS.TextStyle.number(15, .body))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
        }
        if w.done {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.white, DS.Color.readinessGreen.swiftUI)
        } else {
          Image(systemName: "plus")
            .font(.footnote.weight(.bold))
            .foregroundStyle(DS.Color.background.swiftUI)
            .frame(width: 28, height: 28)
            .background(DS.Color.foreground.swiftUI, in: Circle())
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.98))
    .matchedTransitionSource(id: "weight", in: zoom)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("today.weight")
  }
}
