import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';
import 'submission_service.dart';

/// One submission saved on the phone and not uploaded yet.
class PendingSubmission {
  final int id;
  final String employeeId;
  final String? employeeName;
  final String workDate; // YYYY-MM-DD
  final int excusedHours;
  final bool medicalLeave;

  /// The day's % for a Călcat employee, null otherwise.
  final int? manualPercent;
  final Map<String, int> quantities;

  /// Why the server refused it, or null if it simply hasn't gone up yet.
  final String? error;

  const PendingSubmission({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.workDate,
    required this.excusedHours,
    required this.medicalLeave,
    this.manualPercent,
    required this.quantities,
    required this.error,
  });

  int get totalUnits => quantities.values.fold(0, (sum, q) => sum + q);
}

/// Submissions are always written here first, then uploaded by SyncService.
class QueueService {
  Future<void> enqueue({
    required String submissionId,
    required String employeeId,
    required DateTime workDate,
    required int excusedHours,
    required Map<String, int> quantities,
    bool medicalLeave = false,
    int? manualPercent,
  }) async {
    final db = await LocalDb.instance;
    await db.insert('queue', {
      'submission_id': submissionId,
      'employee_id': employeeId,
      'work_date': LocalDb.isoDay(workDate),
      'excused_hours': excusedHours,
      'medical_leave': medicalLeave ? 1 : 0,
      'manual_percent': manualPercent,
      'quantities': jsonEncode(quantities),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<int> pendingCount() async {
    final db = await LocalDb.instance;
    return Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM queue')) ??
        0;
  }

  /// Entries the server refused (for example a second submission for the
  /// same day). They stay on the phone until someone looks at them.
  Future<int> rejectedCount() async {
    final db = await LocalDb.instance;
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM queue WHERE last_error IS NOT NULL')) ??
        0;
  }

  Future<bool> hasPending(String employeeId, String workDate) async {
    final db = await LocalDb.instance;
    final rows = await db.query('queue',
        columns: ['id'],
        where: 'employee_id = ? AND work_date = ?',
        whereArgs: [employeeId, workDate],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<List<PendingSubmission>> listPending() async {
    final db = await LocalDb.instance;
    final rows = await db.rawQuery('''
      SELECT q.*, e.name AS employee_name
      FROM queue q LEFT JOIN employees e ON e.id = q.employee_id
      ORDER BY q.created_at ASC
    ''');
    return rows
        .map((r) => PendingSubmission(
              id: r['id'] as int,
              employeeId: r['employee_id'] as String,
              employeeName: r['employee_name'] as String?,
              workDate: r['work_date'] as String,
              excusedHours: r['excused_hours'] as int,
              medicalLeave: r['medical_leave'] == 1,
              manualPercent: r['manual_percent'] as int?,
              quantities: _decode(r['quantities'] as String),
              error: r['last_error'] as String?,
            ))
        .toList();
  }

  /// Throws the entry away without uploading it.
  Future<void> discard(int id) async {
    final db = await LocalDb.instance;
    await db.delete('queue', where: 'id = ?', whereArgs: [id]);
  }

  /// Uploads queued submissions, oldest first.
  ///
  /// A submission the server refuses because of its content is marked with
  /// the reason and skipped. Anything else (no connection, login no longer
  /// valid, server trouble) is thrown so the caller stops and reports it;
  /// the entries stay queued untouched.
  Future<void> pushPending() async {
    final db = await LocalDb.instance;
    final pending = await db.query('queue', orderBy: 'created_at ASC');
    final service = SubmissionService();

    for (final row in pending) {
      final employeeId = row['employee_id'] as String;
      final workDate = row['work_date'] as String;
      try {
        await service.createSubmission(
          id: row['submission_id'] as String,
          employeeId: employeeId,
          workDate: workDate,
          excusedHours: row['excused_hours'] as int,
          medicalLeave: row['medical_leave'] == 1,
          manualPercent: row['manual_percent'] as int?,
          quantities: _decode(row['quantities'] as String),
        );
      } on PostgrestException catch (e) {
        if (!_refusedForItsContent(e)) rethrow;
        await db.update('queue', {'last_error': e.message},
            where: 'id = ?', whereArgs: [row['id']]);
        continue;
      }
      await db.transaction((txn) async {
        await txn.delete('queue', where: 'id = ?', whereArgs: [row['id']]);
        await txn.insert(
            'submitted_days', {'employee_id': employeeId, 'work_date': workDate},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      });
    }
  }

  /// Postgres error classes 22 (bad data) and 23 (rule violated, e.g. a
  /// duplicate day or a deleted employee) are about this one submission.
  static bool _refusedForItsContent(PostgrestException e) {
    final code = e.code ?? '';
    return code.startsWith('22') || code.startsWith('23');
  }

  static Map<String, int> _decode(String json) =>
      (jsonDecode(json) as Map).map((k, v) => MapEntry(k as String, v as int));
}
