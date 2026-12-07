import '../models/food_detection.dart';

/// Mức độ năng lượng / lành mạnh của món ăn.
enum HealthTier { lowCalorie, balanced, highEnergy }

/// Kết quả đánh giá sức khỏe và quy đổi vận động offline.
class HealthAdvice {
  final HealthTier tier;
  final String tierLabelVi;
  final int briskWalkMinutes;
  final int joggingMinutes;
  final String recommendationVi;

  const HealthAdvice({
    required this.tier,
    required this.tierLabelVi,
    required this.briskWalkMinutes,
    required this.joggingMinutes,
    required this.recommendationVi,
  });
}

/// Bộ phân tích sức khỏe & quy đổi vận động offline (không cần mạng).
class HealthAdvisor {
  const HealthAdvisor._();

  static HealthAdvice evaluateSingle(
    NutritionInfo nutrition, {
    double servings = 1.0,
  }) {
    final HealthTier tier;
    final String tierLabel;

    if (nutrition.calories < 100) {
      tier = HealthTier.lowCalorie;
      tierLabel = 'Ít calo';
    } else if (nutrition.calories < 260 && nutrition.fat < 12) {
      tier = HealthTier.balanced;
      tierLabel = 'Cân bằng';
    } else {
      tier = HealthTier.highEnergy;
      tierLabel = 'Giàu năng lượng';
    }

    final totalCal = nutrition.calories * servings;
    final walkMin = totalCal > 0 ? (totalCal / 4.5).round().clamp(1, 999) : 0;
    final jogMin = totalCal > 0 ? (totalCal / 9.5).round().clamp(1, 999) : 0;

    final String recommendation;
    switch (tier) {
      case HealthTier.highEnergy:
        recommendation =
            'Tương đương ~$walkMin phút đi bộ nhanh — nên kết hợp thêm rau xanh (Bông cải xanh / Cà rốt) và kiểm soát khẩu phần.';
      case HealthTier.balanced:
        recommendation =
            'Tương đương ~$walkMin phút đi bộ nhanh — bữa ăn cân bằng, có thể kết hợp thêm trái cây tươi (Táo / Cam) để bổ sung vitamin.';
      case HealthTier.lowCalorie:
        recommendation =
            'Tương đương ~$walkMin phút đi bộ nhanh — lựa chọn ít calo, giàu chất xơ và vitamin, rất phù hợp kiểm soát cân nặng.';
    }

    return HealthAdvice(
      tier: tier,
      tierLabelVi: tierLabel,
      briskWalkMinutes: walkMin,
      joggingMinutes: jogMin,
      recommendationVi: recommendation,
    );
  }

  static HealthAdvice? evaluateMeal(List<DetectionResult> detections) {
    final withNutrition =
        detections.where((d) => d.nutrition != null).toList(growable: false);
    if (withNutrition.isEmpty) return null;
    if (withNutrition.length == 1) {
      return evaluateSingle(withNutrition.first.nutrition!);
    }

    final totalCal = withNutrition.fold<double>(
      0,
      (sum, d) => sum + d.nutrition!.calories,
    );
    final totalFat = withNutrition.fold<double>(
      0,
      (sum, d) => sum + d.nutrition!.fat,
    );

    final hasHighEnergy = withNutrition.any(
          (d) => evaluateSingle(d.nutrition!).tier == HealthTier.highEnergy,
        ) ||
        totalCal >= 300 ||
        totalFat >= 14;

    final HealthTier tier;
    final String tierLabel;
    if (hasHighEnergy) {
      tier = HealthTier.highEnergy;
      tierLabel = 'Giàu năng lượng';
    } else if (totalCal >= 120) {
      tier = HealthTier.balanced;
      tierLabel = 'Cân bằng';
    } else {
      tier = HealthTier.lowCalorie;
      tierLabel = 'Ít calo';
    }

    final walkMin = totalCal > 0 ? (totalCal / 4.5).round().clamp(1, 999) : 0;
    final jogMin = totalCal > 0 ? (totalCal / 9.5).round().clamp(1, 999) : 0;

    final String recommendation;
    switch (tier) {
      case HealthTier.highEnergy:
        recommendation =
            'Tổng khẩu phần tương đương ~$walkMin phút đi bộ nhanh — nên kết hợp thêm rau xanh (Bông cải xanh / Cà rốt) và hạn chế đồ ngọt.';
      case HealthTier.balanced:
        recommendation =
            'Tổng khẩu phần tương đương ~$walkMin phút đi bộ nhanh — bữa ăn hài hòa năng lượng, rất tốt để duy trì vóc dáng.';
      case HealthTier.lowCalorie:
        recommendation =
            'Tổng khẩu phần tương đương ~$walkMin phút đi bộ nhanh — nhẹ bụng, ít calo và giàu vitamin.';
    }

    return HealthAdvice(
      tier: tier,
      tierLabelVi: tierLabel,
      briskWalkMinutes: walkMin,
      joggingMinutes: jogMin,
      recommendationVi: recommendation,
    );
  }
}
