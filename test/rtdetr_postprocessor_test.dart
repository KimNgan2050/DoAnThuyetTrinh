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

  group('Food101Postprocessor & Two-Stage Fusion', () {
    test('parseLogits computes softmax and returns top-1 Food-101 prediction', () {
      final logits = List<double>.filled(101, -3.0);
      logits[90] = 4.5; // spaghetti_bolognese
      final labels = List<String>.generate(101, (i) => i == 90 ? 'spaghetti_bolognese' : 'dish_$i');

      final pred = Food101Postprocessor.parseLogits([logits], labels);
      expect(pred, isNotNull);
      expect(pred!.classId, 90);
      expect(pred.label, 'spaghetti_bolognese');
      expect(pred.confidence, greaterThan(0.9));
    });

    test('preprocessCropForClassifier crops box and applies ImageNet normalization', () {
      final image = img.Image(width: 100, height: 100);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      final floats = preprocessCropForClassifier(
        image,
        const Rect.fromLTRB(0.2, 0.2, 0.8, 0.8),
        inputSize: 32,
      );

      expect(floats.length, 3 * 32 * 32);
      expect(floats[0], closeTo((1.0 - 0.485) / 0.229, 0.02));
      expect(floats[32 * 32], closeTo((1.0 - 0.456) / 0.224, 0.02));
      expect(floats[2 * 32 * 32], closeTo((1.0 - 0.406) / 0.225, 0.02));
    });

    test('refineDetectionWithFood101 refines spaghetti misclassified as pizza or bowl', () {
      const spagNutrition = NutritionInfo(
        id: 'spaghetti_bolognese',
        nameVi: 'Mì Ý sốt bò bằm',
        calories: 152,
        protein: 7.2,
        carbs: 19.5,
        fat: 4.8,
        unit: '100g',
      );
      const spagPred = Food101Prediction(
        classId: 90,
        label: 'spaghetti_bolognese',
        confidence: 0.82,
      );

      const pizzaDet = DetectionResult(
        normalizedBox: Rect.fromLTRB(0.1, 0.1, 0.9, 0.9),
        classId: 53,
        label: 'pizza',
        confidence: 0.75,
      );
      final refinedPizza = refineDetectionWithFood101(
        pizzaDet,
        spagPred,
        nutritionLookup: (l) => l == 'spaghetti_bolognese' ? spagNutrition : null,
      );
      expect(refinedPizza, isNotNull);
      expect(refinedPizza!.label, 'spaghetti_bolognese');
      expect(refinedPizza.displayName, 'Mì Ý sốt bò bằm');
      expect(refinedPizza.normalizedBox, pizzaDet.normalizedBox);

      const appleDet = DetectionResult(
        normalizedBox: Rect.fromLTRB(0.2, 0.2, 0.5, 0.5),
        classId: 47,
        label: 'apple',
        confidence: 0.85,
      );
      final keptApple = refineDetectionWithFood101(appleDet, spagPred);
      expect(keptApple?.label, 'apple');

      const bowlDet = DetectionResult(
        normalizedBox: Rect.fromLTRB(0.1, 0.2, 0.8, 0.8),
        classId: 45,
        label: 'bowl',
        confidence: 0.70,
      );
      final droppedBowl = refineDetectionWithFood101(
        bowlDet,
        const Food101Prediction(classId: 75, label: 'pho', confidence: 0.20),
      );
      expect(droppedBowl, isNull);
    });
  });

  group('Single-pass YUV camera bundle & ZSL JPEG encoding', () {
    test('preprocessYuvCameraBundle produces NCHW floats and RGB preview across rotations', () {
      const w = 12;
      const h = 8;
      final y = Uint8List.fromList(List<int>.filled(w * h, 190));
      final u = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));
      final v = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));

      for (final angle in [0, 90, 180, 270]) {
        final bundle = preprocessYuvCameraBundle(
          YuvFrameParams(
            width: w,
            height: h,
            yRowStride: w,
            uvRowStride: w ~/ 2,
            uvPixelStride: 1,
            sensorOrientation: angle,
            isFrontCamera: false,
            y: y,
            u: u,
            v: v,
            inputSize: 32,
          ),
          previewSize: 16,
        );
        expect(bundle.floats.length, 3 * 32 * 32);
        expect(bundle.previewRgb.length, 16 * 16 * 3);
        expect(bundle.floats.every((val) => val >= 0.0 && val <= 1.0), isTrue);
        expect(bundle.floats.first, closeTo(190 / 255.0, 0.03));
        expect(bundle.previewRgb.first, inInclusiveRange(182, 198));
        final expectedRatio = (angle == 90 || angle == 270) ? h / w : w / h;
        expect(bundle.aspectRatio, closeTo(expectedRatio, 1e-6));
      }
    });

    test('preprocessCropFromRgbBytes produces ImageNet-normalized NCHW floats', () {
      final rgb = Uint8List.fromList(List<int>.filled(20 * 20 * 3, 255));
      final floats = preprocessCropFromRgbBytes(
        rgb,
        20,
        20,
        const Rect.fromLTRB(0.1, 0.1, 0.9, 0.9),
        inputSize: 16,
      );
      expect(floats.length, 3 * 16 * 16);
      expect(floats[0], closeTo((1.0 - 0.485) / 0.229, 0.02));
      expect(floats[16 * 16], closeTo((1.0 - 0.456) / 0.224, 0.02));
      expect(floats[2 * 16 * 16], closeTo((1.0 - 0.406) / 0.225, 0.02));
    });

    test('encodeYuvToJpegBytes encodes valid JPEG with rotated aspectRatio', () {
      const w = 16;
      const h = 12;
      final y = Uint8List.fromList(List<int>.filled(w * h, 140));
      final u = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));
      final v = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));

      final captured = encodeYuvToJpegBytes(
        YuvFrameParams(
          width: w,
          height: h,
          yRowStride: w,
          uvRowStride: w ~/ 2,
          uvPixelStride: 1,
          sensorOrientation: 90,
          isFrontCamera: false,
          y: y,
          u: u,
          v: v,
        ),
      );
      final decoded = img.decodeJpg(captured.jpegBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, h);
      expect(decoded.height, w);
      expect(captured.aspectRatio, closeTo(h / w, 1e-6));
    });

    test('prepareZslCaptureTask returns both JPEG frame and YuvCameraBundle', () {
      const w = 16;
      const h = 12;
      final y = Uint8List.fromList(List<int>.filled(w * h, 160));
      final u = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));
      final v = Uint8List.fromList(List<int>.filled((w ~/ 2) * (h ~/ 2), 128));

      final prepared = prepareZslCaptureTask(
        YuvFrameParams(
          width: w,
          height: h,
          yRowStride: w,
          uvRowStride: w ~/ 2,
          uvPixelStride: 1,
          sensorOrientation: 90,
          isFrontCamera: false,
          y: y,
          u: u,
          v: v,
          inputSize: 32,
        ),
      );
      expect(img.decodeJpg(prepared.frame.jpegBytes), isNotNull);
      expect(prepared.bundle.floats.length, 3 * 32 * 32);
      expect(prepared.bundle.previewRgb.length, 160 * 160 * 3);
    });
  });
}
