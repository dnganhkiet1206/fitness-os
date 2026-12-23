import ASCNDDesignSystem
import SwiftUI

/// Tấm "con số này nghĩa là gì": một câu mở đầu, rồi các mục ngắn. Mọi tấm giải thích (calo, điểm sẵn
/// sàng, tải tập, ba vòng) dùng chung khung này để cùng cỡ chữ, cùng khoảng cách, cùng nút Đóng.
struct ExplainerPage<Content: View>: View {
  let title: String
  let lede: String
  @ViewBuilder var content: Content
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
          Text(verbatim: lede).font(DS.TextStyle.body)
          content
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Spacing.md)
      }
      .ascndPage()
      .navigationTitle(Text(verbatim: title))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(String(localized: "common.close")) { dismiss() }
        }
      }
    }
    .fittedPageSheet()
  }
}

/// Tên một phần trong tấm giải thích.
struct ExplainerSection: View {
  let title: String
  init(_ title: String) { self.title = title }

  var body: some View {
    Text(verbatim: title)
      .groupTitle()
      .padding(.top, DS.Spacing.sm)
  }
}

/// Một mục: tên đậm, chú thích nhỏ bên phải (trọng số), rồi lời giải thích.
struct ExplainerTerm: View {
  let term: String
  let text: String
  var note: String?

  init(_ term: String, _ text: String, note: String? = nil) {
    self.term = term
    self.text = text
    self.note = note
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.sm) {
        Text(verbatim: term).font(DS.TextStyle.footnote.weight(.bold).monospacedDigit())
        if let note {
          Spacer(minLength: 0)
          Text(verbatim: note)
            .font(DS.TextStyle.caption.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
        }
      }
      ExplainerText(text)
    }
    .accessibilityElement(children: .combine)
  }
}

struct ExplainerText: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(verbatim: text)
      .font(DS.TextStyle.footnote)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
  }
}

/// Một mức của thang: chấm màu, khoảng số, tên mức.
struct ExplainerBand: View {
  let color: Color
  let range: String
  let what: String

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
      Text(verbatim: range)
        .font(DS.TextStyle.number(12, .caption))
        .frame(width: 84, alignment: .leading)
      Text(verbatim: what)
        .font(DS.TextStyle.caption)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .accessibilityElement(children: .combine)
  }
}

/// Lời nhắc cuối tấm (ước lượng, không phải chẩn đoán).
struct ExplainerCaveat: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(verbatim: text)
      .font(DS.TextStyle.caption)
      .foregroundStyle(DS.Color.mutedForeground.swiftUI)
      .padding(DS.Spacing.sm + 2)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(DS.Color.secondary.swiftUI, in: RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
  }
}
