import 'package:flutter_test/flutter_test.dart';
import 'package:food_vision_app/main.dart';

void main() {
  testWidgets('FoodVisionApp builds without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const FoodVisionApp());
    expect(find.byType(FoodVisionApp), findsOneWidget);
  });
}
