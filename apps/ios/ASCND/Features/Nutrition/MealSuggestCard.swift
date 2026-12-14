import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Gợi ý món bằng AI (#527, chủ dự án bật 13/10) — `AiMealSuggest`
/// (`components/ascnd/ai-meal-suggest.tsx`) @ fac9ac2 trên `ai-meal-suggest`:
/// ba món hợp với phần kcal / macro còn lại của ngày, theo bữa đang chọn.
///
/// Khác RN (tốt hơn, NATIVE_IMPROVEMENTS):
/// - nằm NGAY trong màn Ghi bữa, theo bữa đang ghi — RN là thẻ riêng ở tab;
/// - "+ Thêm" đưa món vào bữa đang ghi (một khẩu phần, chỉnh được như mọi
///   món) — RN chỉ cho xem;
/// - đổi bữa thì gợi ý cũ bị bỏ (gợi ý bữa sáng không hợp bữa tối).
struct MealSuggestCard: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let logger: MealLogger
  /// 10/12 (Kiệt: gộp hai thẻ cho gọn): có thì thẻ mang luôn hàng "Tự nhập món ăn" ở chân.
  var onManual: (() -> Void)?

  init(logger: MealLogger, onManual: (() -> Void)? = nil) {
    self.logger = logger
    self.onManual = onManual
  }

  @Environment(AppServices.self) private var services
  @State private var state: Load = .idle
  @State private var added: Set<Int> = []
  @State private var open: Int?
  @State private var work: Task<Void, Never>?
  /// Retrying the identical suggestion request after a timeout / dropped connection reuses its
  /// operation ID, so the server can return the answer it already kept.
  /// Thử lại đúng yêu cầu đó sau khi hết giờ / mất mạng thì giữ mã thao tác.
  @State private var suggestOperation = RetryOperation<[String: JSONValue]>()

  enum Load: Equatable {
    case idle, loading
    case loaded([AIFood.Suggestion])
    case failed(String)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      header
      switch state {
      case .idle: EmptyView()
      case .loading: loading
      case .loaded(let list): suggestions(list)
      case .failed(let message):
        // Lỗi AI (thường là quá tải) không phải lỗi của người dùng: chữ nhạt + thử
        // lại ngay tại chỗ, thay cho một dòng đỏ không làm được gì (16/10).
        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
          Text(message)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .frame(maxWidth: .infinity, alignment: .leading)
          Button("common.retry") { load() }
            .font(DS.TextStyle.footnote.weight(.semibold))
            .frame(minHeight: 44)
        }
      }
      if let onManual { manualRow(onManual) }
    }
    .padding(.horizontal, DS.Spacing.md)
    .padding(.top, DS.Spacing.md)
    .padding(.bottom, onManual == nil ? DS.Spacing.md : DS.Spacing.xs)
    .todayCard()
    .onChange(of: logger.mealType) { _, _ in
      work?.cancel()
      state = .idle
      added = []
      open = nil
    }
    .onDisappear { work?.cancel() }
  }

  /// Chân thẻ: "Tự nhập món ăn" — món chưa có trong danh sách.
  private func manualRow(_ open: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
      Divider().opacity(0.6)
      Button(action: open) {
        HStack(spacing: DS.Spacing.sm) {
          Text(String(localized: "logMeal.custom"))
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
          Spacer(minLength: 0)
          Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
  }

  /// 10/12 (Kiệt: "bỏ logo ASCND AI đi cho gọn"): chỉ chữ + nút, không còn dấu AI tròn.
  private var header: some View {
    HStack(spacing: DS.Spacing.sm) {
      VStack(alignment: .leading, spacing: 1) {
        Text(String(localized: "ms.title")).font(DS.TextStyle.headline)
        Text(String(localized: "ms.hint"))
          .font(DS.TextStyle.caption)
          .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: DS.Spacing.sm)
      if state != .loading {
        Button { load() } label: {
          Text(state == .idle ? String(localized: "ms.cta") : String(localized: "ms.again"))
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(MascotRoomView.signalColor(.meal))
            .padding(.horizontal, DS.Spacing.md)
            .frame(minHeight: 36)
            .background(MascotRoomView.signalColor(.meal).opacity(0.12), in: Capsule())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var loading: some View {
    HStack(spacing: DS.Spacing.sm) {
      IntelligenceOrb(size: 24)
      Text(String(localized: "ms.loading"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .frame(minHeight: 44)
    .accessibilityElement(children: .combine)
  }

  @ViewBuilder private func suggestions(_ list: [AIFood.Suggestion]) -> some View {
    if list.isEmpty {
      Text(String(localized: "ms.empty"))
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    } else {
      VStack(spacing: 0) {
        ForEach(list) { s in
          if s.id != list.first?.id { Divider().opacity(0.6) }
          row(s)
        }
      }
    }
  }

  private func row(_ s: AIFood.Suggestion) -> some View {
    let isOpen = open == s.id
    let isAdded = added.contains(s.id)
    return VStack(alignment: .leading, spacing: DS.Spacing.xs) {
      HStack(alignment: .top, spacing: DS.Spacing.sm) {
        Button {
          withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { open = isOpen ? nil : s.id }
        } label: {
          VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: s.name)
              .font(DS.TextStyle.body.weight(.semibold))
              .multilineTextAlignment(.leading)
            HStack(spacing: 6) {
              (Text(verbatim: DiaryView.whole(s.kcal)).font(DS.TextStyle.number(14, .footnote).weight(.semibold))
                + Text(verbatim: " ") + Text(String(localized: "nc.kcal")))
              Text(verbatim: "· " + DiaryView.macros(s.protein, s.carbs, s.fat))
              if let m = s.prepMinutes {
                Text(verbatim: "·")
                Label(String(localized: "ms.prep \(m)"), systemImage: "clock")
                  .labelStyle(.titleAndIcon)
              }
            }
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(String(localized: "ms.a11y.details")))
        Button {
          guard !isAdded else { return }
          logger.add(s.mealFood(id: UUID().uuidString.lowercased()))
          added.insert(s.id)
        } label: {
          Label(
            isAdded ? String(localized: "ms.added") : String(localized: "ms.add"),
            systemImage: isAdded ? "checkmark" : "plus"
          )
          .font(DS.TextStyle.footnote.weight(.semibold))
          .foregroundStyle(isAdded ? DS.Color.mutedForeground.swiftUI : .white)
          .padding(.horizontal, DS.Spacing.sm)
          .frame(minHeight: 34)
          .background(isAdded ? DS.Color.muted.swiftUI : MascotRoomView.signalColor(.meal), in: Capsule())
          .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        // Thêm một món gợi ý vào bữa: rung nhấn `.button`, không phải
        // `.success` — bữa còn chưa chốt, đây chưa phải hoàn thành.
        .dsHaptic(.button, trigger: isAdded)
      }
      if isOpen {
        if !s.description.isEmpty {
          Text(verbatim: s.description)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
        if !s.ingredients.isEmpty {
          Text(String(localized: "ms.ingredients"))
            .font(DS.TextStyle.caption.weight(.semibold))
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
          Text(verbatim: s.ingredients.joined(separator: " · "))
            .font(DS.TextStyle.footnote)
        }
      }
    }
    .padding(.vertical, DS.Spacing.sm)
  }

  private func load() {
    work?.cancel()
    guard let edge = services.makeEdgeCaller() else {
      state = .failed(WeeklyReviewView.failureText(.notDeployed))
      return
    }
    state = .loading
    added = []
    open = nil
    let body = AIFood.suggestBody(
      mealType: logger.mealType, lang: AppServices.appLang, date: logger.date,
      tzOffsetMinutes: -TimeZone.current.secondsFromGMT() / 60)
    work = Task {
      do throws(EdgeFunction.Failure) {
        let reply = try await edge.call(.mealSuggest, body: body, operationID: suggestOperation.begin(body))
        suggestOperation.succeeded()
        guard !Task.isCancelled else { return }
        state = .loaded(AIFood.suggestions(reply))
      } catch {
        suggestOperation.failed(error)
        guard !Task.isCancelled else { return }
        state = .failed(WeeklyReviewView.failureText(error))
      }
    }
  }
}
