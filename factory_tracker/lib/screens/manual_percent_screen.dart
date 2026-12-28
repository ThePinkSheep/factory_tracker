import 'package:flutter/material.dart';
import '../models/employee.dart';
import 'review_screen.dart';

/// For a "Călcat" employee, whose work can't be counted in pieces: instead
/// of items, the admin sets how much of the norm the day was worth.
/// Starts at 100%, moves in steps of 5 or 10, and stays between 0 and 200.
class ManualPercentScreen extends StatefulWidget {
  final Employee employee;
  final DateTime date;
  final int excusedHours;

  const ManualPercentScreen({
    super.key,
    required this.employee,
    required this.date,
    required this.excusedHours,
  });

  static const min = 0;
  static const max = 200;

  @override
  State<ManualPercentScreen> createState() => _ManualPercentScreenState();
}

class _ManualPercentScreenState extends State<ManualPercentScreen> {
  int _percent = 100;

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  void _change(int delta) => setState(() => _percent =
      (_percent + delta).clamp(ManualPercentScreen.min, ManualPercentScreen.max));

  Widget _stepButton(int delta) {
    final enabled = delta < 0
        ? _percent > ManualPercentScreen.min
        : _percent < ManualPercentScreen.max;
    return SizedBox(
      width: 64,
      height: 64,
      child: ElevatedButton(
        onPressed: enabled ? () => _change(delta) : null,
        style: ElevatedButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: delta < 0 ? Colors.orange[100] : Colors.green[100],
          foregroundColor: Colors.black87,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            delta < 0 ? '$delta' : '+$delta',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.employee.name),
            Text(widget.employee.company, style: const TextStyle(fontSize: 13)),
          ],
        ),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Data: ${_formatDate(widget.date)}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 8),
              const Text(
                'Cât din normă a realizat angajatul în această zi? '
                'Lasă 100% pentru o zi obișnuită.',
              ),
              Expanded(
                child: Center(
                  child: Row(
                    children: [
                      _stepButton(-10),
                      const SizedBox(width: 8),
                      _stepButton(-5),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '$_percent%',
                              key: const Key('manual-percent'),
                              style: const TextStyle(
                                fontSize: 56,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _stepButton(5),
                      const SizedBox(width: 8),
                      _stepButton(10),
                    ],
                  ),
                ),
              ),
              SizedBox(
                height: 56,
                child: ElevatedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReviewScreen(
                        employee: widget.employee,
                        date: widget.date,
                        quantities: const {},
                        items: const [],
                        excusedHours: widget.excusedHours,
                        manualPercent: _percent,
                      ),
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Continuă', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
