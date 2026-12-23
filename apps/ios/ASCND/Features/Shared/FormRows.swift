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
        .lineLimit(2)
        .minimumScaleFactor(0.85)
    }
  }
}

/// Hàng chữ: nhãn trái, ô gõ canh phải.
struct FormTextRow: View {
  let label: String
  @Binding var text: String
  var prompt: String = ""
  @FocusState private var typing: Bool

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
        .focused($typing)
    }
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
    // chạm đâu trên hàng cũng gõ được, không phải nhắm đúng ô số
    .onTapGesture { typing = true }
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
  var prompt = "0"
  /// Câu nói vì sao số không nhận được, cho VoiceOver (chữ đỏ nằm dưới nhóm).
  var problem: String?
  @FocusState private var typing: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // chữ rất lớn mà tên hay đơn vị dài ("mL/kg/min"): tên lên một dòng riêng để không chữ nào gãy đôi
    let big = typeSize.isAccessibilitySize && (label.count > 9 || unit.count > 3)
    let layout = big
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(spacing: DS.Spacing.sm))
    layout {
      FormLabel(text: label, tint: tint)
        .accessibilityHidden(true)
      HStack(spacing: DS.Spacing.sm) {
        TextField(text: $text, prompt: Text(verbatim: prompt)) { Text(verbatim: label) }
          .accessibilityLabel(Text(verbatim: label))
          .accessibilityHint(Text(verbatim: problem ?? ""))
          .keyboardType(keyboard)
          .focused($typing)
          .font(DS.TextStyle.body.weight(.semibold).monospacedDigit())
          .multilineTextAlignment(.trailing)
          .foregroundStyle(bad ? DS.Color.destructive.swiftUI : DS.Color.foreground.swiftUI)
        Text(verbatim: unit)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .lineLimit(1)
          .fixedSize()
          .frame(minWidth: 18, alignment: .leading)
          .accessibilityHidden(true)
      }
    }
    .padding(.vertical, typeSize.isAccessibilitySize ? DS.Spacing.sm : 0)
    .padding(.horizontal, DS.Spacing.md)
    .frame(minHeight: 48)
    .contentShape(Rectangle())
    .onTapGesture { typing = true }
  }
}

/// Câu lỗi ngay dưới hàng của nó, trong cùng thẻ.
struct FormProblem: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.destructive.swiftUI)
      .frame(maxWidth: .infinity, alignment: .trailing)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.bottom, DS.Spacing.sm)
  }
}

/// Chú thích nhỏ trên một nhóm ("Cần mua · 2").
struct FormCaption: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .groupTitle()
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DS.Spacing.xs)
  }
}

/// One choice out of a list, as a card with the question on the left and the current answer on the right; the list
/// opens as a system menu. Use `ChoiceChip`s instead when there are few answers and seeing them all helps to choose.
///
/// Hàng chọn một trong nhiều (ngày tập, kiểu buổi): thẻ một dòng, chạm vào đáp án mở menu hệ thống.
struct MenuRow<Value: Hashable>: View {
  let title: String
  let choices: [Value]
  let tint: Color
  @Binding var value: Value
  let name: (Value) -> String

  var body: some View {
    // Chữ rất lớn: tên và giá trị xếp hai dòng, giá trị không bị cắt "Hôm n…".
    AdaptiveRow(spacing: DS.Spacing.sm, stackedSpacing: 0) {
      Text(verbatim: title)
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
      // Nhãn tự vẽ một dòng: nhãn của `Picker` kiểu menu gãy "Hôm / nay" và tràn thẻ khi chữ rất lớn (23/12).
      Menu {
        Picker(title, selection: $value) {
          ForEach(choices, id: \.self) { Text(verbatim: name($0)).tag($0) }
        }
      } label: {
        HStack(spacing: 4) {
          Text(verbatim: name(value)).font(DS.TextStyle.body).lineLimit(1)
          Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).accessibilityHidden(true)
        }
        .foregroundStyle(tint)
        .padding(.trailing, 12)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .accessibilityLabel(Text(verbatim: title))
      .accessibilityValue(Text(verbatim: name(value)))
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, DS.Spacing.xs)
    .padding(.vertical, 4)
    .frame(minHeight: 52)
    .dsCard(radius: DS.Radius.lg)
  }
}
