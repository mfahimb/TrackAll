import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widgets/top_menu_bar.dart';
import 'package:trackall_app/services/machine/machine_service.dart';
import 'package:trackall_app/services/downtime/new_ctl_downtime_service.dart';
import 'package:trackall_app/services/downtime/technician_task_service.dart';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _border = Color(0xFFCBD5E1);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);

typedef _Opts = List<Map<String, String>>;

class NewCtlDowntimePage extends StatefulWidget {
  const NewCtlDowntimePage({super.key});
  @override
  State<NewCtlDowntimePage> createState() => _NewCtlDowntimePageState();
}

class _NewCtlDowntimePageState extends State<NewCtlDowntimePage> {
  _Opts _causes = [], _users = [];
  String? _cause, _user;

  // Filled from the machine scan (GET_DATA).
  Map<String, String>? _m;

  bool _loading = true, _saving = false, _fetching = false;
  String? _userId;
  String _company = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _userId = prefs.getString('userId');
    _company = prefs.getString('selected_company_id') ?? '';
    try {
      final r = await Future.wait([
        NewCtlDowntimeService.causes(_company),
        NewCtlDowntimeService.resUsers(_company),
      ]);
      _causes = r[0];
      _users = r[1];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _clear() => setState(() {
        _m = null;
        _cause = _user = null;
      });

  // ── Scan ───────────────────────────────────────────────────────────

  Future<void> _scanMachine() async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const _ScanSheet(),
    );
    if (code == null || !mounted) return;
    setState(() => _fetching = true);

    String? oid;
    try {
      final info = await MachineService.fetchMachineInfo(code);
      oid = info?['OID']?.toString();
    } catch (_) {}
    if (oid == null && code.startsWith('AMIM')) oid = code;

    Map<String, String>? data;
    if (oid != null) {
      data = await NewCtlDowntimeService.machineData(oid, _company);
    }
    if (!mounted) return;
    setState(() {
      _fetching = false;
      if (data != null) _m = data;
    });
    if (data == null) {
      _snack(oid == null ? 'Machine not found: $code' : 'No data for this machine',
          Colors.orange);
    }
  }

  // ── Save ───────────────────────────────────────────────────────────

  Future<void> _save() async {
    final missing = <String>[
      if (_m == null) 'Scan machine',
      if (_cause == null) 'Cause',
      if (_user == null) 'Responsible user',
    ];
    if (missing.isNotEmpty) {
      _snack('Required: ${missing.first}', Colors.orange);
      return;
    }
    final dept = _users.firstWhere((u) => u['R'] == _user,
        orElse: () => {'DEPT': ''})['DEPT']!;
    setState(() => _saving = true);
    final r = await NewCtlDowntimeService.save({
      'P_BUILDING': _m!['BUILDING_ID']!,
      'P_PROCESS': _m!['PROCESS_ID']!,
      'P_OP_CAT': '',
      'P_LINE_NO': _m!['LINE_ID']!,
      'P_SMV': _m!['SMV']!,
      'P_CAUSES': _cause!,
      'P_RES_DEPT': dept,
      'P_CID': _company,
      'P_USER': _userId ?? '',
      'P_REMARKS': '',
      'P_RES_USR': _user!,
      'P_DW_AMIM_ID': _m!['MACHINE_ID']!,
      'd_type': 'ENTRY',
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (r['success'] == true) {
      // Machine data resets; cause and user stay for the next entry.
      setState(() => _m = null);
      _snack(r['message']?.toString() ?? 'Saved', _green);
    } else {
      _showError(r['error']?.toString() ?? '');
    }
  }

  void _showError(String detail) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(children: [
          Icon(Icons.error_outline_rounded, color: Colors.red.shade400),
          const SizedBox(width: 8),
          const Text('Save failed',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ]),
        content: SingleChildScrollView(
          child: SelectableText(
            detail.isEmpty ? 'Unknown error' : detail,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w600, color: _textPri),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  void _snack(String m, Color c) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: c,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ── Widgets ────────────────────────────────────────────────────────

  Widget _box(String label, Widget child,
      {VoidCallback? onTap, bool locked = false}) {
    return GestureDetector(
      onTap: locked ? null : onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        decoration: BoxDecoration(
          color: locked ? const Color(0xFFF1F5F9) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: locked ? const Color(0xFFE2E8F0) : _border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w800, color: Colors.black)),
          const SizedBox(height: 2),
          child,
        ]),
      ),
    );
  }

  Widget _select(String label, _Opts items, String? value,
      ValueChanged<String> onChanged,
      {String hint = 'Select', bool enabled = true}) {
    final sel = items.where((e) => e['R'] == value).toList();
    final text = sel.isEmpty ? hint : sel.first['D']!;
    return _box(
      label,
      Row(children: [
        Expanded(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: sel.isEmpty ? FontWeight.w400 : FontWeight.w600,
                  color: sel.isEmpty ? _textSec : _textPri)),
        ),
        const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: _textSec),
      ]),
      locked: !enabled,
      onTap: () async {
        final p = await _pickSheet(label, items, value);
        if (p != null) onChanged(p);
      },
    );
  }

  /// Read-only field. Lock icon only where [lock] is true (End time, Loss qty).
  Widget _readOnly(String label, String text, {bool lock = false}) => _box(
        label,
        Row(children: [
          Expanded(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: text == '-' ? _textSec : _textPri))),
          if (lock) const Icon(Icons.lock_rounded, size: 14, color: _textSec),
        ]),
        locked: true,
      );

  Widget _two(Widget a, Widget b) => Row(children: [
        Expanded(child: a),
        const SizedBox(width: 8),
        Expanded(child: b),
      ]);

  Widget _machineRow() {
    final name = _m?['MACHINE_NAME'];
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: _box(
            'Machine (scan required)',
            Row(children: [
              Expanded(
                child: Text(
                    _fetching
                        ? 'Loading...'
                        : (name == null ? 'Scan machine QR' : name),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight:
                            name == null ? FontWeight.w400 : FontWeight.w700,
                        color: name == null ? _textSec : _textPri)),
              ),
              if (_fetching)
                const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            onTap: _fetching ? null : _scanMachine,
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _fetching ? null : _scanMachine,
          child: Container(
            width: 48,
            decoration: BoxDecoration(
              color: _blue,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.qr_code_scanner_rounded,
                color: Colors.white, size: 22),
          ),
        ),
      ]),
    );
  }

  Future<String?> _pickSheet(String title, _Opts items, String? current) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        String q = '';
        return StatefulBuilder(builder: (ctx, setS) {
          final list = items
              .where((e) => e['D']!.toLowerCase().contains(q.toLowerCase()))
              .toList();
          return Container(
            constraints:
                BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 10),
              Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: _border, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Select $title',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _textPri)),
                ),
              ),
              if (items.length > 6)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    onChanged: (v) => setS(() => q = v),
                    decoration: InputDecoration(
                      hintText: 'Search...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      filled: true,
                      fillColor: const Color(0xFFF1F5F9),
                      contentPadding: EdgeInsets.zero,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none),
                    ),
                  ),
                ),
              Flexible(
                child: list.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(28),
                        child: Text('No options',
                            style: TextStyle(color: _textSec)))
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final e = list[i];
                          final sel = e['R'] == current;
                          return GestureDetector(
                            onTap: () => Navigator.pop(ctx, e['R']),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 13),
                              decoration: BoxDecoration(
                                color: sel
                                    ? _blue.withValues(alpha: 0.1)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: sel
                                        ? _blue.withValues(alpha: 0.5)
                                        : Colors.transparent),
                              ),
                              child: Row(children: [
                                Expanded(
                                  child: Text(e['D']!,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: sel
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: sel ? _blue : _textPri)),
                                ),
                                if (sel)
                                  const Icon(Icons.check_circle_rounded,
                                      color: _blue, size: 20),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
            ]),
          );
        });
      },
    );
  }

  // ── Build ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final scanned = _m != null;
    String v(String k) {
      final s = _m?[k] ?? '';
      return s.isEmpty ? '-' : s;
    }

    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const TopMenuBar(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _blue))
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth:
                            MediaQuery.of(context).size.width >= 700 ? 720 : 480),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A5FB4),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10)),
                              child: const Icon(Icons.hourglass_bottom_rounded,
                                  color: Colors.white, size: 20),
                            ),
                            const SizedBox(width: 10),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Machine Downtime',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700)),
                                Text('Scan the machine first',
                                    style: TextStyle(
                                        color: Color(0xFFCFE3FA),
                                        fontSize: 11)),
                              ],
                            ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _saving ? null : _clear,
                            icon: const Icon(Icons.refresh_rounded, size: 13),
                            label: const Text('Clear',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700)),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.red.shade400,
                              backgroundColor: Colors.red.shade50,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 2),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(children: [
                            _machineRow(),
                            const SizedBox(height: 8),
                            _two(
                              _readOnly('Date',
                                  DateFormat('dd/MM/yyyy').format(DateTime.now())),
                              _readOnly('Start time',
                                  DateFormat('hh:mm a').format(DateTime.now())),
                            ),
                            const SizedBox(height: 8),
                            _two(
                              _readOnly('Building', v('BUILDING_NAME')),
                              _readOnly('Line no', v('LINE_NAME')),
                            ),
                            const SizedBox(height: 8),
                            _two(
                              _readOnly('Process', v('PROCESS_NAME')),
                              _readOnly('SMV', v('SMV')),
                            ),
                            const SizedBox(height: 8),
                            _select('Cause', _causes, _cause,
                                (x) => setState(() => _cause = x),
                                hint: scanned ? 'Select cause' : 'Scan machine first',
                                enabled: scanned),
                            const SizedBox(height: 8),
                            _select('Responsible user', _users, _user,
                                (x) => setState(() => _user = x),
                                hint: scanned ? 'Select user' : 'Scan machine first',
                                enabled: scanned),
                            const SizedBox(height: 8),
                            _two(
                              _readOnly('End time', '--:--', lock: true),
                              _readOnly('Loss qty', '0', lock: true),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _saving ? null : _save,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              backgroundColor: _blue,
                              disabledBackgroundColor: _blue.withValues(alpha: 0.6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              elevation: 2,
                            ),
                            child: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white))
                                : const Text('SAVE',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        letterSpacing: 1)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}

// ── Single-scan sheet: returns the scanned code ─────────────────────

class _ScanSheet extends StatefulWidget {
  const _ScanSheet();
  @override
  State<_ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<_ScanSheet> {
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