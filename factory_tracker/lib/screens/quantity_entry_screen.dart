import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/employee.dart';
import '../models/items.dart';
import '../ro.dart';
import '../services/item_service.dart';
import 'review_screen.dart';

class QuantityEntryScreen extends StatefulWidget {
  final Employee employee;
  final DateTime date;
  final int excusedHours;

  const QuantityEntryScreen({super.key, required this.employee, required this.date, required this.excusedHours});

  @override
  State<QuantityEntryScreen> createState() => _QuantityEntryScreenState();
}

class _QuantityEntryScreenState extends State<QuantityEntryScreen> {  
  final ItemService _service = ItemService();
  List<Item> _allItems = [];
  Set<String> _visibleIds = {};
  final Map<String, TextEditingController> _controllers = {};
  bool _loading = true;
  bool _showHidden = false;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    final allItems = await _service.getAllItems();
    // Usual items that were since deactivated are no longer in allItems.
    final allIds = allItems.map((i) => i.id).toSet();
    final assignedIds = (await _service.getItemIdsForEmployee(widget.employee.id))
        .intersection(allIds);

    if (!mounted) return;
    setState(() {
      _allItems = allItems;
      _visibleIds = assignedIds.isNotEmpty ? assignedIds : allIds;
      for (final item in allItems) {
        _controllers[item.id] = TextEditingController();
      }
      _loading = false;
    });
  }

  void _toggleItem(String itemId) {
    setState(() {
      if (_visibleIds.contains(itemId)) {
        _visibleIds.remove(itemId);
        _controllers[itemId]!.clear();
      } else {
        _visibleIds.add(itemId);
      }
    });
  }

    Future<void> _onSubmit() async {
    final Map<String, int> quantities = {};
    for (final id in _visibleIds) {
        final value = int.tryParse(_controllers[id]!.text) ?? 0;
        if (value > 0) quantities[id] = value;
    }

    // A day with excused hours can be saved without any items.
    if (quantities.isEmpty && widget.excusedHours == 0) {
        ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Introdu cel puțin o cantitate.')),
        );
        return;
    }

    // Saved on the device; uploaded on the next sync.
    await _service.saveEmployeeItems(widget.employee.id, _visibleIds.toList());

    if (mounted) {
        Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ReviewScreen(
            employee: widget.employee,
            date: widget.date,
            quantities: quantities,
            items: _allItems,
            excusedHours: widget.excusedHours,
            ),
        ),
        );
    }
    }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _allItems.where((i) => _visibleIds.contains(i.id)).toList();
    final hiddenItems = _allItems.where((i) => !_visibleIds.contains(i.id)).toList();
    // While the keyboard is open the list gets all the remaining space, so
    // the field being typed in is scrolled into view above the keyboard.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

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
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _allItems.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Nu există încă articole salvate pe acest dispozitiv.\n'
                  'Conectează-te la internet și apasă „Sincronizează” pe '
                  'ecranul principal.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16),
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      // Visible items
                      ...visibleItems.map((item) => _buildVisibleRow(item)),

                      // Hidden items toggle
                      if (hiddenItems.isNotEmpty)
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _showHidden = !_showHidden),
                          icon: Icon(
                              _showHidden ? Icons.expand_less : Icons.expand_more),
                          label: Text(_showHidden
                              ? 'Ascunde celelalte articole'
                              : 'Arată încă ${roCount(hiddenItems.length, 'articol', 'articole')}'),
                        ),

                      if (_showHidden)
                        ...hiddenItems.map((item) => _buildHiddenRow(item)),
                    ],
                  ),
                ),
                if (!keyboardOpen)
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: SizedBox(
                      width: double.infinity,
                      height: 56,
                      child: ElevatedButton(
                        onPressed: _onSubmit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('Verifică și trimite',
                            style: TextStyle(fontSize: 18)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildVisibleRow(Item item) {
    return ItemRow(
      key: ValueKey(item.id),
      item: item,
      controller: _controllers[item.id]!,
      onHide: () => _toggleItem(item.id),
    );
  }

  Widget _buildHiddenRow(Item item) {
    return ListTile(
      title: Text(item.name, style: const TextStyle(color: Colors.grey)),
      trailing: IconButton(
        icon: const Icon(Icons.add_circle_outline, color: Colors.blue),
        onPressed: () => _toggleItem(item.id),
        tooltip: 'Arată articolul',
      ),
    );
  }
}

class ItemRow extends StatelessWidget {
  final Item item;
  final TextEditingController controller;
  final VoidCallback onHide;

  const ItemRow({
    super.key,
    required this.item,
    required this.controller,
    required this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w500)),
                Text(
                    item.averagePerDay > 0
                        ? 'Normă/zi: ${item.averagePerDay == item.averagePerDay.roundToDouble() ? item.averagePerDay.round() : item.averagePerDay.toString().replaceAll('.', ',')}'
                        : 'Fără normă',
                    style: TextStyle(
                        fontSize: 13, color: Colors.grey[600])),
              ],
            ),
          ),
          SizedBox(
            width: 90,
            child: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              // Whole numbers only: the keypad's "-", "," and "." do nothing.
              // Six digits is only there so a number can't overflow.
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20),
              decoration: InputDecoration(
                hintText: '0',
                hintStyle: TextStyle(color: Colors.grey[400]),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8)),
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.visibility_off, color: Colors.grey),
            onPressed: onHide,
            tooltip: 'Ascunde articolul',
          ),
        ],
      ),
    );
  }
}