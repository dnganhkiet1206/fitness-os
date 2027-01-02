import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// One-tap soreness / illness check-in on Today (RDY-02).
///
/// Chip đau cơ / ốm một chạm trên Hôm nay (audit 16/12, RDY-02): tín hiệu chủ
/// quan duy nhất bắt được đau / ốm trước đây nằm sau form sinh trắc nhiều
/// bước, và đau cơ bị bỏ qua khi chưa có tải tập. Một chạm ghi cùng hàng
/// `manual` với form 1–10 (`BiometricLogger.submitCheckIn`), dựng lại ngày
/// nên điểm sẵn sàng + kế hoạch hôm nay đổi ngay: đau nhiều → tập nhẹ hơn,
/// ốm → nghỉ / dời, không nhắc tập. Đã trả lời hôm nay thì thu về một dòng
/// tóm tắt, không hỏi lặp; "Đổi" mới mở lại chip. Tự báo để điều chỉnh buổi
/// tập — không chẩn đoán, không kê đơn.
struct TodaySorenessChip: View {
  let userId: String
  /// Nhịp kéo-để-tải-lại của trang: đọc lại trạng thái đã trả lời.
  var refreshTick = 0
  /// Đang tạm nghỉ: đã trả lời thì chỉ một hàng, vì không có buổi nào để điểm đau cơ đổi.
  var brief = false
  /// Sau khi ghi xong: trang đọc lại điểm / kế hoạch.
  var onSaved: () -> Void = {}

  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var logger: BiometricLogger?
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var loaded = false
  @State private var editing = false
  @State private var busy = false
  @State private var failed = false
  @State private var taps = 0

  private var soreness: Double? { logger?.checkIn?.soreness }
  private var ill: Bool { logger?.checkIn?.ill ?? false }
  private var level: SorenessCheckIn.Level? { SorenessCheckIn.level(forSoreness: soreness) }
  private var answered: Bool { SorenessCheckIn.answered(soreness: soreness, ill: ill) }
  /// Chưa đọc được trạng thái (mất mạng lần đầu): không hỏi mù — có thể đã
  /// trả lời rồi. Hiện nút thử lại thay chip.
  private var unknown: Bool { loaded && logger?.checkIn == nil }

  var body: some View {
    Group {
      if loaded, logger != nil {
        card
      } else {
        // Nhóm rỗng thì SwiftUI không chạy `loadTask`: chip không bao giờ hỏi, nên không bao giờ hiện (23/12).
        Color.clear.frame(height: 0)
      }
    }
    .loadTask(id: refreshTick) {
      if logger == nil { logger = services.makeBiometricLogger(userId: userId) }
      await logger?.loadCheckIn()
      loaded = true
    }
    // Không `close()` khi đổi tab: quay lại Hôm nay chip phải đọc/ghi tiếp được.
  }

  private var oneRow: Bool { answered && !editing && !unknown && !failed && !ill && (brief || level == .fine) }

  private var card: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if unknown {
        HStack(spacing: DS.Spacing.sm) {
          Text(String(localized: "today.sore.title"))
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Spacer()
          Button(String(localized: "common.retry")) {
            Task {
              await logger?.loadCheckIn()
            }
          }
          .font(DS.TextStyle.footnote.weight(.semibold))
          .buttonStyle(TapTargetStyle())
          .foregroundStyle(.tint)
        }
      } else if answered && !editing {
        summary
      } else {
        question
      }
      if failed {
        Text(String(localized: "async.loadFailed"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
    }
    .padding(.horizontal, DS.Spacing.card)
    // Đã trả lời "không đau" thì chỉ còn một hàng: nút 44 điểm tự đủ chỗ thở, thẻ không cao gấp đôi dòng chữ (23/12).
    .padding(.vertical, oneRow ? DS.Spacing.xs : DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .animation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion), value: editing)
    .animation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion), value: answered)
    .dsHaptic(.selection, trigger: taps)
  }

  /// Đã trả lời: một dòng + hệ quả thật + lối đổi / báo đã khoẻ. Không hỏi lặp.
  private var summary: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(spacing: DS.Spacing.sm) {
        Image(systemName: ill ? "cross.case.fill" : "checkmark.circle.fill")
          .foregroundStyle(ill ? DS.Color.metricRose.swiftUI : DS.Color.readinessGreen.swiftUI)
          .accessibilityHidden(true)
        Text(verbatim: summaryText)
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.foreground.swiftUI)
        Spacer()
        if ill {
          Button(String(localized: "today.sore.better")) { tap(.ill(false)) }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .buttonStyle(TapTargetStyle())
            .foregroundStyle(.tint)
            .disabled(busy)
        }
        Button(String(localized: "today.sore.change")) {
          withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) {
            editing = true
          }
        }
        .font(DS.TextStyle.footnote.weight(.semibold))
        .buttonStyle(TapTargetStyle())
        .foregroundStyle(.tint)
        .disabled(busy)
      }
      if ill || (level != .fine && !brief) {
        Text(verbatim: consequenceText)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
    }
    .accessibilityElement(children: .contain)
  }

  /// Hai dòng: câu hỏi (kèm "Đang ốm") và bốn mức. Bản cũ cao gần gấp đôi và không có lối trả lời cho người không đau.
  private var question: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      if typeSize.isAccessibilitySize {
        prompt
        FlowRows(spacing: DS.Spacing.sm, centered: false) { levels(fills: false) }
        illButton
      } else {
        // lề âm: nút 44 điểm không đẩy hàng câu hỏi cao hơn chữ của nó
        HStack(spacing: DS.Spacing.sm) { prompt; illButton }.padding(.top, -10).padding(.bottom, -6)
        HStack(spacing: DS.Spacing.sm) { levels(fills: true) }
      }
    }
  }

  private var prompt: some View {
    Text(String(localized: "today.sore.title"))
      .font(DS.TextStyle.footnote.weight(.semibold))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var illButton: some View {
    Button(String(localized: "today.sore.ill")) { tap(.ill(!ill)) }
      .font(DS.TextStyle.footnote.weight(.semibold))
      .buttonStyle(TapTargetStyle())
      .foregroundStyle(ill ? DS.Color.metricRose.swiftUI : DS.Color.mutedForeground.swiftUI)
      .accessibilityAddTraits(ill ? .isSelected : [])
      .disabled(busy)
  }

  private func levels(fills: Bool) -> some View {
    ForEach(SorenessCheckIn.Level.allCases, id: \.self) { item in
      ChoiceChip(
        title: levelLabel(item), on: level == item && !ill, tint: DS.Color.metricOrangeGraphic.swiftUI,
        ink: DS.Color.primaryForeground.swiftUI, fills: fills
      ) { tap(.soreness(item)) }
      .disabled(busy)
      .opacity(busy ? 0.5 : 1)
    }
  }

  private var summaryText: String {
    if ill { return String(localized: "today.sore.ill") }
    if level == .fine { return String(localized: "today.sore.fineDone") }
    return String(localized: "today.sore.done \((level.map(levelLabel) ?? "").lowercased(with: .app))")
  }

  /// Hệ quả nói thẳng, không chẩn đoán: ốm → nghỉ; đau nhiều → nhẹ đi;
  /// nhẹ → không trừ điểm; còn lại → đã tính vào điểm / kế hoạch.
  private var consequenceText: String {
    if ill { return String(localized: "today.sore.illNote") }
    switch level {
    case .high: return String(localized: "today.sore.highNote")
    case .fine, .light: return String(localized: "today.sore.lightNote")
    case .moderate, nil: return String(localized: "today.sore.counted")
    }
  }

  private func levelLabel(_ level: SorenessCheckIn.Level) -> String {
    switch level {
    case .fine: String(localized: "today.sore.fine")
    case .light: String(localized: "today.sore.light")
    case .moderate: String(localized: "today.sore.moderate")
    case .high: String(localized: "today.sore.high")
    }
  }

  private func tap(_ action: SorenessCheckIn.Action) {
    guard let logger, !busy else { return }
    busy = true
    failed = false
    taps += 1
    Task {
      let outcome = await logger.submitCheckIn(action, online: services.sync.online)
      busy = false
      switch outcome {
      case .saved, .queued:
        withAnimation(DSMotion.animation(DSMotion.fastState, reduceMotion: reduceMotion)) {
          editing = false
        }
        AccessibilityNotification.Announcement(consequenceText).post()
        onSaved()
      case .failed, .invalid, .unavailable:
        failed = true
      }
    }
  }
}
