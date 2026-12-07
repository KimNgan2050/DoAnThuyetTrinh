import 'dart:ui';

import '../models/food_detection.dart';
import 'rtdetr_postprocessor.dart';

/// Làm mượt tọa độ bounding box (EMA) và giữ kết quả qua các frame hụt ngắn để tránh nhấp nháy.
class DetectionStabilizer {
  final double smoothingAlpha;
  final int maxMissedFrames;
  final double matchIouThreshold;

  List<DetectionResult> _lastDetections = const [];
  int _missedCount = 0;

  DetectionStabilizer({
    this.smoothingAlpha = 0.55,
    this.maxMissedFrames = 2,
    this.matchIouThreshold = 0.35,
  });

  List<DetectionResult> update(List<DetectionResult> incoming) {
    if (incoming.isEmpty) {
      _missedCount++;
      if (_missedCount <= maxMissedFrames && _lastDetections.isNotEmpty) {
        return _lastDetections;
      }
      _lastDetections = const [];
      return const [];
    }

    _missedCount = 0;
    final usedPrev = <int>{};
    final stabilized = <DetectionResult>[];

    for (final det in incoming) {
      var bestIdx = -1;
      var bestIou = matchIouThreshold;
      for (var i = 0; i < _lastDetections.length; i++) {
        if (usedPrev.contains(i)) continue;
        final iou = RtdetrPostprocessor.iou(
          det.normalizedBox,
          _lastDetections[i].normalizedBox,
        );
        if (iou >= bestIou) {
          bestIou = iou;
          bestIdx = i;
        }
      }

      if (bestIdx >= 0) {
        usedPrev.add(bestIdx);
        final prev = _lastDetections[bestIdx];
        final a = smoothingAlpha;
        final b = 1.0 - a;
        final smoothedBox = Rect.fromLTRB(
          prev.normalizedBox.left * b + det.normalizedBox.left * a,
          prev.normalizedBox.top * b + det.normalizedBox.top * a,
          prev.normalizedBox.right * b + det.normalizedBox.right * a,
          prev.normalizedBox.bottom * b + det.normalizedBox.bottom * a,
        );
        stabilized.add(
          DetectionResult(
            normalizedBox: smoothedBox,
            classId: det.classId,
            label: det.label,
            confidence: prev.confidence * b + det.confidence * a,
            nutrition: det.nutrition,
          ),
        );
      } else {
        stabilized.add(det);
      }
    }

    _lastDetections = List.unmodifiable(stabilized);
    return _lastDetections;
  }

  void reset() {
    _lastDetections = const [];
    _missedCount = 0;
  }
}
