import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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

/// Service chạy suy luận mô hình RT-DETR (.onnx) trực tiếp trên thiết bị.
class RtdetrDetectorService {
  static const String modelAssetPath = 'assets/models/food_rtdetr.onnx';
  static const String labelsAssetPath = 'assets/models/labels.txt';
  static const int inputSize = 416;
  static const int maxDetections = 10;

  double confidenceThreshold = 0.45;

  OrtSession? _session;
  List<String> _labels = [];
  bool _initialized = false;
  String? _loadError;

  bool get isModelLoaded => _session != null;
  String? get loadError => _loadError;
  List<String> get labels => List.unmodifiable(_labels);

  String get modelFormatLabel {
    final session = _session;
    if (session == null) return 'Chưa có file .onnx';
    return session.outputCount >= 2 ? 'RT-DETR R18 ONNX' : 'RT-DETR ONNX';
  }

  /// Khởi tạo ONNX Runtime, nạp nhãn và đồng bộ file model vào bộ nhớ ứng dụng.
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

      final options = OrtSessionOptions()
        ..setSessionGraphOptimizationLevel(GraphOptimizationLevel.ortEnableAll)
        ..setIntraOpNumThreads(4)
        ..setInterOpNumThreads(1);
      try {
        _session = OrtSession.fromFile(modelFile, options);
      } finally {
        options.release();
      }
      _loadError = null;
      debugPrint(
        'RtdetrDetectorService: Loaded ${_session?.inputNames} -> ${_session?.outputNames}',
      );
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
    final prep = await compute(_preprocessBytesTask, imageBytes);
    if (prep == null) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    return _runTensor(prep.floats, sw, aspectRatio: prep.aspectRatio);
  }

  /// Nhận diện từ khung hình Camera stream (YUV420, NV21 hoặc BGRA8888).
  Future<DetectionOutput> detectFromCameraImage(
    CameraImage cameraImage, {
    int sensorOrientation = 90,
    bool isFrontCamera = false,
  }) async {
    if (_session == null || cameraImage.planes.isEmpty) {
      return const DetectionOutput(detections: [], inferenceMs: 0);
    }
    final sw = Stopwatch()..start();

    final Float32List inputFloats;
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
      inputFloats = await compute(preprocessYuvToNchw, params);
    } else if (cameraImage.format.group == ImageFormatGroup.bgra8888) {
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
    List<OrtValue?> outputs = const [];

    try {
      outputs =
          await session.runAsync(runOptions, {inputName: inputOrt}) ?? const [];
      final rawValues = outputs.map((e) => e?.value).toList(growable: false);
      final detections = RtdetrPostprocessor.parseOutputs(
        outputs: rawValues,
        outputNames: session.outputNames,
        labels: _labels,
        confidenceThreshold: confidenceThreshold,
        maxDetections: maxDetections,
        inputSize: inputSize,
        nutritionLookup: NutritionService.instance.lookup,
      );

      sw.stop();
      return DetectionOutput(
        detections: detections,
        inferenceMs: sw.elapsedMilliseconds,
        imageAspectRatio: aspectRatio,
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
    if (_initialized) {
      OrtEnv.instance.release();
      _initialized = false;
    }
  }
}

PreprocessedImage? _preprocessBytesTask(Uint8List bytes) {
  return preprocessImageBytes(bytes, inputSize: RtdetrDetectorService.inputSize);
}
