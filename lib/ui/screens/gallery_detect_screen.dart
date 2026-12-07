import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/food_detection.dart';
import '../../services/diary_database.dart';
import '../../services/health_advisor.dart';
import '../../services/rtdetr_detector_service.dart';
import '../theme/app_theme.dart';
import '../widgets/bounding_box_painter.dart';
import '../widgets/health_advice_card.dart';
import '../widgets/save_meal_sheet.dart';

/// Màn hình chọn ảnh từ thư viện hoặc chụp ảnh tĩnh để nhận diện thực phẩm.
class GalleryDetectScreen extends StatefulWidget {
  final RtdetrDetectorService detector;
  final VoidCallback onDiaryUpdated;

  const GalleryDetectScreen({
    super.key,
    required this.detector,
    required this.onDiaryUpdated,
  });

  @override
  State<GalleryDetectScreen> createState() => _GalleryDetectScreenState();
}

class _GalleryDetectScreenState extends State<GalleryDetectScreen> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _imageBytes;
  double _imageAspectRatio = 1.0;
  List<DetectionResult> _detections = [];
  int _inferenceMs = 0;
  bool _isLoading = false;

  Future<void> _pickAndDetect(ImageSource source) async {
    try {
      final file = await _picker.pickImage(source: source, maxWidth: 1280);
      if (file == null) return;

      final bytes = await file.readAsBytes();
      setState(() {
        _imageBytes = bytes;
        _detections = [];
        _isLoading = true;
      });

      await _runDetectOnCurrentBytes(bytes);
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi chọn hoặc nhận diện ảnh: $e')),
        );
      }
    }
  }

  Future<void> _runDetectOnCurrentBytes(Uint8List bytes) async {
    final output = await widget.detector.detectFromImageBytes(bytes);
    if (!mounted) return;
    setState(() {
      _detections = output.detections;
      _inferenceMs = output.inferenceMs;
      if (output.imageAspectRatio != null && output.imageAspectRatio! > 0) {
        _imageAspectRatio = output.imageAspectRatio!;
      }
      _isLoading = false;
    });
  }

  Future<void> _saveMeal(DetectionResult det) async {
    final entry = await showModalBottomSheet<MealLogEntry>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SaveMealSheet(
        detection: det,
        initialMealType: 'Bữa phụ',
      ),
    );
    if (entry == null) return;

    await DiaryDatabase.instance.insertLog(entry);
    widget.onDiaryUpdated();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã thêm "${det.displayName}" vào nhật ký!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalCal = _detections.fold<double>(
      0,
      (s, d) => s + (d.nutrition?.calories ?? 0),
    );
    final totalPro = _detections.fold<double>(
      0,
      (s, d) => s + (d.nutrition?.protein ?? 0),
    );
    final totalCarb = _detections.fold<double>(
      0,
      (s, d) => s + (d.nutrition?.carbs ?? 0),
    );
    final totalFat = _detections.fold<double>(
      0,
      (s, d) => s + (d.nutrition?.fat ?? 0),
    );
    final mealAdvice = HealthAdvisor.evaluateMeal(_detections);

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Nhận diện từ ảnh',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ),
              if (_imageBytes != null && !_isLoading)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.surfaceElevated),
                  ),
                  child: Text(
                    widget.detector.isModelLoaded
                        ? '${_detections.length} món • $_inferenceMs ms'
                        : 'Chưa nạp model',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isLoading
                      ? null
                      : () => _pickAndDetect(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('Chọn từ thư viện'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isLoading
                      ? null
                      : () => _pickAndDetect(ImageSource.camera),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.inkDark,
                  ),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('Chụp ảnh'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.surfaceElevated),
            ),
            child: Row(
              children: [
                Text(
                  'Ngưỡng: ${(widget.detector.confidenceThreshold * 100).round()}%',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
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
                    onChangeEnd: (_) {
                      final bytes = _imageBytes;
                      if (bytes != null && !_isLoading) {
                        setState(() => _isLoading = true);
                        _runDetectOnCurrentBytes(bytes);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            height: 260,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.surfaceElevated),
            ),
            clipBehavior: Clip.antiAlias,
            child: _imageBytes == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            size: 42,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Chọn hoặc chụp một ảnh thực phẩm để nhận diện bằng RT-DETR',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Center(
                        child: AspectRatio(
                          aspectRatio: _imageAspectRatio,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(_imageBytes!, fit: BoxFit.fill),
                              CustomPaint(
                                painter: BoundingBoxPainter(
                                  detections: _detections,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_isLoading)
                        ColoredBox(
                          color: Colors.black54,
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          if (_detections.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _BentoMacroCard(
                    title: 'Calories',
                    value: '${totalCal.toStringAsFixed(0)} kcal',
                    color: AppColors.lavender,
                    textColor: AppColors.inkDark,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _BentoMacroCard(
                    title: 'Protein',
                    value: '${totalPro.toStringAsFixed(1)}g',
                    color: AppColors.mint,
                    textColor: AppColors.inkDark,
                    progress: (totalPro / 50.0).clamp(0.0, 1.0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _BentoMacroCard(
                    title: 'Carbs',
                    value: '${totalCarb.toStringAsFixed(1)}g',
                    color: AppColors.yellow,
                    textColor: AppColors.inkDark,
                    progress: (totalCarb / 100.0).clamp(0.0, 1.0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _BentoMacroCard(
                    title: 'Fat',
                    value: '${totalFat.toStringAsFixed(1)}g',
                    color: AppColors.primary,
                    textColor: Colors.white,
                    progress: (totalFat / 35.0).clamp(0.0, 1.0),
                  ),
                ),
              ],
            ),
            if (mealAdvice != null) ...[
              const SizedBox(height: 12),
              HealthAdviceCard(advice: mealAdvice),
            ],
            const SizedBox(height: 16),
            Text(
              'Món ăn phát hiện',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            ..._detections.map((det) {
              final n = det.nutrition;
              final advice = n != null ? HealthAdvisor.evaluateSingle(n) : null;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.surfaceElevated),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                det.displayName,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${(det.confidence * 100).toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    color: AppColors.lavender,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (advice != null)
                                HealthTierBadge(
                                  advice: advice,
                                  compact: true,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            n != null
                                ? '${n.calories.toStringAsFixed(0)} kcal • P: ${n.protein}g • C: ${n.carbs}g • F: ${n.fat}g'
                                : 'Chưa có dữ liệu dinh dưỡng cho "${det.label}"',
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          if (advice != null) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.directions_walk_rounded,
                                  size: 13,
                                  color: AppColors.lavender,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '~${advice.briskWalkMinutes} phút đi bộ nhanh',
                                  style: const TextStyle(
                                    color: AppColors.lavender,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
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
            }),
          ] else if (_imageBytes != null && !_isLoading) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.surfaceElevated),
              ),
              child: const Text(
                'Không phát hiện món ăn nào ở ngưỡng hiện tại. Thử giảm ngưỡng nhận diện hoặc chọn ảnh rõ hơn.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BentoMacroCard extends StatelessWidget {
  final String title;
  final String value;
  final Color color;
  final Color textColor;
  final double? progress;

  const _BentoMacroCard({
    required this.title,
    required this.value,
    required this.color,
    required this.textColor,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: textColor.withValues(alpha: 0.78),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              color: textColor,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: textColor.withValues(alpha: 0.18),
                valueColor: AlwaysStoppedAnimation<Color>(textColor),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
