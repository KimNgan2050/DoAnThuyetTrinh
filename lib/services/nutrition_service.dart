import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/food_detection.dart';

/// Quản lý tra cứu thông tin dinh dưỡng từ file assets/data/nutrition.json.
class NutritionService {
  static final NutritionService instance = NutritionService._();
  NutritionService._();

  final Map<String, NutritionInfo> _items = {};
  bool _loaded = false;

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final raw = await rootBundle.loadString('assets/data/nutrition.json');
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    _items.clear();
    decoded.forEach((key, value) {
      _items[key.toLowerCase()] =
          NutritionInfo.fromJson(key, value as Map<String, dynamic>);
    });
    _loaded = true;
  }

  NutritionInfo? lookup(String label) {
    return _items[label.trim().toLowerCase()];
  }
}
