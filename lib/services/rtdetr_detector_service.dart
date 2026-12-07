import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/food_detection.dart';
import 'nutrition_service.dart';

class DetectionOutput {
  final List<DetectionResult> detections;
  final int inferenceMs;
  final double? imageAspectRatio;
  final String? debugInfo;

  const DetectionOutput({
    required this.detections,
    required this.inferenceMs,
    this.imageAspectRatio,
    this.debugInfo,
  });
}

/// Service chạy suy luận mô hình RT-DETR (.onnx) trực tiếp trên thiết bị.
class RtdetrDetectorService {
  static const String modelAssetPath = 'assets/models/food_rtdetr.onnx';
  static const String labelsAssetPath = 'assets/models/labels.txt';
  static const int inputSize = 416;
  static const double confidenceThreshold = 0.55;
  static const int maxDetections = 8;

  OrtSession? _session;
  List<String> _labels = [];
  bool _initialized = false;
  String? _loadError;

  bool get isModelLoaded => _session != null;
  String? get loadError => _loadError;
  List<String> get labels => List.unmodifiable(_labels);

  /// Khởi tạo ONNX Runtime, nạp nhãn và file model nếu đã có trong assets.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await NutritionService.instance.ensureLoaded();

    final labelsRaw = await rootBundle.loadString(labelsAssetPath);
    _labels = labelsRaw
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    try {
      OrtEnv.instance.init();
      final supportDir = await getApplicationSupportDirectory();
      final modelFile = File(p.join(supportDir.path, 'food_rtdetr.onnx'));
      final modelData = await rootBundle.load(modelAssetPath);
      if (!await modelFile.exists() ||
          await modelFile.length() != modelData.lengthInBytes) {
        await modelFile.writeAsBytes(
          modelData.buffer.asUint8List(
            modelData.offsetInBytes,
            modelData.lengthInBytes,
          ),
          flush: true,
        );
      }
      final options = OrtSessionOptions()
        ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll)
        ..setIntraOpNumThreads(4)
        ..setInterOpNumThreads(1);
      _session = OrtSession.fromFile(modelFile, options);
      options.release();
      _loadError = null;
      debugPrint('RtdetrDetectorService: Loaded model successfully!');
    } catch (e, st) {
      _session = null;
      _loadError = e.toString();
      debugPrint('RtdetrDetectorService load error: $e\n$st');
    }
  }

  /// Nhận diện từ dữ liệu ảnh tĩnh (JPG/PNG).
  Future<DetectionOutput> detectFromImageBytes(Uint8List imageBytes) async {
    if (_session == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    final sw = Stopwatch()..start();
    final prep = await compute(_preprocessImageBytes, imageBytes);
    if (prep == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    return _runTensor(prep.floats, sw, aspectRatio: prep.aspectRatio);
  }

  /// Nhận diện từ khung hình Camera stream (YUV420 trên Android).
  Future<DetectionOutput> detectFromCameraImage(
    CameraImage cameraImage, {
    int sensorOrientation = 90,
  }) async {
    if (_session == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    final sw = Stopwatch()..start();
    final yPlane = Uint8List.fromList(cameraImage.planes[0].bytes);
    final uPlane = Uint8List.fromList(cameraImage.planes[1].bytes);
    final vPlane = Uint8List.fromList(cameraImage.planes[2].bytes);
    final params = _YuvParams(
      width: cameraImage.width,
      height: cameraImage.height,
      yRowStride: cameraImage.planes[0].bytesPerRow,
      uvRowStride: cameraImage.planes[1].bytesPerRow,
      uvPixelStride: cameraImage.planes[1].bytesPerPixel ?? 1,
      sensorOrientation: sensorOrientation,
      y: yPlane,
      u: uPlane,
      v: vPlane,
    );
    final inputFloats = await compute(_preprocessYuvCamera, params);
    return _runTensor(inputFloats, sw);
  }

  Future<DetectionOutput> _runTensor(
    Float32List inputFloats,
    Stopwatch sw, {
    double? aspectRatio,
  }) async {
    final session = _session;
    if (session == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }

    final inputName = session.inputNames.first;
    final inputOrt = OrtValueTensor.createTensorWithDataList(
      inputFloats,
      [1, 3, inputSize, inputSize],
    );
    final runOptions = OrtRunOptions();
    final outputs =
        await session.runAsync(runOptions, {inputName: inputOrt}) ?? [];

    inputOrt.release();
    runOptions.release();

    final detections = <DetectionResult>[];
    String? debugInfo;
    if (outputs.isNotEmpty && outputs.first != null) {
      final rawOutput = outputs.first!.value;
      if (rawOutput is List && rawOutput.isNotEmpty && rawOutput.first is List) {
        final b0 = rawOutput.first as List;
        final rowLen = b0.isNotEmpty && b0.first is List ? (b0.first as List).length : 0;
        final sample = b0.isNotEmpty && b0.first is List
            ? (b0.first as List)
                .take(8)
                .map((e) => (e as num).toStringAsFixed(2))
                .join(', ')
            : '';
        debugInfo = 'shape=[${rawOutput.length}, ${b0.length}, $rowLen] r0=[$sample]';
      }
      detections.addAll(_parseRtdetrOutput(rawOutput));
    }

    for (final out in outputs) {
      out?.release();
    }

    sw.stop();
    return DetectionOutput(
      detections: detections,
      inferenceMs: sw.elapsedMilliseconds,
      imageAspectRatio: aspectRatio,
      debugInfo: debugInfo,
    );
  }

  /// Giải mã output [1, 300, 6] ([cx, cy, w, h, score, classId]) hoặc [1, 300, 4 + numClasses] của RT-DETR.
  List<DetectionResult> _parseRtdetrOutput(Object? rawOutput) {
    if (rawOutput is! List || rawOutput.isEmpty) return const [];
    final batch0 = rawOutput.first;
    if (batch0 is! List || batch0.isEmpty) return const [];

    final firstRow = batch0.first;
    final isCompactSixCol = firstRow is List && firstRow.length == 6;

    var isLogits = false;
    if (!isCompactSixCol) {
      for (final row in batch0) {
        if (row is! List || row.length < 5) continue;
        for (var c = 4; c < row.length; c++) {
          final v = (row[c] as num).toDouble();
          if (v < 0.0 || v > 1.0) {
            isLogits = true;
            break;
          }
        }
        if (isLogits) break;
      }
    }

    final results = <DetectionResult>[];
    for (final row in batch0) {
      if (row is! List || row.length < 6) continue;
      final cx = (row[0] as num).toDouble();
      final cy = (row[1] as num).toDouble();
      final w = (row[2] as num).toDouble();
      final h = (row[3] as num).toDouble();

      int bestClass = -1;
      double bestScore = 0.0;

      if (isCompactSixCol) {
        // Ultralytics >=8.3 end2end RT-DETR ONNX: [cx, cy, w, h, score, class_id]
        bestScore = (row[4] as num).toDouble();
        bestClass = (row[5] as num).round();
      } else {
        for (var c = 4; c < row.length; c++) {
          final raw = (row[c] as num).toDouble();
          final score = isLogits ? _sigmoid(raw) : raw;
          if (score > bestScore) {
            bestScore = score;
            bestClass = c - 4;
          }
        }
      }

      if (bestClass < 0 || bestScore < confidenceThreshold) continue;

      final isPixelScale = cx > 1.5 || cy > 1.5 || w > 1.5 || h > 1.5;
      final scale = isPixelScale ? inputSize.toDouble() : 1.0;

      final left = math.max(0.0, (cx - w / 2) / scale);
      final top = math.max(0.0, (cy - h / 2) / scale);
      final right = math.min(1.0, (cx + w / 2) / scale);
      final bottom = math.min(1.0, (cy + h / 2) / scale);

      final label = bestClass < _labels.length
          ? _labels[bestClass]
          : 'class_$bestClass';
      final nutrition = NutritionService.instance.lookup(label);
      if (_labels.length > 20 && nutrition == null) continue;

      results.add(
        DetectionResult(
          normalizedBox: Rect.fromLTRB(left, top, right, bottom),
          classId: bestClass,
          label: label,
          confidence: bestScore.clamp(0.0, 1.0),
          nutrition: nutrition,
        ),
      );
    }

    results.sort((a, b) => b.confidence.compareTo(a.confidence));
    return _deduplicateByIoU(results, iouThreshold: 0.55);
  }

  static double _sigmoid(double x) {
    if (x >= 0) {
      final z = math.exp(-x);
      return 1.0 / (1.0 + z);
    } else {
      final z = math.exp(x);
      return z / (1.0 + z);
    }
  }

  static List<DetectionResult> _deduplicateByIoU(
    List<DetectionResult> sorted, {
    required double iouThreshold,
  }) {
    final kept = <DetectionResult>[];
    for (final candidate in sorted) {
      var overlaps = false;
      for (final existing in kept) {
        if (existing.classId == candidate.classId &&
            _iou(existing.normalizedBox, candidate.normalizedBox) >
                iouThreshold) {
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

  static double _iou(Rect a, Rect b) {
    final interLeft = math.max(a.left, b.left);
    final interTop = math.max(a.top, b.top);
    final interRight = math.min(a.right, b.right);
    final interBottom = math.min(a.bottom, b.bottom);
    final interW = math.max(0.0, interRight - interLeft);
    final interH = math.max(0.0, interBottom - interTop);
    final interArea = interW * interH;
    if (interArea <= 0) return 0.0;
    final unionArea =
        a.width * a.height + b.width * b.height - interArea;
    return unionArea > 0 ? interArea / unionArea : 0.0;
  }

  void dispose() {
    _session?.release();
    _session = null;
    if (_initialized) {
      OrtEnv.instance.release();
      _initialized = false;
    }
  }
}

class _YuvParams {
  final int width;
  final int height;
  final int yRowStride;
  final int uvRowStride;
  final int uvPixelStride;
  final int sensorOrientation;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;

  const _YuvParams({
    required this.width,
    required this.height,
    required this.yRowStride,
    required this.uvRowStride,
    required this.uvPixelStride,
    required this.sensorOrientation,
    required this.y,
    required this.u,
    required this.v,
  });
}

class _PreprocessedImage {
  final Float32List floats;
  final double aspectRatio;
  const _PreprocessedImage(this.floats, this.aspectRatio);
}

_PreprocessedImage? _preprocessImageBytes(Uint8List imageBytes) {
  final decoded = img.decodeImage(imageBytes);
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final ratio = oriented.height > 0 ? oriented.width / oriented.height : 1.0;
  return _PreprocessedImage(_imageToNchwFloats(oriented), ratio);
}

Float32List _preprocessYuvCamera(_YuvParams p) {
  final out = img.Image(width: p.width, height: p.height);
  for (var y = 0; y < p.height; y++) {
    final yRowOffset = y * p.yRowStride;
    final uvRowOffset = (y >> 1) * p.uvRowStride;
    for (var x = 0; x < p.width; x++) {
      final uvIndex = uvRowOffset + (x >> 1) * p.uvPixelStride;
      final yp = p.y[yRowOffset + x];
      final up = p.u[uvIndex];
      final vp = p.v[uvIndex];

      final r = (yp + 1.402 * (vp - 128)).round().clamp(0, 255);
      final g =
          (yp - 0.344136 * (up - 128) - 0.714136 * (vp - 128)).round().clamp(0, 255);
      final b = (yp + 1.772 * (up - 128)).round().clamp(0, 255);
      out.setPixelRgb(x, y, r, g, b);
    }
  }
  final rotated = p.sensorOrientation != 0
      ? img.copyRotate(out, angle: p.sensorOrientation)
      : out;
  return _imageToNchwFloats(rotated);
}

Float32List _imageToNchwFloats(img.Image source) {
  const size = RtdetrDetectorService.inputSize;
  final resized = img.copyResize(
    source,
    width: size,
    height: size,
    interpolation: img.Interpolation.linear,
  );
  const planeSize = size * size;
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
