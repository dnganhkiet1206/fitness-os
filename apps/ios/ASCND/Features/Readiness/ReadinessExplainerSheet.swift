import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Tấm giải thích điểm sẵn sàng (#527): thang màu, bốn nguồn và trọng số, hai điều người dùng tự báo, những gì
/// không tính. Luật là của `ReadinessEngine` (30/20/30/20, không có HRV thì 25/45/30; trần 35 khi ốm, 40 khi ngủ
/// dưới 4 tiếng; đau nhức trên 4 trừ thẳng vào điểm). Băng ACWR ĐỌC từ `ReadinessCard.AcwrZone`, không gõ lại.
///
/// 23/12: bỏ câu "buổi đầu luôn ra 80 điểm": từ 20/12 engine chưa chấm tải khi chưa có buổi cũ hơn một tuần.
struct ReadinessExplainerSheet: View {
  var body: some View {
    ExplainerPage(title: String(localized: "rd.title"), lede: String(localized: "rx.lede")) {
      VStack(alignment: .leading, spacing: 6) {
        ExplainerBand(color: DS.Color.readinessGreen.swiftUI, range: "75 – 100", what: ReadinessCardView.statusLabel(.green))
        ExplainerBand(color: DS.Color.readinessYellowGraphic.swiftUI, range: "50 – 74", what: ReadinessCardView.statusLabel(.yellow))
        ExplainerBand(color: DS.Color.readinessRed.swiftUI, range: "0 – 49", what: ReadinessCardView.statusLabel(.red))
      }

      ExplainerSection(String(localized: "rx.sources.title"))
      ExplainerTerm(String(localized: "rx.hrv.title"), String(localized: "rx.hrv.body"), note: "30%")
      ExplainerTerm(
        String(localized: "rx.sleep.title"), String(localized: "rx.sleep.body"), note: String(localized: "rx.sleep.weight"))
      ExplainerTerm(
        String(localized: "rx.rhr.title"), String(localized: "rx.rhr.body"), note: String(localized: "rx.rhr.weight"))
      ExplainerTerm(
        String(localized: "rx.load.title"), String(localized: "rx.load.body"), note: String(localized: "rx.load.weight"))
      VStack(alignment: .leading, spacing: 6) {
        ForEach(ReadinessCard.AcwrZone.allCases, id: \.self) { z in
          ExplainerBand(
            color: ReadinessCardView.toneColor(z.tone),
            range: z.band.replacingOccurrences(of: ".", with: Locale.app.decimalSeparator ?? "."), what: Self.zoneWhat(z))
        }
      }
      ExplainerTerm(String(localized: "rx.oneSource.title"), String(localized: "rx.oneSource.body"))

      ExplainerSection(String(localized: "rx.selfReport.title"))
      ExplainerText(String(localized: "rx.selfReport.body"))
      ExplainerSection(String(localized: "rx.notUsed.title"))
      ExplainerText(String(localized: "rx.notUsed.body"))

      ExplainerCaveat(String(localized: "rx.caveat"))
    }
  }

  /// `ZONE_WHAT`: một tên ngắn cho mỗi băng, cặp với `ACWR_BANDS`.
  static func zoneWhat(_ z: ReadinessCard.AcwrZone) -> String {
    switch z {
    case .detraining: String(localized: "rx.zone.detraining")
    case .low: String(localized: "rx.zone.low")
    case .optimal: String(localized: "rx.zone.optimal")
    case .elevated: String(localized: "rx.zone.elevated")
    case .spike: String(localized: "rx.zone.spike")
    }
  }
}
