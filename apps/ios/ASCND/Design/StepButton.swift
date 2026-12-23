import ASCNDDesignSystem
import SwiftUI

/// The round − / + beside a number: 44 pt, a quiet fill that reads on any surface, repeats while held. Compact steppers
/// inside a row (sets and reps during a workout, servings in a meal) keep their own smaller drawing.
///
/// Nút − / + tròn cạnh một con số, dùng chung (23/12: năm nơi vẽ năm kiểu: vuông, viên, tròn 44, tròn 52). Giữ tay thì
/// chạy liên tục.
struct StepButton: View {
  enum Kind { case minus, plus }
  let kind: Kind
  let label: String
  var value: String? = nil
  var tint: Color = DS.Color.foreground.swiftUI
  var disabled = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: kind == .minus ? "minus" : "plus")
        .font(.body.weight(.semibold))
        .foregroundStyle(tint)
        .frame(width: 44, height: 44)
        .background(tint.opacity(0.08), in: Circle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.92))
    .buttonRepeatBehavior(.enabled)
    .disabled(disabled)
    .opacity(disabled ? 0.4 : 1)
    .accessibilityLabel(Text(verbatim: label))
    .accessibilityValue(Text(verbatim: value ?? ""))
  }
}
