import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../../models/food_detection.dart';
import '../../services/diary_database.dart';
import '../../services/rtdetr_detector_service.dart';
import '../widgets/bounding_box_painter.dart';

/// Màn hình quét thực phẩm thời gian thực qua Camera.
class CameraScanScreen extends StatefulWidget {
  final RtdetrDetectorService detector;
  final VoidCallback onDiaryUpdated;
  final bool isActive;

  const CameraScanScreen({
    super.key,
    required this.detector,
    required this.onDiaryUpdated,
    this.isActive = true,
  });

  @override
  State<CameraScanScreen> createState() => _CameraScanScreenState();
}

class _CameraScanScreenState extends State<CameraScanScreen> {
  CameraController? _controller;
  List<DetectionResult> _detections = [];
  bool _isProcessing = false;
  bool _isStreaming = false;
  bool _scanEnabled = false;
  int _lastInferenceMs = 0;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _cameraError = 'Không tìm thấy camera trên thiết bị.');
        return;
      }

      final backCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        backCamera,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() => _controller = controller);
      await _startStream();
    } catch (e) {
      if (mounted) {
        setState(() => _cameraError = 'Lỗi khởi tạo camera: $e');
      }
    }
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (controller == null || _isStreaming || !widget.detector.isModelLoaded) {
      return;
    }

    _isStreaming = true;
    await controller.startImageStream((image) async {
      if (!widget.isActive || !_scanEnabled || _isProcessing || !mounted) return;
      _isProcessing = true;
      try {
        final result = await widget.detector.detectFromCameraImage(
          image,
          sensorOrientation: controller.description.sensorOrientation,
        );
        if (mounted) {
          setState(() {
            _detections = result.detections;
            _lastInferenceMs = result.inferenceMs;
          });
        }
        // Nghỉ 600ms giữa các frame để máy ảo không bị quá tải CPU gây ANR.
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } finally {
        _isProcessing = false;
      }
    });
  }

  Future<void> _saveMeal(DetectionResult det) async {
    final n = det.nutrition;
    final entry = MealLogEntry(
      foodKey: det.label,
      foodName: det.displayName,
      mealType: 'Bữa chính',
      servings: 1.0,
      calories: n?.calories ?? 0,
      protein: n?.protein ?? 0,
      carbs: n?.carbs ?? 0,
      fat: n?.fat ?? 0,
      createdAt: DateTime.now(),
    );
    await DiaryDatabase.instance.insertLog(entry);
    widget.onDiaryUpdated();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã lưu "${det.displayName}" vào nhật ký!')),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_cameraError!, textAlign: TextAlign.center),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }

    final fps = _lastInferenceMs > 0
        ? (1000 / _lastInferenceMs).toStringAsFixed(1)
        : '--';

    return Stack(
      fit: StackFit.expand,
      children: [
        CameraPreview(controller),
        CustomPaint(
          painter: BoundingBoxPainter(detections: _detections),
        ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StatusChip(
                icon: Icons.speed,
                label: 'FPS: $fps ($_lastInferenceMs ms)',
              ),
              _StatusChip(
                icon: widget.detector.isModelLoaded
                    ? Icons.check_circle
                    : Icons.warning_amber,
                label: widget.detector.isModelLoaded
                    ? 'RT-DETR ONNX'
                    : 'Chưa có file .onnx',
                color: widget.detector.isModelLoaded
                    ? Colors.green.shade700
                    : Colors.orange.shade800,
              ),
            ],
          ),
        ),
        if (widget.detector.isModelLoaded)
          Positioned(
            bottom: _detections.isNotEmpty ? 112 : 20,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.icon(
                onPressed: () {
                  setState(() {
                    _scanEnabled = !_scanEnabled;
                    if (!_scanEnabled) {
                      _detections = [];
                    }
                  });
                },
                style: FilledButton.styleFrom(
                  backgroundColor:
                      _scanEnabled ? Colors.red.shade600 : const Color(0xFF10B981),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                icon: Icon(_scanEnabled ? Icons.pause : Icons.play_arrow),
                label: Text(
                  _scanEnabled ? 'Tạm dừng quét AI' : 'Bắt đầu quét AI',
                ),
              ),
            ),
          ),
        if (!widget.detector.isModelLoaded)
          Positioned(
            bottom: 24,
            left: 16,
            right: 16,
            child: Card(
              color: Colors.black87,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  widget.detector.loadError != null
                      ? 'Lỗi nạp model ONNX:\n${widget.detector.loadError}'
                      : 'Chưa tìm thấy ${RtdetrDetectorService.modelAssetPath}.\n'
                          'Hãy chạy Notebook Colab trong thư mục ml_training/ để train và chép file food_rtdetr.onnx vào assets/models/.',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          ),
        if (_detections.isNotEmpty)
          Positioned(
            bottom: 16,
            left: 12,
            right: 12,
            child: SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _detections.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final det = _detections[index];
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                det.displayName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                det.nutrition != null
                                    ? '${det.nutrition!.calories.toStringAsFixed(0)} kcal / ${det.nutrition!.unit}'
                                    : '${(det.confidence * 100).toStringAsFixed(0)}%',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            onPressed: () => _saveMeal(det),
                            icon: const Icon(Icons.add),
                            tooltip: 'Lưu vào nhật ký',
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;

  const _StatusChip({
    required this.icon,
    required this.label,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (color ?? Colors.black87).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 16),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
