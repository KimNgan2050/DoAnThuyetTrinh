import 'dart:ui';

/// Kết quả nhận diện một đối tượng thực phẩm từ mô hình RT-DETR.
class DetectionResult {
  /// Tọa độ chuẩn hóa [0.0, 1.0] theo thứ tự left, top, right, bottom.
  final Rect normalizedBox;
  final int classId;
  final String label;
  final double confidence;
  final NutritionInfo? nutrition;

  const DetectionResult({
    required this.normalizedBox,
    required this.classId,
    required this.label,
    required this.confidence,
    this.nutrition,
  });

  String get displayName => nutrition?.nameVi ?? label;
}

/// Thông tin dinh dưỡng chuẩn cho mỗi loại thực phẩm.
class NutritionInfo {
  final String id;
  final String nameVi;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final String unit;

  const NutritionInfo({
    required this.id,
    required this.nameVi,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.unit,
  });

  factory NutritionInfo.fromJson(String id, Map<String, dynamic> json) {
    return NutritionInfo(
      id: id,
      nameVi: json['name_vi'] as String? ?? id,
      calories: (json['calories'] as num?)?.toDouble() ?? 0,
      protein: (json['protein'] as num?)?.toDouble() ?? 0,
      carbs: (json['carbs'] as num?)?.toDouble() ?? 0,
      fat: (json['fat'] as num?)?.toDouble() ?? 0,
      unit: json['unit'] as String? ?? '100g',
    );
  }
}

/// Bản ghi nhật ký ăn uống lưu trong SQLite.
class MealLogEntry {
  final int? id;
  final String foodKey;
  final String foodName;
  final String mealType;
  final double servings;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final DateTime createdAt;

  const MealLogEntry({
    this.id,
    required this.foodKey,
    required this.foodName,
    required this.mealType,
    required this.servings,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'food_key': foodKey,
      'food_name': foodName,
      'meal_type': mealType,
      'servings': servings,
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'created_at': createdAt.toIso8601String(),
    };
  }

  factory MealLogEntry.fromMap(Map<String, dynamic> map) {
    return MealLogEntry(
      id: map['id'] as int?,
      foodKey: map['food_key'] as String,
      foodName: map['food_name'] as String,
      mealType: map['meal_type'] as String,
      servings: (map['servings'] as num).toDouble(),
      calories: (map['calories'] as num).toDouble(),
      protein: (map['protein'] as num).toDouble(),
      carbs: (map['carbs'] as num).toDouble(),
      fat: (map['fat'] as num).toDouble(),
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
