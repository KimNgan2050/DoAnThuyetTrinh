import 'package:flutter/material.dart';
import '../../models/food_detection.dart';
import '../../services/diary_database.dart';

/// Màn hình nhật ký ăn uống và tổng hợp Calo trong ngày.
class DiaryScreen extends StatefulWidget {
  final int refreshTick;

  const DiaryScreen({super.key, required this.refreshTick});

  @override
  State<DiaryScreen> createState() => _DiaryScreenState();
}

class _DiaryScreenState extends State<DiaryScreen> {
  List<MealLogEntry> _logs = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadToday();
  }

  @override
  void didUpdateWidget(covariant DiaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      _loadToday();
    }
  }

  Future<void> _loadToday() async {
    final rows = await DiaryDatabase.instance.getLogsForDate(DateTime.now());
    if (mounted) {
      setState(() {
        _logs = rows;
        _loading = false;
      });
    }
  }

  Future<void> _deleteEntry(int id) async {
    await DiaryDatabase.instance.deleteLog(id);
    await _loadToday();
  }

  @override
  Widget build(BuildContext context) {
    final totalCal = _logs.fold<double>(0, (sum, e) => sum + e.calories);
    final totalPro = _logs.fold<double>(0, (sum, e) => sum + e.protein);
    final totalCarb = _logs.fold<double>(0, (sum, e) => sum + e.carbs);
    final totalFat = _logs.fold<double>(0, (sum, e) => sum + e.fat);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tổng dinh dưỡng hôm nay',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${totalCal.toStringAsFixed(0)} kcal',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Protein: ${totalPro.toStringAsFixed(1)}g  •  '
                    'Carb: ${totalCarb.toStringAsFixed(1)}g  •  '
                    'Fat: ${totalFat.toStringAsFixed(1)}g',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _logs.isEmpty
                    ? const Center(
                        child: Text('Chưa có món ăn nào được lưu hôm nay.'),
                      )
                    : ListView.builder(
                        itemCount: _logs.length,
                        itemBuilder: (context, index) {
                          final item = _logs[index];
                          final timeStr =
                              '${item.createdAt.hour.toString().padLeft(2, '0')}:${item.createdAt.minute.toString().padLeft(2, '0')}';
                          return Card(
                            child: ListTile(
                              title: Text(item.foodName),
                              subtitle: Text(
                                '$timeStr • ${item.mealType} • ${item.calories.toStringAsFixed(0)} kcal',
                              ),
                              trailing: IconButton(
                                icon: const Icon(Icons.delete_outline),
                                onPressed: item.id == null
                                    ? null
                                    : () => _deleteEntry(item.id!),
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
