import 'package:flutter/material.dart';
import '../models/employee.dart';
import 'quantity_entry_screen.dart';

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
            Text(widget.employee.company,
                style: const TextStyle(fontSize: 13)),
          ],
        ),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: Padding(
            padding: const EdgeInsets.all(32.0),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
                Text(
                'Ore învoite pentru ${_formatDate(widget.date)}',
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 8),
                Text(
                'Alege câte ore a fost învoit angajatul. Lasă „Niciuna” dacă a lucrat toată ziua.',
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
                ),
                const SizedBox(height: 32),

                // Hour buttons 0-8: three rows of three, sized to the space
                // there is (width and height) so all nine show on a phone,
                // and scrollable in case even the smallest size doesn't fit.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const spacing = 16.0;
                      final byWidth = (constraints.maxWidth - 2 * spacing) / 3;
                      final byHeight = (constraints.maxHeight - 2 * spacing) / 3;
                      final size = (byWidth < byHeight ? byWidth : byHeight)
                          .clamp(56.0, 110.0);
                      return Center(
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: spacing,
                            runSpacing: spacing,
                            alignment: WrapAlignment.center,
                            children: List.generate(9, (i) {
                              final selected = _selectedHours == i;
                              return SizedBox(
                                width: size,
                                height: size,
                                child: ElevatedButton(
                                  onPressed: () =>
                                      setState(() => _selectedHours = i),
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
                                          fontWeight: FontWeight.w500),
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

                // Deduction preview
                if (_selectedHours > 0)
                Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.orange.shade200),
                    ),
                    child: Row(
                    children: [
                        const Icon(Icons.info_outline, color: Colors.orange),
                        const SizedBox(width: 12),
                        // Expanded so the line wraps on a narrow phone
                        // instead of running off the edge.
                        Expanded(
                          child: Text(
                            'Reținere: $_selectedHours h × 20 RON = ${_selectedHours * 20} RON',
                            style: const TextStyle(fontSize: 15),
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
                        builder: (_) => QuantityEntryScreen(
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
                    child: const Text('Continuă',
                        style: TextStyle(fontSize: 18)),
                ),
                ),
            ],
            ),
        ),
      ),
    );
  }
}