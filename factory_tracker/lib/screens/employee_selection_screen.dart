import 'package:flutter/material.dart';
import '../models/employee.dart';
import '../services/employee_service.dart';
import '../services/sync_service.dart';
import 'date_selection_screen.dart';

class EmployeeSelectionScreen extends StatefulWidget {
  const EmployeeSelectionScreen({super.key});

  @override
  State<EmployeeSelectionScreen> createState() =>
      _EmployeeSelectionScreenState();
}

class _EmployeeSelectionScreenState extends State<EmployeeSelectionScreen> {
  final EmployeeService _service = EmployeeService();
  List<Employee> _employees = [];
  List<Employee> _filtered = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadEmployees();
  }

  Future<void> _loadEmployees() async {
    var employees = await _service.getEmployees();
    // Nothing saved on the tablet yet (first run): try to download once.
    if (employees.isEmpty) {
      final result = await SyncService.sync(refreshLists: true);
      if (result.status == SyncStatus.ok) {
        employees = await _service.getEmployees();
      }
    }
    if (!mounted) return;
    setState(() {
      _employees = employees;
      _loading = false;
    });
    _onSearch(_query);
  }

  Future<void> _retry() async {
    setState(() => _loading = true);
    await _loadEmployees();
  }

  void _onSearch(String query) {
    _query = query;
    setState(() {
      _filtered = _employees
          .where((e) =>
              e.name.toLowerCase().contains(query.toLowerCase()) ||
              e.company.toLowerCase().contains(query.toLowerCase()))
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alege angajatul'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: TextField(
              onChanged: _onSearch,
              decoration: InputDecoration(
                hintText: 'Caută după nume sau firmă...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _employees.isEmpty
                ? _buildNoData()
                : LayoutBuilder(
                    builder: (context, constraints) {
                        const buttonWidth = 160.0;
                        const spacing = 8.0;
                        final columns =
                            (constraints.maxWidth / (buttonWidth + spacing)).floor();

                        return SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: columns,
                            crossAxisSpacing: spacing,
                            mainAxisSpacing: spacing,
                            childAspectRatio: 3,
                            ),
                            itemCount: _filtered.length,
                            itemBuilder: (context, index) {
                            final employee = _filtered[index];
                            return ElevatedButton(
                                onPressed: () {
                                Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                    builder: (_) =>
                                        DateSelectionScreen(employee: employee),
                                    ),
                                );
                                },
                                style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.blue,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                ),
                                ),
                                child: Text(
                                employee.name,
                                style: const TextStyle(fontSize: 15),
                                overflow: TextOverflow.ellipsis,
                                ),
                            );
                            },
                        ),
                        );
                    },
                ),
            ),
        ],
      ),
    );
  }

  Widget _buildNoData() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off, size: 48, color: Colors.grey[500]),
            const SizedBox(height: 16),
            const Text(
              'Nu există încă angajați salvați pe acest dispozitiv.\n'
              'Conectează-te la internet, verifică pe ecranul principal că '
              'ești autentificat, apoi reîncearcă.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh),
              label: const Text('Reîncearcă'),
            ),
          ],
        ),
      ),
    );
  }
}
