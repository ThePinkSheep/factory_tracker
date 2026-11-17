import 'dart:async';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/queue_service.dart';
import '../services/sync_service.dart';
import 'employee_selection_screen.dart';
import 'login_screen.dart';
import 'pending_screen.dart';
import 'work_days_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _autoSyncEvery = Duration(minutes: 5);

  final _auth = AuthService();
  int _pendingCount = 0;
  int _refusedCount = 0;
  DateTime? _lastSync;
  int _runningSyncs = 0;
  SyncResult? _lastResult;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refreshCounts();
    _sync(refreshLists: true);
    _timer = Timer.periodic(_autoSyncEvery, (_) => _sync());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refreshCounts() async {
    final queue = QueueService();
    final pending = await queue.pendingCount();
    final refused = await queue.rejectedCount();
    final last = await SyncService.lastSyncedAt();
    if (!mounted) return;
    setState(() {
      _pendingCount = pending;
      _refusedCount = refused;
      _lastSync = last;
    });
  }

  Future<void> _sync({bool? refreshLists, bool announce = false}) async {
    if (mounted) setState(() => _runningSyncs++);
    final result = await SyncService.sync(refreshLists: refreshLists);
    await _refreshCounts();
    if (!mounted) return;
    setState(() {
      _runningSyncs--;
      _lastResult = result;
    });
    if (announce) {
      final status = _status();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(status.message),
        backgroundColor: status.color,
      ));
    }
  }

  Future<void> _openPending() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PendingScreen()),
    );
    _sync();
  }

  Future<void> _signInAgain() async {
    final signedIn = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
          builder: (_) => const LoginScreen(returnOnSuccess: true)),
    );
    if (signedIn == true) _sync(refreshLists: true, announce: true);
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Te deconectezi?'),
        content: Text(_pendingCount > 0
            ? 'Înregistrări netrimise încă: $_pendingCount. Rămân pe acest '
                'dispozitiv și se trimit după ce te autentifici din nou.'
            : 'Pentru a te autentifica din nou vei avea nevoie de email, '
                'parolă și internet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Anulează'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Deconectare'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _auth.signOut();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  bool get _needsSignIn =>
      _lastResult?.status == SyncStatus.signInRequired || !_auth.hasSession;

  ({Color color, IconData icon, String message}) _status() {
    final result = _lastResult;

    if (_needsSignIn) {
      return (
        color: Colors.deepOrange,
        icon: Icons.lock_outline,
        message: _pendingCount > 0
            ? 'Autentifică-te pentru a trimite datele. Înregistrări salvate '
                'pe acest dispozitiv: $_pendingCount.'
            : 'Autentifică-te pentru a ține acest dispozitiv la zi.',
      );
    }
    if (_refusedCount > 0) {
      return (
        color: Colors.red,
        icon: Icons.error_outline,
        message: 'Înregistrări refuzate de server: $_refusedCount. '
            'Apasă „Vezi” pentru detalii.',
      );
    }
    if (result?.status == SyncStatus.serverProblem) {
      return (
        color: Colors.orange,
        icon: Icons.warning_amber_outlined,
        message: 'Serverul a raportat o problemă'
            '${result?.detail == null ? '' : ': ${result!.detail}'}. '
            'Datele tale sunt salvate pe acest dispozitiv.',
      );
    }
    if (_pendingCount > 0) {
      return (
        color: Colors.orange,
        icon: Icons.cloud_upload_outlined,
        message: result?.status == SyncStatus.offline
            ? 'Fără internet. Înregistrări salvate pe acest dispozitiv: '
                '$_pendingCount. Se trimit când există conexiune.'
            : 'Înregistrări care așteaptă trimiterea: $_pendingCount.',
      );
    }
    if (result?.status == SyncStatus.offline) {
      return (
        color: Colors.grey,
        icon: Icons.cloud_off,
        message: 'Fără internet. Poți lucra în continuare; datele se trimit mai târziu.',
      );
    }
    return (
      color: Colors.green,
      icon: Icons.cloud_done_outlined,
      message: 'Toate datele au fost trimise.',
    );
  }

  String _formatLastSync() {
    final t = _lastSync;
    if (t == null) return 'Nesincronizat încă';
    final now = DateTime.now();
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return 'Ultima sincronizare: azi la $hm';
    }
    return 'Ultima sincronizare: ${t.day.toString().padLeft(2, '0')}/'
        '${t.month.toString().padLeft(2, '0')}/${t.year} la $hm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Factory Tracker'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'signout') _signOut();
            },
            itemBuilder: (context) => [
              if (_auth.email != null)
                PopupMenuItem<String>(
                  enabled: false,
                  child: Text(_auth.email!),
                ),
              const PopupMenuItem<String>(
                value: 'signout',
                child: Text('Deconectare'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32.0),
            child: Column(
              children: [
                _buildSyncCard(),
                const SizedBox(height: 24),
                _buildMenuButton(
                  context,
                  icon: Icons.edit_note,
                  label: 'Introducere manuală',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const EmployeeSelectionScreen()),
                  ).then((_) => _sync()),
                ),
                const SizedBox(height: 24),
                _buildMenuButton(
                  context,
                  icon: Icons.calendar_month,
                  label: 'Zile lucrătoare',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const WorkDaysScreen()),
                  ).then((_) => _sync()),
                ),
                const SizedBox(height: 24),
                _buildMenuButton(
                  context,
                  icon: Icons.document_scanner,
                  label: 'Scanare formular (OCR)',
                  onTap: null,
                  disabled: true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSyncCard() {
    final status = _status();
    final color = status.color;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(status.icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(status.message,
                          style: const TextStyle(fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(_formatLastSync(),
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey[600])),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_pendingCount > 0)
                TextButton(
                  onPressed: _openPending,
                  child: const Text('Vezi'),
                ),
              if (_needsSignIn)
                TextButton.icon(
                  onPressed: _signInAgain,
                  icon: const Icon(Icons.login),
                  label: const Text('Autentificare'),
                )
              else if (_runningSyncs > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                TextButton.icon(
                  onPressed: () => _sync(refreshLists: true, announce: true),
                  icon: const Icon(Icons.sync),
                  label: const Text('Sincronizează'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMenuButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool disabled = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 100,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 32),
        label: Text(label, style: const TextStyle(fontSize: 22)),
        style: ElevatedButton.styleFrom(
          backgroundColor: disabled ? Colors.grey[300] : Colors.blue,
          foregroundColor: disabled ? Colors.grey[600] : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
