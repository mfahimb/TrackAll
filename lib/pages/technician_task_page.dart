import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trackall_app/services/machine/machine_service.dart';
import 'package:trackall_app/services/notification_service.dart';
import 'package:trackall_app/services/downtime/technician_task_service.dart';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _orange = Color(0xFFF59E0B);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);

/// Technician-only screen: no menu bar, just pending work + scanner.
class TechnicianTaskPage extends StatefulWidget {
  const TechnicianTaskPage({super.key});
  @override
  State<TechnicianTaskPage> createState() => _TechnicianTaskPageState();
}

class _TechnicianTaskPageState extends State<TechnicianTaskPage> {
  List<TechnicianTask> _tasks = [];
  bool _loading = true;
  String _userId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _userId = prefs.getString('userId') ?? '';
    List<TechnicianTask> t = [];
    try {
      t = await TechnicianTaskService.pendingFor(_userId);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _tasks = t;
      _loading = false;
    });
  }

  Future<void> _logout() async {
    try {
      await NotificationService().cancelAllNotifications();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    final rememberMe = prefs.getBool('remember_me') ?? false;
    final ru = prefs.getString('remembered_user');
    final rp = prefs.getString('remembered_pass');
    await prefs.clear();
    if (rememberMe && ru != null && rp != null) {
      await prefs.setBool('remember_me', true);
      await prefs.setString('remembered_user', ru);
      await prefs.setString('remembered_pass', rp);
    }
    if (mounted) Navigator.pushReplacementNamed(context, '/login');
  }

  Future<void> _openScanner(TechnicianTask t) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _TechScanSheet(task: t),
    );
    if (msg != null && mounted) {
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: _green,
        behavior: SnackBarBehavior.floating,
      ));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
 
      body: SafeArea(
        child: Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            color: const Color(0xFF1A5FB4),
            child: Row(children: [
              const Icon(Icons.build_rounded, color: Colors.white, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('My Pending Work',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800)),
                      Text('User $_userId  ·  ${_tasks.length} task(s)',
                          style: const TextStyle(
                              color: Color(0xFFCFE3FA), fontSize: 11)),
                    ]),
              ),
              IconButton(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
              IconButton(
                  onPressed: _logout,
                  icon: const Icon(Icons.logout_rounded, color: Colors.white)),
            ]),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: _blue))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: _tasks.isEmpty
                        ? ListView(children: const [
                            SizedBox(height: 120),
                            Icon(Icons.task_alt_rounded,
                                size: 56, color: Color(0xFFCBD5E1)),
                            SizedBox(height: 10),
                            Center(
                                child: Text('No pending work',
                                    style: TextStyle(color: _textSec))),
                          ])
                        : ListView.separated(
                            padding:
                                const EdgeInsets.fromLTRB(14, 14, 14, 90),
                            itemCount: _tasks.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) => _card(_tasks[i]),
                          ),
                  ),
          ),
        ]),
      ),
    );
  }

    Widget _card(TechnicianTask t) {
    final running = t.status == 'running';
    final c = running ? _orange : _blue;
    final fmt = DateFormat('dd/MM hh:mm a');
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 5, color: c), // status strip
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Flexible(
                        child: Text(t.machineName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: _textPri)),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20)),
                        child: Text(running ? 'IN PROGRESS' : 'PENDING',
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: c)),
                      ),
                    ]),
                    const SizedBox(height: 4),
                    Text('Line ${t.line}  ·  ${t.process}',
                        style: const TextStyle(
                            fontSize: 12, color: _textSec)),
                    Text(t.cause,
                        style: const TextStyle(
                            fontSize: 12, color: _textSec)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(running ? Icons.play_circle_outline : Icons.schedule,
                          size: 13, color: c),
                      const SizedBox(width: 4),
                      Text(
                          running
                              ? 'Started ${fmt.format(t.startAt!)}'
                              : 'Assigned ${fmt.format(t.createdAt)}',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c)),
                    ]),
                  ]),
            ),
          ),
          // Compact scan action
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(
              child: GestureDetector(
                onTap: () => _openScanner(t),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: running ? _green : _blue,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.qr_code_scanner_rounded,
                            color: Colors.white, size: 22),
                      ),
                      const SizedBox(height: 3),
                      Text(running ? 'FINISH' : 'START',
                          style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: running ? _green : _blue)),
                    ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _TechScanSheet extends StatefulWidget {
  final TechnicianTask task;
  const _TechScanSheet({required this.task});
  @override
  State<_TechScanSheet> createState() => _TechScanSheetState();
}

class _TechScanSheetState extends State<_TechScanSheet> {
  final _ctrl = MobileScannerController(
    facing: CameraFacing.back,
    returnImage: false,
    formats: [BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.code39],
  );
  bool _busy = false;
  String? _lastCode;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _msg = 'Scan the machine QR for this task';
  bool? _ok;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _detect(BarcodeCapture cap) async {
    if (_busy) return;
    String? v;
    for (final b in cap.barcodes) {
      final r = b.rawValue;
      if (r != null && r.isNotEmpty) {
        v = r.trim();
        break;
      }
    }
    if (v == null) return;
    final now = DateTime.now();
    // Longer gap so a lingering camera can't fire start+finish by accident.
    if (v == _lastCode && now.difference(_lastAt) < const Duration(seconds: 4)) {
      return;
    }
    _busy = true;
    _lastCode = v;
    _lastAt = now;

    final isDemo = widget.task.id.startsWith('demo_');
    Map<String, dynamic>? info;
    try {
      info = await MachineService.fetchMachineInfo(v);
    } catch (_) {}

    String msg;
    bool ok = false;
    if (info == null && !isDemo) {
      msg = 'Machine not found: $v';
    } else {
      final oid = '${info?['OID'] ?? v}';
      final name = '${info?['AMIM_NAME'] ?? oid}';
      final r = await TechnicianTaskService.scanTask(
        taskId: widget.task.id,
        oid: oid,
        name: name,
        skipMatch: isDemo, // demo machine names are fake
      );
      ok = r['ok'] == true;
      msg = '${r['msg']}';
    }
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, msg); // close; page shows the message
      return;
    }
    setState(() {
      _msg = msg;
      _ok = false;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = _ok == null
        ? Colors.black54
        : (_ok! ? _green : const Color(0xFFEF4444));
    return Container(
      height: MediaQuery.of(context).size.height * 0.6,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(children: [
        const SizedBox(height: 12),
        const Text('Scan Machine QR',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(children: [
                MobileScanner(controller: _ctrl, onDetect: _detect),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    color: color,
                    child: Text(_msg,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
              16, 12, 16, MediaQuery.of(context).padding.bottom + 16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: _blue,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('CLOSE',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 1)),
            ),
          ),
        ),
      ]),
    );
  }
}