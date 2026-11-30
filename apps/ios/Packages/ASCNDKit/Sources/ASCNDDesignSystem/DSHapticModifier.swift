// Cầu SwiftUI cho bảng rung ngữ nghĩa (`DSHaptics.swift`).
//
// Đây là lối vào SwiftUI DUY NHẤT của bảng: `.dsHaptic(_:trigger:)`.
// Không tạo `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator`
// ở call site (chỉ `KoaHapticPlayer` được tạo generator, một lần, static).
// Không dùng Core Haptics / AHAP ở phase này (MOTION_SYSTEM.md §3.1).
//
// QUYẾT ĐỊNH Giảm chuyển động (Phase 0 yêu cầu quyết rõ, không thừa hưởng
// ngầm): layer này KHÔNG tự tắt rung khi Reduce Motion bật — hệ thống tự
// làm mềm / tắt `sensoryFeedback` theo cài đặt máy, như 103 chỗ cũ vẫn làm.
// Chỉ rung của Koa (`KoaHapticPlayer`, qua `KoaHaptics.allowed`) là tắt hẳn
// khi Reduce Motion bật, vì rung Koa gắn với chuyển động mạnh của cảnh.
// Mọi rung ở đây đều đi kèm thay đổi nhìn thấy, nên không có gì mất khi
// rung bị hệ thống tắt.
//
// LƯU Ý: không nối lại đường hết-giờ-nghỉ ở đây. `RestTimerController.
// onRestFinished` đã nối tới `KoaHapticPlayer.restFinished()` (ASCNDApp)
// với bộ chống rung đôi 5 giây so với nhịp "LƯỢT MÌNH!" của màn nghỉ —
// nối thêm `.dsHaptic(.restCompleted)` vào cùng đường sẽ rung đôi
// `.success`. Phase 3–5 nối call site mới phải kiểm tra chỗ nào đã có
// rung hệ thống trước khi thêm.
#if canImport(SwiftUI)
public import SwiftUI

extension SensoryFeedback {
  /// `SensoryFeedback` tương ứng với một loại rung thuần.
  public static func ds(_ feedback: DSHapticFeedback) -> SensoryFeedback {
    switch feedback {
    case .selection: .selection
    case .impact(let weight, let intensity):
      // Trọng lượng suy ra từ chữ ký `.impact(weight:intensity:)` —
      // không nêu tên kiểu lồng nhau: tên `SensoryFeedback.ImpactWeight`
      // đã dùng trước đây KHÔNG tồn tại (app-macos fail, PR #1061).
      switch weight {
      case .light: .impact(weight: .light, intensity: intensity)
      case .medium: .impact(weight: .medium, intensity: intensity)
      case .heavy: .impact(weight: .heavy, intensity: intensity)
      }
    case .success: .success
    case .error: .error
    case .warning: .warning
    case .alignment: .alignment
    }
  }
}

extension View {
  /// Rung ngữ nghĩa khi `value` đổi: tra bảng `DSHaptics` rồi phát qua
  /// `.sensoryFeedback`. Trigger phải là trạng thái SAU khi hành động xong
  /// (vd bộ đếm set đã tăng), không phải nút bấm — không rung `.success`
  /// trước khi hành động thành công.
  ///
  /// Không dùng cho rung mệnh lệnh theo timeline của Koa (đó là
  /// `KoaHapticPlayer`). UI test không được phụ thuộc vào output rung:
  /// rung không phát trên simulator.
  public func dsHaptic<Value: Equatable>(
    _ event: DSHapticEvent,
    trigger value: Value
  ) -> some View {
    sensoryFeedback(SensoryFeedback.ds(DSHaptics.feedback(for: event)), trigger: value)
  }

  /// Rung ngữ nghĩa khi `value` đổi, chỉ khi `onChange` cho phép: cùng bảng
  /// như `dsHaptic(_:trigger:)`, thêm cổng Bool (vd chỉ rung khi pha mới là
  /// `.active`, không rung mọi lần pha đổi). Tương ứng với dạng closure
  /// `sensoryFeedback(_:trigger:condition:)` của SwiftUI (nhãn là
  /// `condition:`, không phải `onChange:` — app-macos fail lần 2, PR #1061).
  public func dsHaptic<Value: Equatable>(
    _ event: DSHapticEvent,
    trigger value: Value,
    onChange: @escaping (Value, Value) -> Bool
  ) -> some View {
    sensoryFeedback(SensoryFeedback.ds(DSHaptics.feedback(for: event)), trigger: value, condition: onChange)
  }

  /// Rung ngữ nghĩa khi `value` đổi, loại rung do `onChange` chọn theo
  /// chuyển đổi (vd xoá xong → `.success`, xoá hỏng → `.error`). Dùng khi
  /// một trigger có thể cho hai loại rung khác nhau — không nối hai
  /// `.dsHaptic` lên cùng một trigger. Tương ứng với dạng closure
  /// `sensoryFeedback(trigger:)` của SwiftUI (dạng chọn feedback theo
  /// chuyển đổi), nhưng trả về loại rung ngữ nghĩa (`DSHapticFeedback`)
  /// thay vì `SensoryFeedback` thô.
  public func dsHaptic<Value: Equatable>(
    trigger value: Value,
    onChange: @escaping (Value, Value) -> DSHapticFeedback?
  ) -> some View {
    sensoryFeedback(trigger: value) { old, new in
      onChange(old, new).map { SensoryFeedback.ds($0) }
    }
  }
}
#endif
