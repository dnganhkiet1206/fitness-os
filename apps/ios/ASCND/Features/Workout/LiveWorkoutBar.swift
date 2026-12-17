import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Thanh "đang tập" kiểu thanh phát nhạc thu nhỏ của Apple Music (Kiệt 17/12): đang tập dở mà
/// thu màn tập xuống / sang tab khác thì một thanh nằm ngay trên thanh tab, chạm là về lại màn tập.
/// Chỉ hiện khi buổi hôm nay đã tick ít nhất một set và chưa chốt (`Phase.active`).
///
/// iOS 26.1+: thanh phụ của thanh tab (`tabViewBottomAccessory(isEnabled:)`, bật / tắt mà không
/// dựng lại TabView). iOS 26.0 không tắt được thanh phụ (sẽ thành dải kính rỗng khi không tập) và
/// iOS 18–25 không có thanh phụ: một viên nổi ngay trên thanh tab thay thế.
struct LiveWorkoutBarModifier: ViewModifier {
  let flow: WorkoutFlow
  let open: () -> Void
  /// Sáng / tối của app, đọc ngoài thanh phụ (kính iOS 26 đổi môi trường bên trong theo nội dung phía sau).
  @Environment(\.colorScheme) private var appScheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var active: Bool { flow.session?.phase == .active }

  func body(content: Content) -> some View {
    if #available(iOS 26.1, *) {
      content.tabViewBottomAccessory(isEnabled: active) {
        LiveWorkoutBar(flow: flow, open: open).environment(\.colorScheme, appScheme)
      }
    } else {
      content.overlay(alignment: .bottom) {
        if active {
          LiveWorkoutBar(flow: flow, open: open)
            .padding(.horizontal, 12)
            .frame(minHeight: 52)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .padding(.horizontal, DS.Spacing.md)
            .padding(.bottom, 64)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(reduceMotion ? nil : .snappy, value: active)
    }
  }
}

/// Nội dung thanh: tên buổi, "Đã xong 4/16 set", đồng hồ buổi, mũi tên mở.
struct LiveWorkoutBar: View {
  let flow: WorkoutFlow
  let open: () -> Void

  private static let accent = MascotRoomView.signalColor(.workout)

  var body: some View {
    let progress = flow.session.map { WorkoutHome.setProgress($0.rows, done: $0.progress.done) } ?? (done: 0, total: 0)
    Button(action: open) {
      HStack(spacing: 10) {
        Image(systemName: "dumbbell.fill")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 32, height: 32)
          .background(Self.accent, in: Circle())
        VStack(alignment: .leading, spacing: 1) {
          Text(verbatim: flow.session?.plan.templateName ?? String(localized: "wh.inProgress"))
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .lineLimit(1)
          Text(String(localized: "wh.progress \(progress.done) \(progress.total)"))
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        if let start = flow.session?.startedAt {
          WorkoutClock(startedAt: start)
        }
        Image(systemName: "chevron.up")
          .font(.system(size: 14, weight: .bold))
          .foregroundStyle(Self.accent)
      }
      .padding(.horizontal, 6)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityHint(Text(String(localized: "workout.minibar.hint")))
    .accessibilityIdentifier("workout.minibar")
  }
}
