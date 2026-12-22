import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Dải trạng thái kết nối ghim dưới thanh trạng thái (#527 · 1.11), port của
/// `components/ascnd/connection-banner.tsx`.
///
/// - Mất mạng: màu vàng readiness, biểu tượng mây gạch, nút "Thử lại" (ĐO lại
///   mạng, không tự tuyên bố đã có — `AppServices.retryNetwork`). Đây là trạng
///   thái duy nhất người dùng tự thoát ra được, nên nó nhận chạm.
/// - Đang kết nối lại: màu xanh metric, vòng quay (đứng yên khi Reduce
///   Motion), KHÔNG có nút — app đang làm đúng việc ấy rồi; dải không nuốt chạm
///   của trang bên dưới.
/// - Có mạng: không có gì, trừ 2 giây "Đã gửi hết" sau khi hàng chờ lúc mất mạng
///   gửi xong (Kiệt duyệt phương án A 28/10).
struct ConnectionBanner: View {
  @Environment(AppServices.self) private var services
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// Có lần ghi nằm trong hàng chờ lúc mất mạng / đang kết nối lại → khi hàng chờ
  /// về 0 thì báo "Đã gửi hết". Ghi lúc có mạng (hàng chờ 1 → 0 trong tích tắc)
  /// không báo gì.
  @State private var waitedOffline = false
  @State private var showsSent = false
  /// Lượt "Đã gửi hết" mới nhất — lượt cũ về muộn không tắt dải của lượt mới.
  @State private var sentGeneration = 0
  /// Số lần ghi bị server từ chối mà người dùng đã thấy và tắt (×), THEO tài
  /// khoản (`DeadBannerAck`): số tắt của người trước không giấu dải báo của
  /// người sau trên cùng máy. Dòng báo hiện lại khi số hỏng TĂNG.
  @AppStorage("ascnd-dead-acked-v2") private var ackedDeadStored = ""
  private var ackedDead: Int {
    DeadBannerAck.count(stored: ackedDeadStored, userId: services.sync.signedInUser)
  }
  /// DEBUG `-uiTestDeadBanner <giây>`: dải "không gửi được" bật lên sau chừng ấy giây — soi bố cục
  /// khi dải xuất hiện lúc một màn đang mở (Kiệt 11/12: tiêu đề lớn đè thẻ).
  @State private var debugDead = 0

  /// Lần ghi CỦA người đang đăng nhập bị từ chối hẳn (không tính hàng của tài khoản
  /// khác — người này không làm gì được với chúng).
  private var deadCount: Int {
    #if DEBUG
      // Soi bố cục khi dải đang hiện (Kiệt 11/12: tiêu đề lớn đè thẻ) mà không cần server từ chối thật.
      if debugDead > 0 { return max(debugDead, ackedDead + 1) }
    #endif
    let user = services.sync.signedInUser?.lowercased()
    return services.sync.outbox.dead.filter { $0.reason != .wrongAccount && $0.reason != .exhausted && $0.entry.userId.lowercased() == user }.count
  }

  var body: some View {
    let pending = services.sync.pendingCount
    VStack(spacing: 0) {
      switch services.net.status {
      case .online:
        if showsSent {
          bar(tone: DS.Color.statusGood, symbol: "checkmark", title: String(localized: "net.sent"), sub: nil, offline: false)
        } else if deadCount > ackedDead {
          deadBar(deadCount)
        }
      case .offline:
        if pending > 0 {
          bar(tone: DS.Color.readinessYellow, symbol: "icloud.slash", title: String(localized: "net.offline.title"),
              sub: String(localized: "net.offline.pending \(pending)"), offline: true)
        } else {
          bar(tone: DS.Color.readinessYellow, symbol: "icloud.slash", title: String(localized: "net.offline"), sub: nil,
              offline: true)
        }
      case .reconnecting:
        bar(tone: DS.Color.metricBlue, symbol: nil,
            title: pending > 0 ? String(localized: "net.sending \(pending)") : String(localized: "net.reconnecting"),
            sub: nil, offline: false)
      }
    }
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion),
      value: services.net.status)
    .animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion),
      value: showsSent)
    .onChange(of: pending, initial: true) { _, count in
      if count > 0, services.net.status != .online { waitedOffline = true }
      if count == 0, waitedOffline { sent() }
    }
    .onChange(of: deadCount, initial: true) { _, count in
      // Hàng chết của chính người này được dọn (gửi lại thành, cắt cũ):
      // hạ mốc đã tắt để lần hỏng sau vẫn báo. Đổi tài khoản thì mốc của
      // người mới đọc riêng, không đụng mốc người cũ.
      if count < ackedDead {
        ackedDeadStored = DeadBannerAck.stored(userId: services.sync.signedInUser, count: count)
      }
    }
    #if DEBUG
      .task {
        guard ProcessInfo.processInfo.arguments.contains("-uiTestDeadBanner") else { return }
        try? await Task.sleep(for: .seconds(UserDefaults.standard.double(forKey: "uiTestDeadBanner")))
        debugDead = 1
      }
    #endif
    .onChange(of: services.net.status) { _, status in
      if status != .online, pending > 0 { waitedOffline = true }
    }
  }

  /// "N lần ghi không gửi được" (mock A, 28/10): server từ chối hẳn — gửi lại cũng
  /// không đổi. Chưa có màn danh sách / gửi lại (mock ghi "Xem" nhưng màn buổi tập
  /// chỉ có dòng chữ), nên chỉ báo và cho tắt.
  private func deadBar(_ count: Int) -> some View {
    HStack(spacing: 8) {
      Image(systemName: "exclamationmark.circle")
        .font(.caption.weight(.semibold))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text(String(localized: "net.dead.title \(count)"))
          .font(DS.TextStyle.caption.weight(.semibold))
        Text(String(localized: "net.dead.sub"))
          .font(DS.TextStyle.caption)
          .opacity(0.8)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button {
        ackedDeadStored = DeadBannerAck.stored(userId: services.sync.signedInUser, count: count)
      } label: {
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .frame(width: 32, height: 32)
          .contentShape(Rectangle().inset(by: -6))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(String(localized: "common.close")))
    }
    .foregroundStyle(DS.Color.statusAttention.swiftUI)
    .padding(.horizontal, 14)
    .padding(.vertical, 4)
    .frame(maxWidth: .infinity)
    .background(alignment: .bottom) {
      DS.Color.statusAttention.swiftUI.opacity(0.35).frame(height: 0.5)
    }
    .background(DS.Color.statusAttention.swiftUI.opacity(0.14), ignoresSafeAreaEdges: .top)
    .background(DS.Color.background.swiftUI, ignoresSafeAreaEdges: .top)
    .accessibilityElement(children: .contain)
    .transition(.opacity)
  }

  /// "Đã gửi hết" (Kiệt duyệt phương án A 28/10): hiện 2 giây rồi tắt.
  private func sent() {
    waitedOffline = false
    showsSent = true
    sentGeneration += 1
    let generation = sentGeneration
    AccessibilityNotification.Announcement(String(localized: "net.sent")).post()
    Task {
      try? await Task.sleep(for: .seconds(2))
      if generation == sentGeneration { showsSent = false }
    }
  }

  /// Phương án A (Kiệt duyệt mock 28/10): dải là một hàng RIÊNG dưới thanh trạng
  /// thái (xếp trên app trong `ASCNDApp`, không phủ lên trang) — trang bị đẩy xuống,
  /// không còn đè chữ ASCND ở đầu Hôm nay. Có lần ghi đang chờ thì dòng thứ hai
  /// nói số ấy, vì "Xong" ở các thẻ chưa có nghĩa là đã lên server.
  private func bar(tone: DSColor, symbol: String?, title: String, sub: String?, offline: Bool) -> some View {
    HStack(spacing: 8) {
      if let symbol {
        Image(systemName: symbol)
          .font(.caption.weight(.semibold))
          .accessibilityHidden(true)
      } else {
        SpinningIcon(reduceMotion: reduceMotion)
      }
      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(DS.TextStyle.caption.weight(.semibold))
          .lineLimit(1)
        if let sub {
          Text(sub)
            .font(DS.TextStyle.caption)
            .opacity(0.8)
            .lineLimit(1)
        }
      }
      .frame(maxWidth: sub == nil ? nil : .infinity, alignment: .leading)
      if offline {
        Button {
          services.retryNetwork()
        } label: {
          Text(String(localized: "net.retry"))
            .font(DS.TextStyle.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(tone.swiftUI.opacity(0.5), lineWidth: 0.5))
            .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
      }
    }
    .foregroundStyle(tone.swiftUI)
    .padding(.horizontal, 14)
    .padding(.top, 4)
    .padding(.bottom, 6)
    .frame(maxWidth: .infinity)
    .background(alignment: .bottom) {
      tone.swiftUI.opacity(0.35).frame(height: 0.5)
    }
    .background(tone.swiftUI.opacity(0.14), ignoresSafeAreaEdges: .top)
    // Nền đặc dưới lớp màu: nền trang (gradient Hôm nay) không lộ qua chữ.
    .background(DS.Color.background.swiftUI, ignoresSafeAreaEdges: .top)
    // Có nút thì giữ nó là một điểm dừng riêng; không thì đọc một câu.
    .accessibilityElement(children: offline ? .contain : .combine)
    .transition(.opacity)
  }
}

/// Vòng quay của "đang kết nối lại" — quay đều để nói "đang có việc chạy";
/// Reduce Motion thì đứng yên, dòng chữ bên cạnh đã nói đủ.
private struct SpinningIcon: View {
  let reduceMotion: Bool
  @State private var spinning = false

  var body: some View {
    Image(systemName: "arrow.clockwise")
      .font(.caption2.weight(.semibold))
      .rotationEffect(.degrees(spinning ? 360 : 0))
      .animation(reduceMotion ? nil : .linear(duration: 1.1).repeatForever(autoreverses: false), value: spinning)
      .onAppear { spinning = !reduceMotion }
      .onChange(of: reduceMotion) { _, reduce in spinning = !reduce }
      .accessibilityHidden(true)
  }
}
