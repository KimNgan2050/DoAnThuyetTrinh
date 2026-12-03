import 'package:flutter/material.dart';
import '../../models/food_detection.dart';

/// Vẽ khung Bounding Box, nhãn thực phẩm và lượng Calo lên ảnh hoặc camera.
class BoundingBoxPainter extends CustomPainter {
  final List<DetectionResult> detections;

  const BoundingBoxPainter({required this.detections});

  static const _palette = [
    Color(0xFF10B981),
    Color(0xFFF59E0B),
    Color(0xFF3B82F6),
    Color(0xFFEF4444),
    Color(0xFF8B5CF6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < detections.length; i++) {
      final det = detections[i];
      final color = _palette[det.classId % _palette.length];

      final rect = Rect.fromLTRB(
        det.normalizedBox.left * size.width,
        det.normalizedBox.top * size.height,
        det.normalizedBox.right * size.width,
        det.normalizedBox.bottom * size.height,
      );

      final boxPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;

      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        boxPaint,
      );

      final pct = (det.confidence * 100).toStringAsFixed(0);
      final kcalText = det.nutrition != null
          ? ' • ${det.nutrition!.calories.toStringAsFixed(0)} kcal'
          : '';
      final labelText = '${det.displayName} $pct%$kcalText';

      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final bgTop = (rect.top - textPainter.height - 6).clamp(
        0.0,
        size.height - textPainter.height - 6,
      );
      final bgRect = Rect.fromLTWH(
        rect.left,
        bgTop,
        textPainter.width + 10,
        textPainter.height + 6,
      );

      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(4)),
        Paint()..color = color,
      );
      textPainter.paint(canvas, Offset(bgRect.left + 5, bgRect.top + 3));
    }
  }

  @override
  bool shouldRepaint(covariant BoundingBoxPainter oldDelegate) {
    return oldDelegate.detections != detections;
  }
}
