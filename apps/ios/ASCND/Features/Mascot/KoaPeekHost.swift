import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Koa ló lên ở mọi tab (#527, đợt 2A — chiến lược Kiệt duyệt 19/10). Ghi bữa ở
/// Dinh dưỡng, xong buổi ở Tập luyện, uống nước từ Ghi nhanh… → khi xu của việc
/// ấy tự về (`AppServices.koaReward`), Koa trồi lên ở mép dưới của tab đang mở với
/// nét mặt hợp việc, một câu ngắn và "+N" xu, rồi tự lặn.
///
/// - Chỉ việc app THẤY vừa xong (`seen`) — không diễn lại việc đã xong lúc app đóng.
/// - Không ở tab Hôm nay: Koa ở đó đã mừng tại chỗ (`TodayDayBlock`).
/// - Hạn mức `KoaPeek` (nghỉ 90 giây, tối đa 4 lần/ngày; xong hết luôn hiện).
/// - Tắt được trong Cài đặt ("Koa ló lên", `mascotCompanion`, mặc định bật).
struct KoaPeekHost: View {
  let tab: AppTab

  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var showing: AppServices.KoaReward?
  /// Thưởng về lúc màn tập đang phủ app.
  @State private var waiting: AppServices.KoaReward?
  /// Rung của lần ló lên hiện tại + bộ đếm chỉ tăng lúc ló lên: trigger
  /// `showing?.id` đổi cả lúc thẻ lặn nên rung thẳng lên nó sẽ rung thêm một
  /// lần lúc thẻ biến mất — `peekTick` chỉ tăng ở `present()` nên chỉ rung
  /// lúc xuất hiện. `peekEvent` đặt cùng lúc với `showing`.
  @State private var peekEvent: DSHapticEvent = .xpCoin
  @State private var peekTick = 0

  static let holdFor: Duration = .milliseconds(3200)
  /// VoiceOver (KOA-T46): 3,2 giây không đủ để tìm tới thẻ và nghe hết — giữ tới khi người dùng tắt
  /// (chạm / vuốt chữ Z), trần an toàn 30 giây để thẻ không nằm lại mãi.
  static let holdForVoiceOver: Duration = .seconds(30)

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      if let showing {
        card(showing)
          .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
          .id(showing.id)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    // Trên thanh tab + dải Ghi nhanh.
    .padding(.horizontal, DS.Spacing.md)
    .padding(.bottom, 132)
    .allowsHitTesting(showing != nil)
    .onChange(of: services.koaReward?.id) { _, _ in
      guard let r = services.koaReward else { return }
      // Đang ở màn tập / tổng kết: thẻ nằm dưới, không ai thấy. Việc lẻ thì tổng kết đã kể; chỉ giữ lúc
      // xong hết việc của ngày.
      guard !services.workoutOnScreen else {
        if r.allDone { waiting = r }
        return
      }
      present(r)
    }
    .onChange(of: services.workoutOnScreen) { _, covered in
      guard !covered, let r = waiting else { return }
      waiting = nil
      present(r)
    }
    // Xu về thường chỉ tick nhẹ (`.xpCoin`); xong hết việc của ngày mới là
    // mốc mục tiêu (`.goalCompleted`, `.success`) — xem `DSHaptics.
    // peekFeedback`. Trước đây mọi lần ló lên đều rung `.success`, kể cả
    // nhận xu thường, và rung thêm một lần nữa lúc thẻ lặn.
    .dsHaptic(peekEvent, trigger: peekTick)
  }

  private func card(_ r: AppServices.KoaReward) -> some View {
    HStack(alignment: .bottom, spacing: DS.Spacing.sm) {
      // Tab Tiến bộ đã có Koa trên trang: một màn một Koa (Kiệt 22/12), nên thẻ chỉ báo xu.
      if tab == .progress {
        Image(systemName: "checkmark.seal.fill")
          .font(.system(size: 34, weight: .semibold))
          .foregroundStyle(DS.Color.readinessYellow.swiftUI)
          .frame(width: 58, height: 64)
      } else {
        MascotFigureView(
          mascotId: services.preferences.mascotSelected, emotion: KoaPeek.emotion(r.quest, allDone: r.allDone),
          equipped: services.koaEquipped, size: 64, animated: !reduceMotion
        )
        // Đủ người, chân chạm đáy thẻ: không cắt Koa bằng mép thẻ (23/12).
        .frame(width: 70, height: 84, alignment: .bottom)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: Self.line(r))
          .font(.system(.subheadline, weight: .semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 3) {
          Image(systemName: "circle.circle.fill").font(.system(.caption2, weight: .bold))
          Text(verbatim: "+\(r.amount)").font(.system(.footnote, weight: .heavy).monospacedDigit())
        }
        .foregroundStyle(DS.Color.readinessYellow.swiftUI)
      }
      .padding(.bottom, 18)
      Spacer(minLength: 0)
    }
    .padding(.leading, 6)
    .padding(.trailing, DS.Spacing.md)
    .padding(.vertical, 8)
    .frame(maxWidth: 360, minHeight: 72, alignment: .leading)
    // Nền đặc, không kính: thẻ nổi trên nội dung đang cuộn — kính để chữ phía sau
    // nhoè xuyên qua, khó đọc (soát trên simulator 19/10).
    .background(DS.Color.card.swiftUI, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 24, style: .continuous)
        .strokeBorder(DS.Color.foreground.swiftUI.opacity(0.08), lineWidth: 0.75)
    }
    .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    .contentShape(Rectangle())
    .onTapGesture { dismiss(r) }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
    .accessibilityHint(Text(String(localized: "koa.peek.dismiss")))
    .accessibilityAction(.escape) { dismiss(r) }
    .accessibilityIdentifier("koa.peek")
  }

  private func present(_ r: AppServices.KoaReward) {
    guard r.seen, tab != .today, services.preferences.mascotCompanion,
      services.session.session?.userId == r.userId
    else { return }
    let now = SystemWallClock().nowMillis()
    let day = LocalDate(now, in: .current)
    let key = "ascnd-koa-peek.\(r.userId)"
    let ledger = (UserDefaults.standard.data(forKey: key)).flatMap { try? JSONDecoder().decode(KoaPeek.Ledger.self, from: $0) }
    let nowMs = Double(now.millis)
    guard KoaPeek.allow(ledger, nowMs: nowMs, day: day, allDone: r.allDone) else { return }
    if let data = try? JSONEncoder().encode(KoaPeek.record(ledger, nowMs: nowMs, day: day)) {
      UserDefaults.standard.set(data, forKey: key)
    }
    AccessibilityNotification.Announcement("\(Self.line(r)) · \(String(localized: "koa.say.coins \(r.amount)"))").post()
    peekEvent = r.allDone ? .goalCompleted : .xpCoin
    peekTick += 1
    // Thẻ ló lên là khoảnh khắc thưởng → token `emphasis` (0.45s, cùng độ
    // nảy 0.3 với lò xo 0.5s cũ, chỉ nhanh hơn 50ms); lặn xuống dùng token
    // `standard` (0.25s thay `easeIn` 0.3s). Nhánh Giảm chuyển động giữ
    // nguyên mờ dần 0.2s có chủ đích — không dùng cổng token (nó sẽ cho
    // hiện tức thì, trái với mờ dần đã ghi trong file này).
    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : DSMotion.emphasis) { showing = r }
    Task {
      try? await Task.sleep(for: voiceOver ? Self.holdForVoiceOver : Self.holdFor)
      dismiss(r)
    }
  }

  private func dismiss(_ r: AppServices.KoaReward) {
    guard showing == r else { return }
    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : DSMotion.standard) { showing = nil }
  }

  /// Câu của Koa cho việc vừa xong.
  static func line(_ r: AppServices.KoaReward) -> String {
    if r.allDone { return String(localized: "koa.peek.allDone") }
    switch r.quest {
    case .meal: return String(localized: "koa.peek.meal")
    case .workout: return String(localized: "koa.peek.workout")
    case .water: return String(localized: "koa.peek.water")
    case .sleep: return String(localized: "koa.peek.sleep")
    case .steps: return String(localized: "koa.peek.steps")
    case .recovery: return String(localized: "koa.peek.recovery")
    case nil:
      switch r.source {
      case "overload": return String(localized: "koa.peek.overload")
      case "explore": return String(localized: "koa.peek.explore")
      case KoaWeek.key: return String(localized: "koa.peek.week")
      default: return String(localized: "koa.peek.reward")
      }
    }
  }
}
