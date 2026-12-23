import SwiftUI

/// Tấm "Mục tiêu tính thế nào?" (#527), mở từ thẻ calo của trang Dinh dưỡng. Các con số trong lời văn là của
/// `FitnessCalc`: −20 % / +10 % / +5 %, sàn 1.200 / 1.500 kcal, béo 25 %, xơ 14 g mỗi 1.000 kcal.
struct NutritionExplainerSheet: View {
  var body: some View {
    ExplainerPage(title: String(localized: "nc.howTarget"), lede: String(localized: "nx.lede")) {
      ExplainerTerm(String(localized: "nx.target.term"), String(localized: "nx.target.body"))
      ExplainerTerm(String(localized: "nx.macros.term"), String(localized: "nx.macros.body"))
      ExplainerTerm(String(localized: "nx.training.term"), String(localized: "nx.training.body"))
      ExplainerTerm(String(localized: "nx.wrong.term"), String(localized: "nx.wrong.body"))
    }
  }
}
