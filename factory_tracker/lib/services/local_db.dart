import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'submission_service.dart';

/// The phone's own SQLite database. The app reads only from here, so it
/// works without internet; SyncService keeps it in step with Supabase.
///
/// Tables:
///   queue                  submissions waiting to be uploaded
///   employees, items       local copies, refreshed by sync
///                          (employees.calcat, items.average_per_day = norm)
///   employee_items         each employee's usual items (local copy)
///   employee_items_dirty   employees whose usual items changed on the
///                          phone and still need uploading
///   submitted_days         employee + day pairs that already have a
///                          submission on the server (recent days only)
///   work_days              days the factory works (from the calendar)
///   work_days_dirty        months (YYYY-MM) changed on the phone and not
///                          uploaded yet
///   meta                   key/value, e.g. last successful sync time
class LocalDb {
  static Future<Database>? _db;

  static Future<Database> get instance {
    // A failed open is not cached, so the next call tries again.
    return _db ??= _open().onError((Object error, StackTrace stack) {
      _db = null;
      return Future<Database>.error(error, stack);
    });
  }

  static Future<Database> _open() async {
    final path = join(await getDatabasesPath(), 'queue.db');
    return openDatabase(
      path,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            submission_id TEXT NOT NULL,
            employee_id TEXT NOT NULL,
            work_date TEXT NOT NULL,
            excused_hours INTEGER NOT NULL DEFAULT 0,
            quantities TEXT NOT NULL,
            created_at TEXT NOT NULL,
            last_error TEXT,
            medical_leave INTEGER NOT NULL DEFAULT 0,
            manual_percent INTEGER
          )
        ''');
        await _createCacheTables(db);
        await _createSubmittedDays(db);
        await _createWorkDays(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE queue ADD COLUMN submission_id TEXT');
          final rows = await db.query('queue', columns: ['id']);
          for (final row in rows) {
            await db.update(
                'queue', {'submission_id': SubmissionService.newId()},
                where: 'id = ?', whereArgs: [row['id']]);
          }
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE queue ADD COLUMN last_error TEXT');
          await _createCacheTables(db);
        }
        if (oldVersion < 4) {
          await _createSubmittedDays(db);
        }
        if (oldVersion < 5) {
          await db.execute(
              'ALTER TABLE queue ADD COLUMN medical_leave INTEGER NOT NULL DEFAULT 0');
          await _createWorkDays(db);
        }
        if (oldVersion < 6) {
          await db.execute('ALTER TABLE queue ADD COLUMN manual_percent INTEGER');
          // Before version 3 the employees table did not exist; step 3 above
          // has just created it with this column already.
          if (oldVersion >= 3) {
            await db.execute(
                'ALTER TABLE employees ADD COLUMN calcat INTEGER NOT NULL DEFAULT 0');
          }
        }
      },
    );
  }

  static Future<void> _createCacheTables(Database db) async {
    await db.execute('''
      CREATE TABLE employees (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        company TEXT NOT NULL DEFAULT '',
        calcat INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        rate REAL NOT NULL,
        average_per_day REAL NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE employee_items (
        employee_id TEXT NOT NULL,
        item_id TEXT NOT NULL,
        PRIMARY KEY (employee_id, item_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE employee_items_dirty (
        employee_id TEXT PRIMARY KEY
      )
    ''');
    await db.execute('''
      CREATE TABLE meta (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
  }

  static Future<void> _createSubmittedDays(Database db) async {
    await db.execute('''
      CREATE TABLE submitted_days (
        employee_id TEXT NOT NULL,
        work_date TEXT NOT NULL,
        PRIMARY KEY (employee_id, work_date)
      )
    ''');
  }

  static Future<void> _createWorkDays(Database db) async {
    await db.execute('CREATE TABLE work_days (day TEXT PRIMARY KEY)');
    await db.execute('CREATE TABLE work_days_dirty (month TEXT PRIMARY KEY)');
  }

  static Future<String?> getMeta(String key) async {
    final db = await instance;
    final rows = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  static Future<void> setMeta(String key, String value) async {
    final db = await instance;
    await db.insert('meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// YYYY-MM-DD, the format work dates are stored in everywhere.
  static String isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
