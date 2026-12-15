#if DEBUG
  import ASCNDCore
  import Foundation

  /// Trả lời giả của `scan-food` / `ai-meal-suggest` / ước lượng của `ai-log-parse` — CHỈ bản Debug, chỉ khi
  /// mở app với `ASCND_FAKE_AI=1` (xem `AppServices.makeEdgeCaller`). Để chụp
  /// và thử giao diện khi project Supabase chưa deploy edge function.
  struct FakeAIEdgeCaller: EdgeCaller {
    func call(_ fn: EdgeFunction.Name, body: [String: JSONValue], operationID: UUID) async throws(EdgeFunction.Failure) -> JSONValue? {
      try? await Task.sleep(for: .seconds(1.2))
      switch fn {
      case .scanFood:
        // Có lời sửa ("note") thì trả bản đã sửa, để thử vòng "Nói thêm cho AI".
        let corrected = body["note"] != nil
        return .object([
          "items": .array([
            corrected
              ? item("Cơm gạo lứt", 170, serving: 120, p: 4, c: 36, f: 1.4, portion: "½ bát", sure: "high")
              : item("Cơm trắng", 260, serving: 200, p: 5, c: 57, f: 0.6, portion: "1 bát", sure: "high"),
            item("Gà nướng mật ong", 320, serving: 150, p: 34, c: 9, f: 16, portion: "1 đùi", sure: "medium"),
            item("Rau muống xào tỏi", 90, serving: 120, p: 3, c: 6, f: 6, portion: "1 đĩa nhỏ", sure: "low"),
          ])
        ])
      case .mealSuggest:
        return .object([
          "suggestions": .array([
            suggestion("Bún gà xé phay", 480, p: 36, c: 58, f: 10, prep: 20, ["bún", "ức gà", "hành tây", "rau răm"]),
            suggestion("Cá hồi áp chảo, khoai lang", 560, p: 38, c: 42, f: 24, prep: 25, ["cá hồi", "khoai lang", "măng tây"]),
            suggestion("Salad đậu phụ mè rang", 390, p: 22, c: 28, f: 20, prep: 10, ["đậu phụ", "xà lách", "mè rang", "dưa leo"]),
          ])
        ])
      case .logParse where body["mode"] == .string("estimate"):
        // "Tự nhập món" (14/12): câu chung chung → unclear, còn lại một ước lượng cố định.
        let text = (body["text"]?.stringValue ?? "").lowercased()
        let vague = ["bữa trưa", "bữa tối", "đồ ăn", "món ngon", "ăn vặt", "lunch", "something"]
        if vague.contains(where: { text.contains($0) }) || text.count < 4 {
          return .object(["mode": .string("estimate"), "status": .string("unclear")])
        }
        return .object([
          "mode": .string("estimate"), "status": .string("ok"), "name": .string("Phở bò tái"),
          "portion": .string("1 tô vừa (~500 g)"), "kcal": .number(450), "protein_g": .number(29),
          "carbs_g": .number(55), "fat_g": .number(12),
        ])
      default:
        throw .notDeployed
      }
    }

    private func item(
      _ name: String, _ kcal: Double, serving: Double, p: Double, c: Double, f: Double, portion: String, sure: String
    ) -> JSONValue {
      .object([
        "food_name": .string(name), "kcal": .number(kcal), "serving_g": .number(serving), "protein_g": .number(p),
        "carbs_g": .number(c), "fat_g": .number(f), "fiber_g": .number(2), "portion_desc": .string(portion),
        "confidence": .string(sure),
      ])
    }

    private func suggestion(
      _ name: String, _ kcal: Double, p: Double, c: Double, f: Double, prep: Double, _ ingredients: [String]
    ) -> JSONValue {
      .object([
        "name": .string(name), "description": .string("Nhiều đạm, vừa phần kcal còn lại."), "kcal": .number(kcal),
        "protein_g": .number(p), "carbs_g": .number(c), "fat_g": .number(f),
        "ingredients": .array(ingredients.map { .string($0) }), "prep_time_min": .number(prep),
      ])
    }
  }
#endif
