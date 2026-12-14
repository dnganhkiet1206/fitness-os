import ASCNDCore
import ASCNDTestSupport
import Foundation
import Testing

/// Góp ý trong app (Kiệt duyệt 13/12/2026) — Lát 1.
struct FeedbackRuleTests {
  @Test func messageNeedsFiveCharactersAfterTrimming() {
    #expect(!Feedback.canSend("   abcd  "))
    #expect(Feedback.canSend("  abcde "))
    #expect(Feedback.message("  hi there \n") == "hi there")
    #expect(Feedback.message(String(repeating: "a", count: 2500)).count == Feedback.maxLength)
  }

  /// Thư mục đầu là id người dùng — đúng điều policy storage và CHECK của bảng đòi.
  @Test func screenshotPathIsInTheUsersFolder() {
    #expect(Feedback.screenshotPath(userId: "U-1", id: "AB") == "u-1/ab.jpg")
  }

  @Test func entryIsOneAppFeedbackRow() {
    let device = Feedback.Device(appVersion: "1.0 (42)", os: "iOS 26.1", model: "iPhone17,1", locale: "vi")
    let e = Feedback.entry(
      id: "F1", userId: "u", kind: .metric, message: "  Calo sai rồi  ", screen: "nutrition",
      metric: .init(name: "kcal", shown: "0", expected: "520"), screenshotPath: nil, device: device,
      createdAt: EpochMillis(1000))
    #expect(e.id == "f1" && e.kind == Feedback.outboxKind && e.userId == "u")
    #expect(e.payload["id"]?.stringValue == "f1")
    #expect(e.payload["user_id"]?.stringValue == "u")
    #expect(e.payload["kind"]?.stringValue == "metric")
    #expect(e.payload["message"]?.stringValue == "Calo sai rồi")
    #expect(e.payload["metric"]?.stringValue == "kcal")
    #expect(e.payload["shown_value"]?.stringValue == "0")
    #expect(e.payload["expected_value"]?.stringValue == "520")
    #expect(e.payload["screenshot_path"] == .null)
    #expect(e.payload["device"]?.stringValue == "iPhone17,1")
    // Không bao giờ tự đặt trạng thái: policy INSERT đòi `status = 'new'` (mặc định của cột).
    #expect(e.payload["status"] == nil && e.payload["admin_note"] == nil)
  }

  @Test func optionalFieldsAreCutToTheirColumnLimits() {
    let device = Feedback.Device(appVersion: "", os: "iOS", model: "m", locale: String(repeating: "x", count: 50))
    let e = Feedback.entry(
      id: "a", userId: "u", kind: .idea, message: "Một ý tưởng", screen: String(repeating: "s", count: 200),
      screenshotPath: nil, device: device, createdAt: EpochMillis(0))
    #expect(e.payload["screen"]?.stringValue?.count == 80)
    #expect(e.payload["locale"]?.stringValue?.count == 20)
    #expect(e.payload["app_version"] == .null)
  }
}

private actor FeedbackOutbox: PlanWriteStore {
  var entries: [OutboxEntry] = []
  var fail = false
  func setFail() { fail = true }
  func enqueue(_ es: [OutboxEntry]) async throws {
    if fail { throw CancellationError() }
    for e in es where !entries.contains(where: { $0.id == e.id }) { entries.append(e) }
  }
  func pending(userId: String) async throws -> [OutboxEntry] { entries.filter { $0.userId == userId } }
}

private actor Uploads: FeedbackScreenshotUploader {
  var paths: [String] = []
  var fail = false
  func setFail() { fail = true }
  func upload(path: String, jpeg: Data) async throws {
    if fail { throw URLError(.notConnectedToInternet) }
    paths.append(path)
  }
}

@MainActor
private struct FeedbackSenderTests {
  let outbox = FeedbackOutbox()
  let uploads = Uploads()
  let device = Feedback.Device(appVersion: "1.0", os: "iOS 26", model: "iPhone", locale: "en")

  func sender(_ onEnqueued: @escaping @MainActor (OutboxEntry) -> Void = { _ in }) -> FeedbackSender {
    FeedbackSender(
      userId: "u", store: outbox, uploader: uploads, clock: ManualClock(EpochMillis(5)),
      makeId: { "id-1" }, onEnqueued: onEnqueued)
  }

  @Test func onlineUploadsTheScreenshotThenQueuesTheRow() async {
    var kicked = 0
    let out = await sender({ _ in kicked += 1 }).send(
      kind: .problem, message: "Vòng calo nhảy", screen: "nutrition", screenshot: Data([1, 2]), online: true,
      device: device)
    #expect(out == .queued(screenshot: true))
    #expect(await uploads.paths == ["u/id-1.jpg"])
    let rows = await outbox.entries
    #expect(rows.count == 1 && rows[0].payload["screenshot_path"]?.stringValue == "u/id-1.jpg")
    #expect(kicked == 1)
  }

  /// Mất mạng: không thử tải ảnh, báo cáo vẫn vào hàng đợi.
  @Test func offlineQueuesWithoutTheScreenshot() async {
    let out = await sender().send(
      kind: .problem, message: "Vòng calo nhảy", screen: nil, screenshot: Data([1]), online: false, device: device)
    #expect(out == .queued(screenshot: false))
    #expect(await uploads.paths.isEmpty)
    #expect(await outbox.entries.first?.payload["screenshot_path"] == .null)
  }

  /// Ảnh tải hỏng không chặn báo cáo.
  @Test func failedUploadStillSendsTheText() async {
    await uploads.setFail()
    let out = await sender().send(
      kind: .idea, message: "Thêm chế độ tối", screen: nil, screenshot: Data([1]), online: true, device: device)
    #expect(out == .queued(screenshot: false))
    #expect(await outbox.entries.count == 1)
  }

  @Test func oversizedScreenshotIsLeftOut() async {
    let big = Data(count: Feedback.maxScreenshotBytes + 1)
    let out = await sender().send(
      kind: .problem, message: "Ảnh quá lớn", screen: nil, screenshot: big, online: true, device: device)
    #expect(out == .queued(screenshot: false))
    #expect(await uploads.paths.isEmpty)
  }

  @Test func tooShortSendsNothing() async {
    let out = await sender().send(
      kind: .problem, message: " ab ", screen: nil, screenshot: nil, online: true, device: device)
    #expect(out == .tooShort)
    #expect(await outbox.entries.isEmpty)
  }

  @Test func localQueueFailureIsReported() async {
    await outbox.setFail()
    var kicked = 0
    let out = await sender({ _ in kicked += 1 }).send(
      kind: .problem, message: "Không lưu được", screen: nil, screenshot: nil, online: true, device: device)
    #expect(out == .failed && kicked == 0)
  }
}
