import ASCNDCore
import ASCNDDesignSystem
import Charts
import SwiftUI

/// Màn sinh trắc học (#527) — `app/biometrics.tsx` @ fac9ac2 trên
/// `BiometricsBook`.
///
/// Như RN:
/// - đọc lỗi trả lời TRƯỚC trường hợp rỗng — không bao giờ nói "chưa ghi gì"
///   thay cho "không đọc được";
/// - mỗi chỉ số một thẻ: chấm trạng thái, giá trị mới nhất (một chữ số lẻ),
///   đơn vị, đường xu hướng khi có ≥ 2 điểm; thẻ HRV chỉ cho loại bạn thật có;
/// - danh sách lần đo mới → cũ, giờ của MÁY; xoá có hỏi lại, xoá xong tính lại
///   điểm ngày ấy và hôm nay;
/// - dòng miễn trừ y khoa ở cuối.
///
/// Như RN (`biometrics.tsx:135`, `:152`): "+" trên thanh điều hướng và nút
/// "Nhập thủ công" ở trạng thái trống mở `LogBiometricsView`; lưu xong đọc lại.
///
/// Khác RN: không có toast — kết quả xoá hiện bằng hộp thoại và đọc bằng
/// VoiceOver.
struct BiometricsView: View {
  let book: BiometricsBook

  @Environment(AppServices.self) private var services
  @State private var logging = false
  @State private var showsAllReadings = false

  @State private var pendingDelete: Biometrics.Sample?
  @State private var outcome: BiometricsBook.DeleteOutcome?

  var body: some View {
    content
      .navigationTitle(String(localized: "bio.title"))
      .navigationBarTitleDisplayMode(.large)
      .ascndPage()
      .loadTask { if case .loading = book.phase { await book.load() } }
      .refreshable { await book.load() }
      .alert(
        String(localized: "bio.delete.title"),
        isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
        presenting: pendingDelete
      ) { sample in
        Button(String(localized: "bio.delete.confirm"), role: .destructive) {
          Task { await delete(sample) }
        }
        Button(String(localized: "common.cancel"), role: .cancel) {}
      } message: { _ in
        Text(String(localized: "bio.delete.message"))
      }
      .alert(
        outcome.map(Self.outcomeText) ?? "",
        isPresented: Binding(get: { outcome != nil && outcome != .deleted }, set: { if !$0 { outcome = nil } })
      ) {
        Button(String(localized: "common.ok"), role: .cancel) {}
      }
      .toolbar {
        BodyLogToolbarButton(label: String(localized: "bio.manual")) { logging = true }
      }
      .sheet(isPresented: $logging) {
        let userId = services.session.session?.userId ?? ""
        LogBiometricsView(makeLogger: { services.makeBiometricLogger(userId: userId) }) {
          Task { await book.load() }
        }
      }
  }

  @ViewBuilder private var content: some View {
    switch book.phase {
    case .loading:
      DSLoadingView(message: String(localized: "bio.loading"))
    case .failed:
      DSErrorView(message: String(localized: "bio.loadFailed")) {
        Task { await book.load() }
      }
    case .empty:
      // Cùng khung với trạng thái trống của `MeasurementsView`: nút ngay dưới
      // chữ (không bị đẩy xuống đáy), và kéo để làm mới vẫn chạy.
      ScrollView {
        VStack(spacing: DS.Spacing.md) {
          KoaEmptyCard(
            spot: .biometrics, title: String(localized: "bio.empty.title"),
            message: String(localized: "bio.empty.message"), actionTitle: String(localized: "bio.manual")
          ) { logging = true }
          ConnectHealthButton { await book.load() }
        }
        .padding(DS.Spacing.md)
      }
    case .ready(let samples):
      ScrollView {
        // Nhiều nhất bảy thẻ cao thấp khác nhau: `LazyVStack` đoán lại chiều cao mãi khi cuộn trên iPhone nhỏ (trang Hồ sơ
        // đứng cứng vì thế, 23/12), nên xếp thường.
        VStack(spacing: DS.Spacing.md) {
          ForEach(Biometrics.metrics(samples).filter { !Biometrics.series($0, samples).isEmpty }, id: \.self) { metric in
            card(metric, samples)
          }
          unmeasured(samples)
          readings
          Text(String(localized: "bio.disclaimer"))
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
            .padding(.top, DS.Spacing.xs)
        }
        .padding(DS.Spacing.md)
      }
    }
  }

  // MARK: - Thẻ chỉ số

  private func card(_ m: Biometrics.Metric, _ samples: [Biometrics.Sample]) -> some View {
    let points = Biometrics.series(m, samples)
    let latest = points.last?.value
    let status = latest.flatMap { Biometrics.status($0, m) }
    let label = Self.label(m, qualified: Biometrics.rmssdQualified(samples))
    let color = Self.color(m)
    return DSCard {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        HStack {
          HStack(spacing: DS.Spacing.sm) {
            if let status {
              Circle().fill(Self.statusColor(status)).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            Text(verbatim: label).font(DS.TextStyle.headline)
          }
          Spacer()
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            // Số màu chữ thường: tình trạng do chấm bên trái nói (trước 29/10 nhịp tim 58 tô đỏ
            // cạnh chấm xanh "bình thường" — trông như báo động). "—" xám, không mang màu chỉ số.
            Text(verbatim: latest.map { Self.number(Biometrics.display($0)) } ?? "—")
              .font(DS.TextStyle.title.monospacedDigit())
              .foregroundStyle(latest == nil ? DS.Color.mutedForeground.swiftUI : DS.Color.foreground.swiftUI)
            Text(verbatim: Self.unit(m))
              .font(DS.TextStyle.footnote)
              .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(Self.a11yValue(latest, unit: Self.unit(m), status: status)))

        if points.count >= 2 {
          Chart(points, id: \.at) { p in
            LineMark(x: .value("t", p.at.date), y: .value("v", p.value))
              .foregroundStyle(color)
              .interpolationMethod(.monotone)
          }
          .chartXAxis(.hidden)
          .frame(height: 90)
          .accessibilityHidden(true)
        }
      }
    }
  }

  /// Chỉ số chưa đo lần nào: mỗi chỉ số một hàng trong MỘT thẻ (23/12: trước mỗi chỉ số một thẻ to chỉ có "— %",
  /// bốn thẻ trống chiếm cả màn iPhone nhỏ và đẩy các lần đo xuống dưới).
  @ViewBuilder private func unmeasured(_ samples: [Biometrics.Sample]) -> some View {
    let empty = Biometrics.metrics(samples).filter { Biometrics.series($0, samples).isEmpty }
    if !empty.isEmpty {
      VStack(spacing: 0) {
        ForEach(Array(empty.enumerated()), id: \.element) { i, m in
          if i > 0 { RowDivider() }
          HStack {
            Text(verbatim: Self.label(m, qualified: Biometrics.rmssdQualified(samples)))
            Spacer(minLength: DS.Spacing.sm)
            Text(String(localized: "metric.note.noData")).foregroundStyle(DS.Color.mutedForeground.swiftUI)
          }
          .font(DS.TextStyle.body)
          .padding(.horizontal, DS.Spacing.md)
          .frame(minHeight: 48)
          .accessibilityElement(children: .combine)
        }
      }
      .dsCard()
    }
  }

  // MARK: - Danh sách lần đo

  /// Mười lần gần nhất; Apple Health ghi mỗi mẫu một lần đo nên danh sách có thể dài cả trăm hàng.
  private static let recentReadings = 10

  private var readings: some View {
    let all = book.newestFirst
    let shown = showsAllReadings ? all : Array(all.prefix(Self.recentReadings))
    return VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      SectionHeading(String(localized: "bio.readings"))
      VStack(spacing: 0) {
        ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
          if i > 0 { RowDivider() }
          reading(s)
        }
        if all.count > shown.count {
          RowDivider()
          Button { showsAllReadings = true } label: {
            Text(String(localized: "wt.log.all \(all.count)"))
              .font(DS.TextStyle.footnote.weight(.semibold))
              .frame(maxWidth: .infinity, minHeight: 48)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      .dsCard()
    }
    .padding(.top, DS.Spacing.xs)
  }

  private func reading(_ s: Biometrics.Sample) -> some View {
    HStack(spacing: DS.Spacing.md) {
      VStack(alignment: .leading, spacing: 2) {
        // Số đo là điều người ta tìm nên đứng trước và đậm; ngày giờ ở dưới.
        Text(Self.summary(s)).font(DS.TextStyle.body)
        // Ngày giờ theo ngôn ngữ của app ("17 thg 10, 18:58"), không phải "2026-10-17 18:58".
        Text(s.at.date, format: .dateTime.day().month(.abbreviated).hour().minute().locale(.app))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      Button {
        pendingDelete = s
      } label: {
        Image(systemName: "trash")
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(book.deleting)
      .accessibilityLabel(Text(String(localized: "bio.delete.a11y")))
    }
    .padding(.leading, DS.Spacing.md)
    .padding(.trailing, DS.Spacing.sm)
    .padding(.vertical, 10)
  }

  private func delete(_ s: Biometrics.Sample) async {
    let result = await book.delete(s)
    outcome = result
    AccessibilityNotification.Announcement(Self.outcomeText(result)).post()
  }

  // MARK: - Chữ, màu

  /// Nhãn thẻ: dịch cho nhịp tim / nhịp thở / đau nhức; ký hiệu kỹ thuật giữ
  /// nguyên như RN (HRV, SpO₂, VO₂max).
  static func label(_ m: Biometrics.Metric, qualified: Bool) -> String {
    switch m {
    case .hr: String(localized: "bio.hr")
    case .hrvSdnn: "HRV · SDNN"
    case .hrv: qualified ? "HRV · RMSSD" : "HRV"
    case .spo2: "SpO₂"
    case .vo2max: "VO₂max"
    case .resp: String(localized: "bio.resp")
    case .soreness: String(localized: "bio.soreness")
    }
  }

  /// Đơn vị — ký hiệu quốc tế giữ nguyên; nhịp thở không có ký hiệu nên dịch.
  static func unit(_ m: Biometrics.Metric) -> String {
    switch m {
    case .hr: String(localized: "unit.bpm")
    case .hrvSdnn, .hrv: "ms"
    case .spo2: "%"
    case .vo2max: "mL/kg/min"
    case .resp: String(localized: "bio.resp.unit")
    case .soreness: "/10"
    }
  }

  static func color(_ m: Biometrics.Metric) -> Color {
    switch m {
    case .hr: DS.Color.destructive.swiftUI
    case .hrvSdnn: DS.Color.readinessGreen.swiftUI
    case .hrv, .resp: DS.Color.metricPurple.swiftUI
    case .spo2: DS.Color.metricBlue.swiftUI
    case .vo2max, .soreness: DS.Color.metricOrange.swiftUI
    }
  }

  static func statusColor(_ s: Biometrics.Status) -> Color {
    switch s {
    case .good: DS.Color.readinessGreen.swiftUI
    case .warn: DS.Color.readinessYellow.swiftUI
    case .bad: DS.Color.readinessRed.swiftUI
    }
  }

  static func statusText(_ s: Biometrics.Status) -> String {
    switch s {
    case .good: String(localized: "bio.status.good")
    case .warn: String(localized: "bio.status.warn")
    case .bad: String(localized: "bio.status.bad")
    }
  }

  /// VoiceOver: giá trị + đơn vị, rồi trạng thái mà chấm màu chỉ nói bằng màu.
  static func a11yValue(_ latest: Double?, unit: String, status: Biometrics.Status?) -> String {
    guard let latest else { return "—" }
    let value = "\(number(Biometrics.display(latest))) \(unit)"
    return status.map { "\(value), \(statusText($0))" } ?? value
  }

  /// `summarise`: các phần đã đo nối bằng " · ", không có gì thì "Không có giá trị".
  static func summary(_ s: Biometrics.Sample) -> String {
    let bits = Biometrics.parts(s).map(partText)
    return bits.isEmpty ? String(localized: "bio.noValues") : bits.joined(separator: " · ")
  }

  /// Dấu thập phân theo ngôn ngữ của app: "14,5", không phải "14.5".
  static func number(_ text: String) -> String {
    NumberInput.display(text, decimalSeparator: Locale.app.decimalSeparator ?? ".")
  }

  static func partText(_ p: Biometrics.Part) -> String {
    switch p {
    case .rhr(let v): String(localized: "bio.part.rhr \(number(v))")
    case .sdnn(let v): "HRV (SDNN) \(number(v)) ms"
    case .rmssd(let v): "HRV \(number(v)) ms"
    case .spo2(let v): "SpO₂ \(number(v))%"
    case .resp(let v): String(localized: "bio.part.resp \(number(v))")
    case .vo2max(let v): "VO₂max \(number(v))"
    }
  }

  static func outcomeText(_ o: BiometricsBook.DeleteOutcome) -> String {
    switch o {
    case .deleted: String(localized: "bio.deleted")
    case .nothingWritten: String(localized: "bio.error.nothingWritten")
    case .failed: String(localized: "async.error.generic")
    case .rebuildFailed: String(localized: "bio.error.rebuild")
    }
  }
}
