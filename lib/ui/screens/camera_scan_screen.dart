import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../services/detection_stabilizer.dart';
import '../../services/diary_database.dart';
import '../../services/health_advisor.dart';
import '../../services/rtdetr_detector_service.dart';
import '../../services/rtdetr_postprocessor.dart';
import '../theme/app_theme.dart';
import '../widgets/bounding_box_painter.dart';
import '../widgets/health_advice_card.dart';
import '../widgets/save_meal_sheet.dart';

/// Màn hình quét thực phẩm thời gian thực và chụp tức thời (Zero-Shutter-Lag) bằng RT-DETR.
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
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final DetectionStabilizer _stabilizer = DetectionStabilizer();
  late final AnimationController _scanAnim;

  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;
  int _initSequence = 0;
  CameraController? _controller;
  List<DetectionResult> _detections = [];
  Uint8List? _frozenImageBytes;
  double? _frozenAspectRatio;
  YuvCameraBundle? _frozenBundle;
  bool _isLiveProcessing = false;
  bool _isStreaming = false;
  bool _scanEnabled = true;
  bool _captureRequested = false;
  bool _analyzingCapture = false;
  bool _shutterFlash = false;
  bool _flashOn = false;
  bool _showThresholdBar = false;
  int _lastInferenceMs = 0;
  String? _cameraError;
  Offset? _focusPoint;
  Timer? _focusTimer;
  Timer? _captureTimeoutTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scanAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _syncScanAnimation();
    widget.detector.classifierReady.addListener(_onClassifierReady);
    _initCamera();
  }

  void _onClassifierReady() {
    if (mounted) setState(() {});
  }

  void _syncScanAnimation() {
    final shouldAnimate = widget.isActive &&
        _scanEnabled &&
        _cameraError == null &&
        _controller != null &&
        _frozenImageBytes == null &&
        _detections.isEmpty;
    if (shouldAnimate) {
      if (!_scanAnim.isAnimating) {
        _scanAnim.repeat(reverse: true);
      }
    } else if (_scanAnim.isAnimating) {
      _scanAnim.stop();
    }
  }

  @override
  void didUpdateWidget(covariant CameraScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive && !widget.isActive) {
      _stabilizer.reset();
      _syncScanAnimation();
      unawaited(_stopStream());
    } else if (!oldWidget.isActive && widget.isActive) {
      _syncScanAnimation();
      if (_controller == null) {
        unawaited(_initCamera(preferredIndex: _cameraIndex));
      } else if (_frozenImageBytes == null) {
        unawaited(_startStream());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _focusTimer?.cancel();
      _captureTimeoutTimer?.cancel();
      _stabilizer.reset();
      if (_scanAnim.isAnimating) _scanAnim.stop();
      unawaited(_stopAndDisposeController());
    } else if (state == AppLifecycleState.resumed && mounted) {
      if (_controller == null && widget.isActive) {
        unawaited(_initCamera(preferredIndex: _cameraIndex));
      }
    }
  }

  Future<void> _stopStream() async {
    final controller = _controller;
    if (controller == null || !_isStreaming) return;
    _isStreaming = false;
    try {
      await controller.stopImageStream();
    } catch (_) {}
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
    final seq = ++_initSequence;
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (seq != _initSequence || !mounted) return;

      if (_cameras.isEmpty) {
        setState(
          () => _cameraError = 'Không tìm thấy camera trên thiết bị.',
        );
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
      if (seq != _initSequence || !mounted) return;

      final controller = CameraController(
        _cameras[targetIdx],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await controller.initialize();
      if (seq != _initSequence || !mounted) {
        await controller.dispose();
        return;
      }

      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        await controller.setExposureMode(ExposureMode.auto);
      } catch (_) {}

      setState(() {
        _controller = controller;
        _cameraError = null;
        _flashOn = false;
      });
      _syncScanAnimation();
      await _startStream();
    } catch (e) {
      if (seq == _initSequence && mounted) {
        setState(() => _cameraError = 'Lỗi khởi tạo camera: $e');
        _syncScanAnimation();
      }
    }
  }

  Future<void> _startStream() async {
    final controller = _controller;
    if (controller == null ||
        _isStreaming ||
        !widget.detector.isModelLoaded ||
        !controller.value.isInitialized ||
        _frozenImageBytes != null) {
      return;
    }

    _isStreaming = true;
    await controller.startImageStream((image) async {
      if (!mounted || _frozenImageBytes != null) return;

      if (_captureRequested) {
        _captureRequested = false;
        _captureTimeoutTimer?.cancel();
        if (image.planes.length >= 3) {
          final isFront =
              controller.description.lensDirection == CameraLensDirection.front;
          final params = YuvFrameParams(
            width: image.width,
            height: image.height,
            yRowStride: image.planes[0].bytesPerRow,
            uvRowStride: image.planes[1].bytesPerRow,
            uvPixelStride: image.planes[1].bytesPerPixel ?? 1,
            sensorOrientation: controller.description.sensorOrientation,
            isFrontCamera: isFront,
            y: Uint8List.fromList(image.planes[0].bytes),
            u: Uint8List.fromList(image.planes[1].bytes),
            v: Uint8List.fromList(image.planes[2].bytes),
            inputSize: RtdetrDetectorService.inputSize,
          );
          unawaited(_handleZslCapture(params));
        } else {
          unawaited(_fallbackTakePicture(controller));
        }
        return;
      }

      if (!widget.isActive ||
          !_scanEnabled ||
          _analyzingCapture ||
          _isLiveProcessing) {
        return;
      }

      _isLiveProcessing = true;
      try {
        final isFront =
            controller.description.lensDirection == CameraLensDirection.front;
        final result = await widget.detector.detectFromCameraImage(
          image,
          sensorOrientation: controller.description.sensorOrientation,
          isFrontCamera: isFront,
        );
        if (mounted &&
            _scanEnabled &&
            _frozenImageBytes == null &&
            !_analyzingCapture) {
          final stabilized = _stabilizer.update(result.detections);
          setState(() {
            _detections = stabilized;
            _lastInferenceMs = result.inferenceMs;
          });
          _syncScanAnimation();
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
      } finally {
        _isLiveProcessing = false;
      }
    });
  }

  Future<void> _handleZslCapture(YuvFrameParams params) async {
    try {
      final prepared = await widget.detector.prepareZslCapture(params);
      if (!mounted) return;
      _stabilizer.reset();
      setState(() {
        _frozenImageBytes = prepared.frame.jpegBytes;
        _frozenAspectRatio = prepared.frame.aspectRatio;
        _frozenBundle = prepared.bundle;
      });
      _syncScanAnimation();

      final output =
          await widget.detector.detectPreparedZslBundle(prepared.bundle);
      if (!mounted) return;
      setState(() {
        _detections = output.detections;
        _lastInferenceMs = output.inferenceMs;
        _analyzingCapture = false;
      });
      _syncScanAnimation();
    } catch (e) {
      if (mounted) {
        setState(() => _analyzingCapture = false);
        _syncScanAnimation();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể phân tích ảnh chụp: $e')),
        );
      }
    }
  }

  Future<void> _onShutterPressed() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        !widget.detector.isModelLoaded ||
        _analyzingCapture) {
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() {
      _shutterFlash = true;
      _analyzingCapture = true;
      _scanEnabled = false;
    });
    _syncScanAnimation();
    Future.delayed(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _shutterFlash = false);
    });

    if (_isStreaming) {
      _captureRequested = true;
      _captureTimeoutTimer?.cancel();
      _captureTimeoutTimer = Timer(const Duration(seconds: 4), () {
        if (!mounted || !_captureRequested) return;
        _captureRequested = false;
        final ctrl = _controller;
        if (ctrl != null && ctrl.value.isInitialized) {
          unawaited(_fallbackTakePicture(ctrl));
        } else {
          setState(() => _analyzingCapture = false);
          _syncScanAnimation();
        }
      });
      return;
    }

    await _fallbackTakePicture(controller);
  }

  Future<void> _fallbackTakePicture(CameraController controller) async {
    try {
      await _stopStream();
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      final output = await widget.detector.detectFromImageBytes(bytes);
      if (mounted) {
        _stabilizer.reset();
        setState(() {
          _frozenImageBytes = bytes;
          _frozenAspectRatio = output.imageAspectRatio;
          _frozenBundle = null;
          _detections = output.detections;
          _lastInferenceMs = output.inferenceMs;
          _analyzingCapture = false;
        });
        _syncScanAnimation();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _analyzingCapture = false);
        _syncScanAnimation();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể chụp ảnh: $e')),
        );
      }
    }
  }

  Future<void> _resumeLiveCamera() async {
    _captureTimeoutTimer?.cancel();
    _stabilizer.reset();
    setState(() {
      _frozenImageBytes = null;
      _frozenAspectRatio = null;
      _frozenBundle = null;
      _detections = [];
      _analyzingCapture = false;
      _captureRequested = false;
      _scanEnabled = true;
    });
    _syncScanAnimation();
    await _startStream();
  }

  Future<void> _onTapToFocus(
    TapDownDetails details,
    BoxConstraints constraints,
  ) async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _frozenImageBytes != null) {
      return;
    }
    final w = constraints.maxWidth;
    final h = constraints.maxHeight;
    if (w <= 0 || h <= 0) return;

    final nx = (details.localPosition.dx / w).clamp(0.0, 1.0);
    final ny = (details.localPosition.dy / h).clamp(0.0, 1.0);

    setState(() => _focusPoint = details.localPosition);
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });

    try {
      await controller.setFocusPoint(Offset(nx, ny));
      await controller.setExposurePoint(Offset(nx, ny));
    } catch (_) {}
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
    _stabilizer.reset();
    setState(() {
      _scanEnabled = true;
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
    widget.detector.classifierReady.removeListener(_onClassifierReady);
    _focusTimer?.cancel();
    _captureTimeoutTimer?.cancel();
    _scanAnim.dispose();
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
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => _onTapToFocus(d, constraints),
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
                        if (_focusPoint != null)
                          Positioned(
                            left: _focusPoint!.dx - 24,
                            top: _focusPoint!.dy - 24,
                            child: IgnorePointer(
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.primary,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          if (_frozenImageBytes == null)
            IgnorePointer(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.78,
                  heightFactor: 0.48,
                  child: AnimatedBuilder(
                    animation: _scanAnim,
                    builder: (context, _) {
                      return CustomPaint(
                        painter: _ScanFramePainter(
                          active: _scanEnabled,
                          locked: _detections.isNotEmpty,
                          beamProgress: _scanAnim.value,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          if (_shutterFlash)
            IgnorePointer(
              child: ColoredBox(color: Colors.white.withValues(alpha: 0.55)),
            ),
          if (_analyzingCapture)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.surfaceElevated),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.primary,
                      ),
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Đang phân tích món ăn...',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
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
                                  widget.detector.clearLiveCache();
                                  _stabilizer.reset();
                                  setState(() {
                                    widget.detector.confidenceThreshold = v;
                                  });
                                },
                                onChangeEnd: (_) async {
                                  final bundle = _frozenBundle;
                                  if (bundle != null && !_analyzingCapture) {
                                    setState(() => _analyzingCapture = true);
                                    final out = await widget.detector
                                        .detectPreparedZslBundle(bundle);
                                    if (mounted) {
                                      setState(() {
                                        _detections = out.detections;
                                        _lastInferenceMs = out.inferenceMs;
                                        _analyzingCapture = false;
                                      });
                                    }
                                  }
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
              bottom: _detections.isNotEmpty ? 138 : 20,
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
                              if (!_scanEnabled) {
                                _stabilizer.reset();
                                _detections = [];
                              }
                            });
                            _syncScanAnimation();
                          },
                        ),
                        const SizedBox(width: 20),
                        _ShutterButton(
                          busy: _analyzingCapture,
                          onTap: _onShutterPressed,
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
                height: 112,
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
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
  final bool locked;
  final double beamProgress;

  const _ScanFramePainter({
    required this.active,
    required this.locked,
    required this.beamProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final color = locked
        ? AppColors.mint
        : (active ? AppColors.primary : Colors.white.withValues(alpha: 0.85));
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
      ..moveTo(0, cornerLen)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(cornerLen, 0)
      ..moveTo(w - cornerLen, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, cornerLen)
      ..moveTo(w, h - cornerLen)
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(w - cornerLen, h)
      ..moveTo(cornerLen, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, h - cornerLen);

    canvas.drawPath(path, paint);

    if (active && !locked) {
      final y = 16.0 + (h - 32.0) * beamProgress;
      final beamPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.0),
            AppColors.primary.withValues(alpha: 0.75),
            AppColors.primary.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(14, y - 1, w - 28, 2))
        ..strokeWidth = 2.0;
      canvas.drawLine(Offset(14, y), Offset(w - 14, y), beamPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanFramePainter oldDelegate) {
    return oldDelegate.active != active ||
        oldDelegate.locked != locked ||
        oldDelegate.beamProgress != beamProgress;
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
