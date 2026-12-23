import ASCNDDesignSystem
import SwiftUI

/// Hàng nhập kiểu iOS cho các màn biểu mẫu (Kiệt duyệt mock 14/12: "đúng màu đúng ý nghĩa").
///
/// Nhãn trái, giá trị + đơn vị phải, cao ≥ 48 pt, các hàng chung một thẻ (`FormGroup`) có kẻ mảnh.
/// Màu: chữ trung tính; chỉ chấm nhỏ trước nhãn mang màu ý nghĩa (macro, nước) khi cần; đỏ
/// (`destructive`) chỉ cho lỗi và xoá.
struct FormGroup<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) {
      content
    }
    .dsCard(radius: DS.Radius.lg)
  }
}

/// Kẻ giữa hai hàng của `FormGroup`.
struct FormDivider: View {
  var body: some View {
    Divider().padding(.leading, DS.Spacing.md)
  }
}

/// Nhãn của một hàng: chấm màu (tuỳ chọn) + chữ.
struct FormLabel: View {
  let text: String
  var tint: Color?

  var body: some View {
    HStack(spacing: 8) {
      if let tint {
        Circle().fill(tint).frame(width: 8, height: 8).accessibilityHidden(true)
      }
      Text(verbatim: text)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.secondaryForeground.swiftUI)
        .lineLimit(1)
    }
  }
}

/// Hàng chữ: nhãn trái, ô gõ canh phải.
struct FormTextRow: View {
  let label: String
  @Binding var text: String
  var prompt: String = ""

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      FormLabel(text: label)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: Text(verbatim: prompt)) { Text(verbatim: label) }
        // Có `prompt` thì iOS không lấy nhãn trong khối trên cho VoiceOver: ô chỉ đọc chữ gợi ý (22/12).
        .accessibilityLabel(Text(verbatim: label))
        .autocorrectionDisabled()  // tên riêng: "Creatine" không bị sửa thành "Creative"
        .font(DS.TextStyle.body.weight(.semibold))
        .multilineTextAlignment(.trailing)
    }
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
  }
}

/// Hàng số: nhãn trái (chấm màu tuỳ chọn), số + đơn vị phải; số đỏ khi ngoài dải.
struct FormNumberRow: View {
  let label: String
  @Binding var text: String
  let unit: String
  var tint: Color?
  var bad = false
  var keyboard: UIKeyboardType = .numberPad

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      FormLabel(text: label, tint: tint)
        .accessibilityHidden(true)
      TextField(text: $text, prompt: Text(verbatim: "0")) { Text(verbatim: label) }
        .accessibilityLabel(Text(verbatim: label))
        .keyboardType(keyboard)
        .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
        .multilineTextAlignment(.trailing)
        .foregroundStyle(bad ? DS.Color.destructive.swiftUI : DS.Color.foreground.swiftUI)
      Text(verbatim: unit)
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .frame(minWidth: 18, alignment: .leading)
        .accessibilityHidden(true)
    }
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
  }
}

/// Chú thích nhỏ trên một nhóm ("Cần mua · 2").
struct FormCaption: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DS.Spacing.xs)
      .accessibilityAddTraits(.isHeader)
  }
}
