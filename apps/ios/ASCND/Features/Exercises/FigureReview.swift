#if DEBUG
  import ASCNDDesignSystem
  import SwiftUI

  /// The owner's decision on each 3D exercise. Kept as one JSON file in Documents so that the agent can read it
  /// from the connected phone (`xcrun devicectl device copy from`). Debug builds only.
  ///
  /// Quyết định duyệt của Kiệt cho từng bài 3D, ghi ở `Documents/figure-reviews.json`.
  @MainActor @Observable
  final class FigureReviewStore {
    struct Decision: Codable {
      enum Status: String, Codable { case approved, rejected }
      var status: Status
      var reasons: [String]
      var note: String
      var round: Int
      var date: Date
    }

    static let shared = FigureReviewStore()

    private(set) var decisions: [String: Decision]
    private(set) var saveFailed = false
    private static let url = URL.documentsDirectory.appending(path: "figure-reviews.json")

    private init() {
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      decisions = (try? Data(contentsOf: Self.url)).flatMap { try? decoder.decode([String: Decision].self, from: $0) } ?? [:]
    }

    /// Quyết định còn hiệu lực: bài sửa lại sau khi duyệt thì phải duyệt lại.
    func decision(_ id: String) -> Decision? {
      decisions[id].flatMap { $0.round == (FigureVerdict.all[id]?.round ?? 1) ? $0 : nil }
    }

    func set(_ id: String, _ status: Decision.Status, reasons: [String], note: String) {
      decisions[id] = Decision(
        status: status, reasons: reasons, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
        round: FigureVerdict.all[id]?.round ?? 1, date: .now)
      save()
    }

    func reopen(_ id: String) {
      decisions[id] = nil
      save()
    }

    private func save() {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      do {
        try encoder.encode(decisions).write(to: Self.url, options: .atomic)
        saveFailed = false
      } catch { saveFailed = true }
    }
  }

  /// The 3D screen with a review button on top; after a decision it moves to the next exercise still waiting.
  ///
  /// Màn 3D kèm nút duyệt. Bảng duyệt mở ở nửa dưới, mô hình phía trên vẫn chạy và xoay được.
  struct FigureReviewFlow: View {
    struct Item: Identifiable { let id: String; let title: String }

    let items: [Item]
    @State var item: Item
    @State private var asking = false
    private let store = FigureReviewStore.shared

    var body: some View {
      ExerciseDemoScreen(name: item.title)
        .id(item.id)
        .overlay(alignment: .topTrailing) {
          Button { asking = true } label: {
            Label { Text(verbatim: label) } icon: { Image(systemName: symbol) }
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(DS.Color.primaryForeground.swiftUI)
              .padding(.horizontal, 16)
              .frame(minHeight: 44)
              .background(Capsule().fill(DS.Color.primary.swiftUI))
              .contentShape(Capsule())
          }
          .buttonStyle(DSPressStyle())
          .environment(\.colorScheme, .dark)
          .padding(.top, 68)
          .padding(.trailing, DS.Spacing.md)
          .accessibilityIdentifier("figure.review")
        }
        .sheet(isPresented: $asking) {
          FigureReviewSheet(id: item.id, title: item.title) { decided in
            asking = false
            if decided { next() }
          }
          .id(item.id)
          .presentationDetents([.medium, .large])
          .presentationBackgroundInteraction(.enabled(upThrough: .medium))
          .preferredColorScheme(.dark)
        }
        .task { if UserDefaults.standard.bool(forKey: "lab.review") { asking = true } }  // chỉ để chụp ảnh kiểm
    }

    private var label: String {
      switch store.decision(item.id)?.status {
      case .approved: "Đã duyệt"
      case .rejected: "Có lỗi"
      case nil: "Duyệt bài này"
      }
    }

    private var symbol: String {
      switch store.decision(item.id)?.status {
      case .approved: "checkmark.seal.fill"
      case .rejected: "exclamationmark.triangle.fill"
      case nil: "checkmark.seal"
      }
    }

    private func next() {
      let i = items.firstIndex { $0.id == item.id } ?? 0
      let order = items[(i + 1)...] + items[..<i]
      if let n = order.first(where: { store.decision($0.id) == nil }) { item = n }
    }
  }

  /// What was found, ready-made reasons to tap, an optional note, and the two answers.
  struct FigureReviewSheet: View {
    let id: String
    let title: String
    /// `true` khi vừa duyệt hay báo chưa đạt, `false` khi chỉ mở lại.
    let onDone: (Bool) -> Void

    private static let good = ["Động tác đúng", "Góc nhìn rõ", "Dụng cụ đúng tỷ lệ", "Lời dạy dễ hiểu", "Lỗi nhỏ, bỏ qua"]
    /// Ghi lỗi (Kiệt 29/12): lỗi gì, ở phần nào, lúc nào.
    private static let faults = [
      "Sai động tác", "Chưa đủ tầm", "Quá tầm", "Bị khựng, giật", "Nhìn cứng", "Cơ thể méo", "Dụng cụ sai tỷ lệ", "Dụng cụ xuyên người",
      "Dụng cụ không chạy", "Góc nhìn khó thấy", "Sai cơ tô màu", "Logo chưa hợp lý", "Lời dạy sai", "Lời dạy khó hiểu",
    ]
    private static let places = ["Cổ tay", "Bàn tay", "Khuỷu", "Vai", "Đầu, cổ", "Lưng", "Hông", "Gối", "Bàn chân", "Dụng cụ"]
    private static let moments = ["Đầu động tác", "Giữa đường", "Cuối động tác", "Lúc quay về", "Cả động tác"]

    @State private var picked: Set<String> = []
    @State private var note = ""
    /// Đang ghi lỗi: bảng đổi sang các nút lỗi.
    @State private var faulting = false
    /// Đã bấm "Tự miêu tả": nút đổi thành ô gõ.
    @State private var writing = false
    @FocusState private var typing: Bool
    private let store = FigureReviewStore.shared

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          Text(verbatim: title).font(DS.TextStyle.title).foregroundStyle(DS.Color.foreground.swiftUI)
            .accessibilityAddTraits(.isHeader)
          ownWords
          if faulting {
            group("Lỗi gì", Self.faults)
            group("Ở phần nào", Self.places)
            group("Lúc nào", Self.moments)
          } else {
            FigureVerdictText(id: id)
            group("Lý do duyệt", Self.good)
          }
          if store.saveFailed {
            Text(verbatim: "Chưa lưu được. Bấm lại lần nữa.").font(DS.TextStyle.footnote).foregroundStyle(DS.Color.metricOrange.swiftUI)
          }
          if store.decision(id) != nil {
            Button { store.reopen(id); onDone(false) } label: {
              Text(verbatim: "Đưa về chờ duyệt").font(DS.TextStyle.body).foregroundStyle(DS.Color.mutedForeground.swiftUI)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, DS.Spacing.md)
      }
      .scrollDismissesKeyboard(.interactively)
      .safeAreaInset(edge: .bottom) {
        HStack(spacing: DS.Spacing.sm) {
          if faulting {
            button("Quay lại", fill: Self.quiet, ink: DS.Color.foreground.swiftUI) { faulting = false }
            button("Lưu lỗi", fill: WorkoutsHomeView.accent, ink: DS.Color.primaryForeground.swiftUI) {
              answer(.rejected, Self.faults + Self.places + Self.moments)
            }
            .disabled(!hasFault)
            .opacity(hasFault ? 1 : 0.45)
          } else {
            button("Ghi lỗi", fill: Self.quiet, ink: DS.Color.foreground.swiftUI) { faulting = true }
            button("Duyệt", fill: WorkoutsHomeView.accent, ink: DS.Color.primaryForeground.swiftUI) { answer(.approved, Self.good) }
          }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, DS.Spacing.sm)
        .background(DS.Color.card.swiftUI)
      }
      .presentationBackground(DS.Color.card.swiftUI)
      .onAppear {
        if let d = store.decision(id) { picked = Set(d.reasons); note = d.note; faulting = d.status == .rejected; writing = !note.isEmpty }
      }
    }

    /// Nút "Tự miêu tả" ở đầu bảng (Kiệt 29/12); bấm thì hiện ô gõ và bàn phím.
    @ViewBuilder private var ownWords: some View {
      if writing {
        TextField(text: $note, axis: .vertical) { Text(verbatim: faulting ? "Tả lỗi bằng lời của bạn" : "Viết nhận xét của bạn") }
          .font(DS.TextStyle.body)
          .lineLimit(2...8)
          .focused($typing)
          // Ô vừa hiện ra: đợi nó vào cây rồi mới bật bàn phím, đặt sớm thì bị bỏ qua.
          .task {
            guard note.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(150))
            typing = true
          }
          .padding(14)
          .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Color.foreground.swiftUI.opacity(0.09)))
          .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
              Spacer()
              Button { typing = false } label: { Text(verbatim: "Xong") }
            }
          }
      } else {
        Button { writing = true } label: {
          Label { Text(verbatim: "Tự miêu tả") } icon: { Image(systemName: "square.and.pencil") }
            .font(DS.TextStyle.body.weight(.semibold))
            .foregroundStyle(DS.Color.foreground.swiftUI)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.Color.foreground.swiftUI.opacity(0.12)))
            .contentShape(Rectangle())
        }
        .buttonStyle(DSPressStyle())
      }
    }

    private func group(_ name: String, _ reasons: [String]) -> some View {
      VStack(alignment: .leading, spacing: DS.Spacing.xs) {
        Text(verbatim: name).font(DS.TextStyle.footnote).foregroundStyle(DS.Color.mutedForeground.swiftUI)
        FlowRows(spacing: 8, centered: false) {
          ForEach(reasons, id: \.self) { r in
            let on = picked.contains(r)
            Button { if on { picked.remove(r) } else { picked.insert(r) } } label: {
              Text(verbatim: r)
                .font(DS.TextStyle.footnote.weight(.medium))
                .foregroundStyle(on ? DS.Color.primaryForeground.swiftUI : DS.Color.foreground.swiftUI)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().fill(on ? DS.Color.primary.swiftUI : DS.Color.foreground.swiftUI.opacity(0.09)))
                .contentShape(Capsule())
            }
            .buttonStyle(DSPressStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
          }
        }
      }
    }

    private static let quiet = DS.Color.foreground.swiftUI.opacity(0.12)

    /// Lưu lỗi cần ít nhất một nút lỗi hoặc một câu tả.
    private var hasFault: Bool {
      !picked.isDisjoint(with: Self.faults + Self.places + Self.moments) || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func answer(_ status: FigureReviewStore.Decision.Status, _ reasons: [String]) {
      store.set(id, status, reasons: reasons.filter(picked.contains), note: note)
      if !store.saveFailed { onDone(true) }
    }

    private func button(_ name: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
      Button(action: action) {
        Text(verbatim: name).font(DS.TextStyle.headline).foregroundStyle(ink)
          .frame(maxWidth: .infinity, minHeight: 50)
          .background(Capsule().fill(fill))
          .contentShape(Capsule())
      }
      .buttonStyle(DSPressStyle())
    }
  }

  /// "Đạt" kèm lý do, hoặc lỗi ở đâu và đã sửa gì.
  struct FigureVerdictText: View {
    let id: String
    /// Danh sách chỉ cần một câu; đủ câu thì đọc ở bảng duyệt.
    var brief = false

    var body: some View {
      VStack(alignment: .leading, spacing: 4) {
        if let v = FigureVerdict.all[id] {
          Text(verbatim: v.wrong == nil ? "Đạt" : "Đạt sau khi sửa")
            .font(DS.TextStyle.footnote.weight(.semibold))
            .foregroundStyle(v.wrong == nil ? Color.green : DS.Color.metricOrange.swiftUI)
          if let good = v.good { Text(verbatim: good) }
          if let wrong = v.wrong { Text(verbatim: "Lỗi: \(wrong)") }
          if !brief, let fixed = v.fixed { Text(verbatim: "Đã sửa: \(fixed)") }
        } else {
          Text(verbatim: "Chưa kiểm")
        }
      }
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
#endif
