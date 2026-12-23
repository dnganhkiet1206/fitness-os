import ASCNDDesignSystem
import SwiftUI

/// The search field at the top of a page: a capsule outlined in the colour of its area (rose for training, orange for
/// food), always above the results so it stays in reach while they scroll.
///
/// Ô tìm ở đầu trang: một viên, viền màu của mảng (tập: hồng, ăn: cam), đứng ngoài danh sách nên cuộn vẫn thấy.
/// 23/12: tấm Thêm bài và Thay bài từng để ô tìm thành một hàng trong danh sách, khác các trang chọn bài khác.
struct SearchPill: View {
  let prompt: String
  @Binding var text: String
  let tint: Color
  var capitals: TextInputAutocapitalization = .never
  var submitLabel: SubmitLabel = .search
  var focus: FocusState<Bool>.Binding?
  var onSubmit: () -> Void = {}

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(tint)
        .accessibilityHidden(true)
      if let focus { field.focused(focus) } else { field }
      if !text.isEmpty {
        Button { text = "" } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("ws.add.clear"))
      }
    }
    .padding(.leading, 18)
    .padding(.trailing, text.isEmpty ? 18 : 4)
    .frame(minHeight: 52)
    .background(Capsule().fill(.regularMaterial))
    .overlay(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1.5))
    .padding(.horizontal, DS.Spacing.md)
  }

  private var field: some View {
    TextField(text: $text, prompt: Text(verbatim: prompt)) { Text(verbatim: prompt) }
      .accessibilityLabel(Text(verbatim: prompt))
      .autocorrectionDisabled()
      .textInputAutocapitalization(capitals)
      .submitLabel(submitLabel)
      .onSubmit(onSubmit)
  }
}
