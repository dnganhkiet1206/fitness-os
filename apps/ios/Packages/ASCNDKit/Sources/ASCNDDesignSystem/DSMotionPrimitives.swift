// Helper chuyển động dùng chung (MOTION_SYSTEM.md §2, §5).
//
// Mỗi helper nhỏ, giới hạn theo giá trị (`value:`) — không animation ẩn
// trên container lớn. Mọi helper đều đi qua `DSMotion.animation`, tức là
// Reduce Motion tắt animation (trả `nil` → đổi trạng thái tức thì).
// Không dùng lại `TodayEntrance` ở đây: nó đã giải quyết entrance rồi,
// file này chỉ thêm những gì chưa có.
#if canImport(SwiftUI)
public import SwiftUI

extension View {
  /// Chuyển trạng thái chọn: segmented control, picker, tab, chọn trong danh
  /// sách. Chỉ trượt / mờ chỉ báo tới lựa chọn mới; KHÔNG scale
  /// (MOTION_SYSTEM.md §5 Selection, token `selection` 0.16s).
  ///
  /// Mẫu chỉ báo trượt: đặt một view (thường là `Capsule`) với
  /// `.matchedGeometryEffect(id: "segment", in: namespace)` ở lựa chọn đang
  /// chọn, rồi áp `.dsSelection(value: selection)` lên nó — hiệu ứng chạy
  /// theo `value`, không theo id.
  public func dsSelection<Value: Equatable>(
    value: Value,
    reduceMotion: Bool
  ) -> some View {
    animation(DSMotion.animation(DSMotion.selection, reduceMotion: reduceMotion), value: value)
  }

  /// Đếm số: XP, calo, streak, cân nặng. Chữ số cuộn thay vì view nhảy
  /// (MOTION_SYSTEM.md §5 Counting numbers, token `count` 0.40s).
  /// Chỉ dùng trên `Text` số — `.contentTransition(.numericText())` không
  /// có tác dụng trên view khác. Reduce Motion: số đổi tức thì (animation
  /// `nil` nên transition số cũng không chạy).
  public func dsCount<Value: Equatable>(
    value: Value,
    reduceMotion: Bool
  ) -> some View {
    contentTransition(.numericText())
      .animation(DSMotion.animation(DSMotion.count, reduceMotion: reduceMotion), value: value)
  }

  /// Tô vòng / thanh đo lần đầu xuất hiện trong phiên: readiness, vòng hoạt
  /// động (token `ringFill` 0.80s). Chỉ dùng cho lần tô đầu tiên — các lần
  /// cập nhật sau dùng `dsFillDelta` để chỉ tô phần chênh.
  /// Reduce Motion: nhảy thẳng tới giá trị cuối (không tô dần).
  public func dsRingFill<Value: Equatable>(
    value: Value,
    reduceMotion: Bool
  ) -> some View {
    animation(DSMotion.animation(DSMotion.ringFill, reduceMotion: reduceMotion), value: value)
  }

  /// Tô vòng / thanh đo khi giá trị đổi sau lần đầu: chỉ phần chênh chuyển
  /// động (token `standard` 0.25s). Dùng cho mọi lần cập nhật sau
  /// `dsRingFill` — tô lại cả vòng 0.80s mỗi lần đổi số là sai token.
  public func dsFillDelta<Value: Equatable>(
    value: Value,
    reduceMotion: Bool
  ) -> some View {
    animation(DSMotion.animation(DSMotion.standard, reduceMotion: reduceMotion), value: value)
  }
}
#endif
