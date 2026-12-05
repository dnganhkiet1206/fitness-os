import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

// Phần đầu tab Hôm nay (#527): `BrandLockup`, chuông Thông báo (thay `StreakChip`
// từ 16/10), `AccountAvatar` của
// `(tabs)/index.tsx` @ fac9ac2. Hàng năng lượng và hàng Koa của RN đã thay bằng
// khối ngày (`RN-PARITY.md`). Logo trở lại thay tiêu đề lớn "Hôm nay" theo chỉ
// thị chủ dự án (13/10, B).

/// Logo + chữ "ASCND" (`brand-lockup.tsx`): cao 44 bằng hàng nút để nằm cùng
/// trục với viên chuỗi ngày và avatar; MỘT phần tử với VoiceOver (không đọc
/// "ASCND ASCND"); không bấm được — danh tính, không phải lối đi. Chữ theo cỡ
/// của máy nhưng có trần (`WORD_MAX_SCALE`).
struct BrandLockup: View {
  /// Gói trả phí (16/10, chủ dự án): thỉnh thoảng — không mặc định, không thay
  /// logo cũ — logo chuyển sang "ASCND Intelligence" vài giây rồi trở lại, để người
  /// dùng gói trả phí nhận ra một thay đổi nhẹ.
  var paid = false
  @State private var showsIntelligence = false
  @State private var visible = true
  /// Tắt từ 05/12 (Kiệt bỏ tên "ASCND Intelligence"); giữ code đổi logo phòng khi có tên mới.
  static let revealsIntelligence = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    // Đổi lần lượt, không chồng lấn (16/10, chủ dự án): logo này mờ hẳn rồi logo
    // kia mới hiện.
    Group {
      if showsIntelligence { intelligence } else { brand }
    }
    .opacity(visible ? 1 : 0)
    .scaleEffect(visible ? 1 : 0.96, anchor: .leading)
    .frame(height: 44)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(String(localized: "brand.name")))
    .accessibilityAddTraits(.isHeader)
    .task(id: paid) { await reveal() }
  }

  /// Lịch hiện: một lần mỗi lần mở trang (sau 2,5 s), tối đa một lần mỗi 3 giờ;
  /// giữ 4 s rồi về logo cũ. Giảm chuyển động: không đổi.
  private func reveal() async {
    // Kiệt 05/12: bỏ tên "ASCND Intelligence" — logo không đổi sang chữ ấy nữa.
    guard Self.revealsIntelligence, paid, !reduceMotion else { return }
    let key = "ascnd-intelligence-reveal-at"
    let last = UserDefaults.standard.double(forKey: key)
    let now = Date().timeIntervalSince1970
    var cap: TimeInterval = 3 * 3600
    #if DEBUG
      // Đang thử gói trả phí (`ASCND_FAKE_TIER`): hiện MỖI lần mở trang.
      if ProcessInfo.processInfo.environment["ASCND_FAKE_TIER"] != nil { cap = 0 }
    #endif
    guard now - last >= cap else { return }
    try? await Task.sleep(for: .seconds(2.5))
    guard !Task.isCancelled else { return }
    UserDefaults.standard.set(now, forKey: key)
    await swap(to: true)
    try? await Task.sleep(for: .seconds(4))
    await swap(to: false)
  }

  /// Mờ hẳn (0,3 s) → đổi nội dung → hiện lại (0,35 s).
  private func swap(to intelligence: Bool) async {
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { visible = false }
    try? await Task.sleep(for: .milliseconds(320))
    showsIntelligence = intelligence
    withAnimation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion)) { visible = true }
  }

  /// Cùng cỡ với logo mặc định (chủ dự án: "cỡ chữ và logo phải tương đương bản
  /// mặc định"; "dùng chung hiệu ứng ánh sáng của AI trong chat"): ký hiệu 37, chữ 22
  /// đậm. Vệt sáng chạy qua nhịp tim, chữ sáng lên lần lượt như AI trong chat.
  private var intelligence: some View {
    HStack(spacing: 7) {
      IntelligenceMark(size: 37, glint: true)
      IntelligenceWaveText(font: .system(size: 22, weight: .bold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
  }

  private var brand: some View {
    HStack(spacing: 7) {
      Image("BrandMark")
        .resizable()
        .interpolation(.high)
        .frame(width: 37, height: 37)
      Text(String(localized: "brand.name"))
        .font(.system(size: 22, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
  }
}

/// Chuông Thông báo (16/10, chủ dự án: thay viên chuỗi ngày trên đầu trang Hôm
/// nay — một chuông cho cả app). Nút 44, nằm chung một viên kính với avatar
/// (01/11, Kiệt khoanh hai nút cũ); chấm đỏ khi có tin chưa đọc hoặc việc cần làm.
struct NotificationBell: View {
  let dot: Bool

  var body: some View {
    Image(systemName: "bell")
      .font(.system(size: 17, weight: .semibold))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .frame(width: 44, height: 44)
      .overlay(alignment: .topTrailing) {
        if dot {
          Circle()
            .fill(DS.Color.destructive.swiftUI)
            .frame(width: 9, height: 9)
            .overlay(Circle().stroke(DS.Color.background.swiftUI, lineWidth: 1.5))
            .offset(x: -11, y: 11)
        }
      }
      .contentShape(Circle())
      .accessibilityLabel(dot ? Text("community.inbox.opennew") : Text("community.inbox.title"))
  }
}

/// Avatar tài khoản (`account-avatar.tsx`): vùng chạm 44, đĩa đặc màu mực như nút chính
/// của trang, chữ cái đầu (`AccountInitials`); không có gì thì hình người. Lối duy nhất
/// vào Cài đặt.
struct AccountAvatar: View {
  let initials: String?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle().fill(DS.Color.foreground.swiftUI).frame(width: 34, height: 34)
        if let initials {
          Text(verbatim: initials)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(DS.Color.background.swiftUI)
            .minimumScaleFactor(0.7)
            .frame(width: 30)
            .dynamicTypeSize(...DynamicTypeSize.large)
        } else {
          Image(systemName: "person.fill")
            .font(.system(size: 15))
            .foregroundStyle(DS.Color.background.swiftUI)
        }
      }
      .frame(width: 44, height: 44)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(String(localized: "community.user.heading")))
    .accessibilityIdentifier("today.account")
  }
}
