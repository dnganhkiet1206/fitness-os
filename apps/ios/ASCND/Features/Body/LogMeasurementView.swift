import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn ghi số đo cơ thể (#527) — `app/log-measurement.tsx` trên `MeasurementLogger`.
///
/// Như RN:
/// - ngày (không qua hôm nay) + 12 ô hai cột, đúng thứ tự; nhãn vòng đo đổi
///   "(cm)" → "(in)" theo đơn vị chiều dài của tài khoản;
/// - ô nhận số thập phân (`decText`: dấu phẩy là dấu chấm, một dấu chấm);
///   ô sai thì viền đỏ + câu "cần nằm trong khoảng…" ngay dưới;
/// - nút lưu sáng khi có ô là số và không ô nào sai; có mạng: lưu rồi đóng;
///   mất mạng: xếp hàng, "đã lưu — sẽ đồng bộ", đóng; lỗi: báo, ở lại.
///
/// Mở từ "+" / nút trống của `MeasurementsView` (RN `body-panel.tsx:952,1016`)
/// và từ deep link `ascnd://log-measurement`.
///
/// Từ "Đo AI" của Ảnh tiến trình (09/11): `prefill` điền sẵn ngày của ảnh và % mỡ ước tính,
/// kèm `note` nói rõ đó là ước tính; người dùng vẫn sửa được và tự bấm Lưu.
struct LogMeasurementView: View {
  let makeLogger: () -> MeasurementLogger?
  var prefill: Prefill?
  var onDone: () -> Void = {}

  struct Prefill {
    var date: Date
    var fields: [MeasurementLog.Field: String]
    var note: String
  }

  @Environment(AppServices.self) private var services
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.dismiss) private var dismiss
  @State private var logger: MeasurementLogger?
  @State private var date = Date()
  @State private var fields: [MeasurementLog.Field: String] = [:]
  @State private var message: String?

  private var dirty: Bool {
    logger?.done != true && fields != (prefill?.fields ?? [:]) && fields.values.contains { !$0.isEmpty }
  }

  private var unit: MeasurementLog.LengthUnit { .init(profile: profile?.profile?.unitsHeight) }

  private var canSave: Bool {
    guard let logger, !logger.submitting, !logger.done else { return false }
    return MeasurementLog.canSave(fields, unit: unit)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          FormGroup {
            AdaptiveRow {
              FormLabel(text: String(localized: "measureLog.date"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
              DatePicker(selection: $date, in: ...Date(), displayedComponents: .date) {
                Text(String(localized: "measureLog.date"))
              }
              .labelsHidden()
            }
            .padding(.horizontal, DS.Spacing.md)
            .padding(.vertical, 6)
            .frame(minHeight: 48)
          }
          if let note = prefill?.note {
            Label { Text(verbatim: note) } icon: { Image(systemName: "sparkles") }
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          ForEach(Self.groups, id: \.self) { group in
            FormGroup {
              ForEach(group, id: \.self) { f in
                if f != group.first { FormDivider() }
                field(f)
              }
            }
          }
        }
        .padding(DS.Spacing.md)
      }
      .scrollDismissesKeyboard(.interactively)
      .ascndPage()
      .formBar(error: message) {
        DSButton(String(localized: "common.save")) { Task { await save() } }
          .disabled(!canSave)
      }
      .navigationTitle(Text("measureLog.title"))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { UnsavedInput.close(dirty: dirty) { dismiss() } }
        }
      }
    }
    .keepsUnsaved(dirty)
    .task {
      guard logger == nil else { return }
      logger = makeLogger()
      if let prefill {
        date = min(prefill.date, Date())
        fields = prefill.fields
      }
    }
    .onDisappear { logger?.close() }
  }

  /// `measure.*` của màn xu hướng — cùng nhãn; "(cm)" → "(in)" như RN `lbl`.
  private func label(_ f: MeasurementLog.Field) -> String {
    let key: String.LocalizationValue =
      switch f {
      case .neck: "measure.neck"
      case .shoulders: "measure.shoulders"
      case .chest: "measure.chest"
      case .waist: "measure.waist"
      case .hips: "measure.hips"
      case .bicepLeft: "measure.bicepl"
      case .bicepRight: "measure.bicepr"
      case .thighLeft: "measure.thighl"
      case .thighRight: "measure.thighr"
      case .calfLeft: "measure.calfl"
      case .calfRight: "measure.calfr"
      case .bodyFat: "measure.bodyfat"
      }
    let text = String(localized: key)
    return unit == .inches ? text.replacingOccurrences(of: "(cm)", with: "(in)") : text
  }

  /// Thân, tay, chân, mỡ cơ thể: mỗi vùng một thẻ, đi từ trên xuống như lúc cầm thước đo.
  private static let groups: [[MeasurementLog.Field]] = [
    [.neck, .shoulders, .chest, .waist, .hips], [.bicepLeft, .bicepRight],
    [.thighLeft, .thighRight, .calfLeft, .calfRight], [.bodyFat],
  ]

  @ViewBuilder private func field(_ f: MeasurementLog.Field) -> some View {
    let problem = MeasurementLog.problem(f, fields[f] ?? "", unit: unit)
    let error = problem.map { String(localized: "weight.outOfRange \($0.min) \($0.max) \($0.unit)") }
    // nhãn trong bảng chữ mang luôn đơn vị: "Cổ (cm)"
    let parts = label(f).split(separator: "(")
    FormNumberRow(
      label: parts.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "",
      text: Binding(get: { fields[f] ?? "" }, set: { fields[f] = NumberInput.decimal($0) }),
      unit: parts.count > 1 ? parts[1].replacingOccurrences(of: ")", with: "") : "",
      bad: error != nil, keyboard: .decimalPad, prompt: "—", problem: error)
    if let error { FormProblem(text: error) }
  }

  private func save() async {
    guard let logger else { return }
    message = nil
    let day = LocalDate(EpochMillis(date), in: .current)
    switch await logger.submit(fields: fields, unit: unit, date: day, online: services.sync.online) {
    case .saved:
      AccessibilityNotification.Announcement(String(localized: "measureLog.saved")).post()
      onDone()
      dismiss()
    case .queued:
      AccessibilityNotification.Announcement(String(localized: "weight.queued")).post()
      onDone()
      dismiss()
    case .invalid, .unavailable:
      break
    case .offline:
      show(String(localized: "async.offline"))
    case .failed:
      show(String(localized: "async.error.generic"))
    }
  }

  private func show(_ text: String) {
    message = text
    AccessibilityNotification.Announcement(text).post()
  }
}
