import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Sheet "Vì sao?" của thẻ việc chính (Evidence-Based Planning M5, 04/12/2026): chỉ những gì luật đã dùng
/// (`PlanEvidence.explain`), mỗi dòng ghi nguồn (đo hôm nay / bạn tự ghi / lịch sử / từ bữa đã ghi), rồi luật.
/// Không có bằng chứng thì thẻ không có nút "Vì sao?" — không bao giờ có sheet rỗng.
struct PlanEvidenceSheet: View {
  let evidence: PlanEvidence.Explanation
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      PaperList {
        Section {
          ForEach(evidence.lines, id: \.self) { line in
            VStack(alignment: .leading, spacing: 4) {
              Text(verbatim: Self.fact(line.fact))
                .font(DS.TextStyle.body)
                .foregroundStyle(DS.Color.foreground.swiftUI)
                .fixedSize(horizontal: false, vertical: true)
              Label(Self.kind(line.kind), systemImage: Self.icon(line.kind))
                .font(DS.TextStyle.footnote)
                .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            }
            .padding(.vertical, 2)
            .accessibilityElement(children: .combine)
          }
        } header: {
          Text("ev.used")
        }
        Section {
          Text(verbatim: Self.rule(evidence.rule))
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .fixedSize(horizontal: false, vertical: true)
        } header: {
          Text("ev.rule")
        } footer: {
          Text("ev.footer").foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      .navigationTitle(Text("ev.title"))
      .ascndPage()
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.close")) { dismiss() }
        }
      }
    }
    .fittedPageSheet()
  }

  static func kind(_ k: PlanEvidence.Kind) -> String {
    switch k {
    case .measured: String(localized: "ev.kind.measured")
    case .selfReported: String(localized: "ev.kind.selfReported")
    case .history: String(localized: "ev.kind.history")
    case .derived: String(localized: "ev.kind.derived")
    }
  }

  static func icon(_ k: PlanEvidence.Kind) -> String {
    switch k {
    case .measured: "waveform.path.ecg"
    case .selfReported: "person.fill"
    case .history: "calendar"
    case .derived: "fork.knife"
    }
  }

  static func fact(_ f: PlanEvidence.Fact) -> String {
    switch f {
    case .sleep(let m, let t):
      String(localized: "ev.fact.sleep \(m / 60) \(m % 60) \(SleepInsights.goal(Double(t) / 60))")
    case .hrvBelow(let p): String(localized: "ev.fact.hrv \(p)")
    case .restingHRAbove(let b): String(localized: "ev.fact.rhr \(b)")
    case .ill: String(localized: "ev.fact.ill")
    case .daysOff(let d): String(localized: "ev.fact.daysOff \(d)")
    case .missedYesterday: String(localized: "ev.fact.missedYesterday")
    case .missedSession(let from):
      String(localized: "ev.fact.missedSession \(TodayPlanHero.weekday(from)) \(TodayPlanHero.day(from))")
    case .proteinLeft(let g): String(localized: "ev.fact.protein \(g)")
    case .soreness(let score): String(localized: "ev.fact.soreness \(score)")
    case .pauseEnded, .landmark(.pauseEnded): String(localized: "ev.fact.pauseEnded")
    case .landmark(.weekStart): String(localized: "ev.fact.weekStart")
    case .landmark(.monthStart): String(localized: "ev.fact.monthStart")
    }
  }

  static func rule(_ r: PlanEvidence.Rule) -> String {
    switch r {
    case .lighterNeedsTwoSignals: String(localized: "ev.rule.lighter")
    case .sorenessCaution: String(localized: "ev.rule.soreness")
    case .illMeansRest: String(localized: "ev.rule.ill")
    case .comeback(.asBefore): String(localized: "ev.rule.comeback.asBefore")
    case .comeback(.lighter): String(localized: "ev.rule.comeback.lighter")
    case .comeback(.short): String(localized: "ev.rule.comeback.short")
    case .freshStart: String(localized: "ev.rule.fresh")
    case .dontMissTwice: String(localized: "ev.rule.dontMissTwice")
    case .makeUpSameWeek: String(localized: "ev.rule.makeUp")
    case .proteinAfterTraining(let g): String(localized: "ev.rule.protein \(g)")
    }
  }
}
