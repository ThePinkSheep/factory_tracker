import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'auth_service.dart';
import 'local_db.dart';
import 'queue_service.dart';

enum SyncStatus {
  /// Everything went through.
  ok,

  /// No connection (or it dropped). Nothing was lost; try again later.
  offline,

  /// The login is missing or no longer valid: an admin has to sign in.
  signInRequired,

  /// The server answered, but with an error. [SyncResult.detail] says what.
  serverProblem,
}

class SyncResult {
  final SyncStatus status;
  final String? detail;
  const SyncResult(this.status, [this.detail]);
}

class _KeptSavedLists implements Exception {
  final String message;
  const _KeptSavedLists(this.message);
}

typedef _Where = PostgrestFilterBuilder<PostgrestList> Function(
    PostgrestFilterBuilder<PostgrestList> query);

/// The only place the app talks to Supabase for data.
///
/// One sync = check the login, upload queued submissions, upload changed
/// "usual items" and, when asked or when the saved lists are over an hour
/// old, download fresh copies of employees, items, usual items and the
/// recent days that already have a submission. If anything fails the sync
/// stops and the phone keeps working from what it has saved.
class SyncService {
  static const _timeout = Duration(seconds: 90);
  static const _refreshListsEvery = Duration(hours: 1);
  static const _knownDaysWindow = Duration(days: 62);

  static Future<SyncResult> _tail =
      Future.value(const SyncResult(SyncStatus.ok));

  /// Never throws. Calls run one after another, never at the same time.
  ///
  /// [refreshLists]: true downloads the lists, false only uploads, null
  /// downloads them only if the last download is over an hour old.
  static Future<SyncResult> sync({bool? refreshLists}) {
    final run = _tail.then((_) => _run(refreshLists));
    _tail = run;
    return run;
  }

  static Future<DateTime?> lastSyncedAt() async {
    final v = await LocalDb.getMeta('last_sync');
    return v == null ? null : DateTime.tryParse(v);
  }

  static Future<SyncResult> _run(bool? refreshLists) async {
    try {
      // Without a limit, one stuck request would block every later sync.
      await _attempt(refreshLists).timeout(_timeout);
      return const SyncResult(SyncStatus.ok);
    } on SignInRequired {
      return const SyncResult(SyncStatus.signInRequired);
    } on AuthRetryableFetchException {
      return const SyncResult(SyncStatus.offline);
    } on AuthException catch (e) {
      return SyncResult(SyncStatus.signInRequired, e.message);
    } on PostgrestException catch (e) {
      return SyncResult(
          _isLoginProblem(e)
              ? SyncStatus.signInRequired
              : SyncStatus.serverProblem,
          e.message);
    } on _KeptSavedLists catch (e) {
      return SyncResult(SyncStatus.serverProblem, e.message);
    } catch (e) {
      debugPrint('Sync stopped: $e');
      return const SyncResult(SyncStatus.offline);
    }
  }

  static bool _isLoginProblem(PostgrestException e) {
    const codes = {'42501', 'PGRST301', 'PGRST302', 'PGRST303', '401', '403'};
    return codes.contains(e.code) || e.message.contains('JWT');
  }

  static Future<void> _attempt(bool? refreshLists) async {
    await AuthService().ensureSession();
    await QueueService().pushPending();
    await _pushEmployeeItems();
    await _pushWorkDays();

    final now = DateTime.now();
    if (refreshLists ?? await _listsAreOld(now)) {
      await _pull();
      await LocalDb.setMeta('last_pull', now.toIso8601String());
    }
    await LocalDb.setMeta('last_sync', now.toIso8601String());
  }

  static Future<bool> _listsAreOld(DateTime now) async {
    final v = await LocalDb.getMeta('last_pull');
    final last = v == null ? null : DateTime.tryParse(v);
    return last == null || now.difference(last).abs() >= _refreshListsEvery;
  }

  static SupabaseClient get _client => Supabase.instance.client;

  /// Uploads one changed group of rows. The "changed" mark stays on while the
  /// upload runs (so a download meanwhile keeps the phone's rows) and is
  /// cleared afterwards only if the rows still match what was sent: a save
  /// made during the upload leaves it marked for the next sync instead of
  /// being lost. On an error the mark stays, unless [keepOnError] returns
  /// false (the server refused the content), and then it is cleared the same
  /// way, so the next download brings back the server's version.
  static Future<void> _upload({
    required String dirtyTable,
    required String keyColumn,
    required Object key,
    required Future<List<Map<String, Object?>>> Function(DatabaseExecutor db) readLocal,
    required Future<void> Function(List<Map<String, Object?>> local) send,
    bool Function(Object error)? keepOnError,
  }) async {
    final db = await LocalDb.instance;
    Set<String> rowSet(List<Map<String, Object?>> rows) =>
        rows.map((r) => r.values.join('|')).toSet();

    final local = await readLocal(db);
    final sent = rowSet(local);

    Future<void> clearIfUnchanged() => db.transaction((txn) async {
          final now = rowSet(await readLocal(txn));
          if (now.length == sent.length && now.containsAll(sent)) {
            await txn.delete(dirtyTable, where: '$keyColumn = ?', whereArgs: [key]);
          }
        });

    try {
      await send(local);
    } catch (e) {
      if (keepOnError == null || keepOnError(e)) rethrow;
      await clearIfUnchanged();
      return;
    }
    await clearIfUnchanged();
  }

  static Future<void> _pushEmployeeItems() async {
    final db = await LocalDb.instance;
    final dirty = await db.query('employee_items_dirty');

    for (final row in dirty) {
      final employeeId = row['employee_id'] as String;
      await _upload(
        dirtyTable: 'employee_items_dirty',
        keyColumn: 'employee_id',
        key: employeeId,
        readLocal: (d) => d.query('employee_items',
            columns: ['item_id'], where: 'employee_id = ?', whereArgs: [employeeId]),
        send: (local) async {
          await _client.from('employee_items').delete().eq('employee_id', employeeId);
          if (local.isNotEmpty) {
            await _client.from('employee_items').insert(local
                .map((r) => {'employee_id': employeeId, 'item_id': r['item_id']})
                .toList());
          }
        },
        // Only give up on the change if the server refused its content (the
        // employee or an item was deleted there); the next download then
        // brings back the server's version. Any other error keeps it queued.
        keepOnError: (e) {
          if (e is! PostgrestException) return true;
          final code = e.code ?? '';
          if (!code.startsWith('22') && !code.startsWith('23')) return true;
          debugPrint('Usual items for $employeeId refused: ${e.message}');
          return false;
        },
      );
    }
  }

  /// Uploads each month whose work days changed on the phone: the server's
  /// days for that month are replaced by the phone's.
  static Future<void> _pushWorkDays() async {
    final db = await LocalDb.instance;
    final dirty = await db.query('work_days_dirty');

    for (final row in dirty) {
      final month = row['month'] as String; // YYYY-MM
      final parts = month.split('-');
      final first = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
      final last = DateTime(first.year, first.month + 1, 0);
      await _upload(
        dirtyTable: 'work_days_dirty',
        keyColumn: 'month',
        key: month,
        readLocal: (d) =>
            d.query('work_days', where: 'day LIKE ?', whereArgs: ['$month-%']),
        send: (local) async {
          await _client
              .from('work_days')
              .delete()
              .gte('day', LocalDb.isoDay(first))
              .lte('day', LocalDb.isoDay(last));
          if (local.isNotEmpty) {
            await _client
                .from('work_days')
                .insert(local.map((r) => {'day': r['day']}).toList());
          }
        },
      );
    }
  }

  static Future<void> _pull() async {
    final since = LocalDb.isoDay(DateTime.now().subtract(_knownDaysWindow));

    // Download everything before touching the saved copy, so a dropped
    // connection halfway leaves it intact.
    final employees = await _fetchAll('employees', 'id, name, company, calcat', ['id'],
        where: (q) => q.eq('active', true));
    final items = await _fetchAll(
        'items', 'id, name, rate, average_per_day', ['id'],
        where: (q) => q.eq('active', true));
    final employeeItems = await _fetchAll(
        'employee_items', 'employee_id, item_id', ['employee_id', 'item_id']);
    // Work days from the start of last year on: enough for the calendar.
    final workDaysSince = '${DateTime.now().year - 1}-01-01';
    final workDays = await _fetchAll('work_days', 'day', ['day'],
        where: (q) => q.gte('day', workDaysSince));
    final submittedDays = await _fetchAll(
        'submissions', 'employee_id, work_date', ['work_date', 'employee_id'],
        where: (q) => q.gte('work_date', since));

    final db = await LocalDb.instance;

    // An account that lost its rights gets empty lists, not an error. Never
    // replace good saved lists with nothing.
    if (employees.isEmpty || items.isEmpty) {
      final saved = Sqflite.firstIntValue(await db.rawQuery(
              'SELECT (SELECT COUNT(*) FROM employees) + (SELECT COUNT(*) FROM items)')) ??
          0;
      if (saved > 0) {
        throw const _KeptSavedLists(
            'Serverul a trimis o listă goală de angajați sau articole, așa că '
            'listele salvate au fost păstrate');
      }
    }

    await db.transaction((txn) async {
      // Employees edited on the phone after this sync started keep their
      // local usual items; they'll be uploaded next time.
      final dirtyRows = await txn.query('employee_items_dirty');
      final dirty = dirtyRows.map((r) => r['employee_id'] as String).toSet();

      await txn.delete('employees');
      await txn.delete('items');
      if (dirty.isEmpty) {
        await txn.delete('employee_items');
      } else {
        await txn.delete('employee_items',
            where: 'employee_id NOT IN (${List.filled(dirty.length, '?').join(',')})',
            whereArgs: dirty.toList());
      }
      await txn.delete('submitted_days', where: 'work_date >= ?', whereArgs: [since]);

      // Months edited on the phone after this sync started keep their days.
      final dirtyMonths = (await txn.query('work_days_dirty'))
          .map((r) => r['month'] as String)
          .toSet();
      final keptDays = (await txn.query('work_days',
              where: 'day >= ?', whereArgs: [workDaysSince]))
          .map((r) => r['day'] as String)
          .where((d) => dirtyMonths.contains(d.substring(0, 7)))
          .toSet();
      await txn.delete('work_days', where: 'day >= ?', whereArgs: [workDaysSince]);

      final batch = txn.batch();
      for (final e in employees) {
        batch.insert('employees', {
          'id': e['id'],
          'name': e['name'],
          'company': e['company'] ?? '',
          'calcat': e['calcat'] == true ? 1 : 0,
        });
      }
      for (final i in items) {
        batch.insert('items', {
          'id': i['id'],
          'name': i['name'],
          'rate': (i['rate'] as num).toDouble(),
          'average_per_day': (i['average_per_day'] as num?)?.toDouble() ?? 0,
        });
      }
      for (final ei in employeeItems) {
        if (dirty.contains(ei['employee_id'])) continue;
        batch.insert('employee_items', {
          'employee_id': ei['employee_id'],
          'item_id': ei['item_id'],
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final d in keptDays) {
        batch.insert('work_days', {'day': d},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final w in workDays) {
        final day = w['day'] as String;
        if (dirtyMonths.contains(day.substring(0, 7))) continue;
        batch.insert('work_days', {'day': day},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final d in submittedDays) {
        batch.insert('submitted_days', {
          'employee_id': d['employee_id'],
          'work_date': d['work_date'],
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    });
  }

  /// Supabase caps how many rows one request returns (1000 by default), so
  /// keep asking for the next page until one comes back empty.
  /// [orderBy] must be unique per row so pages don't overlap or skip.
  static Future<List<Map<String, dynamic>>> _fetchAll(
      String table, String columns, List<String> orderBy,
      {_Where? where}) async {
    const pageSize = 1000;
    final all = <Map<String, dynamic>>[];
    while (true) {
      var filter = _client.from(table).select(columns);
      if (where != null) filter = where(filter);
      var query = filter.order(orderBy.first, ascending: true);
      for (final col in orderBy.skip(1)) {
        query = query.order(col, ascending: true);
      }
      final page = await query.range(all.length, all.length + pageSize - 1);
      if (page.isEmpty) return all;
      all.addAll(page);
    }
  }
}
