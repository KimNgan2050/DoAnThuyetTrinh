import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';
import '../theme/app_theme.dart';

/// Bottom sheet cài đặt thông số cơ thể và mục tiêu Calo theo BMI / TDEE.
class GoalSettingsSheet extends StatefulWidget {
  final UserNutritionProfile initialProfile;

  const GoalSettingsSheet({
    super.key,
    required this.initialProfile,
  });

  @override
  State<GoalSettingsSheet> createState() => _GoalSettingsSheetState();
}

class _GoalSettingsSheetState extends State<GoalSettingsSheet> {
  static const _activities = [
    ('sedentary', 'Ít vận động'),
    ('light', 'Nhẹ'),
    ('moderate', 'Vừa'),
    ('active', 'Nhiều'),
  ];

  static const _goals = [
    ('lose', 'Giảm cân'),
    ('maintain', 'Giữ dáng'),
    ('gain', 'Tăng cân'),
  ];

  late UserNutritionProfile _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.initialProfile;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Cài đặt mục tiêu Calo',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.lavender,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'BMI: ${_profile.bmi.toStringAsFixed(1)} • ${_profile.bmiCategoryVi}',
                          style: const TextStyle(
                            color: AppColors.inkDark,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'TDEE: ${_profile.tdee.toStringAsFixed(0)} kcal',
                          style: TextStyle(
                            color: AppColors.inkDark.withValues(alpha: 0.78),
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Mục tiêu ngày: ${_profile.dailyCalorieGoal.toStringAsFixed(0)} kcal',
                      style: const TextStyle(
                        color: AppColors.inkDark,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Giới tính',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _ChoicePill(
                      label: 'Nam',
                      selected: _profile.gender == 'male',
                      onTap: () => setState(
                        () => _profile = _profile.copyWith(gender: 'male'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _ChoicePill(
                      label: 'Nữ',
                      selected: _profile.gender == 'female',
                      onTap: () => setState(
                        () => _profile = _profile.copyWith(gender: 'female'),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SliderField(
                label: 'Chiều cao',
                valueLabel: '${_profile.heightCm.round()} cm',
                value: _profile.heightCm.clamp(130.0, 210.0),
                min: 130,
                max: 210,
                divisions: 80,
                onChanged: (v) => setState(
                  () => _profile = _profile.copyWith(heightCm: v.roundToDouble()),
                ),
              ),
              _SliderField(
                label: 'Cân nặng',
                valueLabel: '${_profile.weightKg.round()} kg',
                value: _profile.weightKg.clamp(35.0, 140.0),
                min: 35,
                max: 140,
                divisions: 105,
                onChanged: (v) => setState(
                  () => _profile = _profile.copyWith(weightKg: v.roundToDouble()),
                ),
              ),
              _SliderField(
                label: 'Độ tuổi',
                valueLabel: '${_profile.age} tuổi',
                value: _profile.age.toDouble().clamp(12.0, 80.0),
                min: 12,
                max: 80,
                divisions: 68,
                onChanged: (v) => setState(
                  () => _profile = _profile.copyWith(age: v.round()),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Mức độ vận động',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _activities.map((entry) {
                  final selected = _profile.activityLevel == entry.$1;
                  return ChoiceChip(
                    label: Text(entry.$2),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.surfaceElevated,
                    labelStyle: TextStyle(
                      color: selected ? Colors.white : AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide.none,
                    onSelected: (_) => setState(
                      () => _profile = _profile.copyWith(activityLevel: entry.$1),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text(
                'Mục tiêu',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < _goals.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _ChoicePill(
                        label: _goals[i].$2,
                        selected: _profile.goal == _goals[i].$1,
                        onTap: () => setState(
                          () => _profile = _profile.copyWith(goal: _goals[i].$1),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_profile),
                  child: const Text('Lưu mục tiêu'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SliderField extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _SliderField({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(
                color: AppColors.lavender,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _ChoicePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
