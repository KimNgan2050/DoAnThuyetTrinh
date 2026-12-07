import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_vision_app/models/food_detection.dart';
import 'package:food_vision_app/services/rtdetr_postprocessor.dart';
import 'package:image/image.dart' as img;

void main() {
  group('RtdetrPostprocessor - Dual output (logits + pred_boxes)', () {
    List<List<double>> makeLogitsRow(Map<int, double> activeLogits) {
      final row = List<double>.filled(80, -8.0);
      activeLogits.forEach((k, v) => row[k] = v);
      return [row];
    }

    test('maps COCO food IDs 46..55 and filters out non-food classes', () {
      final logits = [
        [
          ...makeLogitsRow({0: 6.0}), // person (non-food)
          ...makeLogitsRow({53: 3.0}), // pizza -> sigmoid(3.0) ~ 0.9526
          ...makeLogitsRow({47: 1.5}), // apple -> sigmoid(1.5) ~ 0.8176
          ...makeLogitsRow({39: 5.0}), // bottle (non-food)
          ...makeLogitsRow({46: -1.0}), // banana below threshold
        ]
      ];
      final boxes = [
        [
          [0.5, 0.5, 0.4, 0.4],
          [0.5, 0.5, 0.6, 0.4],
          [0.2, 0.3, 0.1, 0.1],
          [0.8, 0.8, 0.2, 0.2],
          [0.1, 0.1, 0.1, 0.1],
        ]
      ];

      final results = RtdetrPostprocessor.parseOutputs(
        outputs: [logits, boxes],
        outputNames: const ['logits', 'pred_boxes'],
        labels: const ['apple', 'banana'],
        confidenceThreshold: 0.5,
        nutritionLookup: (label) => label == 'pizza'
            ? const NutritionInfo(
                id: 'pizza',
                nameVi: 'Pizza',
                calories: 266,
                protein: 11,
                carbs: 33,
                fat: 10,
                unit: '100g',
              )
            : null,
      );

      expect(results.length, 2);
      expect(results[0].label, 'pizza');
      expect(results[0].classId, 53);
      expect(results[0].confidence, greaterThan(0.94));
      expect(results[0].nutrition?.nameVi, 'Pizza');
      expect(results[0].normalizedBox.left, closeTo(0.2, 1e-6));
      expect(results[0].normalizedBox.top, closeTo(0.3, 1e-6));
      expect(results[0].normalizedBox.right, closeTo(0.8, 1e-6));
      expect(results[0].normalizedBox.bottom, closeTo(0.7, 1e-6));

      expect(results[1].label, 'apple');
      expect(results[1].classId, 47);
    });

    test('works when pred_boxes precedes logits and clamps/drops invalid boxes', () {
      final logits = [
        [
          List<double>.filled(80, -8.0)..[54] = 2.0, // donut
          List<double>.filled(80, -8.0)..[55] = 2.5, // cake (degenerate box)
        ]
      ];
      final boxes = [
        [
          [0.05, 0.95, 0.3, 0.3], // clamps to [0.0, 0.8, 0.2, 1.0]
          [0.5, 0.5, 0.0, 0.2], // degenerate width == 0
        ]
      ];

      final results = RtdetrPostprocessor.parseOutputs(
        outputs: [boxes, logits],
        outputNames: const ['pred_boxes', 'logits'],
        labels: const [],
        confidenceThreshold: 0.4,
      );

      expect(results.length, 1);
      expect(results[0].label, 'donut');
      expect(results[0].normalizedBox.left, 0.0);
      expect(results[0].normalizedBox.bottom, 1.0);
      expect(results[0].normalizedBox.right, closeTo(0.2, 1e-6));
    });
  });

  group('RtdetrPostprocessor - Single output ([1, N, 4 + C]) & IoU', () {
    test('decodes single tensor with pixel-scale boxes and deduplicates IoU', () {
      final raw = [
        [
          [320.0, 320.0, 160.0, 160.0, 0.9, 0.1], // apple 0.9
          [325.0, 325.0, 160.0, 160.0, 0.8, 0.1], // apple 0.8 (high IoU -> drop)
          [320.0, 320.0, 160.0, 160.0, 0.1, 0.85], // banana 0.85 (diff class -> keep)
          [80.0, 80.0, 64.0, 64.0, 0.75, 0.1], // apple 0.75 (no overlap -> keep)
        ]
      ];

      final results = RtdetrPostprocessor.parseSingleOutput(
        rawOutput: raw,
        labels: const ['apple', 'banana'],
        confidenceThreshold: 0.5,
        inputSize: 640,
      );

      expect(results.length, 3);
      expect(results.map((e) => e.label).toList(), ['apple', 'banana', 'apple']);
      expect(results.first.normalizedBox.left, closeTo(0.375, 1e-6));
      expect(results.first.normalizedBox.right, closeTo(0.625, 1e-6));
    });

    test('iou helper calculates exact intersection over union', () {
      const a = Rect.fromLTRB(0.0, 0.0, 0.5, 0.5);
      const b = Rect.fromLTRB(0.25, 0.25, 0.75, 0.75);
      expect(RtdetrPostprocessor.iou(a, b), closeTo(0.0625 / 0.4375, 1e-6));
    });
  });

  group('Image & Camera Preprocessing', () {
    test('preprocessImageBytes encodes NCHW float32 in [0, 1] with aspectRatio', () {
      final image = img.Image(width: 40, height: 20);
      img.fill(image, color: img.ColorRgb8(255, 128, 0));
      final pngBytes = Uint8List.fromList(img.encodePng(image));

      final prep = preprocessImageBytes(pngBytes, inputSize: 64);
      expect(prep, isNotNull);
      expect(prep!.aspectRatio, closeTo(2.0, 1e-6));
      expect(prep.floats.length, 3 * 64 * 64);
      expect(prep.floats[0], closeTo(1.0, 0.02)); // R
      expect(prep.floats[64 * 64], closeTo(128 / 255.0, 0.02)); // G
      expect(prep.floats[2 * 64 * 64], closeTo(0.0, 0.02)); // B
    });

    test('preprocessYuvToNchw supports rotations 0, 90, 180, 270 and mirror', () {
      const w = 8;
      const h = 6;
      final y = Uint8List.fromList(List<int>.filled(w * h, 180));
      final u = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));
      final v = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));

      for (final angle in [0, 90, 180, 270]) {
        final floats = preprocessYuvToNchw(
          YuvFrameParams(
            width: w,
            height: h,
            yRowStride: w,
            uvRowStride: w ~/ 2,
            uvPixelStride: 1,
            sensorOrientation: angle,
            isFrontCamera: angle == 270,
            y: y,
            u: u,
            v: v,
            inputSize: 32,
          ),
        );
        expect(floats.length, 3 * 32 * 32);
        expect(floats.every((val) => val >= 0.0 && val <= 1.0), isTrue);
        expect(floats.first, closeTo(180 / 255.0, 0.03));
      }
    });

    test('preprocessNv21ToNchw handles single-plane NV21 frames', () {
      const w = 8;
      const h = 6;
      final nv21 = Uint8List.fromList(List<int>.filled(w * h + (w * h) ~/ 2, 128));
      final floats = preprocessNv21ToNchw(
        Nv21FrameParams(
          width: w,
          height: h,
          yRowStride: w,
          sensorOrientation: 90,
          isFrontCamera: false,
          bytes: nv21,
          inputSize: 32,
        ),
      );
      expect(floats.length, 3 * 32 * 32);
      expect(floats.every((val) => val >= 0.0 && val <= 1.0), isTrue);
    });
  });

  group('Food models serialization', () {
    test('MealLogEntry toMap/fromMap round-trips accurately', () {
      final now = DateTime(2026, 12, 7, 11, 30);
      final entry = MealLogEntry(
        id: 7,
        foodKey: 'pizza',
        foodName: 'Pizza',
        mealType: 'Bữa trưa',
        servings: 1.5,
        calories: 399,
        protein: 16.5,
        carbs: 49.5,
        fat: 15,
        createdAt: now,
      );

      final roundTrip = MealLogEntry.fromMap(entry.toMap());
      expect(roundTrip.id, 7);
      expect(roundTrip.foodKey, 'pizza');
      expect(roundTrip.mealType, 'Bữa trưa');
      expect(roundTrip.servings, 1.5);
      expect(roundTrip.calories, 399);
      expect(roundTrip.createdAt, now);
    });
  });
}
