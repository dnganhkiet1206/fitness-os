#if DEBUG
import ASCNDDesignSystem
import SwiftUI

/// Màn Lab "3D" (chỉ bản Debug): mọi bài có bản minh hoạ 3D, chia theo quyết
/// định của Kiệt (29/12): chờ duyệt ở trên, chưa đạt ở giữa, đã duyệt xuống
/// cuối. Chạm một bài để xem mô hình chạy và duyệt ngay tại đó.
struct Demo3DLabView: View {
  private let store = FigureReviewStore.shared
  @State private var open: FigureReviewFlow.Item?

  private struct Row: Identifiable {
    let id: String
    let title: String
    let demo: ExerciseDemo3D.Demo?
  }

  /// Bài vừa sửa đứng trước: đó là những bài cần xem lại nhất.
  private static let rows: [Row] = {
    let all = ExerciseDemo3D.catalog.map { c in
      let demo = ExerciseDemo3D.demo(for: c.key)
      return Row(id: demo?.id ?? c.key, title: c.title, demo: demo)
    }
    let fixed = { (r: Row) in FigureVerdict.all[r.id]?.wrong != nil }
    return all.filter(fixed) + all.filter { !fixed($0) }
  }()

  var body: some View {
    let waiting = Self.rows.filter { store.decision($0.id) == nil }
    let rejected = Self.rows.filter { store.decision($0.id)?.status == .rejected }
    let approved = Self.rows.filter { store.decision($0.id)?.status == .approved }
    NavigationStack {
      List {
        section("Chờ duyệt", waiting, empty: "Đã xem hết các bài.")
        section("Chưa đạt", rejected, empty: nil)
        section("Đã duyệt", approved, empty: nil)
      }
      // Chừa chỗ cho thanh Ghi nhanh + tab bar, dòng cuối không bị che.
      .contentMargins(.bottom, 140, for: .scrollContent)
      .navigationTitle(Text(verbatim: "Duyệt bài 3D"))
    }
    .fullScreenCover(item: $open) { item in
      FigureReviewFlow(items: Self.rows.filter { $0.demo?.isBundled == true }.map { .init(id: $0.id, title: $0.title) }, item: item)
    }
    .task {
      // Mở thẳng một bài khi chụp ảnh kiểm: `-lab.review YES -lab.id <bài>`.
      if let id = UserDefaults.standard.string(forKey: "lab.id"), let r = Self.rows.first(where: { $0.id == id }) {
        open = .init(id: r.id, title: r.title)
      }
    }
  }

  @ViewBuilder
  private func section(_ name: String, _ rows: [Row], empty: String?) -> some View {
    if !rows.isEmpty || empty != nil {
      Section {
        ForEach(rows) { row($0) }
        if rows.isEmpty, let empty { Text(verbatim: empty).foregroundStyle(.secondary) }
      } header: {
        Text(verbatim: "\(name) · \(rows.count)")
      }
    }
  }

  private func row(_ r: Row) -> some View {
    let bundled = r.demo?.isBundled == true
    return Button {
      if bundled { open = .init(id: r.id, title: r.title) }
    } label: {
      HStack(alignment: .top, spacing: 12) {
        poster(r.demo)
          .frame(width: 96, height: 54)
          .clipShape(RoundedRectangle(cornerRadius: 8))
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: r.title).font(.body.weight(.semibold))
          if !bundled {
            Text(verbatim: "Thiếu tệp 3D trong bản cài").font(.footnote).foregroundStyle(.red)
          } else if let d = store.decision(r.id) {
            let said = (d.reasons + [d.note]).filter { !$0.isEmpty }.joined(separator: ". ")
            Text(verbatim: said.isEmpty ? "Không ghi lý do" : said).font(.footnote).foregroundStyle(.secondary)
          } else {
            FigureVerdictText(id: r.id, brief: true)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(Rectangle())  // khoảng trống giữa dòng cũng nhận chạm (iPad)
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private func poster(_ demo: ExerciseDemo3D.Demo?) -> some View {
    if let demo, let url = Bundle.main.url(forResource: demo.posterFile, withExtension: "jpg"),
      let image = UIImage(contentsOfFile: url.path)
    {
      Image(uiImage: image).resizable().scaledToFill()
    } else {
      Color.secondary.opacity(0.2)
    }
  }
}
#endif
