import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/food_detection.dart';
import '../models/user_profile.dart';

/// Lưu trữ và truy vấn nhật ký ăn uống cùng hồ sơ mục tiêu trên SQLite.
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
      version: 2,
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
        await _createUserProfileTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createUserProfileTable(db);
        }
      },
    );
    return _db!;
  }

  Future<void> _createUserProfileTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_profile (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        height_cm REAL NOT NULL,
        weight_kg REAL NOT NULL,
        age INTEGER NOT NULL,
        gender TEXT NOT NULL,
        activity_level TEXT NOT NULL,
        goal TEXT NOT NULL
      )
    ''');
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

  Future<UserNutritionProfile> getUserProfile() async {
    final db = await database;
    final rows = await db.query(
      'user_profile',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) return const UserNutritionProfile();
    return UserNutritionProfile.fromMap(rows.first);
  }

  Future<void> saveUserProfile(UserNutritionProfile profile) async {
    final db = await database;
    await db.insert(
      'user_profile',
      {'id': 1, ...profile.toMap()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<DailyCalorieSummary>> getDailyCaloriesForRange(
    DateTime endDate, {
    int days = 7,
  }) async {
    final db = await database;
    final endDay = DateTime(endDate.year, endDate.month, endDate.day);
    final startDay = endDay.subtract(Duration(days: days - 1));
    final endExclusive = endDay.add(const Duration(days: 1));

    final rows = await db.query(
      'meal_logs',
      columns: ['calories', 'created_at'],
      where: 'created_at >= ? AND created_at < ?',
      whereArgs: [startDay.toIso8601String(), endExclusive.toIso8601String()],
    );

    final totals = <String, double>{};
    for (final row in rows) {
      final dt = DateTime.parse(row['created_at'] as String);
      final key = '${dt.year}-${dt.month}-${dt.day}';
      totals[key] = (totals[key] ?? 0.0) + (row['calories'] as num).toDouble();
    }

    return List.generate(days, (index) {
      final day = startDay.add(Duration(days: index));
      final key = '${day.year}-${day.month}-${day.day}';
      return DailyCalorieSummary(
        date: day,
        calories: totals[key] ?? 0.0,
      );
    });
  }
}
