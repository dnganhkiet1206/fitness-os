import ASCNDCore
import ASCNDDesignSystem
import Foundation
import SwiftUI

/// Thí nghiệm có chủ đích của Koa — giao diện (E1, Kiệt duyệt mock `docs/design/mocks/koa-trial.html` 30/11, 4 tuần).
/// Lõi: `KoaTrial`, `KoaTrialState`. Một thí nghiệm một lúc, lưu trên máy.
enum KoaTrialStore {
  private static func key(_ userId: String) -> String { "ascnd_koa_trial.\(userId)" }

  static func load(userId: String) -> KoaTrialState? {
    UserDefaults.standard.data(forKey: key(userId)).flatMap { try? JSONDecoder().decode(KoaTrialState.self, from: $0) }
  }

  static func save(_ s: KoaTrialState?, userId: String) {
    if let s, let data = try? JSONEncoder().encode(s) {
      UserDefaults.standard.set(data, forKey: key(userId))
    } else {
      UserDefaults.standard.removeObject(forKey: key(userId))
    }
  }

  /// Câu chữ theo cặp: việc phải làm ngày A, ngày B, và câu hỏi về hôm qua.
  static func doIt(_ p: KoaLab.Pair) -> String {
    switch p {
    case .earlySleepVolume: String(localized: "koa.trial.do.sleep")
    case .proteinReadiness: String(localized: "koa.trial.do.protein")
    case .restWalkHRV: String(localized: "koa.trial.do.walk")
    }
  }

  static func ask(_ p: KoaLab.Pair) -> String {
    switch p {
    case .earlySleepVolume: String(localized: "koa.trial.ask.sleep")
    case .proteinReadiness: String(localized: "koa.trial.ask.protein")
    case .restWalkHRV: String(localized: "koa.trial.ask.walk")
    }
  }
}

/// Hôm nay, trong kỳ: một dòng dưới việc chính (② của mock) + câu hỏi về hôm qua khi app chưa biết.
struct KoaTrialTodayCard: View {
  let state: KoaTrialState
  let today: LocalDate
  let onAnswer: (LocalDate, Bool) -> Void

  var body: some View {
    let day = state.dayNumber(today)
    let ask = state.needsAnswer(today: today, known: [:])
    if day != nil || ask != nil {
      VStack(alignment: .leading, spacing: DS.Spacing.sm) {
        Text(verbatim: String(localized: "koa.trial.title \(day ?? state.days) \(state.days)"))
          .font(DS.TextStyle.caption.weight(.semibold))
          .textCase(.uppercase)
          .tracking(0.8)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        if let day, let a = state.plan.assigned(today) {
          Text(verbatim: a ? String(localized: "koa.trial.today.do \(KoaTrialStore.doIt(state.pair))") : String(localized: "koa.trial.today.normal"))
            .font(DS.TextStyle.body)
            .foregroundStyle(DS.Color.foreground.swiftUI)
          ProgressView(value: Double(day), total: Double(state.days))
            .tint(DS.Color.readinessYellow.swiftUI)
            .accessibilityHidden(true)
        }
        if let y = ask {
          Text(verbatim: KoaTrialStore.ask(state.pair))
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          HStack(spacing: DS.Spacing.sm) {
            DSButton(String(localized: "koa.trial.yes"), style: .secondary) { onAnswer(y, true) }
            DSButton(String(localized: "koa.trial.no"), style: .secondary) { onAnswer(y, false) }
          }
        }
      }
      .padding(DS.Spacing.md)
      .frame(maxWidth: .infinity, alignment: .leading)
      .todayCard()
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("today.koaTrial")
    }
  }
}

/// Kết quả cuối kỳ (③a / ③b của mock), thay chỗ thẻ "Koa để ý".
struct KoaTrialResultCard: View {
  let pair: KoaLab.Pair
  let verdict: KoaTrial.Verdict
  let onDone: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("koa.trial.result.title")
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Text(verbatim: Self.line(pair, verdict))
        .font(DS.TextStyle.body)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
      if let detail = Self.detail(verdict) {
        Text(verbatim: detail)
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
      }
      Button(action: onDone) {
        Text("koa.trial.done")
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(DS.Color.readinessYellow.swiftUI)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
      }
      .buttonStyle(.plain)
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
    .accessibilityIdentifier("progress.koaTrial.result")
  }

  static func line(_ pair: KoaLab.Pair, _ v: KoaTrial.Verdict) -> String {
    switch v {
    case .effect(let p, _, _):
      let f = KoaLab.Finding(pair: pair, daysWith: 0, daysWithout: 0, percent: p)
      return String(localized: "koa.trial.result.effect \(KoaLabCard.line(f))")
    case .noClearEffect(let p, _, _): return String(localized: "koa.trial.result.none \(abs(p))")
    case .notEnough: return String(localized: "koa.trial.result.notEnough")
    case .running: return ""
    }
  }

  static func detail(_ v: KoaTrial.Verdict) -> String? {
    switch v {
    case .effect(_, let a, let b): String(localized: "koa.trial.result.effect.detail \(a) \(b)")
    case .noClearEffect: String(localized: "koa.trial.result.none.detail")
    case .notEnough, .running: nil
    }
  }
}
