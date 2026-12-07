import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../services/diary_database.dart';
import '../theme/app_theme.dart';

/// Màn hình nhật ký ăn uống và tổng hợp Calo trong ngày.
class DiaryScreen extends StatefulWidget {
  final int refreshTick;

  const DiaryScreen({super.key, required this.refreshTick});

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  static const double _dailyCalorieGoal = 2000;
  List<MealLogEntry> _logs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadToday();
  }

  @override
  void didUpdateWidget(covariant DiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadToday();
    }
  }

  Future<void> _loadToday() async {
    final rows = await DiaryDatabase.instance.getLogsForDate(DateTime.now());
    if (mounted) {
      setState(() {
        _logs = rows;
        _loading = false;
      });
    }
  }

  Future<void> _deleteEntry(int id) async {
    await DiaryDatabase.instance.deleteLog(id);
    await _loadToday();
  }

  @override
  Widget build(BuildContext context) {
    final totalCal = _logs.fold<double>(0, (sum, e) => sum + e.calories);
    final totalPro = _logs.fold<double>(0, (sum, e) => sum + e.protein);
    final totalCarb = _logs.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalFat = _logs.fold<double>(0, (sum, e) => sum + e.fat);

    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Nhật ký hôm nay',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.surfaceElevated),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: AppColors.lavender,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      dateStr,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.lavender,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Tổng Calo hôm nay',
                    style: TextStyle(
                      color: AppColors.inkDark,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 124,
                  width: 220,
                  child: Stack(
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _CalorieArcGaugePainter(
                            progress:
                                (totalCal / _dailyCalorieGoal).clamp(0.0, 1.0),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              totalCal.toStringAsFixed(0),
                              style: const TextStyle(
                                color: AppColors.inkDark,
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'kcal / ${_dailyCalorieGoal.toInt()}',
                              style: TextStyle(
                                color: AppColors.inkDark.withValues(alpha: 0.7),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _MacroBentoTile(
                  label: 'Protein',
                  value: '${totalPro.toStringAsFixed(1)}g',
                  progress: (totalPro / 120.0).clamp(0.0, 1.0),
                  color: AppColors.mint,
                  textColor: AppColors.inkDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroBentoTile(
                  label: 'Carbs',
                  value: '${totalCarb.toStringAsFixed(1)}g',
                  progress: (totalCarb / 250.0).clamp(0.0, 1.0),
                  color: AppColors.yellow,
                  textColor: AppColors.inkDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroBentoTile(
                  label: 'Fat',
                  value: '${totalFat.toStringAsFixed(1)}g',
                  progress: (totalFat / 70.0).clamp(0.0, 1.0),
                  color: AppColors.primary,
                  textColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            'Món đã lưu (${_logs.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 10),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              ),
            )
          else if (_logs.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.surfaceElevated),
              ),
              child: const Column(
                children: [
                  Icon(
                    Icons.restaurant_outlined,
                    size: 36,
                    color: AppColors.textSecondary,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Chưa có món ăn nào được lưu hôm nay.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            )
          else
            ..._logs.map((item) {
              final timeStr =
                  '${item.createdAt.hour.toString().padLeft(2, '0')}:${item.createdAt.minute.toString().padLeft(2, '0')}';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.surfaceElevated),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  item.foodName,
                                  style: const TextStyle(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${item.mealType} • $timeStr',
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${item.calories.toStringAsFixed(0)} kcal • '
                            'P: ${item.protein.toStringAsFixed(1)}g • '
                            'C: ${item.carbs.toStringAsFixed(1)}g • '
                            'F: ${item.fat.toStringAsFixed(1)}g',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: item.id == null
                          ? null
                          : () => _deleteEntry(item.id!),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _MacroBentoTile extends StatelessWidget {
  final String label;
  final String value;
  final double progress;
  final Color color;
  final Color textColor;

  const _MacroBentoTile({
    required this.label,
    required this.value,
    required this.progress,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: textColor.withValues(alpha: 0.78),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: textColor,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 5,
              backgroundColor: textColor.withValues(alpha: 0.18),
              valueColor: AlwaysStoppedAnimation<Color>(textColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _CalorieArcGaugePainter extends CustomPainter {
  final double progress;

  const _CalorieArcGaugePainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 14.0;
    final radius = math.min(size.width / 2, size.height) - strokeWidth;
    if (radius <= 0) return;

    final center = Offset(size.width / 2, size.height - 6);
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = AppColors.inkDark.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, math.pi, math.pi, false, trackPaint);

    final activePaint = Paint()
      ..color = AppColors.inkDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      math.pi,
      math.pi * progress.clamp(0.0, 1.0),
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CalorieArcGaugePainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
