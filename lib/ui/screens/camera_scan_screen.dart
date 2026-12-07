import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../services/diary_database.dart';
import '../../services/health_advisor.dart';
import '../../services/rtdetr_detector_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bounding_box_painter.dart';
import '../widgets/health_advice_card.dart';
import '../widgets/save_meal_sheet.dart';

/// Màn hình quét thực phẩm thời gian thực và chụp phân tích bằng RT-DETR.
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

class _CameraScanScreenState extends State<CameraScanScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  CameraController? _controller;
  List<DetectionResult> _detections = [];
  Uint8List? _frozenImageBytes;
  double? _frozenAspectRatio;
  bool _isProcessing = false;
  bool _isStreaming = false;
  bool _scanEnabled = false;
  bool _flashOn = false;
  bool _showThresholdBar = false;
  int _lastInferenceMs = 0;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void didUpdateWidget(covariant CameraScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive && _scanEnabled) {
      setState(() => _scanEnabled = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _scanEnabled = false;
      _stopAndDisposeController();
    } else if (state == AppLifecycleState.resumed && mounted) {
      _initCamera(preferredIndex: _cameraIndex);
    }
  }

  Future<void> _stopAndDisposeController() async {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    if (_isStreaming) {
      _isStreaming = false;
      try {
        await controller.stopImageStream();
      } catch (_) {}
    }
    await controller.dispose();
  }

  Future<void> _initCamera({int preferredIndex = 0}) async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        if (mounted) {
          setState(
            () => _cameraError = 'Không tìm thấy camera trên thiết bị.',
          );
        }
        return;
      }

      var targetIdx = preferredIndex;
      if (targetIdx < 0 || targetIdx >= _cameras.length) {
        targetIdx = _cameras.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
        );
        if (targetIdx < 0) targetIdx = 0;
      }
      _cameraIndex = targetIdx;

      await _stopAndDisposeController();

      final controller = CameraController(
        _cameras[targetIdx],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _cameraError = null;
        _flashOn = false;
      });
      await _startStream();
    } catch (e) {
      if (mounted) {
        setState(() => _cameraError = 'Lỗi khởi tạo camera: $e');
      }
    }
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (controller == null ||
        _isStreaming ||
        !widget.detector.isModelLoaded ||
        !controller.value.isInitialized) {
      return;
    }

    _isStreaming = true;
    await controller.startImageStream((image) async {
      if (!widget.isActive ||
          !_scanEnabled ||
          _frozenImageBytes != null ||
          _isProcessing ||
          !mounted) {
        return;
      }
      _isProcessing = true;
      try {
        final isFront =
            controller.description.lensDirection == CameraLensDirection.front;
        final result = await widget.detector.detectFromCameraImage(
          image,
          sensorOrientation: controller.description.sensorOrientation,
          isFrontCamera: isFront,
        );
        if (mounted && _scanEnabled && _frozenImageBytes == null) {
          setState(() {
            _detections = result.detections;
            _lastInferenceMs = result.inferenceMs;
          });
        }
        await Future<void>.delayed(const Duration(milliseconds: 350));
      } finally {
        _isProcessing = false;
      }
    });
  }

  Future<void> _captureAndDetect() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        !widget.detector.isModelLoaded ||
        _isProcessing) {
      return;
    }

    setState(() {
      _scanEnabled = false;
      _isProcessing = true;
    });

    try {
      if (_isStreaming) {
        _isStreaming = false;
        await controller.stopImageStream();
      }
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final output = await widget.detector.detectFromImageBytes(bytes);
      if (mounted) {
        setState(() {
          _frozenImageBytes = bytes;
          _frozenAspectRatio = output.imageAspectRatio;
          _detections = output.detections;
          _lastInferenceMs = output.inferenceMs;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể chụp ảnh: $e')),
        );
      }
      await _startStream();
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<void> _resumeLiveCamera() async {
    setState(() {
      _frozenImageBytes = null;
      _frozenAspectRatio = null;
      _detections = [];
      _scanEnabled = true;
    });
    await _startStream();
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = !_flashOn;
    try {
      await controller.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Camera hiện tại không hỗ trợ đèn flash.'),
          ),
        );
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final nextIdx = (_cameraIndex + 1) % _cameras.length;
    setState(() {
      _scanEnabled = false;
      _frozenImageBytes = null;
      _detections = [];
    });
    await _initCamera(preferredIndex: nextIdx);
  }

  Future<void> _saveMeal(DetectionResult det) async {
    final entry = await showModalBottomSheet<MealLogEntry>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SaveMealSheet(
        detection: det,
        initialMealType: 'Bữa chính',
      ),
    );
    if (entry == null) return;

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
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_stopAndDisposeController());
    super.dispose();
  }

  double _previewAspectRatio(CameraController controller) {
    final size = controller.value.previewSize;
    if (size == null || size.width == 0 || size.height == 0) {
      return 3 / 4;
    }
    return size.height / size.width;
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.videocam_off_outlined,
                size: 48,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                _cameraError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textPrimary),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _initCamera(preferredIndex: _cameraIndex),
                icon: const Icon(Icons.refresh),
                label: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    final fps = _lastInferenceMs > 0
        ? (1000 / _lastInferenceMs).toStringAsFixed(1)
        : '--';
    final totalKcal = _detections.fold<double>(
      0,
      (sum, d) => sum + (d.nutrition?.calories ?? 0),
    );
    final displayRatio =
        _frozenAspectRatio ?? _previewAspectRatio(controller);

    return ColoredBox(
      color: AppColors.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: displayRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_frozenImageBytes != null)
                    Image.memory(_frozenImageBytes!, fit: BoxFit.fill)
                  else
                    CameraPreview(controller),
                  CustomPaint(
                    painter: BoundingBoxPainter(detections: _detections),
                  ),
                ],
              ),
            ),
          ),
          if (_frozenImageBytes == null)
            IgnorePointer(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.78,
                  heightFactor: 0.48,
                  child: CustomPaint(
                    painter: _ScanFramePainter(active: _scanEnabled),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 0,
            left: 16,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'AI Camera',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _StatusPill(
                                    dotColor: widget.detector.isModelLoaded
                                        ? AppColors.mint
                                        : AppColors.primary,
                                    label: widget.detector.modelFormatLabel,
                                  ),
                                  _StatusPill(
                                    label: '$fps FPS • $_lastInferenceMs ms',
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _CircleToolButton(
                          icon: _flashOn ? Icons.flash_on : Icons.flash_off,
                          tooltip: 'Đèn flash',
                          active: _flashOn,
                          onPressed: _toggleFlash,
                        ),
                        const SizedBox(width: 8),
                        _CircleToolButton(
                          icon: Icons.tune,
                          tooltip: 'Ngưỡng nhận diện',
                          active: _showThresholdBar,
                          onPressed: () => setState(
                            () => _showThresholdBar = !_showThresholdBar,
                          ),
                        ),
                        if (_cameras.length > 1) ...[
                          const SizedBox(width: 8),
                          _CircleToolButton(
                            icon: Icons.cameraswitch_outlined,
                            tooltip: 'Đổi camera',
                            onPressed: _switchCamera,
                          ),
                        ],
                      ],
                    ),
                    if (_detections.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.lavender,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'Phát hiện ${_detections.length} món • ${totalKcal.toStringAsFixed(0)} kcal',
                            style: const TextStyle(
                              color: AppColors.inkDark,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (_showThresholdBar) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.surfaceElevated),
                        ),
                        child: Row(
                          children: [
                            Text(
                              'Ngưỡng ${(widget.detector.confidenceThreshold * 100).round()}%',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: widget.detector.confidenceThreshold,
                                min: 0.25,
                                max: 0.85,
                                divisions: 12,
                                onChanged: (v) {
                                  setState(() {
                                    widget.detector.confidenceThreshold = v;
                                  });
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (widget.detector.isModelLoaded)
            Positioned(
              bottom: _detections.isNotEmpty ? 128 : 20,
              left: 16,
              right: 16,
              child: _frozenImageBytes != null
                  ? Center(
                      child: FilledButton.icon(
                        onPressed: _resumeLiveCamera,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Quét tiếp'),
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _ScanModePill(
                          scanning: _scanEnabled,
                          onTap: () {
                            setState(() {
                              _scanEnabled = !_scanEnabled;
                              if (!_scanEnabled) _detections = [];
                            });
                          },
                        ),
                        const SizedBox(width: 20),
                        _ShutterButton(
                          busy: _isProcessing,
                          onTap: _captureAndDetect,
                        ),
                      ],
                    ),
            ),
          if (!widget.detector.isModelLoaded)
            Positioned(
              bottom: 20,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.surfaceElevated),
                ),
                child: Text(
                  widget.detector.loadError != null
                      ? 'Lỗi nạp model ONNX:\n${widget.detector.loadError}'
                      : 'Chưa tìm thấy ${RtdetrDetectorService.modelAssetPath}.',
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
            ),
          if (_detections.isNotEmpty)
            Positioned(
              bottom: 16,
              left: 12,
              right: 12,
              child: SizedBox(
                height: 98,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _detections.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final det = _detections[index];
                    final advice = det.nutrition != null
                        ? HealthAdvisor.evaluateSingle(det.nutrition!)
                        : null;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.surfaceElevated),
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
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                det.nutrition != null
                                    ? '${det.nutrition!.calories.toStringAsFixed(0)} kcal • ${(det.confidence * 100).toStringAsFixed(0)}%'
                                    : '${(det.confidence * 100).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  color: AppColors.lavender,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (advice != null) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    HealthTierBadge(
                                      advice: advice,
                                      compact: true,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '~${advice.briskWalkMinutes}p đi bộ',
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(width: 10),
                          IconButton(
                            onPressed: () => _saveMeal(det),
                            style: IconButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.add),
                            tooltip: 'Lưu vào nhật ký',
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScanFramePainter extends CustomPainter {
  final bool active;

  const _ScanFramePainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final color = active ? AppColors.primary : Colors.white.withValues(alpha: 0.85);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    const cornerLen = 28.0;
    const r = 18.0;
    final w = size.width;
    final h = size.height;

    final path = Path()
      // Top-left
      ..moveTo(0, cornerLen)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(cornerLen, 0)
      // Top-right
      ..moveTo(w - cornerLen, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, cornerLen)
      // Bottom-right
      ..moveTo(w, h - cornerLen)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - cornerLen, h)
      // Bottom-left
      ..moveTo(cornerLen, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - cornerLen);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ScanFramePainter oldDelegate) {
    return oldDelegate.active != active;
  }
}

class _ScanModePill extends StatelessWidget {
  final bool scanning;
  final VoidCallback onTap;

  const _ScanModePill({required this.scanning, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: scanning ? AppColors.surface : Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: scanning ? AppColors.primary : Colors.white,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              scanning ? Icons.pause_circle_filled : Icons.auto_awesome,
              size: 18,
              color: scanning ? AppColors.primary : AppColors.inkDark,
            ),
            const SizedBox(width: 6),
            Text(
              scanning ? 'Tạm dừng' : 'Quét AI',
              style: TextStyle(
                color: scanning ? Colors.white : AppColors.inkDark,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;

  const _ShutterButton({required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        width: 68,
        height: 68,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: busy
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: AppColors.primary,
                  ),
                )
              : const Icon(
                  Icons.camera_alt_outlined,
                  color: AppColors.inkDark,
                  size: 26,
                ),
        ),
      ),
    );
  }
}

class _CircleToolButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onPressed;

  const _CircleToolButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        backgroundColor: active
            ? AppColors.primary
            : AppColors.surface.withValues(alpha: 0.8),
        foregroundColor: Colors.white,
      ),
      icon: Icon(icon, size: 20),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final String label;
  final Color? dotColor;

  const _StatusPill({required this.label, this.dotColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.surfaceElevated),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
