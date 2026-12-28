import 'package:flutter/material.dart';
import '../ro.dart';
import '../services/queue_service.dart';

/// Submissions saved on the phone that have not been uploaded: either still
/// waiting, or refused by the server (with the reason).
class PendingScreen extends StatefulWidget {
  const PendingScreen({super.key});

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  final _queue = QueueService();
  List<PendingSubmission>? _entries;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await _queue.listPending();
    if (mounted) setState(() => _entries = entries);
  }

  static String _formatDay(String isoDay) {
    final parts = isoDay.split('-');
    return parts.length == 3 ? '${parts[2]}/${parts[1]}/${parts[0]}' : isoDay;
  }

  Future<void> _discard(PendingSubmission entry) async {
    final name = entry.employeeName ?? 'acest angajat';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ștergi această înregistrare?'),
        content: Text(
            'Înregistrarea pentru $name din ${_formatDay(entry.workDate)} '
            'nu a fost trimisă. Dacă o ștergi, se pierde definitiv.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Păstrează'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Șterge', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _queue.discard(entry.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Netrimise încă'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: entries == null
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
              ? const Center(
                  child: Text('Toate datele au fost trimise.',
                      style: TextStyle(fontSize: 16)),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) => _buildEntry(entries[index]),
                ),
    );
  }

  Widget _buildEntry(PendingSubmission entry) {
    final refused = entry.error != null;
    final details = StringBuffer()..write(_formatDay(entry.workDate));
    if (entry.medicalLeave) {
      details.write('  •  concediu medical (CM)');
    } else if (entry.manualPercent != null) {
      details.write('  •  normă realizată: ${entry.manualPercent}%');
    } else {
      details.write('  •  ${roCount(entry.quantities.length, 'articol', 'articole')}, '
          '${roCount(entry.totalUnits, 'bucată', 'bucăți')}');
    }
    if (entry.excusedHours > 0) {
      details.write('  •  învoire: ${entry.excusedHours}h');
    }

    return ListTile(
      leading: Icon(
        refused ? Icons.error_outline : Icons.cloud_upload_outlined,
        color: refused ? Colors.red : Colors.orange,
      ),
      title: Text(entry.employeeName ?? 'Angajat care nu mai este în listă'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(details.toString()),
          Text(
            refused ? 'Refuzată: ${entry.error}' : 'Așteaptă trimiterea',
            style: TextStyle(color: refused ? Colors.red : Colors.grey[600]),
          ),
        ],
      ),
      isThreeLine: true,
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline),
        tooltip: 'Șterge înregistrarea',
        onPressed: () => _discard(entry),
      ),
    );
  }
}
