import 'package:flutter_test/flutter_test.dart';
import 'package:food_vision_app/main.dart';
import 'package:food_vision_app/models/food_detection.dart';
import 'package:food_vision_app/services/rtdetr_detector_service.dart';
import 'package:food_vision_app/ui/screens/camera_scan_screen.dart';
import 'package:food_vision_app/ui/screens/gallery_detect_screen.dart';
import 'package:food_vision_app/ui/theme/app_theme.dart';
import 'package:food_vision_app/ui/widgets/bounding_box_painter.dart';
import 'package:food_vision_app/ui/widgets/save_meal_sheet.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('FoodVisionApp builds with Nutri AI dark theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const FoodVisionApp());
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.scaffoldBackgroundColor, AppColors.background);
    expect(find.byType(FoodVisionApp), findsOneWidget);
  });

  testWidgets('BoundingBoxPainter paints safely on tiny and normal canvases', (
    WidgetTester tester,
  ) async {
    const detections = [
      DetectionResult(
        normalizedBox: Rect.fromLTRB(0.0, 0.0, 1.0, 1.0),
        classId: 53,
        label: 'pizza',
        confidence: 0.91,
      ),
      DetectionResult(
        normalizedBox: Rect.fromLTRB(0.1, 0.2, 0.5, 0.7),
        classId: 47,
        label: 'apple',
        confidence: 0.85,
      ),
    ];

    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CustomPaint(
                painter: BoundingBoxPainter(detections: detections),
              ),
            ),
            SizedBox(
              width: 300,
              height: 300,
              child: CustomPaint(
                painter: BoundingBoxPainter(detections: detections),
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('GalleryDetectScreen renders action pills and threshold slider', (
    WidgetTester tester,
  ) async {
    final detector = RtdetrDetectorService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: GalleryDetectScreen(
            detector: detector,
            onDiaryUpdated: () {},
          ),
        ),
      ),
    );

    expect(find.text('Nhận diện từ ảnh'), findsOneWidget);
    expect(find.text('Chọn từ thư viện'), findsOneWidget);
    expect(find.text('Chụp ảnh'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
  });

  testWidgets('SaveMealSheet updates calories with servings and returns MealLogEntry', (
    WidgetTester tester,
  ) async {
    const det = DetectionResult(
      normalizedBox: Rect.fromLTRB(0.1, 0.1, 0.5, 0.5),
      classId: 53,
      label: 'pizza',
      confidence: 0.92,
      nutrition: NutritionInfo(
        id: 'pizza',
        nameVi: 'Pizza',
        calories: 200,
        protein: 10,
        carbs: 20,
        fat: 8,
        unit: '100g',
      ),
    );

    MealLogEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                saved = await showModalBottomSheet<MealLogEntry>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const SaveMealSheet(
                    detection: det,
                    initialMealType: 'Bữa trưa',
                  ),
                );
              },
              child: const Text('Mở'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();

    expect(find.text('Pizza'), findsOneWidget);
    expect(find.textContaining('200 kcal'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.textContaining('300 kcal'), findsOneWidget);

    await tester.tap(find.text('Bữa tối'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lưu vào nhật ký'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.foodKey, 'pizza');
    expect(saved!.mealType, 'Bữa tối');
    expect(saved!.servings, 1.5);
    expect(saved!.calories, 300);
  });

  testWidgets('CameraScanScreen shows retry UI on unavailable camera and toggles isActive cleanly', (
    WidgetTester tester,
  ) async {
    final detector = RtdetrDetectorService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: CameraScanScreen(
            detector: detector,
            isActive: false,
            onDiaryUpdated: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.text('Thử lại'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: CameraScanScreen(
            detector: detector,
            isActive: true,
            onDiaryUpdated: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Thử lại'), findsOneWidget);
  });
}
