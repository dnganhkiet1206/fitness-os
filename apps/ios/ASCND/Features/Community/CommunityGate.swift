/// Khoá lối vào Cộng đồng (Kiệt 30/11, popup báo cáo số 2: "Khoá đường dẫn vào chỉ để biểu tượng đang phát triển, chỉ
/// mở cho dev"). Bản Debug (dev) mở như cũ; bản Release chỉ còn một dòng "đang phát triển" không bấm được, không đường
/// dẫn sâu, không thông báo nền. Code và dữ liệu Cộng đồng giữ nguyên (đóng băng 29/11, luật không xoá).
enum CommunityGate {
  static var isOpen: Bool {
    #if DEBUG
      true
    #else
      false
    #endif
  }
}
