/// Internal load of a session by session-RPE: RPE × total reps; sessions that cannot be measured are
/// excluded.
///
/// Tải nội sinh của một buổi theo phương pháp session-RPE — `lib/session-load.ts`
/// @ fac9ac2, nguyên văn.
///
/// `RPE × tổng rep` của set làm việc (bỏ khởi động, như `volumeLoad`).
/// Buổi không đo được (RPE ngoài 1…10, không có rep làm việc — bài nhập từ
/// đồng hồ có `sets` rỗng) là `nil`, và bị bỏ khỏi CẢ HAI vế của ACWR chứ
/// không tính là buổi tốn 0. Cardio không được quy đổi thời lượng/calo thành
/// tải này.
/// Nguồn `session_rpe` không đồng nhất: ManualLog là RPE cả buổi người dùng
/// chọn; buổi theo kế hoạch là RPE set cao nhất, và set chưa chỉnh dùng
/// `plannedRpe`. Vì vậy đây là proxy tải nội sinh, không phải luôn là cảm
/// nhận thực tế sau buổi.
public enum SessionLoad {
  public static let rpeMin: Double = 1
  public static let rpeMax: Double = 10

  /// `totalReps`: cộng `reps` hữu hạn > 0 của set làm việc (`"8"` tính,
  /// `"45s"` không; `warmup: true` bị bỏ).
  public static func totalReps(_ sets: JSONValue?) -> Double {
    guard case .array(let list)? = sets else { return 0 }
    var n = 0.0
    for s in list where s["warmup"] != .bool(true) {
      let r = JS.number(s["reps"])
      if r.isFinite, r > 0 { n += r }
    }
    return n
  }

  /// `sessionLoad`.
  public static func load(rpe: JSONValue?, sets: JSONValue?) -> Double? {
    let r = JS.number(rpe)
    guard r.isFinite, r >= rpeMin, r <= rpeMax else { return nil }
    let reps = totalReps(sets)
    guard reps > 0 else { return nil }
    return r * reps
  }

  /// Whether a session row's `session_rpe` is effort the athlete actually
  /// reported (`actual` set RPE or a `self_reported` session rating), as
  /// opposed to a `planned` target or an unknown legacy value. This is the
  /// single provenance predicate: any consumer that treats `session_rpe` as
  /// perceived effort must gate on it (WRK-01).
  ///
  /// `planned` là RPE mục tiêu tự sinh, hàng cũ thiếu nguồn là chưa xác minh —
  /// cả hai đều không phải cảm nhận người dùng báo, không bao giờ được nâng
  /// cấp lặng lẽ thành feedback thật.
  public static func isReportedEffort(_ session: JSONValue) -> Bool {
    guard let source = session["session_rpe_source"]?.stringValue else { return false }
    return source == "actual" || source == "self_reported"
  }

  public static func load(_ session: JSONValue) -> Double? {
    // Older rows and planned RPE are not perceived effort. Exclude them rather
    // than pretending a target value was reported by the athlete.
    guard isReportedEffort(session) else { return nil }
    return load(rpe: session["session_rpe"], sets: session["sets"])
  }

  /// `loadWindow`: tổng tải của các buổi đo được.
  public static func window(_ sessions: [JSONValue]) -> Double {
    sessions.reduce(0) { $0 + (load($1) ?? 0) }
  }
}
