import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn nhập chỉ số sinh trắc (#527) — `app/log-biometrics.tsx` trên `BiometricLogger`.
///
/// Như RN:
/// - câu "cần 5 lần đo trong 28 ngày mới hiện lên thẻ điểm sẵn sàng";
/// - năm ô (nhịp tim nghỉ, HRV, SpO₂ | VO₂max, nhịp thở), ô sai thì báo dưới ô
///   và khoá nút; đau nhức 1…10 (chạm lại để bỏ), công tắc "hôm nay bị ốm";
/// - số Apple Health đo hôm nay: ghi chú, điền sẵn một lần, hỏi lại khi đổi;
/// - có mạng: lưu rồi đóng; mất mạng: xếp hàng, "đã lưu — sẽ đồng bộ", đóng.
///
/// Mở từ "+" / nút trống của `BiometricsView` (RN `biometrics.tsx:135,152`),
/// thẻ việc trên Hôm nay và deep link `ascnd://log-biometrics`.
struct LogBiometricsView: View {
  let makeLogger: () -> BiometricLogger?
  var onDone: () -> Void = {}

  @Environment(AppServices.self) private var services
  @Environment(\.dismiss) private var dismiss
  @State private var logger: BiometricLogger?
  @State private var texts: [BiometricLog.Field: String] = [:]
  @State private var soreness: Int?
  @State private var ill = false
  @State private var message: String?
  @State private var confirming = 0
  @State private var prefilled = false
  /// Số lúc mở form (đã điền sẵn), để biết người dùng có sửa gì chưa.
  @State private var opened = Entry()

  private struct Entry: Equatable {
    var texts: [BiometricLog.Field: String] = [:]
    var soreness: Int?
    var ill = false
  }

  private var dirty: Bool {
    logger?.done != true
      && Entry(texts: texts.filter { !$0.value.isEmpty }, soreness: soreness, ill: ill) != opened
  }

  private var canSave: Bool {
    guard let logger, !logger.submitting, !logger.done else { return false }
    return logger.canSave(texts, soreness: soreness, ill: ill)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          note("bioLog.baselineNote")
          if logger?.healthRow != nil { note("sleepLog.healthNote") }
          field(.hr, "bioLog.hr", placeholder: "60", unit: String(localized: "unit.bpm"))
          field(.hrv, "bioLog.hrv", placeholder: "62", unit: "ms")
          AdaptiveRow(alignment: .top, spacing: DS.Spacing.sm, stackedSpacing: DS.Spacing.md) {
            field(.spo2, "bioLog.spo2", placeholder: "97", unit: "%")
            field(.vo2, "bioLog.vo2", placeholder: "44", unit: "mL/kg/min")
          }
          field(.resp, "bioLog.resp", placeholder: "14", unit: "rpm")
          sorenessScale
          Toggle(String(localized: "bioLog.ill"), isOn: $ill)
            .tint(DS.Color.readinessGreen.swiftUI)
            .frame(minHeight: 44)
          if let message {
            Text(verbatim: message)
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.destructive.swiftUI)
          }
          DSButton(String(localized: "common.save")) { requestSave() }
            .disabled(!canSave)
        }
        .padding(DS.Spacing.lg)
      }
      .scrollDismissesKeyboard(.interactively)
      .ascndPage()
      .navigationTitle(Text("bioLog.title"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: dirty) { dismiss() } }
        }
      }
      .alert(
        String(localized: "sleepLog.override.title"),
        isPresented: Binding(get: { confirming > 0 }, set: { if !$0 { confirming = 0 } })
      ) {
        Button(String(localized: "common.cancel"), role: .cancel) {}
        Button(String(localized: "sleepLog.override.confirm")) { Task { await save() } }
      } message: {
        Text(String(localized: "sleepLog.override.message \(confirming)"))
      }
    }
    .keepsUnsaved(dirty)
    .loadTask {
      guard logger == nil else { return }
      let l = makeLogger()
      logger = l
      await l?.load()
      // Điền MỘT lần, chỉ vào ô chưa gõ.
      guard !prefilled, let l else { return }
      prefilled = true
      let untouched = !dirty
      // Lưu là thay hàng ghi tay của hôm nay: mở ra với đúng những gì đã ghi, muốn bỏ thì xoá ô.
      for (f, v) in BiometricLog.prefillManual(l.manualRow) where (texts[f] ?? "").isEmpty { texts[f] = v }
      for (f, v) in BiometricLog.prefill(l.healthRow) where (texts[f] ?? "").isEmpty { texts[f] = v }
      if soreness == nil { soreness = l.checkIn?.soreness.map { Int($0) } }
      if !ill { ill = l.checkIn?.ill == true }
      // Gõ trước khi số cũ về thì vẫn tính là đã sửa.
      if untouched { opened = Entry(texts: texts.filter { !$0.value.isEmpty }, soreness: soreness, ill: ill) }
    }
    .onDisappear { logger?.close() }
  }

  private func note(_ key: String.LocalizationValue) -> some View {
    Text(String(localized: key))
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }

  /// Câu lỗi của ô — `outOfRangeMessage` với cận của nó.
  private func error(_ f: BiometricLog.Field) -> String? {
    guard BiometricLog.bad(f, texts[f] ?? "") else { return nil }
    let unit = f == .resp ? String(localized: "bioLog.breathUnit") : f == .vo2 ? "mL/kg/min" : f == .spo2 ? "%" : f == .hr ? String(localized: "unit.bpm") : "ms"
    return String(localized: "weight.outOfRange \(BiometricsView.number(Units.text(f.bounds.lowerBound))) \(BiometricsView.number(Units.text(f.bounds.upperBound))) \(unit)")
  }

  private func field(_ f: BiometricLog.Field, _ key: String.LocalizationValue, placeholder: String, unit: String) -> some View {
    let err = error(f)
    return VStack(alignment: .leading, spacing: 6) {
      Text(String(localized: key))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        .accessibilityHidden(true)
      HStack {
        TextField(placeholder, text: Binding(get: { texts[f] ?? "" }, set: { texts[f] = NumberInput.decimal($0) }))
          .keyboardType(.decimalPad)
          .accessibilityLabel(Text(String(localized: key)))
          .accessibilityValue(Text(verbatim: err ?? ""))
        Text(verbatim: unit)
          .font(DS.TextStyle.caption)
          .lineLimit(1)
          .fixedSize()
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DS.Spacing.md)
      .frame(minHeight: 48)
      .background(DS.Color.background.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.md))
      .overlay(
        RoundedRectangle(cornerRadius: DS.Radius.md)
          .stroke(err == nil ? DS.Color.border.swiftUI : DS.Color.destructive.swiftUI, lineWidth: 1)
      )
      if let err {
        Text(verbatim: err)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.destructive.swiftUI)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var sorenessScale: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(String(localized: "bioLog.soreness"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      HStack(spacing: 4) {
        ForEach(1...10, id: \.self) { n in
          let on = soreness == n
          Button {
            soreness = on ? nil : n
          } label: {
            Text(verbatim: "\(n)")
              .font(DS.TextStyle.footnote.weight(on ? .bold : .regular))
              .foregroundStyle(on ? DS.Color.primaryForeground.swiftUI : DS.Color.foreground.swiftUI)
              .frame(maxWidth: .infinity, minHeight: 44)
              .background(
                on ? DS.Color.primary.swiftUI : DS.Color.secondary.swiftUI.opacity(0.6),
                in: RoundedRectangle(cornerRadius: DS.Radius.sm))
              // Viền như ô chọn của màn ghi giấc ngủ: không viền thì mười số trông như chữ, không ra nút (22/12).
              .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.sm)
                  .strokeBorder(on ? Color.clear : DS.Color.controlOutline.swiftUI.opacity(0.5), lineWidth: 1))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(verbatim: "\(String(localized: "bioLog.soreness")), \(n)"))
          .accessibilityAddTraits(on ? .isSelected : [])
        }
      }
      // Một lần rung cho cả hàng: gắn ở từng ô thì mười ô cùng rung khi đổi số.
      .dsHaptic(.selection, trigger: soreness)
      Text(String(localized: "bioLog.sorenessHint"))
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }

  private func requestSave() {
    guard let logger else { return }
    let n = BiometricLog.healthChanges(logger.healthRow, texts: texts)
    if n > 0 {
      confirming = n
      return
    }
    Task { await save() }
  }

  private func save() async {
    guard let logger else { return }
    message = nil
    switch await logger.submit(texts: texts, soreness: soreness, ill: ill, online: services.sync.online) {
    case .saved:
      AccessibilityNotification.Announcement(String(localized: "bioLog.saved")).post()
      onDone()
      dismiss()
    case .queued:
      AccessibilityNotification.Announcement(String(localized: "weight.queued")).post()
      onDone()
      dismiss()
    case .invalid, .unavailable:
      break
    case .failed:
      message = String(localized: "async.error.generic")
      AccessibilityNotification.Announcement(String(localized: "async.error.generic")).post()
    }
  }
}
