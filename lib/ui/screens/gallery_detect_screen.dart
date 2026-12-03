import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/food_detection.dart';
import '../../services/diary_database.dart';
import '../../services/rtdetr_detector_service.dart';
import '../widgets/bounding_box_painter.dart';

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
    final file = await _picker.pickImage(source: source, maxWidth: 1280);
    if (file == null) return;

    final bytes = await file.readAsBytes();
    setState(() {
      _imageBytes = bytes;
      _detections = [];
      _isLoading = true;
    });

    final output = await widget.detector.detectFromImageBytes(bytes);
    if (mounted) {
      setState(() {
        _detections = output.detections;
        _inferenceMs = output.inferenceMs;
        if (output.imageAspectRatio != null && output.imageAspectRatio! > 0) {
          _imageAspectRatio = output.imageAspectRatio!;
        }
        _isLoading = false;
      });
    }
  }

  Future<void> _saveMeal(DetectionResult det) async {
    final n = det.nutrition;
    await DiaryDatabase.instance.insertLog(
      MealLogEntry(
        foodKey: det.label,
        foodName: det.displayName,
        mealType: 'Bữa phụ',
        servings: 1.0,
        calories: n?.calories ?? 0,
        protein: n?.protein ?? 0,
        carbs: n?.carbs ?? 0,
        fat: n?.fat ?? 0,
        createdAt: DateTime.now(),
      ),
    );
    widget.onDiaryUpdated();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Đã thêm "${det.displayName}" vào nhật ký!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _pickAndDetect(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Chọn từ thư viện'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickAndDetect(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Chụp ảnh'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            flex: 3,
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: _imageBytes == null
                  ? const Center(
                      child: Text('Chọn hoặc chụp một ảnh thực phẩm để nhận diện'),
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
                          const Center(child: CircularProgressIndicator()),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          if (_imageBytes != null && !_isLoading)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.detector.isModelLoaded
                    ? 'Phát hiện ${_detections.length} món ($_inferenceMs ms)'
                    : 'Chưa nạp file model food_rtdetr.onnx',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            flex: 2,
            child: ListView.builder(
              itemCount: _detections.length,
              itemBuilder: (context, index) {
                final det = _detections[index];
                final n = det.nutrition;
                return Card(
                  child: ListTile(
                    title: Text(
                      '${det.displayName} (${(det.confidence * 100).toStringAsFixed(1)}%)',
                    ),
                    subtitle: Text(
                      n != null
                          ? '${n.calories.toStringAsFixed(0)} kcal • P: ${n.protein}g • C: ${n.carbs}g • F: ${n.fat}g'
                          : 'Chưa có dữ liệu dinh dưỡng cho "${det.label}"',
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.bookmark_add_outlined),
                      onPressed: () => _saveMeal(det),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
