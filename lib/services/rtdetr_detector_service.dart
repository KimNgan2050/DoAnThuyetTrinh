import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/food_detection.dart';
import 'nutrition_service.dart';
import 'rtdetr_postprocessor.dart';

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

class _CachedDish {
  final Rect box;
  final Food101Prediction pred;
  final int timestampMs;

  const _CachedDish({
    required this.box,
    required this.pred,
    required this.timestampMs,
  });
}

/// Service chạy suy luận 2 tầng: RT-DETR (định vị) + Food-101 (phân loại 101 món).
class RtdetrDetectorService {
  static const String modelAssetPath = 'assets/models/food_rtdetr.onnx';
  static const String labelsAssetPath = 'assets/models/labels.txt';
  static const String classifierAssetPath =
      'assets/models/food101_classifier.onnx';
  static const String classifierLabelsAssetPath =
      'assets/models/food101_labels.txt';
  static const int inputSize = 640;
  static const int classifierInputSize = 224;
  static const int maxDetections = 10;
  static const int _stage2CacheTtlMs = 1200;

  double confidenceThreshold = 0.45;
  final ValueNotifier<bool> classifierReady = ValueNotifier<bool>(false);

  OrtSession? _session;
  OrtSession? _classifierSession;
  List<String> _labels = [];
  List<String> _food101Labels = [];
  final List<_CachedDish> _liveCache = [];
  Future<void> _inferenceTail = Future<void>.value();
  bool _initialized = false;
  String? _loadError;

  bool get isModelLoaded => _session != null;
  bool get isClassifierLoaded => _classifierSession != null;
  String? get loadError => _loadError;
  List<String> get labels => List.unmodifiable(_labels);

  void clearLiveCache() => _liveCache.clear();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _inferenceTail = _inferenceTail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  String get modelFormatLabel {
    final session = _session;
    if (session == null) return 'Chưa có file .onnx';
    if (_classifierSession != null) return 'RT-DETR + Food101';
    return session.outputCount >= 2 ? 'RT-DETR R18 ONNX' : 'RT-DETR ONNX';
  }

  /// Khởi tạo ONNX Runtime, nạp RT-DETR trước để mở camera tức thì, Food-101 nạp nền.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await NutritionService.instance.ensureLoaded();

    final labelsRaw = await rootBundle.loadString(labelsAssetPath);
    _labels = _parseLines(labelsRaw);

    try {
      OrtEnv.instance.init();
      final supportDir = await getApplicationSupportDirectory();
      _session = await _loadSessionFromAsset(
        assetPath: modelAssetPath,
        targetFileName: 'food_rtdetr.onnx',
        supportDir: supportDir,
      );
      _loadError = null;
      debugPrint(
        'RtdetrDetectorService: Loaded ${_session?.inputNames} -> ${_session?.outputNames}',
      );
    } catch (e, st) {
      _session = null;
      _loadError = e.toString();
      debugPrint('RtdetrDetectorService load error: $e\n$st');
    }

    unawaited(_initClassifier());
  }

  Future<void> _initClassifier() async {
    try {
      final raw = await rootBundle.loadString(classifierLabelsAssetPath);
      _food101Labels = _parseLines(raw);
      final supportDir = await getApplicationSupportDirectory();
      final session = await _loadSessionFromAsset(
        assetPath: classifierAssetPath,
        targetFileName: 'food101_classifier.onnx',
        supportDir: supportDir,
      );
      if (!_initialized) {
        session.release();
        return;
      }
      _classifierSession = session;
      classifierReady.value = true;
      debugPrint(
        'RtdetrDetectorService: Loaded Food-101 classifier (${_food101Labels.length} classes)',
      );
    } catch (e) {
      _classifierSession = null;
      debugPrint('RtdetrDetectorService classifier skipped: $e');
    }
  }

  Future<OrtSession> _loadSessionFromAsset({
    required String assetPath,
    required String targetFileName,
    required Directory supportDir,
  }) async {
    final modelFile = File(p.join(supportDir.path, targetFileName));
    final modelData = await rootBundle.load(assetPath);
    final needsCopy = !await modelFile.exists() ||
        await modelFile.length() != modelData.lengthInBytes;
    if (needsCopy) {
      await modelFile.writeAsBytes(
        modelData.buffer.asUint8List(
          modelData.offsetInBytes,
          modelData.lengthInBytes,
        ),
        flush: true,
      );
    }

    final threads = math.min(4, math.max(2, Platform.numberOfProcessors ~/ 2));
    final options = OrtSessionOptions()
      ..setIntraOpNumThreads(threads)
      ..setInterOpNumThreads(1)
      ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll);
    try {
      options.appendXnnpackProvider();
    } catch (_) {}

    try {
      return OrtSession.fromFile(modelFile, options);
    } finally {
      options.release();
    }
  }

  static List<String> _parseLines(String raw) {
    return raw
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  /// Nhận diện từ dữ liệu ảnh tĩnh (JPG/PNG).
  Future<DetectionOutput> detectFromImageBytes(Uint8List imageBytes) async {
    if (_session == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    final sw = Stopwatch()..start();
    final decoded = await compute(_decodeAndEncodeImageTask, imageBytes);
    if (decoded == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }

    return _serialized(() async {
      final stage1 = await _runRtdetrTensor(decoded.rtdetr.floats);
      final refined = await _refineImageWithStage2(
        stage1,
        decoded.oriented,
        allowCenterFallback: true,
      );

      sw.stop();
      return DetectionOutput(
        detections: refined,
        inferenceMs: sw.elapsedMilliseconds,
        imageAspectRatio: decoded.rtdetr.aspectRatio,
      );
    });
  }

  /// Bước 1 của ZSL: tạo nhanh JPEG & tensor YUV để đóng băng màn hình ngay lập tức.
  Future<PreparedZslCapture> prepareZslCapture(YuvFrameParams params) {
    return compute(prepareZslCaptureTask, params);
  }

  /// Bước 2 của ZSL: chạy suy luận đầy đủ 2 tầng (tuần tự hóa an toàn) trên gói đã chụp.
  Future<DetectionOutput> detectPreparedZslBundle(
    YuvCameraBundle bundle,
  ) async {
    if (_session == null) {
      return DetectionOutput(
        detections: const [],
        inferenceMs: 0,
        imageAspectRatio: bundle.aspectRatio,
      );
    }
    return _serialized(() async {
      final sw = Stopwatch()..start();
      final stage1 = await _runRtdetrTensor(bundle.floats);
      final detections = await _refineRgbBundleWithStage2(
        stage1,
        bundle,
        maxBoxes: 4,
        useCache: false,
        allowCenterFallback: true,
      );
      sw.stop();
      return DetectionOutput(
        detections: detections,
        inferenceMs: sw.elapsedMilliseconds,
        imageAspectRatio: bundle.aspectRatio,
      );
    });
  }

  /// Chụp tức thời (Zero-Shutter-Lag) & phân tích đầy đủ trực tiếp từ khung YUV420.
  Future<({CapturedCameraFrame frame, DetectionOutput output})?>
      captureAndDetectFromYuv(YuvFrameParams params) async {
    if (_session == null) return null;
    final prepared = await prepareZslCapture(params);
    final output = await detectPreparedZslBundle(prepared.bundle);
    return (frame: prepared.frame, output: output);
  }

  /// Nhận diện từ khung hình Camera stream (YUV420 1-pass, NV21 hoặc BGRA8888).
  Future<DetectionOutput> detectFromCameraImage(
    CameraImage cameraImage, {
    int sensorOrientation = 90,
    bool isFrontCamera = false,
  }) async {
    if (_session == null || cameraImage.planes.isEmpty) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    final sw = Stopwatch()..start();

    if (cameraImage.planes.length >= 3) {
      final params = YuvFrameParams(
        width: cameraImage.width,
        height: cameraImage.height,
        yRowStride: cameraImage.planes[0].bytesPerRow,
        uvRowStride: cameraImage.planes[1].bytesPerRow,
        uvPixelStride: cameraImage.planes[1].bytesPerPixel ?? 1,
        sensorOrientation: sensorOrientation,
        isFrontCamera: isFrontCamera,
        y: Uint8List.fromList(cameraImage.planes[0].bytes),
        u: Uint8List.fromList(cameraImage.planes[1].bytes),
        v: Uint8List.fromList(cameraImage.planes[2].bytes),
        inputSize: inputSize,
      );
      final bundle = await compute(preprocessYuvCameraBundle, params);
      return _serialized(() async {
        final stage1 = await _runRtdetrTensor(bundle.floats);
        final finalDetections = await _refineRgbBundleWithStage2(
          stage1,
          bundle,
          maxBoxes: 2,
          useCache: true,
          allowCenterFallback: false,
        );

        sw.stop();
        return DetectionOutput(
          detections: finalDetections,
          inferenceMs: sw.elapsedMilliseconds,
        );
      });
    }

    final Float32List inputFloats;
    if (cameraImage.format.group == ImageFormatGroup.bgra8888) {
      final params = BgraFrameParams(
        width: cameraImage.width,
        height: cameraImage.height,
        bytesPerRow: cameraImage.planes[0].bytesPerRow,
        sensorOrientation: sensorOrientation,
        isFrontCamera: isFrontCamera,
        bytes: Uint8List.fromList(cameraImage.planes[0].bytes),
        inputSize: inputSize,
      );
      inputFloats = await compute(preprocessBgraToNchw, params);
    } else {
      final params = Nv21FrameParams(
        width: cameraImage.width,
        height: cameraImage.height,
        yRowStride: cameraImage.planes[0].bytesPerRow,
        sensorOrientation: sensorOrientation,
        isFrontCamera: isFrontCamera,
        bytes: Uint8List.fromList(cameraImage.planes[0].bytes),
        inputSize: inputSize,
      );
      inputFloats = await compute(preprocessNv21ToNchw, params);
    }

    return _serialized(() async {
      final detections = await _runRtdetrTensor(inputFloats);
      sw.stop();
      return DetectionOutput(
        detections: detections,
        inferenceMs: sw.elapsedMilliseconds,
      );
    });
  }

  Future<List<DetectionResult>> _runRtdetrTensor(
    Float32List inputFloats,
  ) async {
    final session = _session;
    if (session == null) return const [];

    final inputName = session.inputNames.first;
    final inputOrt = OrtValueTensor.createTensorWithDataList(
      inputFloats,
      [1, 3, inputSize, inputSize],
    );
    final runOptions = OrtRunOptions();
    List<OrtValue?> outputs = const [];

    try {
      outputs =
          await session.runAsync(runOptions, {inputName: inputOrt}) ?? const [];
      final rawValues = outputs.map((e) => e?.value).toList(growable: false);
      return RtdetrPostprocessor.parseOutputs(
        outputs: rawValues,
        outputNames: session.outputNames,
        labels: _labels,
        confidenceThreshold: confidenceThreshold,
        maxDetections: maxDetections,
        inputSize: inputSize,
        cocoClassMap:
            _classifierSession != null ? cocoFoodAndBowlLabels : cocoFoodLabels,
        nutritionLookup: NutritionService.instance.lookup,
      );
    } finally {
      inputOrt.release();
      runOptions.release();
      for (final out in outputs) {
        out?.release();
      }
    }
  }

  Future<List<DetectionResult>> _refineImageWithStage2(
    List<DetectionResult> stage1,
    img.Image orientedImage, {
    required bool allowCenterFallback,
  }) async {
    if (_classifierSession == null) return stage1;

    final refined = <DetectionResult>[];
    for (final det in stage1.take(4)) {
      final floats = preprocessCropForClassifier(
        orientedImage,
        det.normalizedBox,
        inputSize: classifierInputSize,
      );
      final pred = await _classifyFloats(floats);
      final updated = refineDetectionWithFood101(
        det,
        pred,
        nutritionLookup: NutritionService.instance.lookup,
      );
      if (updated != null) {
        refined.add(updated);
      }
    }

    if (refined.isEmpty && allowCenterFallback) {
      const centerBox = Rect.fromLTRB(0.08, 0.08, 0.92, 0.92);
      final floats = preprocessCropForClassifier(
        orientedImage,
        centerBox,
        inputSize: classifierInputSize,
      );
      final pred = await _classifyFloats(floats);
      if (pred != null && pred.confidence >= 0.50) {
        refined.add(
          DetectionResult(
            normalizedBox: centerBox,
            classId: pred.classId + 100,
            label: pred.label,
            confidence: pred.confidence,
            nutrition: NutritionService.instance.lookup(pred.label),
          ),
        );
      }
    }

    return refined;
  }

  Future<List<DetectionResult>> _refineRgbBundleWithStage2(
    List<DetectionResult> stage1,
    YuvCameraBundle bundle, {
    required int maxBoxes,
    required bool useCache,
    required bool allowCenterFallback,
  }) async {
    if (_classifierSession == null) return stage1;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (useCache) {
      _liveCache.removeWhere((c) => nowMs - c.timestampMs > _stage2CacheTtlMs);
    }

    final refined = <DetectionResult>[];
    for (final det in stage1.take(maxBoxes)) {
      Food101Prediction? pred;
      if (useCache) {
        for (final cached in _liveCache) {
          if (RtdetrPostprocessor.iou(det.normalizedBox, cached.box) >= 0.72) {
            pred = cached.pred;
            break;
          }
        }
      }

      if (pred == null) {
        final floats = preprocessCropFromRgbBytes(
          bundle.previewRgb,
          bundle.previewSize,
          bundle.previewSize,
          det.normalizedBox,
          inputSize: classifierInputSize,
        );
        pred = await _classifyFloats(floats);
        if (useCache && pred != null) {
          _liveCache.add(
            _CachedDish(
              box: det.normalizedBox,
              pred: pred,
              timestampMs: nowMs,
            ),
          );
        }
      }

      final updated = refineDetectionWithFood101(
        det,
        pred,
        nutritionLookup: NutritionService.instance.lookup,
      );
      if (updated != null) {
        refined.add(updated);
      }
    }

    if (refined.isEmpty && allowCenterFallback) {
      const centerBox = Rect.fromLTRB(0.08, 0.08, 0.92, 0.92);
      final floats = preprocessCropFromRgbBytes(
        bundle.previewRgb,
        bundle.previewSize,
        bundle.previewSize,
        centerBox,
        inputSize: classifierInputSize,
      );
      final pred = await _classifyFloats(floats);
      if (pred != null && pred.confidence >= 0.50) {
        refined.add(
          DetectionResult(
            normalizedBox: centerBox,
            classId: pred.classId + 100,
            label: pred.label,
            confidence: pred.confidence,
            nutrition: NutritionService.instance.lookup(pred.label),
          ),
        );
      }
    }

    return refined;
  }

  Future<Food101Prediction?> _classifyFloats(Float32List floats) async {
    final session = _classifierSession;
    if (session == null) return null;

    final inputName = session.inputNames.first;
    final inputOrt = OrtValueTensor.createTensorWithDataList(
      floats,
      [1, 3, classifierInputSize, classifierInputSize],
    );
    final runOptions = OrtRunOptions();
    List<OrtValue?> outputs = const [];

    try {
      outputs =
          await session.runAsync(runOptions, {inputName: inputOrt}) ?? const [];
      if (outputs.isEmpty) return null;
      return Food101Postprocessor.parseLogits(
        outputs.first?.value,
        _food101Labels,
      );
    } finally {
      inputOrt.release();
      runOptions.release();
      for (final out in outputs) {
        out?.release();
      }
    }
  }

  void dispose() {
    _session?.release();
    _session = null;
    _classifierSession?.release();
    _classifierSession = null;
    classifierReady.dispose();
    if (_initialized) {
      OrtEnv.instance.release();
      _initialized = false;
    }
  }
}

class _DecodedAndEncoded {
  final img.Image oriented;
  final PreprocessedImage rtdetr;

  const _DecodedAndEncoded(this.oriented, this.rtdetr);
}

_DecodedAndEncoded? _decodeAndEncodeImageTask(Uint8List bytes) {
  final oriented = decodeOrientedImageBytes(bytes);
  if (oriented == null) return null;
  final encoded = encodeImageForRtdetr(
    oriented,
    inputSize: RtdetrDetectorService.inputSize,
  );
  return _DecodedAndEncoded(oriented, encoded);
}
