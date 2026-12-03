import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/food_detection.dart';

/// Lưu trữ và truy vấn nhật ký ăn uống trên SQLite.
class DiaryDatabase {
  static final DiaryDatabase instance = DiaryDatabase._();
  DiaryDatabase._();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'food_vision_diary.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE meal_logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            food_key TEXT NOT NULL,
            food_name TEXT NOT NULL,
            meal_type TEXT NOT NULL,
            servings REAL NOT NULL,
            calories REAL NOT NULL,
            protein REAL NOT NULL,
            carbs REAL NOT NULL,
            fat REAL NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  Future<int> insertLog(MealLogEntry entry) async {
    final db = await database;
    return db.insert('meal_logs', entry.toMap());
  }

  Future<List<MealLogEntry>> getLogsForDate(DateTime date) async {
    final db = await database;
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    final rows = await db.query(
      'meal_logs',
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'created_at DESC',
    );
    return rows.map(MealLogEntry.fromMap).toList();
  }

  Future<int> deleteLog(int id) async {
    final db = await database;
    return db.delete('meal_logs', where: 'id = ?', whereArgs: [id]);
  }
}
