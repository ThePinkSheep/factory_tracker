import 'package:flutter/material.dart';
import '../models/employee.dart';
import '../models/items.dart';
import '../norm.dart';
import '../services/submission_service.dart';
import '../services/queue_service.dart';
import '../services/work_day_service.dart';

class ReviewScreen extends StatefulWidget {
  final Employee employee;
  final DateTime date;
  final Map<String, int> quantities;
  final List<Item> items;
  final int excusedHours;
  final bool medicalLeave;

  /// The day's % for a Călcat employee (no items then).
  final int? manualPercent;

  /// Looks up whether the date is a working day (see
  /// WorkDayService.isWorkDay); replaceable in tests.
  final Future<bool?> Function(DateTime date)? workDayLookup;

  const ReviewScreen({
    super.key,
    required this.employee,
    required this.date,
    required this.quantities,
    required this.items,
    required this.excusedHours,
    this.medicalLeave = false,
    this.manualPercent,
    this.workDayLookup,
  });

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  bool _submitting = false;

  /// False once the phone's calendar says the date is not a working day.
  /// Until then, and when no working days are set for that month, the day
  /// is shown as a working day.
  bool _workingDay = true;

  @override
  void initState() {
    super.initState();
    final lookup = widget.workDayLookup ?? WorkDayService().isWorkDay;
    lookup(widget.date).then((isWorkDay) {
      if (mounted && isWorkDay == false) setState(() => _workingDay = false);
    }).catchError((Object e) {
      debugPrint('Working-day lookup failed: $e');
    });
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/'
        '${date.year}';
  }

  Future<void> _onConfirm() async {
    setState(() => _submitting = true);

    // Always saved on the device first; HomeScreen uploads it right after
    // (and keeps retrying while offline). The id is generated here so a
    // retried upload can never create a duplicate on the server.
    try {
      await QueueService().enqueue(
        submissionId: SubmissionService.newId(),
        employeeId: widget.employee.id,
        workDate: widget.date,
        excusedHours: widget.excusedHours,
        quantities: widget.quantities,
        medicalLeave: widget.medicalLeave,
        manualPercent: widget.manualPercent,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nu s-a putut salva pe acest dispozitiv: $e'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.popUntil(context, (route) => route.isFirst);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Înregistrarea a fost salvată.'),
        backgroundColor: Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final submittedItems = widget.items
        .where((i) => widget.quantities.containsKey(i.id))
        .toList();
    final total = submittedItems.fold(
      0.0,
      (sum, item) => sum + widget.quantities[item.id]! * item.rate,
    );
    final norm = DayNorm.of(
      quantities: widget.quantities,
      items: widget.items,
      excusedHours: widget.excusedHours,
      manualPercent: widget.manualPercent,
      medicalLeave: widget.medicalLeave,
      workingDay: _workingDay,
    );
    final isManual = widget.manualPercent != null;
    final normTitle = _workingDay ? 'Normă realizată' : 'Zi nelucrătoare – bonus';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verifică înregistrarea'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          // Summary header
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: Colors.blue.shade50,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.employee.name,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  widget.employee.company,
                  style: TextStyle(color: Colors.grey[600]),
                ),
                const SizedBox(height: 4),
                Text(
                  'Data lucrată: ${_formatDate(widget.date)}',
                  style: const TextStyle(fontSize: 16),
                ),
              ],
            ),
          ),

          // Items list
          Expanded(
            child: submittedItems.isEmpty
                ? Center(
                    child: widget.medicalLeave
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.local_hospital_outlined,
                                size: 48,
                                color: Colors.red[300],
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'Concediu medical (CM)',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Angajatul nu a fost la lucru.',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                          )
                        : isManual
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                normTitle,
                                style: const TextStyle(fontSize: 18),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                norm.label,
                                style: const TextStyle(
                                  fontSize: 48,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          )
                        : Text(
                            'Nicio bucată lucrată în această zi.',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey[600],
                            ),
                          ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: submittedItems.length,
                    separatorBuilder: (_, _) => const Divider(),
                    itemBuilder: (context, index) {
                      final item = submittedItems[index];
                      final quantity = widget.quantities[item.id]!;
                      final earned = quantity * item.rate;

                      return Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                          Text(
                            'x $quantity',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Text(
                            '${earned.toStringAsFixed(2)} RON',
                            style: TextStyle(
                              fontSize: 16,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
          // Excused hours are only noted; nothing is deducted.
          if (widget.excusedHours > 0)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.orange.shade50,
              child: Text(
                'Ore învoite: ${widget.excusedHours}h (angajatul nu a fost la lucru)',
                style: const TextStyle(fontSize: 15),
              ),
            ),
          // The day's share of the norm (pay-by-norm trial).
          if (!widget.medicalLeave && !isManual)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.blue.shade50,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$normTitle: ${norm.label}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (norm.itemsWithoutNorm.isNotEmpty)
                    Text(
                      'Fără normă (contează 0): ${norm.itemsWithoutNorm.join(', ')}',
                      style: TextStyle(fontSize: 14, color: Colors.orange[900]),
                    ),
                ],
              ),
            ),
          if (!widget.medicalLeave && !isManual)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: Colors.grey.shade100,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Total',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${total.toStringAsFixed(2)} RON',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),

          // Buttons
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _submitting
                          ? null
                          : () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        'Înapoi',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _submitting ? null : _onConfirm,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: _submitting
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text(
                              'Confirmă',
                              style: TextStyle(fontSize: 16),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
