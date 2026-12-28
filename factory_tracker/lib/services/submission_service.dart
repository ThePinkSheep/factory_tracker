import 'dart:math';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';
import 'queue_service.dart';

class SubmissionService {
  SupabaseClient get _client => Supabase.instance.client;

  // Random v4 UUID. Generated on the device so retries reuse the same id
  // and create_submission can ignore duplicates.
  static String newId() {
    final rnd = Random.secure();
    final b = List<int>.generate(16, (_) => rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final hex = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  /// Inserts the submission and its lines in one transaction
  /// (see supabase/02_admin_only.sql). [workDate] is YYYY-MM-DD.
  Future<void> createSubmission({
    required String id,
    required String employeeId,
    required String workDate,
    required Map<String, int> quantities,
    required int excusedHours,
    bool medicalLeave = false,
    int? manualPercent,
  }) async {
    await _client.rpc('create_submission', params: {
      'p_id': id,
      'p_employee_id': employeeId,
      'p_work_date': workDate,
      'p_excused_hours': excusedHours,
      // Only sent when true, so a CM-free upload also works against a
      // database that has not had step 4 yet.
      if (medicalLeave) 'p_medical_leave': true,
      // Same for the Călcat percentage (step 5).
      'p_manual_percent': ?manualPercent,
      'p_lines': quantities.entries
          .map((e) => {'item_id': e.key, 'quantity': e.value})
          .toList(),
    });
  }

  /// True if this employee already has a submission for that day: one
  /// waiting on this phone, or one on the server.
  ///
  /// Online, the server is asked (so a submission deleted in the dashboard
  /// can be entered again straight away). Offline, the phone uses what it
  /// learned at the last sync.
  Future<bool> existsFor(String employeeId, DateTime date) async {
    final day = LocalDb.isoDay(date);
    if (await QueueService().hasPending(employeeId, day)) return true;

    final db = await LocalDb.instance;
    final key = {'employee_id': employeeId, 'work_date': day};
    try {
      final rows = await Future(() => _client
          .from('submissions')
          .select('id')
          .eq('employee_id', employeeId)
          .eq('work_date', day)
          .limit(1)).timeout(const Duration(seconds: 4));
      if (rows.isEmpty) {
        await db.delete('submitted_days',
            where: 'employee_id = ? AND work_date = ?',
            whereArgs: [employeeId, day]);
      } else {
        await db.insert('submitted_days', key,
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return rows.isNotEmpty;
    } catch (_) {
      final rows = await db.query('submitted_days',
          where: 'employee_id = ? AND work_date = ?',
          whereArgs: [employeeId, day],
          limit: 1);
      return rows.isNotEmpty;
    }
  }
}
