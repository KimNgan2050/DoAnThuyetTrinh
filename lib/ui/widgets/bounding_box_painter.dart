import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../theme/app_theme.dart';

/// Vẽ khung Bounding Box, nhãn thực phẩm và lượng Calo lên ảnh hoặc camera.
class BoundingBoxPainter extends CustomPainter {
  final List<DetectionResult> detections;

  const BoundingBoxPainter({required this.detections});

  static const _palette = [
    AppColors.primary,
    AppColors.mint,
    AppColors.lavender,
    AppColors.yellow,
    Color(0xFF38BDF8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    for (var i = 0; i < detections.length; i++) {
      final det = detections[i];
      final color = _palette[det.classId % _palette.length];
      final textColor =
          color.computeLuminance() > 0.55 ? AppColors.inkDark : Colors.white;

      final rect = Rect.fromLTRB(
        det.normalizedBox.left * size.width,
        det.normalizedBox.top * size.height,
        det.normalizedBox.right * size.width,
        det.normalizedBox.bottom * size.height,
      );

      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(8));
      canvas.drawRRect(
        rrect,
        Paint()..color = color.withValues(alpha: 0.12),
      );

      final boxPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawRRect(rrect, boxPaint);

      final pct = (det.confidence * 100).toStringAsFixed(0);
      final kcalText = det.nutrition != null
          ? ' • ${det.nutrition!.calories.toStringAsFixed(0)} kcal'
          : '';
      final labelText = '${det.displayName} $pct%$kcalText';

      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: TextStyle(
            color: textColor,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final bgWidth = textPainter.width + 12;
      final bgHeight = textPainter.height + 6;
      final maxLeft = math.max(0.0, size.width - bgWidth);
      final maxTop = math.max(0.0, size.height - bgHeight);

      final bgLeft = rect.left.clamp(0.0, maxLeft);
      final bgTop = (rect.top - bgHeight).clamp(0.0, maxTop);
      final bgRect = Rect.fromLTWH(bgLeft, bgTop, bgWidth, bgHeight);

      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(6)),
        Paint()..color = color,
      );
      textPainter.paint(canvas, Offset(bgRect.left + 6, bgRect.top + 3));
    }
  }

  @override
  bool shouldRepaint(covariant BoundingBoxPainter oldDelegate) {
    return oldDelegate.detections != detections;
  }
}
