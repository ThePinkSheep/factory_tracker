import 'package:sqflite/sqflite.dart';
import '../models/items.dart';
import 'local_db.dart';

/// Reads items from the device's local copy (see SyncService).
class ItemService {
  Future<List<Item>> getAllItems() async {
    final db = await LocalDb.instance;
    final rows = await db.query('items', orderBy: 'name COLLATE NOCASE');
    return rows.map((e) => Item.fromJson(e)).toList();
  }

  Future<Set<String>> getItemIdsForEmployee(String employeeId) async {
    final db = await LocalDb.instance;
    final rows = await db.query('employee_items',
        columns: ['item_id'],
        where: 'employee_id = ?',
        whereArgs: [employeeId]);
    return rows.map((r) => r['item_id'] as String).toSet();
  }

  /// Remembers the employee's usual items on the device and marks them for
  /// upload on the next sync.
  Future<void> saveEmployeeItems(String employeeId, List<String> itemIds) async {
    final db = await LocalDb.instance;
    await db.transaction((txn) async {
      await txn.delete('employee_items',
          where: 'employee_id = ?', whereArgs: [employeeId]);
      for (final id in itemIds) {
        await txn.insert('employee_items', {'employee_id': employeeId, 'item_id': id});
      }
      await txn.insert('employee_items_dirty', {'employee_id': employeeId},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    });
  }
}
