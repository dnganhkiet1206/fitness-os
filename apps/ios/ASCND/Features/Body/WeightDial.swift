import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Bộ nhập cân nặng dùng chung (Kiệt 18/12: "Cân nặng mục tiêu" và "Cân hôm nay" đồng nhất,
/// lấy màn mục tiêu làm chuẩn): cái cân vẽ tay (kim chạy theo thước), số to một chữ số lẻ,
/// thước kéo bước 0,1 có số ở mỗi đơn vị nguyên, nút −/+ hai bên, rung theo khấc, VoiceOver
/// chỉnh bằng vuốt lên / xuống.
///
/// `value` là số theo đơn vị đang hiện (kg / lb); bên gọi tự đổi ra kg khi lưu.
struct WeightDial: View {
  let unit: WeightUnit
  /// Dải cho phép, tính bằng kg; thước chỉ có vạch trong dải.
  let rangeKg: ClosedRange<Double>
  /// Vạch mở đầu, tính bằng kg (kẹp vào dải).
  let seedKg: Double
  /// Nhãn VoiceOver của số.
  let label: String
  @Binding var value: Double
  /// Cạnh của cái cân. Dưới ~200 thì chữ số trên mặt cân dính nhau (soát 18/12).
  var scaleSize: CGFloat = 210

  /// Cao của tấm chứa bộ nhập: thanh tiêu đề, viên chữ, cái cân, thước và nút Lưu.
  static let sheetHeight: CGFloat = 600

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var tick: Int?
  /// Vạch đang chọn, giữ qua nhịp thước đổi bề ngang (`tick` tạm về `nil`).
  @State private var held: Int?

  private var minTick: Int { Int((unit.convert(rangeKg.lowerBound) * 10).rounded(.up)) }
  private var maxTick: Int { Int((unit.convert(rangeKg.upperBound) * 10).rounded(.down)) }
  private var seed: Int { min(maxTick, max(minTick, Int((unit.convert(seedKg) * 10).rounded()))) }
  private var current: Int { tick ?? held ?? seed }
  private var shown: Double { Double(current) / 10 }

  var body: some View {
    VStack(spacing: 0) {
      // Mặt cân và con số là MỘT phần tử: mặt cân cũng hiện số, giấu riêng nó thì bộ kiểm trợ năng báo chữ không
      // đọc được (29/12).
      VStack(spacing: 0) {
        BathroomScale(value: shown, unit: unit.label)
          .frame(width: scaleSize, height: scaleSize)
          .animation(DSMotion.animation(DSMotion.emphasis, reduceMotion: reduceMotion), value: shown)
          .padding(.vertical, DS.Spacing.sm)
          .accessibilityHidden(true)

        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(verbatim: shown.formatted(.number.precision(.fractionLength(1)).locale(.app)))
            .font(DS.TextStyle.number(48, .largeTitle).weight(.bold))
            .monospacedDigit()
            .contentTransition(.numericText(value: shown))
            .animation(DSMotion.animation(DSMotion.count, reduceMotion: reduceMotion), value: shown)
          Text(verbatim: unit.label)
            .font(DS.TextStyle.number(18, .title3))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(verbatim: label))
      .accessibilityValue(Text(verbatim: WeightTrendCard.number(shown) + " " + unit.label))
      .accessibilityAdjustableAction { dir in step(dir == .increment ? 1 : -1) }

      HStack(spacing: DS.Spacing.sm) {
        StepButton(kind: .minus, label: String(localized: "wt.goal.down")) { step(-1) }
        ruler
        StepButton(kind: .plus, label: String(localized: "wt.goal.up")) { step(1) }
      }
      .padding(.top, DS.Spacing.md)
    }
    .onAppear {
      tick = seed
      value = Double(seed) / 10
    }
    .onChange(of: tick) { _, new in
      if let new { value = Double(new) / 10 }
    }
    // Mỗi vạch rung nhẹ; qua một đơn vị nguyên rung chắc hơn — cú kéo có "khấc" để cảm.
    .dsHaptic(trigger: tick) { old, new in
      guard let old, let new else { return nil }
      return Int((Double(old) / 10).rounded(.down)) != Int((Double(new) / 10).rounded(.down))
        ? .impact(weight: .medium, intensity: 0.8) : .selection
    }
  }

  private func step(_ by: Int) {
    let next = min(maxTick, max(minTick, current + by))
    withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) { tick = next }
  }

  /// Thước kéo: vạch 0,1; dài ở đơn vị nguyên (kèm số), vừa ở nửa đơn vị; kim có quầng; hai đầu
  /// mờ dần. Dải chỉ từ min tới max — không vạch nào ngoài dải.
  private var ruler: some View {
    GeometryReader { geo in
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(alignment: .top, spacing: 0) {
          ForEach(minTick...maxTick, id: \.self) { t in
            let major = t % 10 == 0
            let half = t % 5 == 0
            VStack(spacing: 6) {
              Capsule()
                .fill(DS.Color.foreground.swiftUI.opacity(major ? 0.6 : half ? 0.35 : 0.18))
                .frame(width: major ? 2 : 1.5, height: major ? 34 : half ? 24 : 14)
              Text(verbatim: major ? "\(t / 10)" : " ")
                .font(.caption2.weight(.semibold).monospacedDigit())
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .fixedSize()
                .frame(width: 10, height: 14)
            }
            .frame(width: 10, height: 60, alignment: .top)
            .id(t)
          }
        }
        .scrollTargetLayout()
      }
      .contentMargins(.horizontal, geo.size.width / 2 - 5, for: .scrollContent)
      .scrollTargetBehavior(.viewAligned)
      .scrollPosition(id: $tick, anchor: .center)
      // Bề ngang đổi (tấm phủ iPad nới ra, xoay, gập máy) thì lề hai bên đổi mà thước đứng yên: kim lệch khỏi vạch
      // đang chọn (22/12). Bỏ rồi đặt lại vạch để thước cuộn về đúng chỗ; số hiện trên màn giữ nguyên trong lúc đó.
      .onChange(of: geo.size.width) { _, _ in
        guard tick != nil else { return }
        held = current
        tick = nil
        Task { @MainActor in tick = held }
      }
      .mask(LinearGradient(stops: [
        .init(color: .clear, location: 0), .init(color: .black, location: 0.18),
        .init(color: .black, location: 0.82), .init(color: .clear, location: 1),
      ], startPoint: .leading, endPoint: .trailing))
      .overlay(alignment: .top) {
        Capsule()
          .fill(DS.Color.readinessRed.swiftUI)
          .frame(width: 3, height: 46)
          .shadow(color: DS.Color.readinessRed.swiftUI.opacity(0.5), radius: 6)
          .offset(y: -6)
          .allowsHitTesting(false)
      }
    }
    .frame(height: 60)
    // Thước là một điều khiển: VoiceOver đọc nó như con số phía trên và vuốt lên / xuống để chỉnh. Giấu đi thì số
    // trên thước (75, 76, 77) là chữ nhìn thấy mà không đọc được — bộ kiểm trợ năng báo 3 mục (29/12).
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: label))
    .accessibilityValue(Text(verbatim: WeightTrendCard.number(shown) + " " + unit.label))
    .accessibilityAdjustableAction { dir in step(dir == .increment ? 1 : -1) }
  }
}

/// Viên chữ ngữ cảnh trên đầu bộ nhập cân ("Tăng 2,1 kg", "−0,3 kg so với lần cân gần nhất").
struct WeightContextChip: View {
  let text: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Text(verbatim: text ?? " ")
      .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
      .foregroundStyle(WeightTrendCard.tint)
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, 6)
      .background(WeightTrendCard.tint.opacity(0.12), in: Capsule())
      .opacity(text == nil ? 0 : 1)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: text)
  }
}
