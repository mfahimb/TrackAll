import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widgets/top_menu_bar.dart';
import '../services/machine_qr.dart';
import 'package:trackall_app/services/machine/layout_verify_service.dart';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _orange = Color(0xFFF59E0B);
const _border = Color(0xFFCBD5E1);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);

typedef _Opts = List<Map<String, String>>;

class VerifyLayoutPage extends StatefulWidget {
  const VerifyLayoutPage({super.key});
  @override
  State<VerifyLayoutPage> createState() => _VerifyLayoutPageState();
}

class _VerifyLayoutPageState extends State<VerifyLayoutPage> {
  final _qr = MachineQrService();
  _Opts _buyers = [], _styles = [], _layouts = [], _rows = [];
  // row index -> 1 = verified OK, 2 = replaced/swapped (not saved yet)
  final Map<int, int> _status = {};
  String? _buyer, _buyerLabel, _style, _styleLabel, _layout, _layoutLabel;
  bool _loading = true, _loadingRows = false;
  String _company = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    _company = prefs.getString('selected_company_id') ?? '';
    _buyers = await LayoutVerifyService.buyers(_company);
    _qr.preload();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _onBuyer(Map<String, String> p) async {
    setState(() {
      _buyer = p['R'];
      _buyerLabel = p['D'];
      _style = _styleLabel = _layout = _layoutLabel = null;
      _styles = [];
      _layouts = [];
      _rows = [];
      _status.clear();
    });
    final s = await LayoutVerifyService.styles(p['R']!, _company);
    if (mounted) setState(() => _styles = s);
  }

  Future<void> _onStyle(Map<String, String> p) async {
    setState(() {
      _style = p['R'];
      _styleLabel = p['D'];
      _layout = _layoutLabel = null;
      _layouts = [];
      _rows = [];
      _status.clear();
    });
    final l = await LayoutVerifyService.layouts(p['R']!);
    if (mounted) setState(() => _layouts = l);
  }

  Future<void> _onLayout(Map<String, String> p) async {
    setState(() {
      _layout = p['R'];
      _layoutLabel = p['D'];
      _rows = [];
      _status.clear();
      _loadingRows = true;
    });
    final r = await LayoutVerifyService.rows(p['R']!);
    if (mounted) {
      setState(() {
        _rows = r;
        _loadingRows = false;
      });
    }
  }

  Future<Map<String, String>?> _pickSheet(
      String title, _Opts items, String? current) {
    return showModalBottomSheet<Map<String, String>>(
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
                maxHeight: MediaQuery.of(ctx).size.height * 0.75),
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
                            onTap: () => Navigator.pop(ctx, e),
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

  Widget _field(String label, String? value, String hint, bool enabled,
      VoidCallback onTap) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        decoration: BoxDecoration(
          color: enabled ? Colors.white : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.black)),
          const SizedBox(height: 2),
          Row(children: [
            Expanded(
              child: Text(value ?? hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight:
                          value == null ? FontWeight.w400 : FontWeight.w600,
                      color: value == null ? _textSec : _textPri)),
            ),
            const Icon(Icons.keyboard_arrow_down_rounded,
                size: 18, color: _textSec),
          ]),
        ]),
      ),
    );
  }

  String _short(String id) => id.replaceAll('AMIM', '').replaceAll('x', '');

  String _label(String id) {
    String? n;
    try {
      n = _qr.lookup(id);
    } catch (_) {}
    return n ?? _short(id);
  }

  void _snack(String m, Color c) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: c,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _scan(int i) async {
    final raw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => const _OneScanSheet(),
    );
    if (raw == null || !mounted) return;

    final full = _qr.fullAmimId(raw);
    final row = _rows[i];

    final r = await LayoutVerifyService.verifyMachine(
      layoutId: _layout!,
      mrId: row['MR_ID']!,
      processSl: row['SL']!,
      machineQr: full,
    );
    if (!mounted) return;

    final st = r['status']!.toUpperCase();
    final msg = r['message']!;

    if (st == 'UPDATE_READY') {
      final oldName = _label(row['ID']!);
      final newName = _label(full);
      final ok = await _confirm(
        'Replace machine',
        '${msg.isNotEmpty ? '$msg\n\n' : ''}'
            'SL ${row['SL']}\n'
            'Existing machine: $oldName\n'
            'New machine: $newName',
        'REPLACE',
      );
      if (ok == true) {
        final u = await LayoutVerifyService.updateMachine(
          mrId: row['MR_ID']!,
          machineId: full,
        );
        if (!mounted) return;
        if (u['ok'] == true) {
          HapticFeedback.mediumImpact();
          setState(() {
            _rows[i]['ID'] = full;
            _status[i] = 1;
          });
          _snack(
              '${u['message']}'.isEmpty
                  ? 'Layout updated'
                  : '${u['message']}',
              _green);
        } else {
          await _alert('Update failed', '${u['message']}');
        }
      }
    } else if (st == 'NOT_APPLICABLE') {
      await _alert('Not applicable', msg);
    } else if (['OK', 'MATCH', 'MATCHED', 'VERIFIED', 'SUCCESS'].contains(st)) {
      HapticFeedback.mediumImpact();
      setState(() => _status[i] = 1);
      _snack(msg.isEmpty ? 'Layout OK' : msg, _green);
    } else {
      await _alert(st.isEmpty ? 'Unknown response' : st, msg);
    }
  }

  Future<void> _alert(String title, String msg) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(children: [
            Icon(Icons.error_outline_rounded, color: Colors.red.shade400),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ]),
          content: SelectableText(msg.isEmpty ? 'No message' : msg,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: _textPri)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );

  Future<bool?> _confirm(String title, String msg, String action) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(children: [
            const Icon(Icons.warning_amber_rounded, color: _orange),
            const SizedBox(width: 8),
            Text(title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w800)),
          ]),
          content: Text(msg,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: _textPri)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('CANCEL')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(action)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final verified = _status.values.where((s) => s == 1).length;
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const TopMenuBar(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _blue))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                        child: Row(children: [
                          Expanded(
                            child: _field('Buyer', _buyerLabel, 'Select',
                                true, () async {
                              final p =
                                  await _pickSheet('Buyer', _buyers, _buyer);
                              if (p != null) _onBuyer(p);
                            }),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _field(
                                'Style no',
                                _styleLabel,
                                _buyer == null ? 'Select buyer' : 'Select',
                                _buyer != null, () async {
                              final p =
                                  await _pickSheet('Style', _styles, _style);
                              if (p != null) _onStyle(p);
                            }),
                          ),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: _field(
                            'Layout',
                            _layoutLabel,
                            _style == null ? 'Select style' : 'Select layout',
                            _style != null, () async {
                          final p =
                              await _pickSheet('Layout', _layouts, _layout);
                          if (p != null) _onLayout(p);
                        }),
                      ),
                      if (_rows.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                          child: Row(children: [
                            Text('Verified $verified / ${_rows.length}',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _textPri)),
                          ]),
                        ),
                      Expanded(
                        child: _loadingRows
                            ? const Center(
                                child: CircularProgressIndicator(color: _blue))
                            : _rows.isEmpty
                                ? Center(
                                    child: Text(
                                        _layout == null
                                            ? 'Select buyer, style and layout'
                                            : 'No rows found',
                                        style: const TextStyle(
                                            color: _textSec)))
                                : ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(
                                        14, 0, 14, 20),
                                    itemCount: _rows.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 6),
                                    itemBuilder: (_, i) => _rowTile(i),
                                  ),
                      ),
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _rowTile(int i) {
    final r = _rows[i];
    final s = _status[i];
    final color = s == 1 ? _green : (s == 2 ? _orange : _blue);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: s == null ? Colors.white : color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: s == null ? _border : color),
      ),
      child: Row(children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(6)),
          child: Text(r['SL']!,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r['OP'] ?? '',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: _blue)),
                Text(_label(r['ID']!),
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _textPri)),
                Text(r['TYPE'] ?? '',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _textSec)),
                if (s != null)
                  Text(s == 1 ? 'Layout OK' : 'Replaced (not saved)',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: color)),
              ]),
        ),
        IconButton(
          onPressed: () => _scan(i),
          icon: const Icon(Icons.qr_code_scanner_rounded, color: _blue),
        ),
      ]),
    );
  }
}

// ── Single-scan sheet: closes with the first code read ─────────────

class _OneScanSheet extends StatefulWidget {
  const _OneScanSheet();
  @override
  State<_OneScanSheet> createState() => _OneScanSheetState();
}

class _OneScanSheetState extends State<_OneScanSheet> {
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

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.5,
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
              child: MobileScanner(
                controller: _ctrl,
                onDetect: (cap) {
                  if (_done) return;
                  for (final b in cap.barcodes) {
                    final v = b.rawValue?.trim();
                    if (v != null && v.isNotEmpty) {
                      _done = true;
                      Navigator.pop(context, v);
                      return;
                    }
                  }
                },
              ),
            ),
          ),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        SizedBox(height: MediaQuery.of(context).padding.bottom + 8),
      ]),
    );
  }
}