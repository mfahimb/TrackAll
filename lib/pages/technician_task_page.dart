import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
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
  bool _busy = false;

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

  void _snack(String m, Color c) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: c,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<bool?> _confirm(TechnicianTask t, bool starting) {
    final c = starting ? _blue : _green;
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(children: [
          Icon(starting ? Icons.play_circle_rounded : Icons.check_circle_rounded,
              color: c),
          const SizedBox(width: 8),
          Text(starting ? 'Start work?' : 'Finish work?',
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ]),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.machineName,
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _textPri)),
              const SizedBox(height: 4),
              Text('Line ${t.line}  ·  ${t.process}',
                  style: const TextStyle(fontSize: 12.5, color: _textSec)),
              Text(t.cause,
                  style: const TextStyle(fontSize: 12.5, color: _textSec)),
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: c,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Yes',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Future<void> _openScanner(TechnicianTask t) async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const _TechScanSheet(),
    );
    if (code == null || !mounted) return;

    final isDemo = t.id.startsWith('demo_');
    setState(() => _busy = true);
    Map<String, dynamic>? info;
    try {
      info = await MachineService.fetchMachineInfo(code);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _busy = false);

    if (info == null && !isDemo) {
      _snack('Machine not found: $code', const Color(0xFFEF4444));
      return;
    }
    final oid = '${info?['OID'] ?? code}';
    final name = '${info?['AMIM_NAME'] ?? oid}';
    final match = t.machineId == oid ||
        t.machineId == name ||
        t.machineName == name;
    if (!isDemo && !match) {
      _snack('Wrong machine. This task is for ${t.machineName}',
          const Color(0xFFEF4444));
      return;
    }

    String remarks = 'Working Done';
    if (t.status == 'pending') {
      final yes = await _confirm(t, true);
      if (yes != true || !mounted) return;
    } else {
      final c = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (_) => _CommentSheet(task: t),
      );
      if (c == null || !mounted) return; // cancelled
      if (c.trim().isNotEmpty) remarks = c.trim();
    }

    setState(() => _busy = true);
    final r = await TechnicianTaskService.scanTask(
      taskId: t.id,
      oid: oid,
      name: name,
      skipMatch: isDemo,
      remarks: remarks,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _snack('${r['msg']}', r['ok'] == true ? _green : const Color(0xFFEF4444));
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
          if (_busy) const LinearProgressIndicator(minHeight: 3),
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

Widget _info(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 14, color: _textSec),
        const SizedBox(width: 6),
        Text('$label: ',
            style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _textSec)),
        Expanded(
          child: Text(value.isEmpty || value == 'null' ? '-' : value,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: color ?? _textPri)),
        ),
      ]),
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
                    _info(Icons.apartment_rounded, 'Building', t.building),
                    _info(Icons.linear_scale_rounded, 'Line', t.line),
                    _info(Icons.settings_rounded, 'Process', t.process),
                    _info(Icons.report_problem_rounded, 'Cause', t.cause,
                        color: const Color(0xFFDC2626)),
                    const SizedBox(height: 6),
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
  const _TechScanSheet();
  @override
  State<_TechScanSheet> createState() => _TechScanSheetState();
}

class _TechScanSheetState extends State<_TechScanSheet> {
  final _ctrl = MobileScannerController(
    facing: CameraFacing.back,
    returnImage: false,
    formats: [BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.code39],
  );
  bool _done = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final r = b.rawValue;
      if (r != null && r.trim().isNotEmpty) {
        _done = true;
        Navigator.pop(context, r.trim());
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
                Center(
                  child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                      border: Border.all(color: _blue, width: 2.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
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
class _CommentSheet extends StatefulWidget {
  final TechnicianTask task;
  const _CommentSheet({required this.task});
  @override
  State<_CommentSheet> createState() => _CommentSheetState();
}

class _CommentSheetState extends State<_CommentSheet> {
  final _ctrl = TextEditingController();
  final _speech = stt.SpeechToText();
  bool _ready = false;
  bool _listening = false; // mic icon state
  bool _want = false; // user turned the mic on and hasn't stopped it
  bool _starting = false;
  String? _locale;
  String _base = ''; // everything committed so far (typed + finished phrases)
  String _lastSpoken = ''; // latest phrase text from the engine

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  @override
  void dispose() {
    _want = false;
    _speech.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _initSpeech() async {
    try {
      _ready = await _speech.initialize(
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') _onStopped();
        },
        onError: (e) {
          if (!mounted) return;
          final m = e.errorMsg.toLowerCase();
          if (e.permanent) {
            _want = false;
            setState(() => _listening = false);
          }
          if (m.contains('language')) {
            _msg('Bangla voice not available. Install it: Settings > '
                'Google > Voice > Offline speech recognition > Bangla.');
          } else if (m.contains('permission')) {
            _msg('Microphone permission denied');
          } else if (m.contains('network')) {
            _msg('Internet needed for Bangla voice');
          }
        },
      );
      if (_ready) {
        final all = await _speech.locales();
        final bn = all
            .where((l) => l.localeId.toLowerCase().startsWith('bn'))
            .toList();
        _locale = bn.isNotEmpty
            ? bn
                .firstWhere((l) => l.localeId.replaceAll('-', '_') == 'bn_BD',
                    orElse: () => bn.first)
                .localeId
            : 'bn_BD'; // not listed: still try online recognition
      }
    } catch (_) {
      _ready = false;
    }
    if (mounted) setState(() {});
  }

  void _msg(String m) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Engine stopped (pause/timeout). Keep what we have and listen again.
  void _onStopped() {
    if (!mounted) return;
    _base = _ctrl.text.trim();
    _lastSpoken = '';
    if (_want) {
      Future.delayed(const Duration(milliseconds: 400), () {
        if (mounted && _want) _listen();
      });
    } else {
      setState(() => _listening = false);
    }
  }

  int _prefix(String a, String b) {
    var i = 0;
    while (i < a.length && i < b.length && a[i] == b[i]) {
      i++;
    }
    return i;
  }

  Future<void> _listen() async {
    if (_starting || _speech.isListening) return;
    _starting = true;
    try {
      await _speech.listen(
        localeId: _locale,
        listenFor: const Duration(minutes: 5),
        pauseFor: const Duration(seconds: 10),
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: stt.ListenMode.dictation,
        ),
        onResult: (r) {
          final spoken = r.recognizedWords;
          if (spoken.isEmpty) return;
          // Engine restarted its text without saying so: new phrase.
          final need = _lastSpoken.length < 3 ? _lastSpoken.length : 3;
          if (_lastSpoken.isNotEmpty && _prefix(_lastSpoken, spoken) < need) {
            _base = _ctrl.text.trim();
          }
          _ctrl.text = _base.isEmpty ? spoken : '$_base $spoken';
          _ctrl.selection =
              TextSelection.collapsed(offset: _ctrl.text.length);
          _lastSpoken = spoken;
          if (r.finalResult) {
            _base = _ctrl.text.trim();
            _lastSpoken = '';
          }
          if (mounted) setState(() {});
        },
      );
    } finally {
      _starting = false;
    }
  }

  Future<void> _toggleMic() async {
    if (!_ready) {
      _msg('Voice input not available on this device');
      return;
    }
    if (_listening || _want) {
      _want = false;
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    _want = true;
    _base = _ctrl.text.trim();
    _lastSpoken = '';
    setState(() => _listening = true);
    await _listen();
  }

  Future<void> _save() async {
    _want = false;
    if (_speech.isListening) await _speech.stop();
    if (mounted) Navigator.pop(context, _ctrl.text);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 14, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const Icon(Icons.check_circle_rounded, color: _green),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Finish work · ${widget.task.machineName}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _textPri)),
            ),
          ]),
          const SizedBox(height: 12),
          Stack(children: [
            TextField(
              controller: _ctrl,
              minLines: 4,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 15, color: _textPri),
              decoration: InputDecoration(
                hintText: _listening
                    ? 'Listening... (Bangla)'
                    : 'Type a comment or tap the mic',
                hintStyle: const TextStyle(fontSize: 13, color: _textSec),
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.fromLTRB(12, 12, 56, 12),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: _blue, width: 1.5)),
              ),
            ),
            Positioned(
              right: 8,
              top: 8,
              child: GestureDetector(
                onTap: _toggleMic,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _listening ? const Color(0xFFEF4444) : _blue,
                    shape: BoxShape.circle,
                    boxShadow: _listening
                        ? [
                            BoxShadow(
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: 0.4),
                                blurRadius: 10,
                                spreadRadius: 3)
                          ]
                        : null,
                  ),
                  child: Icon(
                      _listening ? Icons.stop_rounded : Icons.mic_rounded,
                      color: Colors.white,
                      size: 22),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Cancel',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                onPressed: _save,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  backgroundColor: _green,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('SAVE',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 1)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}