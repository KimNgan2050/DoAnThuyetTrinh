import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_vision_app/models/food_detection.dart';
import 'package:food_vision_app/services/detection_stabilizer.dart';

void main() {
  group('DetectionStabilizer', () {
    DetectionResult makeDet(
      Rect box, {
      int classId = 53,
      String label = 'pizza',
      double confidence = 0.85,
    }) {
      return DetectionResult(
        normalizedBox: box,
        classId: classId,
        label: label,
        confidence: confidence,
      );
    }

    test('smooths overlapping bounding boxes via EMA', () {
      final stabilizer = DetectionStabilizer(smoothingAlpha: 0.5);

      final first = stabilizer.update([
        makeDet(const Rect.fromLTRB(0.10, 0.10, 0.50, 0.50), confidence: 0.8),
      ]);
      expect(first.length, 1);
      expect(first[0].normalizedBox.left, closeTo(0.10, 1e-6));

      final second = stabilizer.update([
        makeDet(const Rect.fromLTRB(0.20, 0.20, 0.60, 0.60), confidence: 0.9),
      ]);
      expect(second.length, 1);
      expect(second[0].normalizedBox.left, closeTo(0.15, 1e-6));
      expect(second[0].normalizedBox.top, closeTo(0.15, 1e-6));
      expect(second[0].normalizedBox.right, closeTo(0.55, 1e-6));
      expect(second[0].normalizedBox.bottom, closeTo(0.55, 1e-6));
      expect(second[0].confidence, closeTo(0.85, 1e-6));
    });

    test('holds detections across missed frames up to maxMissedFrames then clears', () {
      final stabilizer = DetectionStabilizer(maxMissedFrames: 2);

      stabilizer.update([makeDet(const Rect.fromLTRB(0.1, 0.1, 0.5, 0.5))]);
      expect(stabilizer.update(const []).length, 1);
      expect(stabilizer.update(const []).length, 1);
      expect(stabilizer.update(const []), isEmpty);
    });

    test('keeps new non-overlapping boxes and resets cleanly', () {
      final stabilizer = DetectionStabilizer();

      stabilizer.update([makeDet(const Rect.fromLTRB(0.05, 0.05, 0.25, 0.25))]);
      final next = stabilizer.update([
        makeDet(
          const Rect.fromLTRB(0.60, 0.60, 0.90, 0.90),
          classId: 47,
          label: 'apple',
        ),
      ]);
      expect(next.length, 1);
      expect(next[0].label, 'apple');
      expect(next[0].normalizedBox.left, closeTo(0.60, 1e-6));

      stabilizer.reset();
      expect(stabilizer.update(const []), isEmpty);
    });
  });
}
