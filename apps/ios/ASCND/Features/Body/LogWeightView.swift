import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Màn ghi cân nặng (#527 Phase 4) — `app/log-weight.tsx` trên `WeightLogger`.
///
/// Như RN:
/// - thước 0,1 theo đơn vị của tài khoản (kg / lb), thang 20–400 kg đổi sang
///   đơn vị ấy (`FitnessCalc.weightBounds`);
/// - hạt giống: cân hôm nay ?? hồ sơ ?? 70;
/// - số to một chữ số lẻ + đơn vị; ngoài dải thì nói và khoá nút;
/// - có mạng: lưu rồi đóng; mất mạng: xếp hàng, nói "đã lưu — sẽ đồng bộ",
///   đóng; lỗi: báo, ở lại màn.
///
/// Khác RN: chưa ghi ngược Apple Health (#527 guardrail).
///
/// 18/12 (Kiệt: "2 mục này nên đồng nhất"): dùng chung `WeightDial` với "Cân nặng mục tiêu" —
/// cái cân nhỏ có kim chạy theo thước, thước có số, nút −/+; viên chữ trên đầu so với lần cân gần
/// nhất (thay câu khẩu hiệu); tiêu đề nhỏ "Cân hôm nay", nút "Lưu".
struct LogWeightView: View {
  /// Mỗi lần mở màn một sổ mới — như mỗi lần RN mở màn một `useMutation` mới
  /// (sau khi xếp hàng, nút chết tới khi màn đóng).
  let makeLogger: () -> WeightLogger?
  var onDone: () -> Void = {}

  @Environment(AppServices.self) private var services
  @Environment(ProfileBook.self) private var profile: ProfileBook?
  @Environment(\.weightUnit) private var unit
  @Environment(\.dismiss) private var dismiss
  @State private var logger: WeightLogger?
  /// Số cân người dùng vừa nói với Koa (16/10) — vạch khởi đầu.
  var presetKg: Double?
  @State private var message: String?

  /// Số đang chọn theo đơn vị hiện (do `WeightDial` cập nhật).
  @State private var value: Double = 0

  /// Lần cân gần nhất làm mốc so: cân hôm nay nếu đã ghi, không thì cân trong hồ sơ (hồ sơ theo
  /// lần cân mới nhất).
  private var referenceKg: Double? { logger?.todayKg ?? profile?.profile?.weightKg }
  private var seedKg: Double { WeightLog.seedKg(today: presetKg ?? logger?.todayKg, profile: profile?.profile?.weightKg) }
  private var kg: Double { unit.toKg(value) }
  private var outOfRange: Bool { value > 0 && !WeightLog.plausible(kg) }

  /// "−0,3 kg so với lần cân gần nhất"; lần cân đầu tiên thì không có viên chữ.
  private var deltaLine: String? {
    guard logger?.correcting == nil, let ref = referenceKg, value > 0 else { return nil }
    let d = unit.convert(kg) - unit.convert(ref)
    if abs(d) < 0.05 { return String(localized: "weight.delta.same") }
    let sign = d > 0 ? "+" : "−"
    return String(localized: "weight.delta.vsLast \(sign + WeightTrendCard.number(abs(d))) \(unit.label)")
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        // Khối nhập nằm giữa màn, hơi thấp — ngón cái với tới thước và −/+.
        Spacer(minLength: DS.Spacing.sm)
        if logger?.loaded == true {
          WeightContextChip(text: deltaLine)
          WeightDial(
            unit: unit, rangeKg: FitnessCalc.weightBounds, seedKg: seedKg,
            label: String(localized: logger?.correcting == nil ? "weight.title" : "wh.body.weight"), value: $value)
        } else {
          ProgressView().frame(maxWidth: .infinity, minHeight: 300)
        }
        Spacer(minLength: DS.Spacing.md)
        if outOfRange {
          let b = WeightLog.boundsText(unit)
          Text(String(localized: "weight.outOfRange \(b.min) \(b.max) \(unit.label)"))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
        }
        if let message {
          Text(verbatim: message)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .padding(.bottom, DS.Spacing.sm)
        }
        DSButton(String(localized: "common.save")) { Task { await save() } }
          .disabled(logger?.loaded != true || logger?.pending == true || outOfRange)
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.bottom, DS.Spacing.md)
      .ascndPage()
      .navigationTitle(Text(verbatim: logger?.correcting.map { $0.dayMonth(weekday: true) } ?? String(localized: "weight.title")))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.cancel")) { dismiss() }
        }
      }
    }
    .loadTask {
      guard logger == nil else { return }
      let l = makeLogger()
      logger = l
      await l?.load()
    }
    .onDisappear { logger?.close() }
  }

  private func save() async {
    guard let logger else { return }
    message = nil
    switch await logger.submit(kg: kg, online: services.sync.online) {
    case .saved:
      // Hồ sơ đã theo lần cân này (`invalidateQueries(['profile'])`).
      await profile?.refresh()
      onDone()
      dismiss()
    case .queued:
      AccessibilityNotification.Announcement(String(localized: "weight.queued")).post()
      onDone()
      dismiss()
    case .outOfRange, .unavailable:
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
