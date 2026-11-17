import 'package:flutter/material.dart';
import '../ro.dart';
import '../services/local_db.dart';
import '../services/work_day_service.dart';

/// Calendar where the admin marks the days the factory works in a month.
/// Opens on the current month; the arrows move between months.
class WorkDaysScreen extends StatefulWidget {
  const WorkDaysScreen({super.key});

  @override
  State<WorkDaysScreen> createState() => _WorkDaysScreenState();
}

class _WorkDaysScreenState extends State<WorkDaysScreen> {
  static const _monthNames = [
    'Ianuarie',
    'Februarie',
    'Martie',
    'Aprilie',
    'Mai',
    'Iunie',
    'Iulie',
    'August',
    'Septembrie',
    'Octombrie',
    'Noiembrie',
    'Decembrie',
  ];
  static const _weekdayNames = ['L', 'Ma', 'Mi', 'J', 'V', 'S', 'D'];

  final _service = WorkDayService();
  late DateTime _month;
  Set<String> _selected = {};
  Set<String> _saved = {};
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _load();
  }

  bool get _changed =>
      _selected.length != _saved.length || !_selected.containsAll(_saved);

  int get _daysInMonth => DateTime(_month.year, _month.month + 1, 0).day;

  String _key(int day) =>
      LocalDb.isoDay(DateTime(_month.year, _month.month, day));

  Future<void> _load() async {
    setState(() => _loading = true);
    final days = await _service.daysIn(_month);
    if (!mounted) return;
    setState(() {
      _saved = days;
      _selected = {...days};
      _loading = false;
    });
  }

  /// Asks before throwing away unsaved changes. True means go ahead.
  Future<bool> _confirmDiscard() async {
    if (!_changed) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Renunți la modificări?'),
        content: const Text('Zilele alese în această lună nu au fost salvate.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Rămân'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Renunț'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _changeMonth(int delta) async {
    if (!await _confirmDiscard()) return;
    _month = DateTime(_month.year, _month.month + delta);
    await _load();
  }

  void _toggle(int day) {
    final key = _key(day);
    setState(() {
      if (!_selected.remove(key)) _selected.add(key);
    });
  }

  void _selectMondayToFriday() {
    setState(() {
      _selected = {
        for (var d = 1; d <= _daysInMonth; d++)
          if (DateTime(_month.year, _month.month, d).weekday <= DateTime.friday)
            _key(d),
      };
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await _service.saveMonth(_month, _selected);
    if (!mounted) return;
    setState(() {
      _saved = {..._selected};
      _saving = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Salvat: ${roCount(_selected.length, 'zi lucrătoare', 'zile lucrătoare')} '
          'în ${_monthNames[_month.month - 1].toLowerCase()}.',
        ),
        backgroundColor: Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _selected = {..._saved});
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Zile lucrătoare'),
          backgroundColor: Colors.blue,
          foregroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _buildMonthHeader(),
                const SizedBox(height: 8),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : SingleChildScrollView(child: _buildGrid()),
                ),
                const SizedBox(height: 8),
                Text(
                  'Alese: ${roCount(_selected.length, 'zi lucrătoare', 'zile lucrătoare')}',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _loading ? null : _selectMondayToFriday,
                        child: const Text('Luni – vineri'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _loading
                            ? null
                            : () => setState(() => _selected = {}),
                        child: const Text('Golește'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _loading || _saving || !_changed ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      _changed ? 'Salvează' : 'Salvat',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthHeader() {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Luna anterioară',
          onPressed: _loading ? null : () => _changeMonth(-1),
        ),
        Expanded(
          child: Text(
            '${_monthNames[_month.month - 1]} ${_month.year}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Luna următoare',
          onPressed: _loading ? null : () => _changeMonth(1),
        ),
      ],
    );
  }

  Widget _buildGrid() {
    // Monday-first grid: blank cells before the 1st.
    final leading = DateTime(_month.year, _month.month, 1).weekday - 1;
    final cells = leading + _daysInMonth;
    final rows = (cells / 7).ceil();
    final today = LocalDb.isoDay(DateTime.now());

    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    _weekdayNames[i],
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: i >= 5 ? Colors.red[300] : Colors.grey[700],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: _buildCell(r * 7 + c - leading + 1, today)),
            ],
          ),
      ],
    );
  }

  Widget _buildCell(int day, String today) {
    if (day < 1 || day > _daysInMonth) return const AspectRatio(aspectRatio: 1);
    final key = _key(day);
    final selected = _selected.contains(key);
    return AspectRatio(
      aspectRatio: 1,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: selected ? Colors.blue : Colors.grey[200],
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: key == today
                ? const BorderSide(color: Colors.orange, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _toggle(day),
            child: Center(
              child: Text(
                '$day',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: selected ? Colors.white : Colors.black87,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
