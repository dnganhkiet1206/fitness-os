import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Phòng thí nghiệm của Koa (29/11, Kiệt duyệt mock `koa-lab.html` bản 2): MỘT dòng "Koa để ý" ở tab Tiến bộ,
/// chỉ khi `KoaLab.finding` có phát hiện đủ chắc. Chạm: chi tiết mở tại chỗ (số ngày mỗi bên, chữ "đi kèm", không
/// phải "vì"); "Ẩn phát hiện này" = không nói lại cặp ấy 28 ngày. Không lời khuyên y tế.
struct KoaLabCard: View {
  let finding: KoaLab.Finding
  let onHide: () -> Void
  /// E1 (30/11): đề nghị "Thử 4 tuần" ngay trong thẻ; `nil` khi đang có thí nghiệm.
  var onTry: (() -> Void)? = nil
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("koa.lab.title")
        .font(DS.TextStyle.caption.weight(.semibold))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      Button {
        withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { expanded.toggle() }
      } label: {
        HStack(alignment: .top, spacing: DS.Spacing.sm) {
          // Koa của trang này đứng ở hàng hạng phía trên (22/12: một màn một Koa).
          Image(systemName: "lightbulb.fill")
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.readinessYellowGraphic.swiftUI)
            .frame(width: 34, height: 34)
            .background(DS.Color.secondary.swiftUI.opacity(0.6), in: Circle())
            .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: Self.line(finding))
              .font(DS.TextStyle.body)
              .foregroundStyle(DS.Color.foreground.swiftUI)
              .fixedSize(horizontal: false, vertical: true)
            if !expanded {
              Text("koa.lab.why")
                .font(DS.TextStyle.footnote.weight(.semibold))
                .foregroundStyle(DS.Color.readinessYellow.swiftUI)
            }
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("progress.koaLab")
      if let onTry {
        Text(verbatim: String(localized: "koa.trial.offer \(KoaTrialStore.doIt(finding.pair))"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        DSButton(String(localized: "koa.trial.start"), style: .primary, action: onTry)
          .accessibilityIdentifier("progress.koaLab.try")
      }
      if expanded {
        Text(verbatim: String(localized: "koa.lab.detail \(finding.daysWith) \(finding.daysWithout)"))
          .font(DS.TextStyle.footnote)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          .fixedSize(horizontal: false, vertical: true)
        Button(action: onHide) {
          Text("koa.lab.hide")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(DS.Color.readinessYellow.swiftUI)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("progress.koaLab.hide")
      }
    }
    .padding(DS.Spacing.md)
    .frame(maxWidth: .infinity, alignment: .leading)
    .todayCard()
  }

  /// Một câu theo cặp và chiều chênh; số luôn là trị tuyệt đối, chiều nằm trong chữ.
  static func line(_ f: KoaLab.Finding) -> String {
    let p = abs(f.percent), up = f.percent > 0
    return switch f.pair {
    case .earlySleepVolume: up ? String(localized: "koa.lab.sleep.more \(p)") : String(localized: "koa.lab.sleep.less \(p)")
    case .proteinReadiness: up ? String(localized: "koa.lab.protein.more \(p)") : String(localized: "koa.lab.protein.less \(p)")
    case .restWalkHRV: up ? String(localized: "koa.lab.walk.more \(p)") : String(localized: "koa.lab.walk.less \(p)")
    }
  }

  // MARK: - Ẩn (máy này)

  private static func key(_ userId: String) -> String { "ascnd_koa_lab_hidden.\(userId)" }

  static func hidden(userId: String) -> [KoaLab.Pair: LocalDate] {
    let raw = UserDefaults.standard.dictionary(forKey: key(userId)) as? [String: String] ?? [:]
    var out: [KoaLab.Pair: LocalDate] = [:]
    for (k, v) in raw { if let p = KoaLab.Pair(rawValue: k), let d = LocalDate(v) { out[p] = d } }
    return out
  }

  static func hide(_ pair: KoaLab.Pair, userId: String, on day: LocalDate) {
    var raw = UserDefaults.standard.dictionary(forKey: key(userId)) as? [String: String] ?? [:]
    raw[pair.rawValue] = day.description
    UserDefaults.standard.set(raw, forKey: key(userId))
  }
}
