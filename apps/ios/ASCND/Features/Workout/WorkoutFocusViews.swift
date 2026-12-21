import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

// Các mảnh của màn tập "từng set một" (#527, thiết kế lại 14/10 — chủ dự án
// duyệt mock v2). Thuần trình bày: nhận số + callback; ghi vẫn đi qua
// `WorkoutSessionController` trong `WorkoutView`. Logic thuần ở
// `WorkoutFocus` (ASCNDCore).

@MainActor private var accent: Color { WorkoutsHomeView.accent }

// MARK: - Đầu màn: ngày + thanh tiến độ theo bài

struct SessionProgressHeader: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let eyebrow: String
  let exercises: [WorkoutFocus.Exercise]
  /// Bài của set kế tiếp — đoạn ấy được tô đậm viền.
  let current: String?
  /// Đồng hồ buổi (12/11): lúc tích set đầu tiên; `nil` = chưa bắt đầu hay đã chốt, không hiện.
  var startedAt: EpochMillis? = nil

  private var done: Int { exercises.reduce(0) { $0 + $1.done } }
  private var total: Int { exercises.reduce(0) { $0 + $1.total } }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .firstTextBaseline) {
        Text(verbatim: eyebrow)
          .font(DS.TextStyle.caption.weight(.semibold))
          .textCase(.uppercase)
          .tracking(0.6)
          .foregroundStyle(accent)
        Spacer(minLength: DS.Spacing.sm)
        if let startedAt { WorkoutClock(startedAt: startedAt) }
        Text(String(localized: "ws.sets.progress \(done) \(total)"))
          .font(DS.TextStyle.mono(.caption))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .contentTransition(.numericText())
      }
      // Một đoạn cho mỗi bài, dài theo số set — đọc ra "còn bao nhiêu" như
      // thanh của RN, mà vẫn biết đang ở bài nào.
      GeometryReader { geo in
        let gap: CGFloat = 4
        let width = max(0, geo.size.width - gap * CGFloat(max(0, exercises.count - 1)))
        HStack(spacing: gap) {
          ForEach(exercises) { ex in
            let w = total > 0 ? width * CGFloat(ex.total) / CGFloat(total) : 0
            ZStack(alignment: .leading) {
              Capsule().fill(DS.Color.foreground.swiftUI.opacity(0.08))
              Capsule()
                .fill(accent.opacity(ex.isComplete || ex.key != current ? 1 : 0.85))
                .frame(width: ex.total > 0 ? w * CGFloat(ex.done) / CGFloat(ex.total) : 0)
            }
            .frame(width: w)
          }
        }
      }
      .frame(height: 6)
      .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: done)
      .accessibilityHidden(true)
    }
    .accessibilityElement(children: .combine)
  }
}

/// Thời gian đã tập ("12:05", quá một giờ "1:02:05"), chạy mỗi giây từ set đầu tiên.
struct WorkoutClock: View {
  let startedAt: EpochMillis

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let seconds = max(0, Int(context.date.timeIntervalSince1970 - Double(startedAt.millis) / 1000))
      Label {
        Text(verbatim: Self.format(seconds))
      } icon: {
        Image(systemName: "stopwatch")
      }
      .font(DS.TextStyle.mono(.caption).weight(.semibold))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(Text(String(localized: "ws.clock.a11y \(Self.spoken(seconds))")))
    }
  }

  static func format(_ seconds: Int) -> String {
    let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
  }

  /// "12 phút 5 giây" cho VoiceOver.
  static func spoken(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(.app))
  }
}

// MARK: - Ô số lớn với − / +

struct FocusStepper: View {
  @Binding var text: String
  /// "kg" / "lb" / "reps".
  let unitLabel: String
  /// Tên đọc cho VoiceOver ("Tạ (kg)", "Reps").
  let name: String
  let editable: Bool
  var keyboard: UIKeyboardType = .decimalPad
  var placeholder = "0"
  let focus: FocusState<WorkoutView.FieldFocus?>.Binding
  let field: WorkoutView.FieldFocus
  /// Bản nhỏ cho ô nhập trong dạng bảng (hai ô cạnh nhau).
  var compact = false
  let step: (String, Int) -> String

  var body: some View {
    HStack(spacing: compact ? 0 : DS.Spacing.sm) {
      roundButton("minus", String(localized: "ws.step.dec \(name)")) { text = step(text, -1) }
      VStack(spacing: 0) {
        TextField(placeholder, text: $text)
          .keyboardType(keyboard)
          .multilineTextAlignment(.center)
          .font(.system(size: compact ? 22 : 34, weight: .semibold, design: .rounded))
          .minimumScaleFactor(0.6)
          .lineLimit(1)
          .focused(focus, equals: field)
          .disabled(!editable)
          .accessibilityLabel(Text(verbatim: name))
        Text(verbatim: unitLabel)
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity)
      roundButton("plus", String(localized: "ws.step.inc \(name)")) { text = step(text, 1) }
    }
    .padding(compact ? 4 : DS.Spacing.sm)
    .background((compact ? DS.Color.card.swiftUI : DS.Color.foreground.swiftUI.opacity(0.04)), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
    .dsHaptic(.selection, trigger: text)
  }

  private func roundButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font((compact ? Font.footnote : Font.title3).weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(minWidth: compact ? 44 : 48, minHeight: compact ? 44 : 48)
        // Vòng nhỏ vẽ BÊN TRONG vùng chạm ≥ 44pt.
        .background(
          Circle().fill(compact ? DS.Color.foreground.swiftUI.opacity(0.05) : DS.Color.card.swiftUI)
            .padding(compact ? 6 : 0))
        .overlay(Circle().strokeBorder(DS.Color.foreground.swiftUI.opacity(compact ? 0 : 0.08)))
    }
    .buttonStyle(TodayPressStyle())
    .buttonRepeatBehavior(.enabled)
    .disabled(!editable)
    .opacity(editable ? 1 : 0.4)
    .accessibilityLabel(Text(verbatim: label))
  }
}

// MARK: - Nghỉ giữa set

struct FocusRestCard: View {
  let timer: RestTimer
  /// "Curl · Set 3/3 · 15 kg × 10" — `nil` khi đã hết set.
  let next: String?
  /// Set vừa xong là kỷ lục (`nil` = không).
  var record: String?
  var onAdjust: (Int) -> Void
  var onSkip: () -> Void
  var onSetPaused: (Bool) -> Void

  @Environment(AppServices.self) private var services: AppServices?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// Số lần chạm ±15 / Bỏ qua — trigger rung `.button`. Tạm dừng rung riêng
  /// qua `.toggle` theo `paused`, không đếm vào đây (kẻo rung đôi một chạm).
  @State private var tapTick = 0

  /// Màu Tập, cùng màu với thanh tiến độ và nút "Xong set" của màn này.
  private var tint: Color { DS.Color.metricRose.swiftUI }

  /// Koa nghỉ cùng người dùng, cùng dáng với Live Activity. "Koa ló lên" tắt thì vòng chỉ còn số giây.
  @ViewBuilder private var koa: some View {
    if let services, services.preferences.mascotCompanion {
      let state: RestKoa = timer.isPaused ? .waiting : record == nil ? .resting : .record
      MascotFigureView(
        mascotId: services.preferences.mascotSelected, emotion: state.emotion, equipped: services.koaEquipped,
        size: 88, animated: !reduceMotion
      )
      .frame(width: 96, height: 98, alignment: .bottom)
      .accessibilityHidden(true)
    }
  }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.25)) { context in
      let now = EpochMillis(context.date)
      let left = timer.remaining(at: now)
      let paused = timer.isPaused
      let warning = RestTimer.warns(left: left, paused: paused)
      VStack(spacing: DS.Spacing.md) {
        if let record {
          Text(verbatim: record)
            .font(DS.TextStyle.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(DS.Color.readinessYellow.swiftUI)
        }
        // Koa nằm trong vòng: một khối duy nhất, số giây là thứ đọc đầu tiên sau Koa.
        ZStack {
          Circle().stroke(DS.Color.foreground.swiftUI.opacity(0.08), lineWidth: 8)
          Circle()
            .trim(from: 0, to: timer.ringFraction(at: now))
            .stroke(
              warning ? DS.Color.readinessYellow.swiftUI : tint,
              style: StrokeStyle(lineWidth: 8, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
          VStack(spacing: 2) {
            koa
            Text(verbatim: RestTimer.label(seconds: left))
              .font(.system(size: 42, weight: .semibold, design: .rounded))
              .contentTransition(.numericText(countsDown: true))
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
            Text(paused ? String(localized: "workout.rest.title.paused") : String(localized: "workout.rest.title"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
              .lineLimit(1)
          }
          .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .frame(width: 236, height: 236)
        .accessibilityElement()
        .accessibilityLabel(Text(String(format: String(localized: "workout.rest.left"), left)))

        HStack(spacing: DS.Spacing.sm) {
          chip(Text(verbatim: "−15s"), String(format: String(localized: "workout.rest.adjust"), "-15")) { tapTick += 1; onAdjust(-15) }
          chip(Image(systemName: paused ? "play.fill" : "pause.fill"),
               String(localized: paused ? "workout.rest.resume" : "workout.rest.pause")) { onSetPaused(!paused) }
          chip(Text(verbatim: "+15s"), String(format: String(localized: "workout.rest.adjust"), "+15")) { tapTick += 1; onAdjust(15) }
        }

        if let next {
          VStack(spacing: 2) {
            Text(String(localized: "ws.rest.next"))
              .font(DS.TextStyle.caption)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            Text(verbatim: next)
              .font(DS.TextStyle.headline.monospacedDigit())
              .multilineTextAlignment(.center)
          }
          .accessibilityElement(children: .combine)
        }

        Button { tapTick += 1; onSkip() } label: {
          Text(String(localized: "ws.rest.skip"))
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 50)
            .overlay(Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.15)))
            .contentShape(Capsule())
        }
        .buttonStyle(TodayPressStyle())
        .accessibilityIdentifier("workout.rest.skip")
      }
      .padding(DS.Spacing.card)
      .frame(maxWidth: .infinity)
      .todayCard()
      .dsHaptic(.button, trigger: tapTick)
      .dsHaptic(.toggle, trigger: paused)
    }
  }

  private func chip<Label: View>(_ label: Label, _ a11y: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      label
        .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .padding(.horizontal, DS.Spacing.md)
        .frame(minWidth: 64, minHeight: 44)
        .background(DS.Color.foreground.swiftUI.opacity(0.08), in: Capsule())
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(verbatim: a11y))
  }
}

// MARK: - Các bài trong buổi

struct ExerciseQueue: View {
  let exercises: [WorkoutFocus.Exercise]
  let current: String?
  let onPick: (String) -> Void
  /// Sửa set đã tập (Kiệt 15/12): bài xong chạm để sửa; bài đang tập thì
  /// giữ lâu. `nil` = chỉ đọc như trước.
  var onEdit: ((String) -> Void)?
  /// Xoá bài khỏi buổi (Kiệt 16/12): giữ lâu → "Xoá khỏi buổi". `nil` hay
  /// `canRemove` trả false (bài có set đã lưu) = không có mục ấy.
  var canRemove: (String) -> Bool = { _ in false }
  var onRemove: ((WorkoutFocus.Exercise) -> Void)?
  /// Thay bài giữa buổi (WRK-03): giữ lâu → "Thay bài". Bài xong hết
  /// (`canSwap` false) thì không có mục ấy.
  var canSwap: (String) -> Bool = { _ in false }
  var onSwap: ((WorkoutFocus.Exercise) -> Void)?

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text(String(localized: "ws.queue"))
        .font(DS.TextStyle.footnote.weight(.semibold))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(Array(exercises.enumerated()), id: \.element.id) { i, ex in
          if i > 0 { Divider().padding(.leading, 48).opacity(0.5) }
          row(i, ex)
        }
      }
      .todayCard()
    }
  }

  private func row(_ i: Int, _ ex: WorkoutFocus.Exercise) -> some View {
    let isCurrent = ex.key == current
    let edits = ex.isComplete && onEdit != nil
    return Button {
      if edits { onEdit?(ex.key) } else { onPick(ex.key) }
    } label: {
      HStack(spacing: 12) {
        ZStack {
          Circle().fill(ex.isComplete ? accent : accent.opacity(isCurrent ? 0.16 : 0.08))
          if ex.isComplete {
            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
          } else {
            Text(verbatim: "\(i + 1)")
              .font(DS.TextStyle.mono(.caption).weight(.semibold))
              .foregroundStyle(accent)
          }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
        Text(verbatim: ex.name)
          .font(DS.TextStyle.body.weight(isCurrent ? .semibold : .regular))
          .foregroundStyle(ex.isComplete ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
          .lineLimit(1)
        Spacer(minLength: DS.Spacing.sm)
        Text(verbatim: "\(ex.done)/\(ex.total)")
          .font(DS.TextStyle.mono(.footnote))
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if isCurrent {
          Image(systemName: "arrowtriangle.left.fill")
            .font(.caption2)
            .foregroundStyle(accent)
            .accessibilityHidden(true)
        } else if edits {
          Image(systemName: "pencil")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(ex.isComplete && onEdit == nil)
    .contextMenu {
      if let onSwap, canSwap(ex.key) {
        Button {
          onSwap(ex)
        } label: {
          Label(String(localized: "ws.swap.menu"), systemImage: "arrow.left.arrow.right")
        }
      }
      if let onEdit, ex.done > 0 {
        Button {
          onEdit(ex.key)
        } label: {
          Label(String(localized: "ws.edit.menu"), systemImage: "pencil")
        }
      }
      if let onRemove, canRemove(ex.key) {
        Button(role: .destructive) {
          onRemove(ex)
        } label: {
          Label(String(localized: "ws.removeFromSession"), systemImage: "trash")
        }
      }
    }
    .accessibilityHint(edits ? Text(String(localized: "ws.edit.hint")) : Text(verbatim: ""))
    .accessibilityAddTraits(isCurrent ? .isSelected : [])
    .accessibilityValue(Text(verbatim: "\(ex.done)/\(ex.total)"))
  }
}

// MARK: - Ngày chưa tới: xem trước

struct WorkoutPreviewView: View {
  let eyebrow: String
  let name: String
  let meta: String
  let lines: [WorkoutFocus.Preview]
  /// "Thứ Năm".
  let opensOn: String
  var onChange: (() -> Void)?

  @Environment(\.weightUnit) private var unit
  @Environment(\.locale) private var locale

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: eyebrow)
          .font(DS.TextStyle.caption.weight(.semibold))
          .textCase(.uppercase)
          .tracking(0.6)
          .foregroundStyle(accent)
        Text(verbatim: name)
          .font(DS.TextStyle.largeTitle.weight(.bold))
          .accessibilityAddTraits(.isHeader)
        Text(verbatim: meta)
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .padding(.horizontal, 4)

      VStack(spacing: 0) {
        ForEach(Array(lines.enumerated()), id: \.element.id) { i, line in
          if i > 0 { Divider().padding(.leading, 56).opacity(0.5) }
          row(i, line)
        }
      }
      .todayCard()

      HStack(spacing: DS.Spacing.sm) {
        Image(systemName: "calendar.badge.clock")
          .accessibilityHidden(true)
        Text(String(localized: "ws.preview.opens \(opensOn)"))
          .font(DS.TextStyle.footnote.weight(.medium))
        Spacer(minLength: 0)
      }
      .foregroundStyle(DS.Color.metricPurple.swiftUI)
      .padding(DS.Spacing.md)
      .background(DS.Color.metricPurple.swiftUI.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))

      if let onChange {
        Button(action: onChange) {
          Label(String(localized: "ws.preview.change"), systemImage: "arrow.left.arrow.right")
            .font(DS.TextStyle.headline)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 50)
            .overlay(Capsule().strokeBorder(DS.Color.foreground.swiftUI.opacity(0.15)))
            .contentShape(Capsule())
        }
        .buttonStyle(TodayPressStyle())
      }
    }
  }

  private func row(_ i: Int, _ line: WorkoutFocus.Preview) -> some View {
    var parts = ["\(line.sets) × \(line.reps)"]
    if let kg = line.weightKg { parts.append(unit.localizedLoad(kg, locale: locale) ?? unit.load(kg)) }
    parts.append(String(localized: "ws.preview.rest \(line.restSeconds)"))
    return HStack(spacing: 12) {
      Text(verbatim: "\(i + 1)")
        .font(DS.TextStyle.mono(.footnote).weight(.semibold))
        .foregroundStyle(accent)
        .frame(width: 30, height: 30)
        .background(accent.opacity(0.12), in: Circle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: line.name)
          .font(DS.TextStyle.body.weight(.semibold))
          .lineLimit(2)
        Text(verbatim: parts.joined(separator: " · "))
          .font(DS.TextStyle.footnote.monospacedDigit())
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.vertical, 12)
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Dải nghỉ gọn (dạng bảng)

/// Nghỉ trong dạng bảng: một dải xanh — vòng nhỏ, thời gian, −15 / tạm dừng /
/// +15, Bỏ qua. Thẻ nghỉ lớn chỉ hợp với màn từng set.
struct RestStrip: View {
  let timer: RestTimer
  var onAdjust: (Int) -> Void
  var onSkip: () -> Void
  var onSetPaused: (Bool) -> Void

  /// Số lần chạm ±15 / Bỏ qua — trigger rung `.button`. Tạm dừng rung riêng
  /// qua `.toggle` theo `paused`, không đếm vào đây (kẻo rung đôi một chạm).
  @State private var tapTick = 0

  private var tint: Color { DS.Color.metricBlue.swiftUI }

  var body: some View {
    TimelineView(.periodic(from: .now, by: 0.25)) { context in
      let now = EpochMillis(context.date)
      let left = timer.remaining(at: now)
      let paused = timer.isPaused
      let warning = RestTimer.warns(left: left, paused: paused)
      HStack(spacing: DS.Spacing.sm) {
        ZStack {
          Circle().stroke(tint.opacity(0.18), lineWidth: 4)
          Circle()
            .trim(from: 0, to: timer.ringFraction(at: now))
            .stroke(warning ? DS.Color.destructive.swiftUI : tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: 30, height: 30)
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 0) {
          Text(paused ? String(localized: "workout.rest.title.paused") : String(localized: "workout.rest.title"))
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(tint)
          Text(verbatim: RestTimer.label(seconds: left))
            .font(DS.TextStyle.mono(.title3).weight(.semibold))
            .contentTransition(.numericText(countsDown: true))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(String(format: String(localized: "workout.rest.left"), left)))
        Spacer(minLength: 0)
        button(Text(verbatim: "−15"), String(format: String(localized: "workout.rest.adjust"), "-15")) { tapTick += 1; onAdjust(-15) }
        button(Image(systemName: paused ? "play.fill" : "pause.fill"),
               String(localized: paused ? "workout.rest.resume" : "workout.rest.pause")) { onSetPaused(!paused) }
        button(Text(verbatim: "+15"), String(format: String(localized: "workout.rest.adjust"), "+15")) { tapTick += 1; onAdjust(15) }
        Button(String(localized: "workout.rest.skip")) { tapTick += 1; onSkip() }
          .accessibilityIdentifier("workout.rest.skip")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(tint)
          .frame(minWidth: 44, minHeight: 44)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.vertical, DS.Spacing.xs)
      .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
      .dsHaptic(.button, trigger: tapTick)
      .dsHaptic(.toggle, trigger: paused)
    }
  }

  private func button<L: View>(_ label: L, _ a11y: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      label
        .font(DS.TextStyle.footnote.weight(.semibold).monospacedDigit())
        .foregroundStyle(tint)
        .frame(minWidth: 44, minHeight: 44)
    }
    .buttonStyle(TodayPressStyle())
    .accessibilityLabel(Text(verbatim: a11y))
  }
}

// MARK: - Ảnh của bài (lối vào hướng dẫn)

/// Ảnh vuông bo góc của một bài: ảnh / poster hướng dẫn, dấu ▶ khi có video.
/// Chưa có ảnh: chữ cái đầu trên nền màu Tập luyện. Trang trí — nút bọc nó
/// (cùng tên bài) mới là vùng chạm.
struct ExerciseThumb: View {
  let name: String
  let thumbnail: ExerciseGuideBook.Thumbnail?
  /// Có hướng dẫn để mở (bài thêm tay thì không).
  let linked: Bool
  var size: CGFloat = 52
  /// Poster của bản minh hoạ 3D trong app (chỉ Debug): thay ảnh / chữ cái và
  /// mang nhãn "3D" + ▶ để người dùng nhận ra bài có hướng dẫn 3D (Kiệt 13/11).
  var demoPoster: URL?

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(accent.opacity(0.12))
      if let demoPoster, let image = UIImage(contentsOfFile: demoPoster.path) {
        Image(uiImage: image).resizable().scaledToFill()
      } else if let url = thumbnail?.url {
        AsyncImage(url: url) { phase in
          if case .success(let image) = phase {
            image.resizable().scaledToFill()
          } else {
            initial
          }
        }
      } else {
        initial
      }
    }
    .frame(width: size, height: size)
    .overlay(alignment: .topLeading) {
      if demoPoster != nil {
        Text(verbatim: "3D")
          .font(.system(size: 9, weight: .heavy, design: .rounded))
          .foregroundStyle(.white)
          .padding(.horizontal, 4)
          .padding(.vertical, 1.5)
          .background(.black.opacity(0.55), in: Capsule())
          .padding(4)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(alignment: .bottomTrailing) {
      if linked {
        Image(systemName: thumbnail?.isVideo == true || demoPoster != nil ? "play.fill" : "book.fill")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(.white)
          .padding(5)
          .background(accent, in: Circle())
          .overlay(Circle().strokeBorder(DS.Color.card.swiftUI, lineWidth: 2))
          .offset(x: 4, y: 4)
      }
    }
    .accessibilityHidden(true)
  }

  private var initial: some View {
    Text(verbatim: String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
      .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
      .foregroundStyle(accent)
  }
}
