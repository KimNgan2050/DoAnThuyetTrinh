import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:image/image.dart' as img;

import '../models/food_detection.dart';

/// Ánh xạ 10 lớp thực phẩm trong bộ COCO 80 lớp (theo thứ tự của RT-DETR COCO).
const Map<int, String> cocoFoodLabels = {
  46: 'banana',
  47: 'apple',
  48: 'sandwich',
  49: 'orange',
  50: 'broccoli',
  51: 'carrot',
  52: 'hot dog',
  53: 'pizza',
  54: 'donut',
  55: 'cake',
};

/// Kết quả tiền xử lý ảnh đầu vào cho RT-DETR.
class PreprocessedImage {
  final Float32List floats;
  final double aspectRatio;

  const PreprocessedImage(this.floats, this.aspectRatio);
}

/// Tham số khung hình camera YUV420 (3 planes).
class YuvFrameParams {
  final int width;
  final int height;
  final int yRowStride;
  final int uvRowStride;
  final int uvPixelStride;
  final int sensorOrientation;
  final bool isFrontCamera;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int inputSize;

  const YuvFrameParams({
    required this.width,
    required this.height,
    required this.yRowStride,
    required this.uvRowStride,
    required this.uvPixelStride,
    required this.sensorOrientation,
    required this.isFrontCamera,
    required this.y,
    required this.u,
    required this.v,
    this.inputSize = 640,
  });
}

/// Tham số khung hình camera NV21 (1 plane).
class Nv21FrameParams {
  final int width;
  final int height;
  final int yRowStride;
  final int sensorOrientation;
  final bool isFrontCamera;
  final Uint8List bytes;
  final int inputSize;

  const Nv21FrameParams({
    required this.width,
    required this.height,
    required this.yRowStride,
    required this.sensorOrientation,
    required this.isFrontCamera,
    required this.bytes,
    this.inputSize = 640,
  });
}

/// Tham số khung hình camera BGRA8888 (1 plane).
class BgraFrameParams {
  final int width;
  final int height;
  final int bytesPerRow;
  final int sensorOrientation;
  final bool isFrontCamera;
  final Uint8List bytes;
  final int inputSize;

  const BgraFrameParams({
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.sensorOrientation,
    required this.isFrontCamera,
    required this.bytes,
    this.inputSize = 640,
  });
}

/// Giải mã và hậu xử lý đầu ra của mô hình RT-DETR / DETR.
class RtdetrPostprocessor {
  const RtdetrPostprocessor._();

  /// Tự động nhận diện cấu trúc đầu ra (2 tensor `logits` + `pred_boxes` hoặc 1 tensor gộp).
  static List<DetectionResult> parseOutputs({
    required List<Object?> outputs,
    required List<String> outputNames,
    required List<String> labels,
    required double confidenceThreshold,
    int maxDetections = 10,
    double iouThreshold = 0.55,
    int inputSize = 640,
    Map<int, String>? cocoClassMap,
    NutritionInfo? Function(String label)? nutritionLookup,
  }) {
    if (outputs.isEmpty) return const [];

    if (outputs.length >= 2) {
      int logitsIdx = outputNames.indexWhere(
        (n) => n.toLowerCase().contains('logit'),
      );
      int boxesIdx = outputNames.indexWhere(
        (n) => n.toLowerCase().contains('box'),
      );

      if (logitsIdx < 0 || boxesIdx < 0 || logitsIdx == boxesIdx) {
        final d0 = _lastDim(outputs[0]);
        final d1 = _lastDim(outputs[1]);
        if (d0 == 4 && d1 > 4) {
          boxesIdx = 0;
          logitsIdx = 1;
        } else if (d1 == 4 && d0 > 4) {
          logitsIdx = 0;
          boxesIdx = 1;
        }
      }

      if (logitsIdx >= 0 &&
          boxesIdx >= 0 &&
          logitsIdx < outputs.length &&
          boxesIdx < outputs.length) {
        return parseDualOutputs(
          logitsRaw: outputs[logitsIdx],
          boxesRaw: outputs[boxesIdx],
          confidenceThreshold: confidenceThreshold,
          maxDetections: maxDetections,
          iouThreshold: iouThreshold,
          inputSize: inputSize,
          classMap: cocoClassMap ?? cocoFoodLabels,
          fallbackLabels: labels,
          nutritionLookup: nutritionLookup,
        );
      }
    }

    return parseSingleOutput(
      rawOutput: outputs.first,
      labels: labels,
      confidenceThreshold: confidenceThreshold,
      maxDetections: maxDetections,
      iouThreshold: iouThreshold,
      inputSize: inputSize,
      nutritionLookup: nutritionLookup,
    );
  }

  /// Giải mã chuẩn RT-DETR HuggingFace: `logits [1, N, C]` và `pred_boxes [1, N, 4]`.
  static List<DetectionResult> parseDualOutputs({
    required Object? logitsRaw,
    required Object? boxesRaw,
    required double confidenceThreshold,
    int maxDetections = 10,
    double iouThreshold = 0.55,
    int inputSize = 640,
    Map<int, String> classMap = cocoFoodLabels,
    List<String> fallbackLabels = const [],
    NutritionInfo? Function(String label)? nutritionLookup,
  }) {
    if (logitsRaw is! List || logitsRaw.isEmpty) return const [];
    if (boxesRaw is! List || boxesRaw.isEmpty) return const [];

    final logitsBatch = logitsRaw.first;
    final boxesBatch = boxesRaw.first;
    if (logitsBatch is! List || boxesBatch is! List) return const [];

    final count = math.min(logitsBatch.length, boxesBatch.length);
    if (count == 0) return const [];

    final isLogits = _hasLogitRange(logitsBatch);
    final results = <DetectionResult>[];

    for (var i = 0; i < count; i++) {
      final clsRow = logitsBatch[i];
      final boxRow = boxesBatch[i];
      if (clsRow is! List || boxRow is! List || boxRow.length < 4) continue;

      final useCocoFoodFilter = clsRow.length >= 80;
      var bestClass = -1;
      var bestScore = 0.0;

      for (var c = 0; c < clsRow.length; c++) {
        if (useCocoFoodFilter && !classMap.containsKey(c)) continue;
        final raw = (clsRow[c] as num).toDouble();
        final score = isLogits ? sigmoid(raw) : raw;
        if (score > bestScore) {
          bestScore = score;
          bestClass = c;
        }
      }

      if (bestClass < 0 || bestScore < confidenceThreshold) continue;

      final rect = _decodeBox(
        (boxRow[0] as num).toDouble(),
        (boxRow[1] as num).toDouble(),
        (boxRow[2] as num).toDouble(),
        (boxRow[3] as num).toDouble(),
        inputSize,
      );
      if (rect == null) continue;

      final label = useCocoFoodFilter
          ? classMap[bestClass]!
          : (bestClass < fallbackLabels.length
              ? fallbackLabels[bestClass]
              : 'class_$bestClass');

      results.add(
        DetectionResult(
          normalizedBox: rect,
          classId: bestClass,
          label: label,
          confidence: bestScore.clamp(0.0, 1.0),
          nutrition: nutritionLookup?.call(label),
        ),
      );
    }

    results.sort((a, b) => b.confidence.compareTo(a.confidence));
    return deduplicateByIoU(
      results,
      iouThreshold: iouThreshold,
      maxDetections: maxDetections,
    );
  }

  /// Giải mã đầu ra 1 tensor `[1, N, 6]` hoặc `[1, N, 4 + numClasses]`.
  static List<DetectionResult> parseSingleOutput({
    required Object? rawOutput,
    required List<String> labels,
    required double confidenceThreshold,
    int maxDetections = 10,
    double iouThreshold = 0.55,
    int inputSize = 640,
    NutritionInfo? Function(String label)? nutritionLookup,
  }) {
    if (rawOutput is! List || rawOutput.isEmpty) return const [];
    final batch0 = rawOutput.first;
    if (batch0 is! List) return const [];

    final isCompactSixCol =
        batch0.isNotEmpty && batch0.first is List && (batch0.first as List).length == 6;
    final isLogits = !isCompactSixCol && _hasLogitRange(batch0, startCol: 4);
    final results = <DetectionResult>[];

    for (final row in batch0) {
      if (row is! List || row.length < 5) continue;
      if (isCompactSixCol && row.length < 6) continue;

      var bestClass = -1;
      var bestScore = 0.0;
      if (isCompactSixCol) {
        bestScore = (row[4] as num).toDouble();
        bestClass = (row[5] as num).round();
      } else {
        for (var c = 4; c < row.length; c++) {
          final raw = (row[c] as num).toDouble();
          final score = isLogits ? sigmoid(raw) : raw;
          if (score > bestScore) {
            bestScore = score;
            bestClass = c - 4;
          }
        }
      }

      if (bestClass < 0 || bestScore < confidenceThreshold) continue;

      final rect = _decodeBox(
        (row[0] as num).toDouble(),
        (row[1] as num).toDouble(),
        (row[2] as num).toDouble(),
        (row[3] as num).toDouble(),
        inputSize,
      );
      if (rect == null) continue;

      final label = bestClass < labels.length
          ? labels[bestClass]
          : 'class_$bestClass';
      final nutrition = nutritionLookup?.call(label);
      if (labels.length > 20 && nutritionLookup != null && nutrition == null) {
        continue;
      }

      results.add(
        DetectionResult(
          normalizedBox: rect,
          classId: bestClass,
          label: label,
          confidence: bestScore.clamp(0.0, 1.0),
          nutrition: nutrition,
        ),
      );
    }

    results.sort((a, b) => b.confidence.compareTo(a.confidence));
    return deduplicateByIoU(
      results,
      iouThreshold: iouThreshold,
      maxDetections: maxDetections,
    );
  }

  static int _lastDim(Object? tensor) {
    if (tensor is! List || tensor.isEmpty) return -1;
    final b0 = tensor.first;
    if (b0 is! List || b0.isEmpty) return -1;
    final row0 = b0.first;
    return row0 is List ? row0.length : -1;
  }

  static bool _hasLogitRange(List<dynamic> batch, {int startCol = 0}) {
    for (final row in batch) {
      if (row is! List || row.length <= startCol) continue;
      for (var c = startCol; c < row.length; c++) {
        final v = (row[c] as num).toDouble();
        if (v < 0.0 || v > 1.0) return true;
      }
    }
    return false;
  }

  static Rect? _decodeBox(
    double cx,
    double cy,
    double w,
    double h,
    int inputSize,
  ) {
    if (w <= 0 || h <= 0) return null;
    final isPixelScale = cx > 1.5 || cy > 1.5 || w > 1.5 || h > 1.5;
    final scale = isPixelScale ? inputSize.toDouble() : 1.0;

    final left = ((cx - w / 2) / scale).clamp(0.0, 1.0);
    final top = ((cy - h / 2) / scale).clamp(0.0, 1.0);
    final right = ((cx + w / 2) / scale).clamp(0.0, 1.0);
    final bottom = ((cy + h / 2) / scale).clamp(0.0, 1.0);
    if (right <= left || bottom <= top) return null;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  static double sigmoid(double x) {
    if (x >= 0) {
      final z = math.exp(-x);
      return 1.0 / (1.0 + z);
    }
    final z = math.exp(x);
    return z / (1.0 + z);
  }

  static List<DetectionResult> deduplicateByIoU(
    List<DetectionResult> sorted, {
    required double iouThreshold,
    required int maxDetections,
  }) {
    final kept = <DetectionResult>[];
    for (final candidate in sorted) {
      var overlaps = false;
      for (final existing in kept) {
        if (existing.classId == candidate.classId &&
            iou(existing.normalizedBox, candidate.normalizedBox) > iouThreshold) {
          overlaps = true;
          break;
        }
      }
      if (!overlaps) {
        kept.add(candidate);
        if (kept.length >= maxDetections) break;
      }
    }
    return kept;
  }

  static double iou(Rect a, Rect b) {
    final interLeft = math.max(a.left, b.left);
    final interTop = math.max(a.top, b.top);
    final interRight = math.min(a.right, b.right);
    final interBottom = math.min(a.bottom, b.bottom);
    final interW = math.max(0.0, interRight - interLeft);
    final interH = math.max(0.0, interBottom - interTop);
    final interArea = interW * interH;
    if (interArea <= 0) return 0.0;
    final unionArea = a.width * a.height + b.width * b.height - interArea;
    return unionArea > 0 ? interArea / unionArea : 0.0;
  }
}

/// Tiền xử lý ảnh tĩnh (JPG/PNG), tự xoay theo EXIF để khớp khung hiển thị.
PreprocessedImage? preprocessImageBytes(
  Uint8List imageBytes, {
  int inputSize = 640,
}) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final ratio = oriented.height > 0 ? oriented.width / oriented.height : 1.0;
  return PreprocessedImage(_imageToNchwFloats(oriented, inputSize), ratio);
}

Float32List _imageToNchwFloats(img.Image source, int size) {
  final resized = img.copyResize(
    source,
    width: size,
    height: size,
    interpolation: img.Interpolation.linear,
  );
  final planeSize = size * size;
  final rgbBytes = resized.getBytes(order: img.ChannelOrder.rgb);
  final inputFloats = Float32List(3 * planeSize);
  for (var i = 0; i < planeSize; i++) {
    final base = i * 3;
    inputFloats[i] = rgbBytes[base] / 255.0;
    inputFloats[planeSize + i] = rgbBytes[base + 1] / 255.0;
    inputFloats[2 * planeSize + i] = rgbBytes[base + 2] / 255.0;
  }
  return inputFloats;
}

/// Chuyển trực tiếp YUV420 (3 planes) sang tensor NCHW [1, 3, size, size], có xoay & lật gương.
Float32List preprocessYuvToNchw(YuvFrameParams p) {
  final size = p.inputSize;
  final planeSize = size * size;
  final floats = Float32List(3 * planeSize);
  final angle = ((p.sensorOrientation % 360) + 360) % 360;
  final rotatedSwap = angle == 90 || angle == 270;
  final outW = rotatedSwap ? p.height : p.width;
  final outH = rotatedSwap ? p.width : p.height;

  for (var dy = 0; dy < size; dy++) {
    final oy = ((dy + 0.5) * outH / size).floor().clamp(0, outH - 1);
    for (var dx = 0; dx < size; dx++) {
      var ox = ((dx + 0.5) * outW / size).floor().clamp(0, outW - 1);
      if (p.isFrontCamera) {
        ox = outW - 1 - ox;
      }

      final (sx, sy) = _inverseRotate(ox, oy, p.width, p.height, angle);
      final yIdx = sy * p.yRowStride + sx;
      final uvIdx = (sy >> 1) * p.uvRowStride + (sx >> 1) * p.uvPixelStride;

      final yp = p.y[yIdx];
      final up = p.u[uvIdx];
      final vp = p.v[uvIdx];

      final idx = dy * size + dx;
      _writeYuvPixel(floats, idx, planeSize, yp, up, vp);
    }
  }
  return floats;
}

/// Chuyển NV21 (1 plane) sang tensor NCHW [1, 3, size, size].
Float32List preprocessNv21ToNchw(Nv21FrameParams p) {
  final size = p.inputSize;
  final planeSize = size * size;
  final floats = Float32List(3 * planeSize);
  final angle = ((p.sensorOrientation % 360) + 360) % 360;
  final rotatedSwap = angle == 90 || angle == 270;
  final outW = rotatedSwap ? p.height : p.width;
  final outH = rotatedSwap ? p.width : p.height;
  final yPlaneBytes = p.yRowStride * p.height;

  for (var dy = 0; dy < size; dy++) {
    final oy = ((dy + 0.5) * outH / size).floor().clamp(0, outH - 1);
    for (var dx = 0; dx < size; dx++) {
      var ox = ((dx + 0.5) * outW / size).floor().clamp(0, outW - 1);
      if (p.isFrontCamera) {
        ox = outW - 1 - ox;
      }

      final (sx, sy) = _inverseRotate(ox, oy, p.width, p.height, angle);
      final yIdx = sy * p.yRowStride + sx;
      final uvOffset = yPlaneBytes + (sy >> 1) * p.yRowStride + (sx & ~1);

      final yp = p.bytes[yIdx];
      final vp = uvOffset < p.bytes.length ? p.bytes[uvOffset] : 128;
      final up = uvOffset + 1 < p.bytes.length ? p.bytes[uvOffset + 1] : 128;

      final idx = dy * size + dx;
      _writeYuvPixel(floats, idx, planeSize, yp, up, vp);
    }
  }
  return floats;
}

/// Chuyển BGRA8888 (1 plane) sang tensor NCHW [1, 3, size, size].
Float32List preprocessBgraToNchw(BgraFrameParams p) {
  final size = p.inputSize;
  final planeSize = size * size;
  final floats = Float32List(3 * planeSize);
  final angle = ((p.sensorOrientation % 360) + 360) % 360;
  final rotatedSwap = angle == 90 || angle == 270;
  final outW = rotatedSwap ? p.height : p.width;
  final outH = rotatedSwap ? p.width : p.height;

  for (var dy = 0; dy < size; dy++) {
    final oy = ((dy + 0.5) * outH / size).floor().clamp(0, outH - 1);
    for (var dx = 0; dx < size; dx++) {
      var ox = ((dx + 0.5) * outW / size).floor().clamp(0, outW - 1);
      if (p.isFrontCamera) {
        ox = outW - 1 - ox;
      }

      final (sx, sy) = _inverseRotate(ox, oy, p.width, p.height, angle);
      final offset = sy * p.bytesPerRow + sx * 4;
      final b = p.bytes[offset];
      final g = p.bytes[offset + 1];
      final r = p.bytes[offset + 2];

      final idx = dy * size + dx;
      floats[idx] = r / 255.0;
      floats[planeSize + idx] = g / 255.0;
      floats[2 * planeSize + idx] = b / 255.0;
    }
  }
  return floats;
}

(int, int) _inverseRotate(int ox, int oy, int srcW, int srcH, int angle) {
  switch (angle) {
    case 90:
      return (oy.clamp(0, srcW - 1), (srcH - 1 - ox).clamp(0, srcH - 1));
    case 180:
      return ((srcW - 1 - ox).clamp(0, srcW - 1), (srcH - 1 - oy).clamp(0, srcH - 1));
    case 270:
      return ((srcW - 1 - oy).clamp(0, srcW - 1), ox.clamp(0, srcH - 1));
    default:
      return (ox.clamp(0, srcW - 1), oy.clamp(0, srcH - 1));
  }
}

void _writeYuvPixel(
  Float32List floats,
  int idx,
  int planeSize,
  int yp,
  int up,
  int vp,
) {
  final uDiff = up - 128;
  final vDiff = vp - 128;
  final r = (yp + 1.402 * vDiff).round().clamp(0, 255);
  final g = (yp - 0.344136 * uDiff - 0.714136 * vDiff).round().clamp(0, 255);
  final b = (yp + 1.772 * uDiff).round().clamp(0, 255);
  floats[idx] = r / 255.0;
  floats[planeSize + idx] = g / 255.0;
  floats[2 * planeSize + idx] = b / 255.0;
}
