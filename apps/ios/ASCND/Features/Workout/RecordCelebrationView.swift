import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Khoảnh khắc kỷ lục sau khi ghi buổi (#527, `log-workout`) —
/// `components/ascnd/record-celebration.tsx` @ fac9ac2.
///
/// RN behavior (giữ nguyên):
/// - phủ LÊN form (không thay form) trên nền thẻ đặc — đọc kỷ lục qua hai mươi
///   ô nhập là không đọc được;
/// - Koa "tự hào" 150 điểm hiện mờ dần + nảy; dưới là thẻ: tiêu đề ("Kỷ lục
///   mới" / "N kỷ lục mới"), tối đa ba dòng (`recordLine`, mức tăng lớn nhất
///   trước), rồi "Chạm để tiếp tục";
/// - tự đi sau 2,6 giây (30 giây khi VoiceOver), chạm bất kỳ đâu sau
///   arm-delay 350ms để đi sớm — chỉ đi MỘT lần;
/// - Reduce Motion: hiện ngay, Koa đứng yên;
/// - VoiceOver: một vùng modal, đọc tiêu đề và các dòng thành một câu;
///   kích hoạt/escape bằng VoiceOver đóng ngay, không qua arm-delay.
///
/// Khác RN: không phát sự kiện `personal_record` cho sân khấu Koa (`emitKoa`)
/// — sân khấu phản ứng của Koa chưa có ở native.
struct RecordCelebrationView: View {
  let records: [PersonalRecord]
  let unit: WeightUnit
  let onDone: () -> Void

  /// `RECORD_HOLD_MS`.
  static let holdMilliseconds = 2_600
  /// `MAX_LINES`.
  static let maxLines = 3

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var shown = false
  @State private var popped = false
  @State private var left = false
  @State private var appearedAt = Date.now

  private var title: String {
    records.count > 1
      ? String(localized: "pr.titleMany \(records.count)")
      : String(localized: "pr.title")
  }

  private var lines: [String] { records.prefix(Self.maxLines).map(Self.line(unit: unit)) }

  var body: some View {
    Button(action: leaveFromTap) {
      VStack(spacing: DS.Spacing.sm) {
        MascotFigureView(emotion: .proud, wearsOwn: true, size: 150, animated: !reduceMotion, stage: true, greet: true)
          .opacity(shown ? 1 : 0)
          .scaleEffect(0.86 + (popped ? 0.14 : 0))
          .accessibilityHidden(true)
        VStack(spacing: DS.Spacing.xs) {
          Text(verbatim: title)
            .font(DS.TextStyle.caption.weight(.heavy))
            .tracking(2.5)
            .textCase(.uppercase)
            .foregroundStyle(DS.Color.primary.swiftUI)
            .padding(.bottom, 2)
          ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(verbatim: line)
              .font(DS.TextStyle.headline)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .multilineTextAlignment(.center)
              .lineLimit(2)
          }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Spacing.md)
        .padding(.horizontal, DS.Spacing.lg)
        .background(DS.Color.background.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.xl))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.xl).stroke(DS.Color.border.swiftUI, lineWidth: 0.5))
        Text(String(localized: "pr.continue"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .padding(.top, DS.Spacing.sm)
      }
      .padding(DS.Spacing.xl)
      .phoneColumn()
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(DS.Color.card.swiftUI.ignoresSafeArea())
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .opacity(shown ? 1 : 0)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: ([title] + lines).joined(separator: ". ")))
    .accessibilityHint(Text(String(localized: "pr.continue")))
    .accessibilityAddTraits(.isModal)
    .accessibilityAction(.escape) { leave() }
    .task {
      appearedAt = .now
      // Hiện thẻ dùng token `standard` (0.25s, gần bằng `easeOut` 0.22s
      // cũ); Koa nảy lên dùng token `emphasis` (0.45s, cùng thời lượng
      // với lò xo cũ, giữ trễ 0.09s) — nảy ít hơn một chút (bounce 0.3
      // thay damping 0.55), đúng mức kiềm chế của §2. Cả hai qua cổng
      // `DSMotion.animation` nên khi bật Giảm chuyển động chúng gán ngay
      // tức thì, không animation (nhánh `if reduceMotion` cũ bỏ vì cổng
      // đã lo; giữ nhánh thì chú thích dài đẩy lời gọi ra khỏi cửa sổ
      // 5 dòng của `native-motion-audit` làm cổng gate đỏ). Không thêm
      // rung: màn này chỉ phủ lên sau khi lưu buổi, mà `ManualLogView`
      // đã rung `.workoutCompleted` (`.success`) lúc lưu xong — thêm
      // `.achievement` ở đây sẽ rung `.success` hai lần cùng lúc.
      withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { shown = true }
      withAnimation(DSMotion.animation(DSMotion.emphasis.delay(0.09), reduceMotion: reduceMotion)) { popped = true }
      let hold = CelebrationTiming.autoDismissMilliseconds(standard: Self.holdMilliseconds, voiceOver: voiceOver)
      try? await Task.sleep(for: .milliseconds(hold))
      if !Task.isCancelled { leave() }
    }
  }

  private func leaveFromTap() {
    let elapsed = Int(Date.now.timeIntervalSince(appearedAt) * 1_000)
    guard CelebrationTiming.shouldDismiss(elapsedMilliseconds: elapsed, viaCloseButton: voiceOver) else { return }
    leave()
  }

  /// Chạm và hẹn giờ cùng về đây; chỉ lần đầu được đi.
  private func leave() {
    guard !left else { return }
    left = true
    onDone()
  }

  /// Số trong dòng kỷ lục theo dấu thập phân của ngôn ngữ app ("82,5 kg") —
  /// cùng nguồn với `WeightUnit.localizedLoad` (`Locale.app`): khi app theo
  /// ngôn ngữ máy (chưa ghi đè) thì vẫn đúng, thay vì ép về "." của "en" như
  /// `Locale(identifier: code ?? "en")` trước đây.
  private static func decimals(_ p: RecordLine.Parts) -> RecordLine.Parts {
    let mark = Locale.app.decimalSeparator ?? "."
    func fix(_ s: String) -> String { s.replacingOccurrences(of: ".", with: mark) }
    return RecordLine.Parts(
      form: p.form, exercise: p.exercise, value: fix(p.value), previous: fix(p.previous),
      atWeight: fix(p.atWeight), count: p.count)
  }

  /// `recordLine` trên bảng dịch.
  static func line(unit: WeightUnit) -> (PersonalRecord) -> String {
    { r in
      let p = decimals(RecordLine.parts(r, unit: unit))
      switch p.form {
      case .weight:
        return String(localized: "pr.weight \(p.exercise) \(p.value) \(unit.label) \(p.previous)")
      case .firstLoad:
        return String(localized: "pr.firstLoad \(p.exercise) \(p.value) \(unit.label)")
      case .reps:
        return p.count == 1
          ? String(localized: "pr.reps.one \(p.exercise) \(p.atWeight) \(unit.label) \(p.previous)")
          : String(localized: "pr.reps.other \(p.exercise) \(p.count) \(p.atWeight) \(unit.label) \(p.previous)")
      case .repsBodyweight:
        return p.count == 1
          ? String(localized: "pr.repsBody.one \(p.exercise) \(p.previous)")
          : String(localized: "pr.repsBody.other \(p.exercise) \(p.count) \(p.previous)")
      }
    }
  }
}
