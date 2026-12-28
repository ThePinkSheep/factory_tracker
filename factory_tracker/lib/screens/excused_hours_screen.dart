import 'package:flutter/material.dart';
import '../models/employee.dart';
import 'manual_percent_screen.dart';
import 'quantity_entry_screen.dart';
import 'review_screen.dart';

class ExcusedHoursScreen extends StatefulWidget {
  final Employee employee;
  final DateTime date;

  const ExcusedHoursScreen({
    super.key,
    required this.employee,
    required this.date,
  });

  @override
  State<ExcusedHoursScreen> createState() => _ExcusedHoursScreenState();
}

class _ExcusedHoursScreenState extends State<ExcusedHoursScreen> {
  int _selectedHours = 0;

  /// Concediu medical: the employee was not at work, so no items are asked.
  bool _medicalLeave = false;

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ore învoite pentru ${_formatDate(widget.date)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Alege câte ore a fost învoit angajatul. Lasă „Niciuna” dacă a '
                'lucrat toată ziua, sau alege „CM” dacă a fost în concediu medical.',
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              ),
              const SizedBox(height: 16),

              // Medical leave, above the hour buttons.
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () => setState(() => _medicalLeave = true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _medicalLeave
                        ? Colors.red[400]
                        : Colors.grey[200],
                    foregroundColor: _medicalLeave
                        ? Colors.white
                        : Colors.black87,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'CM – concediu medical',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Hour buttons 0-8: three rows of three, sized to the space
              // there is (width and height) so all nine show on a phone,
              // and scrollable in case even the smallest size doesn't fit.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const spacing = 12.0;
                    final byWidth = (constraints.maxWidth - 2 * spacing) / 3;
                    final byHeight = (constraints.maxHeight - 2 * spacing) / 3;
                    final size = (byWidth < byHeight ? byWidth : byHeight)
                        .clamp(44.0, 110.0);
                    return Center(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          alignment: WrapAlignment.center,
                          children: List.generate(9, (i) {
                            final selected =
                                !_medicalLeave && _selectedHours == i;
                            return SizedBox(
                              width: size,
                              height: size,
                              child: ElevatedButton(
                                onPressed: () => setState(() {
                                  _medicalLeave = false;
                                  _selectedHours = i;
                                }),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: selected
                                      ? Colors.blue
                                      : Colors.grey[200],
                                  foregroundColor: selected
                                      ? Colors.white
                                      : Colors.black87,
                                  padding: const EdgeInsets.all(8),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                // Scales the label down if it is wider
                                // than the button ("Niciuna").
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    i == 0 ? 'Niciuna' : '${i}h',
                                    style: const TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                    );
                  },
                ),
              ),

              if (_medicalLeave)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.info_outline, color: Colors.red),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Angajatul nu a fost la lucru. Nu se introduc articole.',
                          style: TextStyle(fontSize: 15),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),

              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        // CM skips the items and goes straight to review; a
                        // Călcat employee gets a % instead of items.
                        builder: (_) => _medicalLeave
                            ? ReviewScreen(
                                employee: widget.employee,
                                date: widget.date,
                                quantities: const {},
                                items: const [],
                                excusedHours: 0,
                                medicalLeave: true,
                              )
                            : widget.employee.calcat
                                ? ManualPercentScreen(
                                    employee: widget.employee,
                                    date: widget.date,
                                    excusedHours: _selectedHours,
                                  )
                                : QuantityEntryScreen(
                                    employee: widget.employee,
                                    date: widget.date,
                                    excusedHours: _selectedHours,
                                  ),
                      ),
                    );
                  },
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
