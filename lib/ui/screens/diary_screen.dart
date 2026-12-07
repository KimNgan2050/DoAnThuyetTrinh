import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../models/user_profile.dart';
import '../../services/diary_database.dart';
import '../theme/app_theme.dart';
import '../widgets/goal_settings_sheet.dart';
import '../widgets/weekly_calorie_chart.dart';

/// Màn hình nhật ký ăn uống, mục tiêu BMI/TDEE và thống kê 7 ngày.
class DiaryScreen extends StatefulWidget {
  final int refreshTick;

  const DiaryScreen({super.key, required this.refreshTick});

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  late DateTime _selectedDate;
  UserNutritionProfile _profile = const UserNutritionProfile();
  List<MealLogEntry> _logs = [];
  List<DailyCalorieSummary> _weeklySummaries = [];
  bool _loading = true;

  static DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  @override
  void initState() {
    super.initState();
    _selectedDate = _dateOnly(DateTime.now());
    _loadData();
  }

  @override
  void didUpdateWidget(covariant DiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final today = _dateOnly(DateTime.now());
    final diff = today.difference(_selectedDate).inDays;
    final chartEndDate = (diff >= 0 && diff < 7) ? today : _selectedDate;

    final profileFuture = DiaryDatabase.instance.getUserProfile();
    final logsFuture = DiaryDatabase.instance.getLogsForDate(_selectedDate);
    final weeklyFuture = DiaryDatabase.instance.getDailyCaloriesForRange(
      chartEndDate,
      days: 7,
    );

    final profile = await profileFuture;
    final rows = await logsFuture;
    final weekly = await weeklyFuture;

    if (mounted) {
      setState(() {
        _profile = profile;
        _logs = rows;
        _weeklySummaries = weekly;
        _loading = false;
      });
    }
  }

  void _shiftDate(int deltaDays) {
    final today = _dateOnly(DateTime.now());
    final candidate = _dateOnly(_selectedDate.add(Duration(days: deltaDays)));
    if (candidate.isAfter(today)) return;
    setState(() {
      _selectedDate = candidate;
      _loading = true;
    });
    _loadData();
  }

  Future<void> _pickDate() async {
    final today = _dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      firstDate: DateTime(2024),
      lastDate: today,
    );
    if (picked == null) return;
    setState(() {
      _selectedDate = _dateOnly(picked);
      _loading = true;
    });
    _loadData();
  }

  Future<void> _openGoalSettings() async {
    final updated = await showModalBottomSheet<UserNutritionProfile>(
      context: context,
      isScrollControlled: true,
      builder: (_) => GoalSettingsSheet(initialProfile: _profile),
    );
    if (updated == null) return;
    await DiaryDatabase.instance.saveUserProfile(updated);
    await _loadData();
  }

  Future<void> _deleteEntry(int id) async {
    await DiaryDatabase.instance.deleteLog(id);
    await _loadData();
  }

  static String _formatDateFull(DateTime d) {
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/'
        '${d.year}';
  }

  static String _formatDateShort(DateTime d) {
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final totalCal = _logs.fold<double>(0, (sum, e) => sum + e.calories);
    final totalPro = _logs.fold<double>(0, (sum, e) => sum + e.protein);
    final totalCarb = _logs.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalFat = _logs.fold<double>(0, (sum, e) => sum + e.fat);

    final goal = _profile.dailyCalorieGoal;
    final isOverLimit = totalCal > goal;
    final today = _dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));
    final isToday = _selectedDate == today;
    final isYesterday = _selectedDate == yesterday;
    final canGoForward = _selectedDate.isBefore(today);

    final dateStr = _formatDateFull(_selectedDate);
    final dateShort = _formatDateShort(_selectedDate);
    final datePillLabel = isToday
        ? 'Hôm nay • $dateStr'
        : (isYesterday ? 'Hôm qua • $dateShort' : dateStr);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Nhật ký dinh dưỡng',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              TextButton.icon(
                onPressed: _openGoalSettings,
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.lavender,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: AppColors.surfaceElevated),
                  ),
                ),
                icon: const Icon(Icons.tune_rounded, size: 17),
                label: const Text(
                  'Cài đặt mục tiêu',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.surfaceElevated),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => _shiftDate(-1),
                  icon: const Icon(Icons.chevron_left),
                  color: AppColors.textPrimary,
                  tooltip: 'Hôm trước',
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                            color: AppColors.lavender,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            datePillLabel,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: canGoForward ? () => _shiftDate(1) : null,
                  icon: const Icon(Icons.chevron_right),
                  color: canGoForward
                      ? AppColors.textPrimary
                      : AppColors.surfaceElevated,
                  tooltip: 'Hôm sau',
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.lavender,
              borderRadius: BorderRadius.circular(24),
              border: isOverLimit
                  ? Border.all(color: AppColors.danger, width: 2)
                  : null,
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Tổng Calo ${isToday ? "hôm nay" : dateShort}',
                        style: const TextStyle(
                          color: AppColors.inkDark,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.inkDark.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        'BMI ${_profile.bmi.toStringAsFixed(1)} • ${_profile.goalLabelVi}',
                        style: const TextStyle(
                          color: AppColors.inkDark,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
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
                            progress: (totalCal / goal).clamp(0.0, 1.0),
                            isOverLimit: isOverLimit,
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
                              style: TextStyle(
                                color: isOverLimit
                                    ? AppColors.danger
                                    : AppColors.inkDark,
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'kcal / ${goal.toStringAsFixed(0)}',
                              style: TextStyle(
                                color: AppColors.inkDark.withValues(alpha: 0.72),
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
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: isOverLimit
                        ? AppColors.danger
                        : AppColors.inkDark.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    isOverLimit
                        ? 'Vượt mục tiêu +${(totalCal - goal).toStringAsFixed(0)} kcal'
                        : 'Còn lại ${(goal - totalCal).toStringAsFixed(0)} kcal • ${_profile.bmiCategoryVi}',
                    style: TextStyle(
                      color: isOverLimit ? Colors.white : AppColors.inkDark,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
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
                  progress: (totalPro / _profile.proteinGoalG).clamp(0.0, 1.0),
                  color: AppColors.mint,
                  textColor: AppColors.inkDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroBentoTile(
                  label: 'Carbs',
                  value: '${totalCarb.toStringAsFixed(1)}g',
                  progress: (totalCarb / _profile.carbsGoalG).clamp(0.0, 1.0),
                  color: AppColors.yellow,
                  textColor: AppColors.inkDark,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MacroBentoTile(
                  label: 'Fat',
                  value: '${totalFat.toStringAsFixed(1)}g',
                  progress: (totalFat / _profile.fatGoalG).clamp(0.0, 1.0),
                  color: AppColors.primary,
                  textColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          WeeklyCalorieChart(
            summaries: _weeklySummaries,
            dailyGoal: goal,
            selectedDate: _selectedDate,
            onSelectDate: (d) {
              setState(() {
                _selectedDate = _dateOnly(d);
                _loading = true;
              });
              _loadData();
            },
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
              child: Column(
                children: [
                  const Icon(
                    Icons.restaurant_outlined,
                    size: 36,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isToday
                        ? 'Chưa có món ăn nào được lưu hôm nay.'
                        : 'Không có món ăn nào được lưu ngày $dateStr.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary),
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
  final bool isOverLimit;

  const _CalorieArcGaugePainter({
    required this.progress,
    this.isOverLimit = false,
  });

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
      ..color = isOverLimit ? AppColors.danger : AppColors.inkDark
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
    return oldDelegate.progress != progress ||
        oldDelegate.isOverLimit != isOverLimit;
  }
}
