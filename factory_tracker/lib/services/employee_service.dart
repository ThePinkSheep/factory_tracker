import '../models/employee.dart';
import 'local_db.dart';

/// Reads employees from the device's local copy (see SyncService).
class EmployeeService {
  Future<List<Employee>> getEmployees() async {
    final db = await LocalDb.instance;
    final rows = await db.query('employees', orderBy: 'name COLLATE NOCASE');
    return rows.map((e) => Employee.fromJson(e)).toList();
  }
}
