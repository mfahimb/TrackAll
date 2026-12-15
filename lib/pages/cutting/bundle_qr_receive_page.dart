import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/top_menu_bar.dart';
import 'package:trackall_app/services/cutting/bundle_receive_service.dart';
import 'dart:async';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _border = Color(0xFFCBD5E1);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);
const _yellow = Color(0xFFFEF9C3);

typedef _Opts = List<Map<String, String>>;

// issue type ids from GET_ISSUE_TYPE
const _kReject = '53';
const _kAlter = '51';
const _kSpot = '52';

// ─────────────────────────────────────────────
// SHARED HELPERS
// ─────────────────────────────────────────────
String _fmtDateTime(DateTime d) {
  const m = [
    'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
    'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'
  ];
  final h12 = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final ap = d.hour >= 12 ? 'PM' : 'AM';
  return '${d.day.toString().padLeft(2, '0')}-${m[d.month - 1]}-${d.year} '
      '${h12.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')} $ap';
}

String? _textOf(_Opts items, String? value) {
  for (final e in items) {
    if (e['R'] == value) return e['D'];
  }
  return null;
}

Future<String?> _pickOption(
    BuildContext context, String title, _Opts items, String? current,
    {bool search = false}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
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
            if (search || items.length > 6)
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
                      child: Text('No results found.',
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
                                  ? _blue.withValues(alpha: 0.08)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: sel
                                      ? _blue.withValues(alpha: 0.4)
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
                                        color: _textPri)),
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

class _FieldBox extends StatelessWidget {
  final String label, hint;
  final String? text;
  final bool required;
  final IconData? icon;
  final VoidCallback? onTap;
  const _FieldBox({
    this.label = '',
    this.hint = '--Select--',
    this.text,
    this.required = false,
    this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final selected = text != null;
    final hasLabel = label.isNotEmpty;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: hasLabel ? null : 44,
        padding: EdgeInsets.fromLTRB(10, hasLabel ? 9 : 0, 8, hasLabel ? 9 : 0),
        decoration: BoxDecoration(
          color: disabled ? const Color(0xFFE2E8F0) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? _blue.withValues(alpha: 0.5) : _border),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2)),
          ],
        ),
        child: Row(children: [
          if (icon != null) ...[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: _blue.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: _blue),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasLabel) ...[
                    Text(required ? '${label.toUpperCase()} *' : label.toUpperCase(),
                        style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                            color: _textSec)),
                    const SizedBox(height: 2),
                  ],
                  Text(text ?? hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? _textPri : _textSec)),
                ]),
          ),
          const Icon(Icons.keyboard_arrow_down_rounded,
              color: _textSec, size: 20),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// MODELS
// ─────────────────────────────────────────────
class _IssueLine {
  String? nameId, nameText;
  String qty = '';
}

class _BundleRow {
  final BundleInfo info;
  final DateTime scannedAt = DateTime.now();
  late final reject =
      TextEditingController(text: _q(['PD_REJECT_QTY', 'REJECT_QTY']));
  late final alter =
      TextEditingController(text: _q(['PD_ALTER_QTY', 'ALTER_QTY']));
  late final spot =
      TextEditingController(text: _q(['PD_SPOT_QTY', 'SPOT_QTY']));
  late final replace =
      TextEditingController(text: _q(['PD_REPLACE_QTY', 'REPLACE_QTY']));

  /// first matching key from the GET_QR_DATA row, else '0'
  String _q(List<String> keys) {
    for (final k in keys) {
      final v = info.raw[k];
      if (v != null) {
        return (int.tryParse(v.toString().split('.').first) ?? 0).toString();
      }
    }
    return '0';
  }
  /// issues per type id (53 reject / 51 alter / 52 spot)
  final Map<String, List<_IssueLine>> issues = {};

  int issueTotal(String typeId) => (issues[typeId] ?? [])
      .fold(0, (s, l) => s + (int.tryParse(l.qty.trim()) ?? 0));
        bool hasIssue(String typeId) => (issues[typeId] ?? []).isNotEmpty;

  /// reject qty that came back from the server; the user can't go below it
  int minReject = 0;

  _BundleRow(this.info) {
    minReject = n(reject);
  }

  static int n(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  /// reject + alter + spot
  int get used => n(reject) + n(alter) + n(spot);

  /// prod qty after reject / alter / spot are taken out and replace is added back
  int get remaining => info.prodQty - used + n(replace);

   /// only alter + spot can be replaced (reject can't)
  int get maxReplace => n(alter) + n(spot);

  void dispose() {
    reject.dispose();
    alter.dispose();
    spot.dispose();
    replace.dispose();
  }
}

// ─────────────────────────────────────────────
// PAGE
// ─────────────────────────────────────────────
class BundleQrReceivePage extends StatefulWidget {
  const BundleQrReceivePage({super.key});
  @override
  State<BundleQrReceivePage> createState() => _BundleQrReceivePageState();
}

class _BundleQrReceivePageState extends State<BundleQrReceivePage>
    with SingleTickerProviderStateMixin {
  _Opts _lines = [];
  _Opts _depts = [];
  String? _dept, _line;
  bool _loading = true, _saving = false;
  String? _error;
  String _company = '';
  String _group = '';
    final Map<String, _Opts> _issueCache = {};
  String? _user;
  final List<_BundleRow> _bundles = [];

  MobileScannerController _ctrl = _newCtrl();

  static MobileScannerController _newCtrl() => MobileScannerController(
        facing: CameraFacing.back,
        detectionSpeed: DetectionSpeed.normal,
        returnImage: false,
        formats: [
          BarcodeFormat.qrCode,
          BarcodeFormat.code128,
          BarcodeFormat.code39,
          BarcodeFormat.ean13,
          BarcodeFormat.ean8,
          BarcodeFormat.upcA,
          BarcodeFormat.upcE,
        ],
      );

  MobileScannerController _freshController() {
    _ctrl.dispose();
    _ctrl = _newCtrl();
    return _ctrl;
  }

  bool _busy = false;
  bool _issueOpen = false; // blocks double / stacked issue popups
  bool _camVisible = false;
  final Set<String> _sessionCodes = {};
  late AnimationController _pulse;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.87, end: 1.0)
        .animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut));
    _init();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _pulse.dispose();
    for (final b in _bundles) {
      b.dispose();
    }
    super.dispose();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _company = prefs.getString('selected_company_id') ?? '';
    _group = prefs.getString('selected_login_group') ?? '';
    _user = prefs.getString('userId');
    try {
      final r = await Future.wait([
        BundleReceiveService.fetchLines(_company),
        BundleReceiveService.fetchDepartments(_company),
      ]);
      _lines = r[0];
      _depts = r[1];
      _error = null;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    }
        // warm the issue-name cache (fire and forget)
    for (final t in [_kReject, _kAlter, _kSpot]) {
      BundleReceiveService.fetchIssueNames(t, _group)
          .then((v) => _issueCache[t] = v)
          .catchError((_) {});
    }
    if (mounted) setState(() => _loading = false);
  }

  void _snack(String m, Color c) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: c,
      behavior: SnackBarBehavior.floating,
    ));
  }

  // ── Camera / scan (same flow as Line Wise Machine scan) ────────────

  void _startScan() {
    if (_dept == null || _line == null) {
      _snack('Select department and line first', Colors.orange);
      return;
    }
    if (_user == null || _user!.isEmpty) {
      _snack('User not identified', Colors.red);
      return;
    }
    _busy = false;
    _sessionCodes.clear();
    _freshController();
    setState(() => _camVisible = true);
  }

  Future<void> _stopCamera() async {
    if (mounted) setState(() => _camVisible = false);
    await _ctrl.stop();
    _ctrl.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_busy || !_camVisible) return;
    String? code;
    for (final b in capture.barcodes) {
      final v = b.rawValue;
      if (v != null && v.isNotEmpty) {
        code = v;
        break;
      }
    }
    if (code == null || _sessionCodes.contains(code)) return;
    _sessionCodes.add(code);
    _busy = true;
    _handleBundle(code);
  }

  Future<void> _handleBundle(String raw) async {
    await _stopCamera();
    final qr = raw.trim();

    if (_bundles.any((b) => b.info.qr == qr)) {
      _snack('Already scanned!', Colors.orange);
      _busy = false;
      _startScan();
      return;
    }

    BundleInfo? info;
    try {
      info = await BundleReceiveService.scanBundle(
          qr: qr,
          dept: _dept!,
          line: _line!,
          company: _company,
          user: _user ?? '');
    } catch (e) {
      // show the server message (e.g. no remaining qty) and stop
      _snack(e.toString().replaceFirst('Exception: ', ''), Colors.red);
      _busy = false;
      return;
    }
    if (!mounted) {
      _busy = false;
      return;
    }
    if (info == null) {
      _snack('Bundle not found: $qr', Colors.red);
      _busy = false;
      return;
    }
    setState(() {
      _bundles.insert(0, _BundleRow(info!));
    });
    _snack('✓ ${info.bundleNo} added', _green);
    _busy = false;
  }

  Future<void> _save() async {
    if (_dept == null || _line == null) {
      _snack('Select department and line', Colors.orange);
      return;
    }
    if (_bundles.isEmpty) {
      _snack('Scan at least one bundle', Colors.orange);
      return;
    }
    if (_user == null || _user!.isEmpty) {
      _snack('User not identified', Colors.red);
      return;
    }
    final issueErr = _issueError();
    if (issueErr != null) {
      _snack(issueErr, Colors.orange);
      return;
    }
    setState(() => _saving = true);
    Map<String, dynamic> r;
    try {
      r = await BundleReceiveService.saveReceive(
        dept: _dept!,
        line: _line!,
        submit: true,
        company: _company,
        appUserId: _user!,
        bundles: _bundles
            .map((b) => {
                  'bundle_qr': b.info.qr,
                  'bundle_no': b.info.bundleNo,
                  'ph_id': b.info.phId,
                  'raw': b.info.raw,
                  'size': b.info.size,
                  'prod_qty': b.info.prodQty,
                  'bundle_qty': b.info.bundleQty,
                  'issues': [
                    for (final t in [_kReject, _kAlter, _kSpot])
                      for (final l in (b.issues[t] ?? []))
                        {
                          'qc_type': t,
                          'issue_type': l.nameId,
                          'reject_qty': int.tryParse(l.qty.trim()) ?? 0,
                        }
                  ],
                  'scan_time': _fmtDateTime(b.scannedAt),
                  'reject_qty': _BundleRow.n(b.reject),
                  'alter_qty': _BundleRow.n(b.alter),
                  'spot_qty': _BundleRow.n(b.spot),
                  'replace_qty': _BundleRow.n(b.replace),
                })
            .toList(),
      );
    } catch (e) {
      r = {'success': false, 'message': e.toString()};
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final ok = r['success'] == true;
    _snack(r['message']?.toString() ?? (ok ? 'Saved' : 'Failed'),
        ok ? _green : Colors.red);
    // if a later bundle failed, drop the ones already saved so a retry
    // doesn't insert their QC rows twice
    final done =
        ((r['saved'] as List?) ?? []).map((e) => e.toString()).toSet();
    if (!ok && done.isNotEmpty) {
      setState(() => _bundles.removeWhere((b) {
            if (done.contains(b.info.qr)) {
              b.dispose();
              return true;
            }
            return false;
          }));
    }
    if (ok) {
      setState(() {
        for (final b in _bundles) {
          b.dispose();
        }
        _bundles.clear();
      });
    }
  }

  void _clear() {
    _busy = false;
    _sessionCodes.clear();
    _ctrl.stop();
    setState(() {
      _camVisible = false;
      _dept = null;
      _line = null;
      for (final b in _bundles) {
        b.dispose();
      }
      _bundles.clear();
    });
  }

  Future<void> _openIssue(_BundleRow b, String typeId, String title,
      TextEditingController c) async {
    if (_issueOpen) return;
    final qty = _BundleRow.n(c);
    if (qty <= 0) return;
    _issueOpen = true;
    // drop focus first so Flutter doesn't restore it to a field afterwards
    FocusManager.instance.primaryFocus?.unfocus();
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _IssueEntryDialog(
        bundle: b,
        typeId: typeId,
        typeTitle: title,
        qty: qty,
        user: _user ?? '',
        group: _group,
        cache: _issueCache,
      ),
    );
    _issueOpen = false;
    if (mounted) setState(() {});
  }

  /// called when a Reject / Alter / Spot field loses focus
  void _maybeIssue(_BundleRow b, String typeId, String title,
      TextEditingController c) {
    if (_issueOpen) return;
    final q = _BundleRow.n(c);
    if (typeId == _kReject && q < b.minReject) return;
    if (q == 0) {
      if (b.issues.remove(typeId) != null) setState(() {});
      return;
    }
    if (!b.hasIssue(typeId)) _openIssue(b, typeId, title, c);
  }

  String? _issueError() {
    for (final b in _bundles) {
      final m = <String, List<dynamic>>{
        'Reject': [_kReject, b.reject],
        'Alter': [_kAlter, b.alter],
        'Spot': [_kSpot, b.spot],
      };
      for (final e in m.entries) {
        final q = _BundleRow.n(e.value[1] as TextEditingController);
        if (q > 0 && !b.hasIssue(e.value[0] as String)) {
          return '${e.key} issue entry incomplete (bundle ${b.info.bundleNo})';
        }
      }
    }
    return null;
  }

  Widget _issueButtons(_BundleRow b) {
    final items = <List<dynamic>>[
      ['Reject', _kReject, b.reject],
      ['Alter', _kAlter, b.alter],
      ['Spot', _kSpot, b.spot],
    ].where((i) => _BundleRow.n(i[2] as TextEditingController) > 0).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: items.map((i) {
          final c = i[2] as TextEditingController;
          final t = i[1] as String;
          final done = b.hasIssue(t);
          return OutlinedButton.icon(
            onPressed: () => _openIssue(b, t, i[0] as String, c),
            icon: Icon(
                done ? Icons.check_circle_rounded : Icons.error_outline_rounded,
                size: 16,
                color: done ? _green : Colors.orange),
            label: Text('${i[0]} issues'),
            style: OutlinedButton.styleFrom(
                foregroundColor: _blue,
                side: const BorderSide(color: _border)),
          );
        }).toList(),
      ),
    );
  }

  int _sum(int Function(_BundleRow) f) =>
      _bundles.fold(0, (s, b) => s + f(b));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const TopMenuBar(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _blue))
              : _error != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, style: const TextStyle(color: _textSec)),
                        TextButton(
                            onPressed: () {
                              setState(() => _loading = true);
                              _init();
                            },
                            child: const Text('Retry')),
                      ]),
                    )
                  : LayoutBuilder(builder: (context, cons) {
                    final w = cons.maxWidth;
                    final isTab = w >= 700;
                    final maxW = isTab ? 960.0 : 480.0;
                    final contentW = (w < maxW ? w : maxW) - 32;
                    final cols = contentW >= 700 ? 2 : 1;
                    final cardW = (contentW - 10 * (cols - 1)) / cols;
                    return Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxW),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          children: [
                            if (_bundles.isEmpty) ...[
                              _topHeader(),
                              const SizedBox(height: 10),
                            ],
                            _headerFields(),
                            const SizedBox(height: 10),
                            if (_camVisible) ...[
                              Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 560),
                                  child: _Viewport(
                                    controller: _ctrl,
                                    onDetect: _onDetect,
                                    pulseAnim: _pulseAnim,
                                    height: isTab ? 380 : 320,
                                    label: 'Point at Bundle QR Code',
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (_bundles.isEmpty)
                              Row(children: [
                                Expanded(
                                  child: _MainBtn(
                                    scanning: _camVisible,
                                    onTap: _startScan,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                _ResetBtn(onTap: _clear),
                              ]),
                            SizedBox(height: _bundles.isEmpty ? 20 : 4),
                            Row(children: [
                              const _ListTitle(text: 'Scanned Bundles'),
                              const SizedBox(width: 8),
                              if (_bundles.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                      color: _blue,
                                      borderRadius: BorderRadius.circular(20)),
                                  child: Text('${_bundles.length}',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800)),
                                ),
                              const Spacer(),
                              if (_bundles.isNotEmpty) ...[
                                GestureDetector(
                                  onTap: _clear,
                                  child: Container(
                                    width: 42,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(colors: [
                                        Color(0xFFF97316),
                                        Color(0xFFEA580C)
                                      ]),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(Icons.refresh_rounded,
                                        color: Colors.white, size: 20),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              SizedBox(
                                height: 38,
                                child: ElevatedButton(
                                  onPressed: _bundles.isNotEmpty && !_saving
                                      ? _save
                                      : null,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _green,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(10)),
                                  ),
                                  child: _saving
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: Colors.white))
                                      : const Text('Save'),
                                ),
                              ),
                            ]),
                            const SizedBox(height: 10),
                            if (_bundles.isEmpty)
                              const _Hint(
                                  icon: Icons.qr_code_2_rounded,
                                  text: 'Tap Scan Bundle to begin'),
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              children: _bundles
                                  .asMap()
                                  .entries
                                  .map((e) => SizedBox(
                                      width: cardW,
                                      child: _bundleCard(e.value, e.key + 1)))
                                  .toList(),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    );
                  }),
        ),
        // pinned: sits right above the keyboard
        if (_bundles.isNotEmpty)
          SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth:
                        MediaQuery.of(context).size.width >= 700 ? 960 : 480),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _sumBar(),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _topHeader() {
    final String status;
    final String badge;
    final Color dot;
    if (_camVisible) {
      status = 'Scanning for bundle QR code...';
      badge = 'SCANNING';
      dot = const Color(0xFFFBBF24);
    } else if (_bundles.isNotEmpty) {
      status = 'Bundle scanned — review and save';
      badge = 'READY';
      dot = const Color(0xFF34D399);
    } else {
      status = 'Select department and line, then scan';
      badge = 'IDLE';
      dot = Colors.white38;
    }
    return _TopHeader(
      status: status,
      badge: badge,
      dot: dot,
      line: _textOf(_lines, _line),
      count: _bundles.length,
    );
  }

  Future<void> _pickDept() async {
    final p = await _pickOption(context, 'Department', _depts, _dept);
    if (p != null) setState(() => _dept = p);
  }

  Future<void> _pickLine() async {
    final p = await _pickOption(context, 'Line', _lines, _line, search: true);
    if (p != null) setState(() => _line = p);
  }

  BoxDecoration _stripDeco(double r) => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2)),
        ],
      );

  /// Department | Line | Submit in ONE slim strip.
  /// After a bundle is scanned it folds into a single read-only line.
  Widget _headerFields() {
    final deptText = _textOf(_depts, _dept);
    final lineText = _textOf(_lines, _line);

    if (_bundles.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
        decoration: _stripDeco(12),
        child: Row(children: [
          const Icon(Icons.lock_outline_rounded, size: 14, color: _textSec),
          const SizedBox(width: 6),
          Expanded(
            child: Text('${deptText ?? '-'}  ·  ${lineText ?? '-'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _textPri)),
          ),
        ]),
      );
    }

    return Container(
      decoration: _stripDeco(14),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 5,
            child: _StripCell(
                label: 'Department *', text: deptText, onTap: _pickDept),
          ),
          const VerticalDivider(width: 1, thickness: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            flex: 3,
            child:
                _StripCell(label: 'Line *', text: lineText, onTap: _pickLine),
          ),
        ]),
      ),
    );
  }

  Widget _kv(String label, String value) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label,
            style: const TextStyle(
                fontSize: 11, fontWeight: FontWeight.w600, color: _textSec)),
        const SizedBox(height: 1),
        Text(value.isEmpty ? '-' : value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w800, color: _textPri)),
      ]);
  Widget _qtyField(String label, _BundleRow b, TextEditingController c,
          {String? typeId, int min = 0}) =>
      Expanded(
        child: _QtyBox(
          label: label,
          controller: c,
          min: min,
          onBelowMin: () =>
              _snack('$label cannot be less than $min', Colors.orange),
          onChanged: () => _onQty(b, c),
          onCommit: typeId == null
              ? null
              : () => _maybeIssue(b, typeId, label, c),
        ),
      );

  void _setQty(TextEditingController c, int v) {
    final t = (v < 0 ? 0 : v).toString();
    c.value = TextEditingValue(
        text: t, selection: TextSelection.collapsed(offset: t.length));
  }

  /// reject + alter + spot  <= prod qty
  /// replace                <= what was taken out (never above the overall qty)
  void _onQty(_BundleRow b, TextEditingController c) {
    if (identical(c, b.replace)) {
      final max = b.maxReplace;
      if (_BundleRow.n(c) > max) {
        _setQty(c, max);
        _snack('Replace cannot exceed $max (Alter + Spot)', Colors.orange);
      }
    } else {
      final max = b.info.prodQty - (b.used - _BundleRow.n(c));
      if (_BundleRow.n(c) > max) {
        _setQty(c, max);
        _snack(
            'Reject + Alter + Spot cannot exceed Prod qty (${b.info.prodQty})',
            Colors.orange);
      }
      // taking qty out of reject/alter/spot lowers what replace may add
      if (_BundleRow.n(b.replace) > b.maxReplace) {
        _setQty(b.replace, b.maxReplace);
      }
    }
    setState(() {});
  }

  Widget _bundleCard(_BundleRow b, int index) => Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade100, width: 1.2),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                blurRadius: 6,
                offset: const Offset(0, 2))
          ],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [Color(0xFF1A73E8), Color(0xFF1557B0)]),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text('$index',
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _kv('Bundle No.', b.info.bundleNo)),
                  const SizedBox(width: 8),
                  Expanded(child: _kv('Order No.', b.info.order)),
                ]),
                const SizedBox(height: 8),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: _kv('Item Color', b.info.color)),
                  const SizedBox(width: 8),
                  Expanded(child: _kv('Size', b.info.size)),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Icon(Icons.access_time_rounded,
                      color: Colors.grey.shade400, size: 12),
                  const SizedBox(width: 5),
                  Text('Bundle ${b.info.bundleQty} · Prod ${b.remaining}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.black45)),
                ]),
              ]),
            ),
            InkWell(
              onTap: () => setState(() {
                _bundles.remove(b);
                b.dispose();
              }),
              child: const Padding(
                padding: EdgeInsets.all(4),
                child: Icon(Icons.close_rounded, size: 18, color: _textSec),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            _qtyField('Reject', b, b.reject,
                typeId: _kReject, min: b.minReject),
            const SizedBox(width: 8),
            _qtyField('Alter', b, b.alter, typeId: _kAlter),
            const SizedBox(width: 8),
            _qtyField('Spot', b, b.spot, typeId: _kSpot),
            const SizedBox(width: 8),
            _qtyField('Replace', b, b.replace),
          ]),
          _issueButtons(b),
        ]),
      );

  Widget _sumBar() {
    Widget cell(String l, int v) => Expanded(
          child: Column(children: [
            Text('$v',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800)),
            Text(l,
                style: const TextStyle(color: Colors.white70, fontSize: 9)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFF1A73E8), Color(0xFF1557B0)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        cell('Bundle', _sum((b) => b.info.bundleQty)),
        cell('Prod', _sum((b) => b.remaining)),
        cell('Reject', _sum((b) => _BundleRow.n(b.reject))),
        cell('Alter', _sum((b) => _BundleRow.n(b.alter))),
        cell('Spot', _sum((b) => _BundleRow.n(b.spot))),
        cell('Replace', _sum((b) => _BundleRow.n(b.replace))),
      ]),
    );
  }
}

// ─────────────────────────────────────────────
// ISSUE ENTRY POPUP (tick issue + write point)
// ─────────────────────────────────────────────
class _IssueEntryDialog extends StatefulWidget {
  final _BundleRow bundle;
  final String typeId, typeTitle, user, group;
  final int qty;
  final Map<String, _Opts> cache;
  const _IssueEntryDialog({
    required this.cache,
    required this.bundle,
    required this.typeId,
    required this.typeTitle,
    required this.qty,
    required this.user,
    required this.group,
  });
  @override
  State<_IssueEntryDialog> createState() => _IssueEntryDialogState();
}

class _IssueEntryDialogState extends State<_IssueEntryDialog> {
  _Opts _names = [];
  final Map<String, bool> _checked = {};
  final Map<String, TextEditingController> _pts = {};
  bool _loading = true, _saving = false;
  String? _err;

  int _pt(String id) => int.tryParse(_pts[id]?.text.trim() ?? '') ?? 0;

  int get _total => _names
      .where((e) => _checked[e['R']] == true)
      .fold(0, (s, e) => s + _pt(e['R']!));

  @override
  void initState() {
    super.initState();
    if (widget.cache[widget.typeId] != null) {
      _names = widget.cache[widget.typeId]!;
      _prefill();
      _loading = false;
      _refresh(); // pick up new issues from the database
    } else {
      _load();
    }
  }

  Future<void> _refresh() async {
    try {
      final fresh = await BundleReceiveService.fetchIssueNames(
          widget.typeId, widget.group);
      widget.cache[widget.typeId] = fresh;
      if (!mounted) return;
      // add only issues that are new, keep what the user already ticked
      final known = _names.map((e) => e['R']).toSet();
      final added = fresh.where((e) => !known.contains(e['R'])).toList();
      if (added.isEmpty) return;
      setState(() {
        for (final e in added) {
          _checked[e['R']!] = false;
          _pts[e['R']!] = TextEditingController();
        }
        _names = fresh;
      });
    } catch (_) {}
  }

  void _prefill() {
    final old = {
      for (final l in (widget.bundle.issues[widget.typeId] ?? []))
        if (l.nameId != null) l.nameId!: l.qty
    };
    for (final e in _names) {
      final id = e['R']!;
      final has = old.containsKey(id);
      _checked[id] = has;
      _pts[id] = TextEditingController(text: has ? old[id]! : '');
    }
  }

  @override
  void dispose() {
    for (final c in _pts.values) {
      c.dispose();
    }
    super.dispose();
  }

    Future<void> _load() async {
    try {
      _names = await BundleReceiveService.fetchIssueNames(
          widget.typeId, widget.group);
      widget.cache[widget.typeId] = _names;
      _prefill();
    } catch (e) {
      _err = e.toString().replaceFirst('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final used = _names.where((e) => _checked[e['R']] == true).toList();
    if (used.isEmpty) {
      setState(() => _err = 'Tick at least one issue');
      return;
    }
    if (used.any((e) => _pt(e['R']!) <= 0)) {
      setState(() => _err = 'Write a point for every ticked issue');
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    final lines = used
        .map((e) => _IssueLine()
          ..nameId = e['R']
          ..nameText = e['D']
          ..qty = _pt(e['R']!).toString())
        .toList();
    Map<String, dynamic> r;
    try {
      r = await BundleReceiveService.saveIssue(
        bundleQr: widget.bundle.info.qr,
        issueType: widget.typeId,
        rasQty: _total.toString(),
        appUserId: widget.user,
        rows: lines
            .map((l) => {'name_id': l.nameId!, 'qty': l.qty})
            .toList(),
      );
    } catch (e) {
      r = {'success': false, 'message': e.toString()};
    }
    if (!mounted) return;
    if (r['success'] == true) {
      widget.bundle.issues[widget.typeId] = lines;
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _err = r['message']?.toString() ?? 'Failed';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            color: _blue,
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(children: [
              Expanded(
                child: Text('${widget.typeTitle} Issues',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.pop(context, false),
              ),
            ]),
          ),
          if (_loading)
            const Padding(
                padding: EdgeInsets.all(40),
                child: CircularProgressIndicator(color: _blue))
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: Row(children: [
                Expanded(
                    child: _infoBox(
                        '${widget.typeTitle} QTY', '${widget.qty}')),
                const SizedBox(width: 10),
                Expanded(child: _infoBox('POINTS ENTERED', '$_total')),
              ]),
            ),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: Text(_err!,
                    style: const TextStyle(color: Colors.red, fontSize: 12)),
              ),
            Flexible(
              child: _names.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(28),
                      child: Text('No issues found.',
                          style: TextStyle(color: _textSec)))
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      itemCount: _names.length,
                      itemBuilder: (_, i) => _row(_names[i]),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
              child: SizedBox(
                width: double.infinity,
                height: 42,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    elevation: 0,
                    backgroundColor: _blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Text('Save'),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _infoBox(String label, String value) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: _yellow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: _textSec)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800, color: _textPri)),
        ]),
      );

  Widget _row(Map<String, String> e) {
    final id = e['R']!;
    final on = _checked[id] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
      decoration: BoxDecoration(
        color: on ? _blue.withValues(alpha: 0.06) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: on ? _blue.withValues(alpha: 0.4) : _border),
      ),
      child: Row(children: [
        Checkbox(
          value: on,
          activeColor: _blue,
          visualDensity: VisualDensity.compact,
          onChanged: (v) => setState(() {
            _checked[id] = v == true;
            if (v != true) _pts[id]!.clear();
            _err = null;
          }),
        ),
        Expanded(
          child: Text(e['D']!,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                  color: _textPri)),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 64,
          height: 40,
          child: TextField(
            controller: _pts[id],
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) => setState(() {
              // typing a point ticks the box automatically
              _checked[id] = v.trim().isNotEmpty;
              _err = null;
            }),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Point',
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: _border)),
            ),
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────
// QTY INPUT (typing replaces the 0)
// ─────────────────────────────────────────────
class _QtyBox extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback? onCommit; // fired when the field loses focus
  final int min; // value can't end below this
  final VoidCallback? onBelowMin;
  const _QtyBox(
      {required this.label,
      required this.controller,
      required this.onChanged,
      this.onCommit,
      this.min = 0,
      this.onBelowMin});
  @override
  State<_QtyBox> createState() => _QtyBoxState();
}

class _QtyBoxState extends State<_QtyBox> {
  final _focus = FocusNode();
  String _startText = '';
    Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      final c = widget.controller;
      if (_focus.hasFocus) {
        _startText = c.text;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_focus.hasFocus) {
            c.selection =
                TextSelection(baseOffset: 0, extentOffset: c.text.length);
          }
        });
        // after the keyboard has opened, bring this field into view
        Future.delayed(const Duration(milliseconds: 350), () {
          if (mounted && _focus.hasFocus) {
            Scrollable.ensureVisible(context,
                alignment: 0.15,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut);
          }
        });
      } else {
        if (c.text.trim().isEmpty) {
          c.text = '0';
          widget.onChanged();
        }
        // can't end below the minimum
        if (widget.min > 0 &&
            (int.tryParse(c.text.trim()) ?? 0) < widget.min) {
          c.text = '${widget.min}';
          widget.onChanged();
          widget.onBelowMin?.call();
        }
        // only when the user actually changed this field
        if (c.text != _startText) widget.onCommit?.call();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label,
          style: const TextStyle(fontSize: 11, color: _textSec)),
      const SizedBox(height: 3),
      SizedBox(
        height: 38,
        child: TextField(
          controller: widget.controller,
          focusNode: _focus,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (_) {
            widget.onChanged();
            // open the popup ~0.5s after the last keystroke
            _debounce?.cancel();
            if (widget.onCommit != null) {
              _debounce = Timer(const Duration(milliseconds: 500), () {
                if (mounted) {
                  _startText = widget.controller.text;
                  widget.onCommit!.call();
                }
              });
            }
          },
          textInputAction: TextInputAction.done,
          onEditingComplete: () => _focus.unfocus(),
          onTapOutside: (_) => _focus.unfocus(),
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _border)),
          ),
        ),
      ),
    ]);
  }
}

// ─────────────────────────────────────────────
// SCAN WIDGETS (same look as Line Wise Machine scan)
// ─────────────────────────────────────────────
class _MainBtn extends StatelessWidget {
  final bool scanning;
  final VoidCallback onTap;
  const _MainBtn({required this.scanning, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = scanning ? 'Scanning Bundle...' : 'Scan Bundle';
    final grad = scanning
        ? [Colors.grey.shade400, Colors.grey.shade500]
        : [const Color(0xFF1A73E8), const Color(0xFF1557B0)];
    return GestureDetector(
      onTap: scanning ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: grad,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(scanning ? Icons.hourglass_top_rounded : Icons.qr_code_rounded,
              color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800)),
          if (scanning) ...[
            const SizedBox(width: 10),
            const SizedBox(
              width: 14,
              height: 14,
              child:
                  CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Viewport extends StatelessWidget {
  final MobileScannerController controller;
  final void Function(BarcodeCapture)? onDetect;
  final Animation<double> pulseAnim;
  final String label;
  final double height;
  const _Viewport(
      {required this.controller,
      required this.onDetect,
      required this.pulseAnim,
      required this.label,
      this.height = 320});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Stack(fit: StackFit.expand, children: [
        MobileScanner(controller: controller, onDetect: onDetect),
        IgnorePointer(child: CustomPaint(painter: _OverlayP())),
        IgnorePointer(
          child: Center(
            child: AnimatedBuilder(
              animation: pulseAnim,
              builder: (_, __) => Transform.scale(
                scale: pulseAnim.value,
                child: SizedBox(
                    width: 280,
                    height: 190,
                    child: CustomPaint(painter: _BracketsP())),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: [
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.68),
                ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.crop_free_rounded,
                  color: Colors.white70, size: 14),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _OverlayP extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.black.withValues(alpha: 0.48);
    final cw = size.width * 0.86;
    final ch = size.height * 0.55;
    canvas.drawPath(
      Path()
        ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
        ..addRRect(RRect.fromRectAndRadius(
            Rect.fromLTWH(
                (size.width - cw) / 2, (size.height - ch) / 2, cw, ch),
            const Radius.circular(12)))
        ..fillType = PathFillType.evenOdd,
      p,
    );
  }

  @override
  bool shouldRepaint(_) => false;
}

class _BracketsP extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF60A5FA)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const l = 24.0;
    const r = Radius.circular(5);
    canvas.drawPath(
        Path()
          ..moveTo(0, l)
          ..lineTo(0, 5)
          ..arcToPoint(const Offset(5, 0), radius: r)
          ..lineTo(l, 0),
        p);
    canvas.drawPath(
        Path()
          ..moveTo(size.width - l, 0)
          ..lineTo(size.width - 5, 0)
          ..arcToPoint(Offset(size.width, 5), radius: r)
          ..lineTo(size.width, l),
        p);
    canvas.drawPath(
        Path()
          ..moveTo(0, size.height - l)
          ..lineTo(0, size.height - 5)
          ..arcToPoint(Offset(5, size.height), radius: r)
          ..lineTo(l, size.height),
        p);
    canvas.drawPath(
        Path()
          ..moveTo(size.width - l, size.height)
          ..lineTo(size.width - 5, size.height)
          ..arcToPoint(Offset(size.width, size.height - 5), radius: r)
          ..lineTo(size.width, size.height - l),
        p);
  }

  @override
  bool shouldRepaint(_) => false;
}

class _TopHeader extends StatelessWidget {
  final String status, badge;
  final Color dot;
  final String? line;
  final int count;
  const _TopHeader(
      {required this.status,
      required this.badge,
      required this.dot,
      required this.line,
      required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [Color(0xFF1A73E8), Color(0xFF1557B0)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF1A73E8).withValues(alpha: 0.3),
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25))),
          child: const Icon(Icons.qr_code_scanner_rounded,
              color: Colors.white, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Bundle QR Receive',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            const SizedBox(height: 2),
            Text('${line ?? 'No line'} · $count bundle${count == 1 ? '' : 's'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11,
                    color: Colors.white.withValues(alpha: 0.8),
                    fontWeight: FontWeight.w600)),
          ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: dot.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: dot.withValues(alpha: 0.45)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text(badge,
                style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: dot,
                    letterSpacing: 0.8)),
          ]),
        ),
      ]),
    );
  }
}

class _ResetBtn extends StatelessWidget {
  final VoidCallback onTap;
  final String? label;
  const _ResetBtn({required this.onTap, this.label});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFFF97316), Color(0xFFEA580C)]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
          if (label != null) ...[
            const SizedBox(width: 10),
            Text(label!,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800)),
          ],
        ]),
      ),
    );
  }
}

class _ListTitle extends StatelessWidget {
  final String text;
  const _ListTitle({required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(
              color: _blue, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 10),
      Text(text,
          style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Colors.black87)),
    ]);
  }
}

class _Hint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Hint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(vertical: 36),
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.grey.shade100, width: 1.2),
      ),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: const BoxDecoration(
              color: Color(0xFFEEF4FF), shape: BoxShape.circle),
          child: Icon(icon,
              size: 36, color: const Color(0xFF1A73E8).withValues(alpha: 0.4)),
        ),
        const SizedBox(height: 12),
        Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.grey.shade400)),
      ]),
    );
  }
}

class _StripCell extends StatelessWidget {
  final String label, hint;
  final String? text;
  final VoidCallback onTap;
  const _StripCell(
      {required this.label,
      required this.text,
      required this.onTap,
      this.hint = '--Select--'});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
        child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: _textSec)),
              const SizedBox(height: 2),
              Row(children: [
                Expanded(
                  child: Text(text ?? hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              text == null ? FontWeight.w500 : FontWeight.w800,
                          color: text == null ? _textSec : _textPri)),
                ),
                const Icon(Icons.arrow_drop_down_rounded,
                    size: 20, color: _textSec),
              ]),
            ]),
      ),
    );
  }
}