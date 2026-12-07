/// Hồ sơ thể trạng và mục tiêu Calo cá nhân hóa theo BMI & TDEE (Mifflin-St Jeor).
class UserNutritionProfile {
  final double heightCm;
  final double weightKg;
  final int age;
  final String gender; // 'male' | 'female'
  final String activityLevel; // 'sedentary' | 'light' | 'moderate' | 'active'
  final String goal; // 'lose' | 'maintain' | 'gain'

  const UserNutritionProfile({
    this.heightCm = 165.0,
    this.weightKg = 58.0,
    this.age = 21,
    this.gender = 'female',
    this.activityLevel = 'light',
    this.goal = 'maintain',
  });

  double get bmi {
    final hM = heightCm / 100.0;
    return hM > 0 ? weightKg / (hM * hM) : 0.0;
  }

  String get bmiCategoryVi {
    final value = bmi;
    if (value < 18.5) return 'Thiếu cân';
    if (value < 25.0) return 'Bình thường';
    if (value < 30.0) return 'Thừa cân';
    return 'Béo phì';
  }

  /// Tính BMR theo công thức Mifflin-St Jeor.
  double get bmr {
    final base = 10.0 * weightKg + 6.25 * heightCm - 5.0 * age;
    return gender == 'male' ? base + 5.0 : base - 161.0;
  }

  double get activityMultiplier {
    switch (activityLevel) {
      case 'sedentary':
        return 1.2;
      case 'moderate':
        return 1.55;
      case 'active':
        return 1.725;
      case 'light':
      default:
        return 1.375;
    }
  }

  double get tdee => bmr * activityMultiplier;

  double get dailyCalorieGoal {
    switch (goal) {
      case 'lose':
        return (tdee - 400.0).clamp(1200.0, 4500.0);
      case 'gain':
        return (tdee + 400.0).clamp(1200.0, 4500.0);
      case 'maintain':
      default:
        return tdee.clamp(1200.0, 4500.0);
    }
  }

  double get proteinGoalG => (dailyCalorieGoal * 0.25) / 4.0;
  double get carbsGoalG => (dailyCalorieGoal * 0.50) / 4.0;
  double get fatGoalG => (dailyCalorieGoal * 0.25) / 9.0;

  String get goalLabelVi {
    switch (goal) {
      case 'lose':
        return 'Giảm cân';
      case 'gain':
        return 'Tăng cân';
      case 'maintain':
      default:
        return 'Giữ dáng';
    }
  }

  UserNutritionProfile copyWith({
    double? heightCm,
    double? weightKg,
    int? age,
    String? gender,
    String? activityLevel,
    String? goal,
  }) {
    return UserNutritionProfile(
      heightCm: heightCm ?? this.heightCm,
      weightKg: weightKg ?? this.weightKg,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      activityLevel: activityLevel ?? this.activityLevel,
      goal: goal ?? this.goal,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'height_cm': heightCm,
      'weight_kg': weightKg,
      'age': age,
      'gender': gender,
      'activity_level': activityLevel,
      'goal': goal,
    };
  }

  factory UserNutritionProfile.fromMap(Map<String, dynamic> map) {
    return UserNutritionProfile(
      heightCm: (map['height_cm'] as num?)?.toDouble() ?? 165.0,
      weightKg: (map['weight_kg'] as num?)?.toDouble() ?? 58.0,
      age: (map['age'] as num?)?.toInt() ?? 21,
      gender: (map['gender'] as String?) ?? 'female',
      activityLevel: (map['activity_level'] as String?) ?? 'light',
      goal: (map['goal'] as String?) ?? 'maintain',
    );
  }
}

/// Tổng hợp Calo của một ngày dùng cho biểu đồ 7 ngày.
class DailyCalorieSummary {
  final DateTime date;
  final double calories;

  const DailyCalorieSummary({
    required this.date,
    required this.calories,
  });
}
