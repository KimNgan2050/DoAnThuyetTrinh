import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/user_profile.dart';
import '../theme/app_theme.dart';

/// Biểu đồ cột thống kê Calo 7 ngày gần nhất, vẽ bằng CustomPainter.
class WeeklyCalorieChart extends StatelessWidget {
  final List<DailyCalorieSummary> summaries;
  final double dailyGoal;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onSelectDate;

  const WeeklyCalorieChart({
    super.key,
    required this.summaries,
    required this.dailyGoal,
    required this.selectedDate,
    required this.onSelectDate,
  });

  static bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static String _weekdayLabel(DateTime d) {
    if (d.weekday == DateTime.sunday) return 'CN';
    return 'T${d.weekday + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final activeDays = summaries.where((s) => s.calories > 0).length;
    final totalWeek = summaries.fold<double>(0, (sum, e) => sum + e.calories);
    final avg = activeDays > 0 ? totalWeek / activeDays : 0.0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.surfaceElevated),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Thống kê 7 ngày',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'TB: ${avg.toStringAsFixed(0)} kcal',
                  style: const TextStyle(
                    color: AppColors.lavender,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (summaries.isEmpty)
            const SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  'Chưa có dữ liệu tuần.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else ...[
            SizedBox(
              height: 150,
              width: double.infinity,
              child: CustomPaint(
                painter: _WeeklyBarChartPainter(
                  summaries: summaries,
                  dailyGoal: dailyGoal,
                  selectedDate: selectedDate,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: summaries.map((item) {
                final isSelected = _isSameDay(item.date, selectedDate);
                final dateShort =
                    '${item.date.day.toString().padLeft(2, '0')}/${item.date.month.toString().padLeft(2, '0')}';
                return Expanded(
                  child: InkWell(
                    onTap: () => onSelectDate(item.date),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          Text(
                            _weekdayLabel(item.date),
                            style: TextStyle(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontSize: 11,
                              fontWeight:
                                  isSelected ? FontWeight.bold : FontWeight.w600,
                            ),
                          ),
                          Text(
                            dateShort,
                            style: TextStyle(
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _WeeklyBarChartPainter extends CustomPainter {
  final List<DailyCalorieSummary> summaries;
  final double dailyGoal;
  final DateTime selectedDate;

  const _WeeklyBarChartPainter({
    required this.summaries,
    required this.dailyGoal,
    required this.selectedDate,
  });

  static bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  static String _formatCompactCal(double cal) {
    if (cal >= 1000) {
      return '${(cal / 1000).toStringAsFixed(1)}k';
    }
    return cal.toStringAsFixed(0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (summaries.isEmpty) return;

    const topPadding = 20.0;
    const bottomPadding = 4.0;
    final chartHeight = math.max(1.0, size.height - topPadding - bottomPadding);
    final baselineY = size.height - bottomPadding;

    final maxDayCal = summaries.fold<double>(
      0.0,
      (m, s) => math.max(m, s.calories),
    );
    final maxVal = math.max(
      500.0,
      math.max(dailyGoal * 1.15, maxDayCal * 1.15),
    );

    // Đường tham chiếu mục tiêu nét đứt.
    final goalRatio = (dailyGoal / maxVal).clamp(0.0, 1.0);
    final goalY = baselineY - goalRatio * chartHeight;
    final dashPaint = Paint()
      ..color = AppColors.textSecondary.withValues(alpha: 0.45)
      ..strokeWidth = 1.2;

    const dashWidth = 5.0;
    const dashSpace = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, goalY),
        Offset(math.min(x + dashWidth, size.width), goalY),
        dashPaint,
      );
      x += dashWidth + dashSpace;
    }

    final goalLabelPainter = TextPainter(
      text: TextSpan(
        text: 'Mục tiêu',
        style: TextStyle(
          color: AppColors.textSecondary.withValues(alpha: 0.8),
          fontSize: 10,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    goalLabelPainter.paint(
      canvas,
      Offset(0, math.max(0.0, goalY - goalLabelPainter.height - 2)),
    );

    final slotWidth = size.width / summaries.length;
    final barWidth = math.min(26.0, slotWidth * 0.52);

    for (var i = 0; i < summaries.length; i++) {
      final item = summaries[i];
      final centerX = slotWidth * i + slotWidth / 2;
      final isSelected = _isSameDay(item.date, selectedDate);
      final isOver = item.calories > dailyGoal;

      if (item.calories <= 0) {
        final emptyRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(centerX - barWidth / 2, baselineY - 4, barWidth, 4),
          const Radius.circular(3),
        );
        canvas.drawRRect(
          emptyRect,
          Paint()..color = AppColors.surfaceElevated,
        );
        continue;
      }

      final barHeight = math.max(
        6.0,
        (item.calories / maxVal).clamp(0.0, 1.0) * chartHeight,
      );
      final barTop = baselineY - barHeight;

      final Color barColor;
      if (isOver) {
        barColor = AppColors.danger;
      } else if (isSelected) {
        barColor = AppColors.primary;
      } else {
        barColor = AppColors.lavender;
      }

      final barRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(centerX - barWidth / 2, barTop, barWidth, barHeight),
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      );
      canvas.drawRRect(barRect, Paint()..color = barColor);

      final textPainter = TextPainter(
        text: TextSpan(
          text: _formatCompactCal(item.calories),
          style: TextStyle(
            color: isOver
                ? AppColors.danger
                : (isSelected ? AppColors.primary : AppColors.textSecondary),
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(
          centerX - textPainter.width / 2,
          math.max(0.0, barTop - textPainter.height - 2),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WeeklyBarChartPainter oldDelegate) {
    return oldDelegate.summaries != summaries ||
        oldDelegate.dailyGoal != dailyGoal ||
        !_isSameDay(oldDelegate.selectedDate, selectedDate);
  }
}
