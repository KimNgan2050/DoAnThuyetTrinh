import 'package:material_ui/material_ui.dart';

import '../../services/health_advisor.dart';
import '../theme/app_theme.dart';

(Color bg, Color fg) _tierColors(HealthTier tier) {
  switch (tier) {
    case HealthTier.lowCalorie:
      return (AppColors.mint, AppColors.inkDark);
    case HealthTier.balanced:
      return (AppColors.yellow, AppColors.inkDark);
    case HealthTier.highEnergy:
      return (AppColors.danger, Colors.white);
  }
}

/// Nhãn phân loại mức lành mạnh (Ít calo / Cân bằng / Giàu năng lượng).
class HealthTierBadge extends StatelessWidget {
  final HealthAdvice advice;
  final bool compact;

  const HealthTierBadge({
    super.key,
    required this.advice,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _tierColors(advice.tier);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        advice.tierLabelVi,
        style: TextStyle(
          color: fg,
          fontSize: compact ? 10.5 : 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Thẻ hiển thị gợi ý sức khỏe & quy đổi vận động thông minh (offline).
class HealthAdviceCard extends StatelessWidget {
  final HealthAdvice advice;
  final String title;

  const HealthAdviceCard({
    super.key,
    required this.advice,
    this.title = 'Gợi ý sức khỏe & Vận động',
  });

  @override
  Widget build(BuildContext context) {
    final (bg, _) = _tierColors(advice.tier);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: bg.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.health_and_safety_outlined,
                color: bg,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              HealthTierBadge(advice: advice),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ExercisePill(
                icon: Icons.directions_walk_rounded,
                label: '~${advice.briskWalkMinutes} phút đi bộ nhanh',
              ),
              _ExercisePill(
                icon: Icons.directions_run_rounded,
                label: '~${advice.joggingMinutes} phút chạy bộ',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            advice.recommendationVi,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExercisePill extends StatelessWidget {
  final IconData icon;
  final String label;

  const _ExercisePill({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: AppColors.lavender),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
