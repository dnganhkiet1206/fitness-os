import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

// Ghi chú theo set, nhắc ghi chú lần trước, drop set, nhãn FST-7 / superset (Kiệt 16/12).

/// Popup ghi chú của một set: ô chữ, kèm ghi chú lần trước của cùng set nếu có.
struct SetNoteSheet: View {
  let title: String
  /// Ghi chú lần trước của bài (theo set), để đối chiếu.
  let previous: [SetNote]
  let initial: String
  /// Lưu; trả `false` khi không lưu được (set đã nằm trong buổi đã chốt).
  let save: (String) async -> Bool

  @State private var text: String
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  init(title: String, previous: [SetNote], initial: String, save: @escaping (String) async -> Bool) {
    self.title = title
    self.previous = previous
    self.initial = initial
    self.save = save
    _text = State(initialValue: initial)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          ZStack(alignment: .topLeading) {
            if text.isEmpty {
              Text(String(localized: "ws.note.placeholder"))
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .padding(.horizontal, 5)
                .padding(.vertical, 8)
                .accessibilityHidden(true)
            }
            TextEditor(text: $text)
              .font(DS.TextStyle.body)
              .scrollContentBackground(.hidden)
              .frame(minHeight: 120)
              .focused($focused)
              .accessibilityLabel(Text("ws.note.title"))
              .onChange(of: text) { _, new in
                if new.count > SetTechniques.maxNoteLength { text = String(new.prefix(SetTechniques.maxNoteLength)) }
              }
          }
          .padding(DS.Spacing.sm)
          .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          Text(verbatim: "\(text.count)/\(SetTechniques.maxNoteLength)")
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity, alignment: .trailing)
          if !previous.isEmpty {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
              Text(String(localized: "ws.note.lastTime"))
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .accessibilityAddTraits(.isHeader)
              ForEach(previous, id: \.self) { note in
                NoteLine(note: note)
              }
            }
          }
        }
        .padding(DS.Spacing.md)
      }
      .navigationTitle(Text(verbatim: title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: text != initial) { dismiss() } }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(String(localized: "common.save")) {
            Task {
              if await save(text) { dismiss() }
            }
          }
          .disabled(text == initial)
        }
      }
      .onAppear { focused = true }
    }
    .keepsUnsaved(text != initial)
    .presentationDetents([.medium, .large])
    .fullSheet()
    .presentationBackground(DS.Color.background.swiftUI)
  }
}

/// Một dòng ghi chú: "Set 2 · Trái 8, phải 9".
struct NoteLine: View {
  let note: SetNote

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
      Text(String(localized: "ws.note.setN \(note.setNumber)"))
        .font(DS.TextStyle.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(WorkoutsHomeView.accent)
        .fixedSize()
      Text(verbatim: note.text)
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

/// Nhắc ghi chú lần trước ở set đầu của bài: trượt xuống từ trên, tự ẩn sau
/// `seconds` giây (thanh thời gian chạy ngược), chạm × để ẩn sớm, "Mở ghi chú"
/// để xem / sửa.
struct NoteReminderBanner: View {
  static let seconds = 30

  let exercise: String
  let notes: [SetNote]
  let onOpen: () -> Void
  let onClose: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var progress: CGFloat = 1

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      HStack(alignment: .top, spacing: DS.Spacing.sm) {
        Image(systemName: "note.text")
          .font(.title3)
          .foregroundStyle(WorkoutsHomeView.accent)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
          Text(String(localized: "ws.note.reminder \(exercise)"))
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
          ForEach(notes.prefix(3), id: \.self) { note in
            NoteLine(note: note)
          }
        }
        Spacer(minLength: 0)
        Button(action: onClose) {
          Image(systemName: "xmark")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("common.close"))
      }
      HStack {
        Button(action: onOpen) {
          Label(String(localized: "ws.note.open"), systemImage: "square.and.pencil")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(WorkoutsHomeView.accent)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Spacer(minLength: 0)
      }
      // Thời gian còn lại của lời nhắc.
      GeometryReader { geo in
        Capsule()
          .fill(WorkoutsHomeView.accent.opacity(0.5))
          .frame(width: geo.size.width * progress, height: 3)
      }
      .frame(height: 3)
      .accessibilityHidden(true)
    }
    .padding(DS.Spacing.md)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .strokeBorder(WorkoutsHomeView.accent.opacity(0.35), lineWidth: 1))
    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
    .onAppear {
      // Giảm chuyển động: thanh đứng yên, lời nhắc vẫn tự ẩn đúng giờ.
      withAnimation(DSMotion.animation(.linear(duration: Double(Self.seconds)), reduceMotion: reduceMotion)) {
        progress = reduceMotion ? 1 : 0
      }
    }
    .accessibilityElement(children: .contain)
  }
}

/// Các lần hạ tạ của set đang tập: tạ, reps, nút bỏ; "+ Drop" thêm lần kế.
struct DropSetRows: View {
  let drops: [DropEntry]
  let unitLabel: String
  let editable: Bool
  let onChange: (Int, String?, String?) -> Void
  let onRemove: (Int) -> Void

  @ScaledMetric(relativeTo: .body) private var fieldWidth: CGFloat = 56
  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      ForEach(Array(drops.enumerated()), id: \.offset) { i, d in
        // Cỡ chữ lớn: nhãn và nút bỏ lên hàng trên, hai ô số xuống hàng dưới.
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Spacing.sm) {
            label(i)
            fields(i, d)
            Spacer(minLength: 0)
            removeButton(i)
          }
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Spacing.sm) {
              label(i)
              Spacer(minLength: 0)
              removeButton(i)
            }
            HStack(spacing: DS.Spacing.sm) { fields(i, d) }
          }
        }
      }
    }
  }

  private func label(_ i: Int) -> some View {
    HStack(spacing: DS.Spacing.sm) {
      Image(systemName: "arrow.turn.down.right")
        .font(.caption.weight(.semibold))
        .accessibilityHidden(true)
      Text(String(localized: "ws.drop.n \(i + 1)"))
        .font(DS.TextStyle.caption.weight(.semibold))
        .fixedSize()
    }
    .foregroundStyle(WorkoutsHomeView.accent)
  }

  @ViewBuilder private func fields(_ i: Int, _ d: DropEntry) -> some View {
    field(
      NumberInput.display(d.weightText, decimalSeparator: Locale.app.decimalSeparator ?? "."), suffix: unitLabel, keyboard: .decimalPad,
      label: String(localized: "ws.drop.weight \(i + 1)")
    ) { onChange(i, $0, nil) }
    Text(verbatim: "×")
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .accessibilityHidden(true)
    field(
      d.repsText, suffix: String(localized: "ws.reps.unit"), keyboard: .numbersAndPunctuation,
      label: String(localized: "ws.drop.reps \(i + 1)")
    ) { onChange(i, nil, $0) }
  }

  @ViewBuilder private func removeButton(_ i: Int) -> some View {
    if editable {
      Button {
        onRemove(i)
      } label: {
        Image(systemName: "minus.circle.fill")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(minWidth: 44, minHeight: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "ws.drop.remove \(i + 1)")))
    }
  }

  private func field(
    _ value: String, suffix: String, keyboard: UIKeyboardType, label: String, set: @escaping (String) -> Void
  ) -> some View {
    HStack(spacing: 2) {
      TextField("0", text: Binding(get: { value }, set: set))
        .keyboardType(keyboard)
        .multilineTextAlignment(.trailing)
        .font(DS.TextStyle.body.monospacedDigit().weight(.semibold))
        .frame(width: fieldWidth)
        .disabled(!editable)
        .accessibilityLabel(Text(verbatim: label))
      Text(verbatim: suffix)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .padding(.horizontal, DS.Spacing.sm)
    .frame(minHeight: 40)
    .background(DS.Color.secondary.swiftUI, in: Capsule())
  }
}

/// Nhãn nhỏ cạnh số set: "FST-7", "Superset".
struct TechniqueBadge: View {
  let text: String
  var tint: Color = WorkoutsHomeView.accent

  var body: some View {
    Text(verbatim: text)
      .font(DS.TextStyle.caption.weight(.semibold))
      .foregroundStyle(tint)
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(tint.opacity(0.14), in: Capsule())
  }
}
