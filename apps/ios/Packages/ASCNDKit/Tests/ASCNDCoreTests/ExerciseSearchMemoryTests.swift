@testable import ASCNDCore
import Foundation
import Testing

/// Kho giả trong bộ nhớ.
private final class MemoryStore: ExerciseSearchMemoryStore, @unchecked Sendable {
  private let lock = NSLock()
  private var data: [String: Data] = [:]
  func load(userId: String) -> Data? { lock.withLock { data[userId] } }
  func save(userId: String, _ d: Data) { lock.withLock { data[userId] = d } }
}

@MainActor
struct ExerciseSearchMemoryTests {
  @Test func recentIsNewestFirstDedupedAndCapped() {
    let m = ExerciseSearchMemory(userId: "U1", store: MemoryStore())
    m.recordSearch("squat")
    m.recordSearch("bench")
    m.recordSearch("  Squát ")  // cùng khoá với "squat": lên đầu, giữ cách viết mới
    #expect(m.recent == ["Squát", "bench"])
    for i in 0..<20 { m.recordSearch("curl \(i)") }
    #expect(m.recent.count == ExerciseSearchMemory.recentLimit)
    m.recordSearch("   ")
    m.recordSearch("the a")  // chỉ từ nối: không ghi
    #expect(m.recent.first == "curl 19")
  }

  @Test func persistsPerUserAndClears() {
    let store = MemoryStore()
    let a = ExerciseSearchMemory(userId: "A", store: store)
    a.recordPick(query: "squat", exerciseName: "Barbell Squat")
    let again = ExerciseSearchMemory(userId: "a", store: store)
    #expect(again.recent == ["squat"])
    #expect(again.picks(for: "squat") == [PersonalRecords.exerciseKey("Barbell Squat"): 1])
    #expect(ExerciseSearchMemory(userId: "B", store: store).recent.isEmpty)
    again.clear()
    #expect(ExerciseSearchMemory(userId: "A", store: store).recent.isEmpty)
  }

  /// Gõ dở ("squ") hay gõ dài hơn ("bench press") vẫn nhớ lựa chọn của lần tìm trước.
  @Test func picksMatchByPrefixBothWays() {
    let m = ExerciseSearchMemory(userId: "u", store: MemoryStore())
    m.recordPick(query: "squat", exerciseName: "Front Barbell Squat")
    m.recordPick(query: "bench", exerciseName: "Dumbbell Bench Press")
    #expect(m.picks(for: "squ")[PersonalRecords.exerciseKey("Front Barbell Squat")] == 1)
    #expect(m.picks(for: "bench press")[PersonalRecords.exerciseKey("Dumbbell Bench Press")] == 1)
    #expect(m.picks(for: "curl").isEmpty)
  }

  /// Bài đã chọn sau khi tìm lên đầu ở lần tìm sau — nhưng không kéo bài không khớp vào.
  @Test func pickedExerciseRisesToTop() {
    let before = RealLibrary.top("squat", 1)
    #expect(before != ["Front Barbell Squat"])
    let m = ExerciseSearchMemory(userId: "u", store: MemoryStore())
    m.recordPick(query: "squat", exerciseName: "Front Barbell Squat")
    let after = ExerciseSearch.rank(RealLibrary.all, query: "squat", picks: m.picks(for: "squat"))
    #expect(after.first?.name == "Front Barbell Squat")
    m.recordPick(query: "squat", exerciseName: "Bench Press")
    let stray = ExerciseSearch.rank(RealLibrary.all, query: "squat", picks: m.picks(for: "squat"))
    #expect(!stray.contains { $0.name == "Bench Press" })
  }
}

/// "Có phải bạn muốn…" trên thư viện thật.
struct ExerciseCorrectionTests {
  /// Gõ sai nặng (ngoài ngân sách của bộ tìm thường) → không ra gì → sửa ra đúng bài.
  @Test func heavyTyposAreCorrected() {
    let cases: [(String, String)] = [
      ("squaat", "Barbell Squat"),  // thừa chữ
      ("dedlif", "Deadlift"),  // thiếu hai chữ
      ("bech pres", "Bench Press"),
      ("lat puldwn", "Lat Pulldown"),
      ("hamer crul", "Hammer Curls"),
      ("đelif", "Deadlift"),  // bàn phím Telex: "dedlif" thành "đelif" (simulator 29/11)
      ("delif", "Deadlift"),  // thiếu nhiều chữ: dãy con, cùng chữ đầu
      ("squt", "Barbell Squat"),
    ]
    for (typed, want) in cases {
      guard let fixed = ExerciseSearch.correction(typed, in: RealLibrary.all) else {
        Issue.record("không sửa được \(typed)")
        continue
      }
      let names = ExerciseSearch.rank(RealLibrary.all, query: fixed).prefix(5).map(\.name)
      #expect(names.contains(want), "\(typed) → \(fixed) → \(names)")
    }
  }

  @Test func correctWordsAreLeftAlone() {
    #expect(ExerciseSearch.correction("bench press", in: RealLibrary.all) == nil)
    #expect(ExerciseSearch.correction("squ", in: RealLibrary.all) == nil)  // đang gõ dở
    #expect(ExerciseSearch.correction("xq", in: RealLibrary.all) == nil)  // quá ngắn để đoán
  }
}
