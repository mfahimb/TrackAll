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

class _ScanResult {
  final String msg;
  final bool ok;
  const _ScanResult(this.msg, this.ok);
}

class NewCtlDowntimePage extends StatefulWidget {
  const NewCtlDowntimePage({super.key});
  @override
  State<NewCtlDowntimePage> createState() => _NewCtlDowntimePageState();
}

class _NewCtlDowntimePageState extends State<NewCtlDowntimePage> {
  String _smvVal = '';

  _Opts _buildings = [], _lines = [], _processes = [], _categories = [];
  _Opts _machines = [], _causes = [], _depts = [], _users = [];
  String? _building, _line, _process, _category, _cause, _dept, _user;

  // Machine selection: many, from the dropdown and/or scanning.
  final List<Map<String, String>> _picked = [];

  bool _loading = true, _saving = false;
  String? _userId;
  String _company = '';
  String? _mlId;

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
        NewCtlDowntimeService.buildings(_company),
        NewCtlDowntimeService.categories(_company),
        NewCtlDowntimeService.causes(_company),
        NewCtlDowntimeService.departments(_company),
      ]);
      _buildings = r[0];
      _categories = r[1];
      _causes = r[2];
      _depts = r[3];
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  void _resetFromLine() {
    _process = null;
    _processes = [];
    _machines = [];
    _picked.clear();
    _mlId = null;
    _smvVal = '';
  }

  Future<void> _onBuilding(String v) async {
    setState(() {
      _building = v;
      _line = null;
      _lines = [];
      _resetFromLine();
    });
    final l = await NewCtlDowntimeService.lines(v, _company);
    if (mounted) setState(() => _lines = l);
  }

  Future<void> _onLine(String v) async {
    setState(() {
      _line = v;
      _resetFromLine();
    });
    final p = await NewCtlDowntimeService.processes(v, _company);
    if (mounted) setState(() => _processes = p);
  }

  Future<void> _onProcess(String v) async {
    final p = _processes.firstWhere((e) => e['R'] == v, orElse: () => {});
    setState(() {
      _process = v;
      _mlId = p['ML_ID'];
      _smvVal = p['SMV'] ?? '';
      _machines = [];
      _picked.clear();
    });
    final m = await NewCtlDowntimeService.machines(_mlId ?? '', v, _company);
    if (mounted) setState(() => _machines = m);
  }

  Future<void> _onDept(String v) async {
    setState(() {
      _dept = v;
      _user = null;
      _users = [];
    });
    final u = await NewCtlDowntimeService.users(v, _company);
    if (mounted) setState(() => _users = u);
  }

  Future<void> _pickMachines() async {
    final r = await _pickMulti('Machine', _machines, _picked);
    if (r == null) return;
    setState(() {
      _picked
        ..clear()
        ..addAll(r);
    });
  }

  Future<List<Map<String, String>>?> _pickMulti(
      String title, _Opts items, List<Map<String, String>> current) {
    return showModalBottomSheet<List<Map<String, String>>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        String q = '';
        final sel = current.map((e) => e['R']!).toSet();
        return StatefulBuilder(builder: (ctx, setS) {
          final list = items
              .where((e) => e['D']!.toLowerCase().contains(q.toLowerCase()))
              .toList();
          return Container(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.8),
            padding:
                EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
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
                child: Row(children: [
                  Text('Select $title',
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: _textPri)),
                  const Spacer(),
                  Text('${sel.length} selected',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _blue)),
                ]),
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
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          final e = list[i];
                          final on = sel.contains(e['R']);
                          return GestureDetector(
                            onTap: () => setS(() {
                              on ? sel.remove(e['R']) : sel.add(e['R']!);
                            }),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 13),
                              decoration: BoxDecoration(
                                color: on
                                    ? _blue.withValues(alpha: 0.1)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: on
                                        ? _blue.withValues(alpha: 0.5)
                                        : Colors.transparent),
                              ),
                              child: Row(children: [
                                Expanded(
                                  child: Text(e['D']!,
                                      style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: on
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: on ? _blue : _textPri)),
                                ),
                                Icon(
                                    on
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    color: on ? _blue : _textSec,
                                    size: 22),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    16, 8, 16, MediaQuery.of(ctx).padding.bottom + 16),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(
                        ctx, items.where((e) => sel.contains(e['R'])).toList()),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      backgroundColor: _blue,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      elevation: 2,
                    ),
                    child: Text('DONE  ·  ${sel.length}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: 1)),
                  ),
                ),
              ),
            ]),
          );
        });
      },
    );
  }

  Widget _machineBox() {
    final n = _picked.length;
    final text = _process == null
        ? 'Select process first'
        : n == 0
            ? 'Select or scan'
            : n == 1
                ? _picked.first['D']!
                : '$n machines selected';
    return _box(
      'Machine',
      Row(children: [
        Expanded(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: n == 0 ? FontWeight.w400 : FontWeight.w600,
                  color: n == 0 ? _textSec : _textPri)),
        ),
        const Icon(Icons.keyboard_arrow_down_rounded,
            size: 18, color: _textSec),
      ]),
      locked: _process == null,
      onTap: _pickMachines,
    );
  }

  void _clear() {
    setState(() {
      _smvVal = '';
      _building = _line = _process = _category = null;
      _cause = _dept = _user = null;
      _mlId = null;
      _lines = [];
      _processes = [];
      _machines = [];
      _users = [];
      _picked.clear();
    });
  }

  Future<void> _scanMachine() async {
    if (_process == null) {
      _snack('Select process first', Colors.orange);
      return;
    }
    final result = await showModalBottomSheet<List<Map<String, String>>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _ScanSheet(
        allowed: _machines,
        initial: List.from(_picked),
      ),
    );
    if (result == null) return;
    setState(() {
      _picked
        ..clear()
        ..addAll(result);
    });
  }

  // ── Save ───────────────────────────────────────────────────────────

  Future<void> _save() async {
    final missing = <String>[
      if (_building == null) 'Building',
      if (_line == null) 'Line',
      if (_process == null) 'Process',
      if (_picked.isEmpty) 'Machine',
      if (_cause == null) 'Cause',
      if (_dept == null) 'Responsible dept',
      if (_user == null) 'Responsible user',
    ];
    if (missing.isNotEmpty) {
      _snack('Required: ${missing.first}', Colors.orange);
      return;
    }
    setState(() => _saving = true);
     final r = await NewCtlDowntimeService.save({
      'P_BUILDING': _building!,
      'P_PROCESS': _process!,
      'P_OP_CAT': _category ?? '',
      'P_LINE_NO': _line!,
      'P_SMV': _smvVal,
      'P_CAUSES': _cause!,
      'P_RES_DEPT': _dept!,
      'P_CID': _company,
      'P_USER': _userId ?? '',
      'P_REMARKS': '',
      'P_RES_USR': _user!,
      'P_DW_AMIM_ID': _picked.map((e) => e['R']).join(','),
    });
    if (!mounted) return;
    setState(() => _saving = false);
    final ok = r['success'] == true;
    if (ok) {
      String nm(_Opts l, String? v) =>
          l.firstWhere((e) => e['R'] == v, orElse: () => {'D': v ?? ''})['D']!;
      await TechnicianTaskService.addTasks(_picked
          .map((m) => TechnicianTask(
                id: '${DateTime.now().microsecondsSinceEpoch}_${m['R']}',
                machineId: m['R']!,
                machineName: m['D']!,
                line: nm(_lines, _line),
                process: nm(_processes, _process),
                cause: nm(_causes, _cause),
                dept: nm(_depts, _dept),
                assignedTo: _user!,
                createdBy: _userId ?? '',
                createdAt: DateTime.now(),
              ))
          .toList());
      // Only the machine selection resets; everything else stays.
      setState(() => _picked.clear());
    }
    if (ok) {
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
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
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
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.black)),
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
        const Icon(Icons.keyboard_arrow_down_rounded,
            size: 18, color: _textSec),
      ]),
      locked: !enabled,
      onTap: () async {
        final p = await _pickSheet(label, items, value);
        if (p != null) onChanged(p);
      },
    );
  }

  Widget _lockedBox(String label, String text) => _box(
        label,
        Row(children: [
          Expanded(
              child: Text(text,
                  style: const TextStyle(fontSize: 13, color: _textSec))),
          const Icon(Icons.lock_rounded, size: 14, color: _textSec),
        ]),
        locked: true,
      );

  Widget _two(Widget a, Widget b) => Row(children: [
        Expanded(child: a),
        const SizedBox(width: 8),
        Expanded(child: b),
      ]);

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
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.7),
            padding:
                EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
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
                              child: const Icon(
                                  Icons.hourglass_bottom_rounded,
                                  color: Colors.white,
                                  size: 20),
                            ),
                            const SizedBox(width: 10),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('New CAL/CTL Downtime',
                                    style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700)),
                                Text('Fill the details and save',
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
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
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
                            _two(
                              _lockedBox('Date',
                                  DateFormat('dd/MM/yyyy').format(DateTime.now())),
                              _select('Building', _buildings, _building,
                                  _onBuilding),
                            ),
                            const SizedBox(height: 8),
                            _two(
                              _select('Line no', _lines, _line, _onLine,
                                  hint: _building == null
                                      ? 'Select building'
                                      : 'Select',
                                  enabled: _building != null),
                              _select('Process', _processes, _process,
                                  _onProcess,
                                  hint: _line == null
                                      ? 'Select line'
                                      : 'Select',
                                  enabled: _line != null),
                            ),
                            const SizedBox(height: 8),
                            _two(
                              _lockedBox('SMV',
                                  _smvVal.isEmpty ? '0.00' : _smvVal),
                              _select('Operation category (optional)',
                                  _categories, _category,
                                  (v) => setState(() => _category = v)),
                            ),
                            const SizedBox(height: 8),
                            IntrinsicHeight(
                              child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: _machineBox()),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: _scanMachine,
                                      child: Container(
                                        width: 48,
                                        decoration: BoxDecoration(
                                          color: _blue,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: const Icon(
                                            Icons.qr_code_scanner_rounded,
                                            color: Colors.white,
                                            size: 22),
                                      ),
                                    ),
                                  ]),
                            ),
                             if (_picked.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: _picked
                                      .map((m) => Chip(
                                            label: Text(m['D']!,
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                            deleteIcon: const Icon(
                                                Icons.close_rounded,
                                                size: 14),
                                            onDeleted: () =>
                                                setState(() => _picked.remove(m)),
                                            visualDensity:
                                                VisualDensity.compact,
                                            backgroundColor: _blue
                                                .withValues(alpha: 0.08),
                                            side: BorderSide(
                                                color: _blue.withValues(
                                                    alpha: 0.3)),
                                          ))
                                      .toList(),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            _select('Cause', _causes, _cause,
                                (v) => setState(() => _cause = v),
                                hint: 'Select cause'),
                            const SizedBox(height: 8),
                            _two(
                              _lockedBox('Start time',
                                  DateFormat('hh:mm a').format(DateTime.now())),
                              _lockedBox('End time', '--:--'),
                            ),
                            const SizedBox(height: 8),
                            _two(
                              _select('Responsible dept', _depts, _dept,
                                  _onDept),
                              _select('Responsible user', _users, _user,
                                  (v) => setState(() => _user = v),
                                  hint: _dept == null
                                      ? 'Select dept'
                                      : 'Select',
                                  enabled: _dept != null),
                            ),
                            const SizedBox(height: 8),
                            _lockedBox('Loss qty', '0'),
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
                              disabledBackgroundColor:
                                  _blue.withValues(alpha: 0.6),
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

// ── Scanner sheet: camera on top, scanned list below ────────────────

class _ScanSheet extends StatefulWidget {
  final _Opts allowed;
  final _Opts initial;
  const _ScanSheet({required this.allowed, required this.initial});

  @override
  State<_ScanSheet> createState() => _ScanSheetState();
}

class _ScanSheetState extends State<_ScanSheet> {
  final _ctrl = MobileScannerController(
    facing: CameraFacing.back,
    returnImage: false,
    formats: [BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.code39],
  );
  late List<Map<String, String>> _list;
  bool _busy = false;
  bool _active = true;
  String? _lastCode;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);
  String _msg = 'Point at machine QR code';
  bool? _ok;

  @override
  void initState() {
    super.initState();
    _list = List.from(widget.initial);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _active = !_active);
    _active ? _ctrl.start() : _ctrl.stop();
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
    if (v == _lastCode && now.difference(_lastAt) < const Duration(seconds: 2)) {
      return;
    }
    _busy = true;
    _lastCode = v;
    _lastAt = now;

    Map<String, dynamic>? res;
    try {
      res = await MachineService.fetchMachineInfo(v);
    } catch (_) {}
    if (!mounted) return;

    String msg;
    bool ok = false;
    if (res == null) {
      msg = 'Machine not found: $v';
    } else {
      final oid = '${res['OID']}';
      final name = '${res['AMIM_NAME'] ?? oid}';
      final hit = widget.allowed
          .where((m) => m['R'] == oid || m['R'] == name || m['D'] == name)
          .toList();
      if (hit.isEmpty) {
        msg = '$name is not in this process list';
      } else if (_list.any((m) => m['R'] == hit.first['R'])) {
        msg = '$name already added';
      } else {
        _list.insert(0, hit.first);
        msg = '$name added';
        ok = true;
      }
    }
    setState(() {
      _msg = msg;
      _ok = ok ? true : false;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _ok == null
        ? Colors.black54
        : (_ok! ? _green : const Color(0xFFEF4444));

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(children: [
        const SizedBox(height: 12),
        Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            const Icon(Icons.qr_code_scanner_rounded, color: _blue, size: 20),
            const SizedBox(width: 8),
            const Text('Scan Machine QR',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Spacer(),
            TextButton.icon(
              onPressed: _toggle,
              icon: Icon(_active ? Icons.pause_circle : Icons.play_circle,
                  size: 16),
              label: Text(_active ? 'Pause' : 'Resume',
                  style: const TextStyle(fontSize: 12)),
              style: TextButton.styleFrom(
                foregroundColor: _blue,
                backgroundColor: const Color(0xFFE8F0FE),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 220,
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
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 7),
                    color: statusColor,
                    child: Text(_msg,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Text('Scanned Machines (${_list.length})',
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w800)),
            const Spacer(),
            if (_list.isNotEmpty)
              GestureDetector(
                onTap: () => setState(() => _list.clear()),
                child: Text('Clear All',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.red.shade400)),
              ),
          ]),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: _list.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.qr_code_2_rounded,
                        color: Colors.grey.shade300, size: 48),
                    const SizedBox(height: 8),
                    Text('No machines scanned yet',
                        style: TextStyle(
                            color: Colors.grey.shade400,
                            fontSize: 13,
                            fontWeight: FontWeight.w500)),
                  ]),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) => Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F4FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFD0E0FF)),
                    ),
                    child: Row(children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: _blue,
                            borderRadius: BorderRadius.circular(6)),
                        child: Text('${i + 1}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_list[i]['D']!,
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: Colors.black87)),
                      ),
                      GestureDetector(
                        onTap: () => setState(() => _list.removeAt(i)),
                        child: Icon(Icons.close_rounded,
                            size: 18, color: Colors.red.shade400),
                      ),
                    ]),
                  ),
                ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
              16, 8, 16, MediaQuery.of(context).padding.bottom + 16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => Navigator.pop(context, _list),
              icon: const Icon(Icons.check_rounded,
                  color: Colors.white, size: 18),
              label: Text(
                _list.isEmpty
                    ? 'OK (No Machines Selected)'
                    : 'OK  ·  ${_list.length} Machine${_list.length > 1 ? 's' : ''} Added',
                style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 0.5),
              ),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor:
                    _list.isEmpty ? Colors.grey.shade400 : _blue,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
           ]),
    );
  }
}