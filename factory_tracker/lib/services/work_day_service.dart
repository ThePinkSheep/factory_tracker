import 'package:sqflite/sqflite.dart';
import 'local_db.dart';

/// The days the factory works, kept on the device and uploaded by
/// SyncService. A month is saved as a whole.
class WorkDayService {
  static String monthKey(DateTime month) =>
      '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}';

  /// Work days of [month] as YYYY-MM-DD strings.
  Future<Set<String>> daysIn(DateTime month) async {
    final db = await LocalDb.instance;
    final rows = await db.query('work_days',
        where: 'day LIKE ?', whereArgs: ['${monthKey(month)}-%']);
    return rows.map((r) => r['day'] as String).toSet();
  }

  /// Whether [date] is marked as a working day, or null if no working days
  /// are set for its month at all (the calendar was not filled in yet).
  Future<bool?> isWorkDay(DateTime date) async {
    final days = await daysIn(date);
    if (days.isEmpty) return null;
    return days.contains(LocalDb.isoDay(date));
  }

  /// Replaces the work days of [month] and marks the month for upload.
  Future<void> saveMonth(DateTime month, Set<String> days) async {
    final key = monthKey(month);
    final db = await LocalDb.instance;
    await db.transaction((txn) async {
      await txn.delete('work_days', where: 'day LIKE ?', whereArgs: ['$key-%']);
      for (final d in days) {
        if (!d.startsWith('$key-')) continue;
        await txn.insert('work_days', {'day': d},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await txn.insert('work_days_dirty', {'month': key},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }
}
