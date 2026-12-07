import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../services/health_advisor.dart';
import '../theme/app_theme.dart';
import 'health_advice_card.dart';

/// Bottom sheet chọn bữa ăn và khẩu phần trước khi lưu món vào nhật ký.
class SaveMealSheet extends StatefulWidget {
  final DetectionResult detection;
  final String initialMealType;

  const SaveMealSheet({
    super.key,
    required this.detection,
    this.initialMealType = 'Bữa chính',
  });

  @override
  State<SaveMealSheet> createState() => _SaveMealSheetState();
}

class _SaveMealSheetState extends State<SaveMealSheet> {
  static const _mealTypes = [
    'Bữa sáng',
    'Bữa trưa',
    'Bữa tối',
    'Bữa phụ',
  ];

  late String _mealType;
  double _servings = 1.0;

  @override
  void initState() {
    super.initState();
    _mealType = _mealTypes.contains(widget.initialMealType)
        ? widget.initialMealType
        : _mealTypes[1];
  }

  void _changeServings(double delta) {
    setState(() {
      _servings = (_servings + delta).clamp(0.5, 5.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.detection.nutrition;
    final cal = (n?.calories ?? 0) * _servings;
    final pro = (n?.protein ?? 0) * _servings;
    final carb = (n?.carbs ?? 0) * _servings;
    final fat = (n?.fat ?? 0) * _servings;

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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.detection.displayName,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.lavender,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${(widget.detection.confidence * 100).toStringAsFixed(0)}%',
                      style: const TextStyle(
                        color: AppColors.inkDark,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (n != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _MiniMacroPill(
                      label: '${cal.toStringAsFixed(0)} kcal',
                      color: AppColors.lavender,
                      textColor: AppColors.inkDark,
                    ),
                    _MiniMacroPill(
                      label: 'P ${pro.toStringAsFixed(1)}g',
                      color: AppColors.mint,
                      textColor: AppColors.inkDark,
                    ),
                    _MiniMacroPill(
                      label: 'C ${carb.toStringAsFixed(1)}g',
                      color: AppColors.yellow,
                      textColor: AppColors.inkDark,
                    ),
                    _MiniMacroPill(
                      label: 'F ${fat.toStringAsFixed(1)}g',
                      color: AppColors.primary,
                      textColor: Colors.white,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                HealthAdviceCard(
                  advice: HealthAdvisor.evaluateSingle(n, servings: _servings),
                  title: 'Đánh giá khẩu phần ${_servings.toStringAsFixed(1)}x',
                ),
              ] else
                const Text(
                  'Chưa có dữ liệu dinh dưỡng chi tiết',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              const SizedBox(height: 18),
              Text(
                'Khẩu phần (${n?.unit ?? '100g'})',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _StepButton(
                    icon: Icons.remove,
                    onPressed:
                        _servings > 0.5 ? () => _changeServings(-0.5) : null,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Text(
                      '${_servings.toStringAsFixed(1)}x',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  _StepButton(
                    icon: Icons.add,
                    onPressed:
                        _servings < 5.0 ? () => _changeServings(0.5) : null,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Loại bữa ăn',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _mealTypes
                    .map(
                      (type) => ChoiceChip(
                        label: Text(type),
                        selected: _mealType == type,
                        selectedColor: AppColors.primary,
                        backgroundColor: AppColors.surfaceElevated,
                        side: BorderSide.none,
                        labelStyle: TextStyle(
                          color: _mealType == type
                              ? Colors.white
                              : AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(() => _mealType = type),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop(
                      MealLogEntry(
                        foodKey: widget.detection.label,
                        foodName: widget.detection.displayName,
                        mealType: _mealType,
                        servings: _servings,
                        calories: cal,
                        protein: pro,
                        carbs: carb,
                        fat: fat,
                        createdAt: DateTime.now(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.check),
                  label: const Text('Lưu vào nhật ký'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniMacroPill extends StatelessWidget {
  final String label;
  final Color color;
  final Color textColor;

  const _MiniMacroPill({
    required this.label,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;

  const _StepButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.surfaceElevated,
        foregroundColor: AppColors.textPrimary,
        disabledBackgroundColor: AppColors.surfaceElevated.withValues(alpha: 0.4),
      ),
      icon: Icon(icon),
    );
  }
}
