import Foundation
import Testing

@testable import ASCNDCore

/// Numbers below were measured with Apple Vision on sample photos (23 Dec 2026), not invented.
struct BodyPhotoScreenTests {
  typealias S = BodyCheck.PhotoSignals
  typealias F = BodyCheck.PhotoSignals.Figure

  @Test func realPeopleWithAWholeTorsoAreSent() {
    // Người đứng ở bãi biển, vận động viên thể hình trên sân khấu, tự chụp trước gương (máy không thấy khớp).
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.69, hips: 0.50, height: 0.90)], person: 0.87)) == nil)
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.70, hips: 0.33, height: 0.93)], person: 0.94)) == nil)
    #expect(BodyCheck.screen(S(face: 0.2, person: 0.46)) == nil)
  }

  @Test func drawingsStatuesAndRendersAreRefused() {
    for drawn in [0.92, 0.88, 0.83] { #expect(BodyCheck.screen(S(drawn: drawn)) == .notReal) }
    #expect(BodyCheck.screen(S(person: 0.21, model: 0.83)) == .notReal)
    #expect(BodyCheck.screen(S(model: 0.61)) == .notReal)
    #expect(BodyCheck.screen(S(person: 0.47, model: 0.21)) == .notReal)  // tượng bán thân
    // Người thật đứng cạnh một bức tranh.
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.7, hips: 0.6, height: 0.8)], person: 0.9, drawn: 0.4)) == nil)
    // Hình 3D của chính app: đủ khớp, nhưng không phải người thật.
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.89, hips: 0.84, height: 0.3)], person: 0.16)) == .notReal)
  }

  @Test func otherPhotosSayWhatIsMissing() {
    #expect(BodyCheck.screen(S()) == .noPerson)
    #expect(BodyCheck.screen(S(person: 0.14, jacket: 0.69)) == .noPerson)  // áo khoác treo, không có người
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.38, hips: 0, height: 0.8)], person: 0.55)) == .partial)
    #expect(BodyCheck.screen(S(face: 0.5, person: 0.9)) == .partial)
    #expect(BodyCheck.screen(S(figures: [F(shoulders: 0.72, hips: 0.33, height: 0.78)], person: 0.81, jacket: 0.24)) == .covered)
    let two = [F(shoulders: 0.7, hips: 0.6, height: 0.8), F(shoulders: 0.7, hips: 0.6, height: 0.7)]
    #expect(BodyCheck.screen(S(figures: two, person: 0.9)) == .manyPeople)
    // Người đi ngang phía xa không tính.
    let passer = [two[0], F(shoulders: 0.4, hips: 0.4, height: 0.2)]
    #expect(BodyCheck.screen(S(figures: passer, person: 0.9)) == nil)
  }

  /// Máy không dò được dáng người thì chỉ dùng những gì chắc: tranh vẽ vẫn bị chặn, người thật vẫn được gửi đi.
  @Test func withoutBodyJointsOnlyTheClearCasesAreRefused() {
    #expect(BodyCheck.screen(S(figures: nil, drawn: 0.83)) == .notReal)
    #expect(BodyCheck.screen(S(figures: nil, person: 0.05)) == .noPerson)
    #expect(BodyCheck.screen(S(figures: nil, face: 0.5, person: 0.9)) == nil)
  }

  @Test func serverReasonsMatchByName() {
    #expect(BodyCheck.Rejection(serverReason: "not_real") == .notReal)
    #expect(BodyCheck.Rejection(serverReason: "covered") == .covered)
    #expect(BodyCheck.Rejection(serverReason: nil) == .unclear)
    #expect(BodyCheck.Rejection(serverReason: "something new") == .unclear)
    // Đúng bộ tên của `supabase/functions/body-check/clamp.ts`.
    #expect(Set(BodyCheck.Rejection.allCases.map(\.rawValue)) == ["not_real", "no_person", "many_people", "partial", "covered", "unclear"])
  }
}
