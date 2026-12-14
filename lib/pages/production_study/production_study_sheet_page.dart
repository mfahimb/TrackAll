import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart'; // NEW dependency – add to pubspec.yaml
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trackall_app/services/production_study/production_study_export.dart';
import 'package:trackall_app/services/production_study/production_study_service.dart';

// ── TrackAll light theme (same palette as Time Study) ───────────────────
const _blue   = Color(0xFF1A73E8);
const _blueDk = Color(0xFF1557B0);
const _bg     = Color(0xFFF0F4FA);
const _line   = Color(0xFFE3E8F0);
const _ink    = Color(0xFF1F2937);
const _mute   = Color(0xFF8A97AB);
const _green  = Color(0xFF0F9D58);
const _greenDk = Color(0xFF0B8043);
const _amber  = Color(0xFFF59E0B);
const _amberDk = Color(0xFFD97706);
const _red    = Color(0xFFEA4335);
const _redDk  = Color(0xFFC5221F);

enum _Sw { idle, running, paused, stopped }

const _delayIcons = <String, IconData>{
  'Thread': Icons.content_cut_rounded,
  'Needle': Icons.push_pin_outlined,
  'Machine': Icons.settings_rounded,
  'Waiting': Icons.hourglass_empty_rounded,
  'Rework': Icons.replay_rounded,
  'Fatigue': Icons.person_outline_rounded,
  'Others': Icons.more_horiz_rounded,
};

class ProductionStudySheetPage extends StatefulWidget {
  const ProductionStudySheetPage({super.key});
  @override
  State<ProductionStudySheetPage> createState() => _ProductionStudySheetPageState();
}

class _ProductionStudySheetPageState extends State<ProductionStudySheetPage>
    with SingleTickerProviderStateMixin {
  final _svc = ProductionStudyService();
  late final TabController _tabs;
  ProductionStudy _s = ProductionStudy();

  // stopwatch
  final Stopwatch _sw = Stopwatch();
  Timer? _ticker;
  _Sw _state = _Sw.idle;
  int _lastMark = 0;
  int _lapNo = 0;
  double? _pending;
  int _row = 0;

  final Map<String, TextEditingController> _c = {};
  bool _loading = true;
  bool _beep = true;
  bool _haptic = true;
  bool _busy = false;
  Uint8List? _pdf;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this)..addListener(() => setState(() {}));
    _init();
  }

  Future<void> _init() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _beep = sp.getBool('ps_audio_beep') ?? true;
      _haptic = sp.getBool('ps_haptic') ?? true;
    } catch (_) {}
    final d = await _svc.loadDraft();
    if (d != null) _s = d;
    _syncControllers();
    if (mounted) setState(() => _loading = false);
  }

  TextEditingController _ctl(String k, String v) =>
      _c.putIfAbsent(k, () => TextEditingController(text: v));

  String _numTxt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  void _syncControllers() {
    for (final e in {
      'factory': _s.factoryName, 'buyer': _s.buyer, 'style': _s.style,
      'line': _s.line, 'unit': _s.unit, 'studyBy': _s.studyBy,
      'operation': _s.operation, 'operator': _s.operatorName,
      'smv': _s.smv?.toString() ?? '', 'target': _s.target?.toString() ?? '',
      'remarks': _s.remarks,
      'rating': _numTxt(_s.rating), 'allowance': _numTxt(_s.allowance),
      for (var i = 0; i < ProductionStudyConfig.hours; i++)
        'hr$i': _s.hourly[i]?.toString() ?? '',
    }.entries) {
      _ctl(e.key, e.value).text = e.value;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _debounce?.cancel();
    _tabs.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _persist() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () => _svc.saveDraft(_s));
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(m, style: const TextStyle(fontWeight: FontWeight.w700)),
        duration: const Duration(milliseconds: 1400),
        behavior: SnackBarBehavior.floating,
        backgroundColor: _ink,
      ));
  }

  // ═════════════════════════ Feedback (beep / vibration) ═════════════════
  void _fx({bool sound = false, bool strong = false}) {
    if (_haptic) {
      strong ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick();
    }
    if (_beep && sound) SystemSound.play(SystemSoundType.click);
  }

  // ═════════════════════════ Stopwatch ═══════════════════════════════════
  String get _elapsed {
    final ms = _sw.elapsedMilliseconds;
    final h = ms ~/ 3600000, m = (ms ~/ 60000) % 60, sec = (ms ~/ 1000) % 60, t = (ms ~/ 100) % 10;
    String p(int v) => v.toString().padLeft(2, '0');
    return '${p(h)}:${p(m)}:${p(sec)}.$t';
  }

  String _fmtSec(double s) {
    final ms = (s * 1000).round();
    final m = (ms ~/ 60000), sec = (ms ~/ 1000) % 60, t = (ms ~/ 100) % 10;
    return '00:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}.$t';
  }

  void _start() {
    if (_state == _Sw.stopped || _state == _Sw.idle && _sw.elapsedMilliseconds > 0) {
      _sw.reset();
      _lastMark = 0;
      _lapNo = 0;
    }
    _s.startTime ??= DateTime.now();
    _sw.start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) setState(() {});
    });
    _fx(sound: true);
    setState(() => _state = _Sw.running);
  }

  void _push() {
    if (_state != _Sw.running) return;
    _sw.stop();
    _fx();
    setState(() => _state = _Sw.paused);
  }

  void _stop() {
    if (_state == _Sw.idle || _state == _Sw.stopped) return;
    _sw.stop();
    _ticker?.cancel();
    _s.endTime = DateTime.now();
    _persist();
    _fx(sound: true, strong: true);
    setState(() => _state = _Sw.stopped);
  }

  void _lap() {
    if (_state != _Sw.running) return;
    final now = _sw.elapsedMilliseconds;
    _pending = (now - _lastMark) / 1000.0;
    _lastMark = now;
    _lapNo++;
    _fx(sound: true, strong: true);
    setState(() {});
  }

  bool _needLap() {
    if (_pending == null) {
      _toast('Press LAP first, then tap a slot to save the time');
      return true;
    }
    return false;
  }

  void _afterAssign(String label) {
    final v = _pending!;
    _fx();
    _pending = null;
    _s.endTime = DateTime.now();
    _persist();
    setState(() {});
    _toast('$label: ${v.toStringAsFixed(1)}s saved');
  }

  StudyRow get _cur => _s.rows[_row];

  void _assignCell(int i) {
    if (_cur.cycles[i] != null) return;
    if (_needLap()) return;
    _cur.cycles[i] = double.parse(_pending!.toStringAsFixed(1));
    _afterAssign('C${i + 1}');
    if (_cur.isFull) _toast('Row ${_row + 1} complete – tap Save & Next');
  }

  void _assignBundle() {
    if (_needLap()) return;
    _cur.bundle = double.parse(_pending!.toStringAsFixed(1));
    _afterAssign('Bundle Handling');
  }

  void _assignBobbin() {
    if (_needLap()) return;
    _cur.bobbin = double.parse(_pending!.toStringAsFixed(1));
    _afterAssign('Bobbin Change');
  }

  void _assignDelay(String k) {
    if (_needLap()) return;
    _cur.delays[k] = double.parse(_pending!.toStringAsFixed(1));
    _afterAssign(k);
  }

  Future<void> _editValue(String title, double? cur, ValueChanged<double?> set) async {
    final ctl = TextEditingController(text: cur?.toStringAsFixed(1) ?? '');
    final res = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Edit $title', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: 'sec', hintText: 'Empty = clear'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, ctl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (res == null) return;
    set(res.isEmpty ? null : double.tryParse(res));
    _persist();
    setState(() {});
  }

  Future<void> _stopStudy() async => _stop();

  void _resetRow() {
    _cur.clear();
    _persist();
    setState(() {});
    _toast('Row ${_row + 1} cleared');
  }

  void _saveNext() {
    _persist();
    if (_row < ProductionStudyConfig.maxRows - 1) {
      setState(() {
        _row++;
        _pending = null;
      });
      _toast('Row ${_row + 1} ready');
    } else {
      _toast('All ${ProductionStudyConfig.maxRows} rows used – go to Analysis');
      _tabs.animateTo(2);
    }
  }

  // ═════════════════════════ Build ═══════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    return MediaQuery(
      data: mq.copyWith(textScaler: mq.textScaler.clamp(minScaleFactor: 0.9, maxScaleFactor: 1.15)),
      child: Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(children: [
                _header(),
                _tabBar(),
                Expanded(
                  child: _cap(TabBarView(
                    controller: _tabs,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [_timerTab(), _detailsTab(), _analysisTab(), _reportTab()],
                  )),
                ),
                if (_tabs.index == 0) _cap(_timerBottomBar()),
              ]),
      ),
    ));
  }

  /// Centers content with a max width so tablets / landscape don't stretch it.
  Widget _cap(Widget child) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: child),
      );

  Widget _header() => Container(
        padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [_blue, _blueDk], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        child: Row(children: [
          IconButton(
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_rounded, color: Colors.white)),
          _circleIcon(Icons.timer_outlined),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Production Study Sheet',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white)),
              Text('Measure · Analyze · Improve', style: TextStyle(fontSize: 10, color: Colors.white70)),
            ]),
          ),
          GestureDetector(onTap: _showInfo, child: _circleIcon(Icons.info_outline_rounded)),
          const SizedBox(width: 8),
          GestureDetector(onTap: _showSettings, child: _circleIcon(Icons.settings_rounded)),
        ]),
      );

  Widget _circleIcon(IconData i) => Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25))),
        child: Icon(i, color: Colors.white, size: 18),
      );

  Widget _tabBar() => Container(
        color: Colors.white,
        child: TabBar(
          controller: _tabs,
          labelColor: _blue,
          unselectedLabelColor: _mute,
          indicatorColor: _blue,
          indicatorWeight: 3,
          labelStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
          tabs: const [
            Tab(height: 56, icon: Icon(Icons.timer_outlined, size: 19), text: 'Timer'),
            Tab(height: 56, icon: Icon(Icons.assignment_outlined, size: 19), text: 'Details'),
            Tab(height: 56, icon: Icon(Icons.bar_chart_rounded, size: 19), text: 'Analysis'),
            Tab(height: 56, icon: Icon(Icons.description_outlined, size: 19), text: 'Report'),
          ],
        ),
      );

  // ─────────────────────────── shared widgets ────────────────────────────
  Widget _card({required Widget child, EdgeInsets? pad}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: pad ?? const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: child,
      );

  Widget _label(String t, {Color color = _blue}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t.toUpperCase(),
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color, letterSpacing: 0.6)),
      );

  Widget _gradBtn(String label, {required List<Color> colors, IconData? icon, VoidCallback? onTap, bool dim = false}) =>
      GestureDetector(
        onTap: dim ? null : onTap,
        child: Opacity(
          opacity: dim ? 0.45 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) ...[Icon(icon, color: Colors.white, size: 17), const SizedBox(width: 6)],
              Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
          ),
        ),
      );

  Widget _field(String key, String label,
      {TextInputType type = TextInputType.text, required ValueChanged<String> onChanged, TextCapitalization cap = TextCapitalization.words}) {
    return TextField(
      controller: _ctl(key, ''),
      keyboardType: type,
      textCapitalization: cap,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink),
      onChanged: (v) {
        onChanged(v);
        _persist();
      },
      decoration: _dec(label),
    );
  }

  InputDecoration _dec(String? label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        labelStyle: const TextStyle(fontSize: 12, color: _mute),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _line)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _blue, width: 1.5)),
      );

  Widget _pair(Widget a, Widget b) => Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);

  // ═════════════════════════ TAB 1 – Timer ═══════════════════════════════
  Widget _timerTab() {
    final running = _state == _Sw.running;
    final statusColor = running ? _green : (_state == _Sw.paused ? _amberDk : _mute);
    final statusText = running
        ? 'RUN'
        : _state == _Sw.paused
            ? 'PUSH'
            : _state == _Sw.stopped
                ? 'STOP'
                : 'READY';
    final subText = running
        ? 'ROW ${_row + 1} RUNNING · Lap $_lapNo'
        : _state == _Sw.paused
            ? 'PUSHED – Press START to resume'
            : _state == _Sw.stopped
                ? 'STOPPED – START begins a new run'
                : 'Press START to begin';

    return ListView(padding: const EdgeInsets.all(10), children: [
      _card(
        child: Column(children: [
          Row(children: [
            Icon(Icons.circle, size: 9, color: statusColor),
            const SizedBox(width: 5),
            Text(statusText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: statusColor)),
            const Spacer(),
            Flexible(child: Text(subText, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _mute))),
          ]),
          const SizedBox(height: 8),
          Text(_elapsed,
              style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: _ink, letterSpacing: 1,
                  fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
                color: _pending != null ? const Color(0xFFE6F6EC) : const Color(0xFFF3F6FB),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _pending != null ? _green : _line)),
            child: Text(
              _pending != null
                  ? 'RECORDED: ${_fmtSec(_pending!)} (${_pending!.toStringAsFixed(1)}s)  ↓ Tap a slot below to save'
                  : 'Press LAP to record a time',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _pending != null ? _greenDk : _mute),
            ),
          ),
        ]),
      ),
      Row(children: [
        Expanded(
          child: running
              ? _gradBtn('LAP', icon: Icons.timer_outlined, colors: const [_blue, _blueDk], onTap: _lap)
              : _gradBtn('START', icon: Icons.play_arrow_rounded, colors: const [_blue, _blueDk], onTap: _start),
        ),
        const SizedBox(width: 8),
        Expanded(child: _gradBtn('PUSH', icon: Icons.pause_rounded, colors: const [_amber, _amberDk], onTap: _push, dim: !running)),
        const SizedBox(width: 8),
        Expanded(
            child: _gradBtn('STOP', icon: Icons.stop_rounded, colors: const [_red, _redDk], onTap: _stop,
                dim: _state == _Sw.idle || _state == _Sw.stopped)),
      ]),
      const SizedBox(height: 10),
      _rowSelector(),
      const SizedBox(height: 10),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Process time (C1 – C10)'),
          const Text('Press LAP, then tap a slot to save. Double-tap a filled slot to edit.',
              style: TextStyle(fontSize: 10.5, color: _mute)),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (_, bc) {
            const gap = 6.0;
            final w = ((bc.maxWidth - gap * 4) / 5).floorToDouble();
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (var i = 0; i < ProductionStudyConfig.cellsPerRow; i++)
                SizedBox(width: w, height: (w * 0.82).clamp(44.0, 64.0), child: _cell(i)),
            ]);
          }),
        ]),
      ),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Effective time (bundle & bobbin)'),
          Row(children: [
            Expanded(child: _effPill('Bundle', Icons.layers_outlined, _s.rows.where((r) => r.bundle != null).length,
                _assignBundle, () => _editValue('Bundle R${_row + 1}', _cur.bundle, (v) => _cur.bundle = v))),
            const SizedBox(width: 8),
            Expanded(child: _effPill('Bobbin', Icons.album_outlined, _s.rows.where((r) => r.bobbin != null).length,
                _assignBobbin, () => _editValue('Bobbin R${_row + 1}', _cur.bobbin, (v) => _cur.bobbin = v))),
          ]),
          _effTable(),
        ]),
      ),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Non-effective delays & downtime', color: _redDk),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final k in ProductionStudyConfig.delayKeys) _delayPill(k),
          ]),
          _delayTable(),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Text(
            'R${_row + 1} Avg: ${_cur.avg?.toStringAsFixed(1) ?? '--'}s | Total: ${_cur.cycleSum.toStringAsFixed(1)}s',
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _blue),
          ),
          const Spacer(),
          GestureDetector(
            onTap: _showMatrix,
            child: const Text('≡ 20-Row Matrix ›', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: _blue)),
          ),
        ]),
      ),
    ]);
  }

  Widget _rowSelector() => SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: ProductionStudyConfig.maxRows,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final on = i == _row;
            final n = _s.rows[i].filled;
            return GestureDetector(
              onTap: () => setState(() => _row = i),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: on ? _blue : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: on ? _blue : const Color(0xFFDBE3EF)),
                ),
                child: Text(n > 0 ? 'R${i + 1} ($n)' : 'R${i + 1}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: on ? Colors.white : const Color(0xFF5A6B85))),
              ),
            );
          },
        ),
      );

  Widget _cell(int i) {
    final v = _cur.cycles[i];
    final filled = v != null;
    return GestureDetector(
      onTap: () => filled ? null : _assignCell(i),
      onDoubleTap: filled ? () => _editValue('C${i + 1}', v, (x) => _cur.cycles[i] = x) : null,
      child: Container(
        decoration: BoxDecoration(
          color: filled ? _blue : const Color(0xFFEAF1FD),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: filled ? _blue : const Color(0xFFD3E1F8)),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('C${i + 1}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: filled ? Colors.white70 : const Color(0xFF8AA3CC))),
          Text(filled ? v.toStringAsFixed(1) : '--',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: filled ? Colors.white : const Color(0xFF8AA3CC))),
        ]),
      ),
    );
  }

  Widget _effPill(String label, IconData icon, int count, VoidCallback onTap, VoidCallback onDouble) => GestureDetector(
        onTap: onTap,
        onDoubleTap: onDouble,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
              color: const Color(0xFFE6F6EC), borderRadius: BorderRadius.circular(10), border: Border.all(color: _green, width: 1.4)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 16, color: _greenDk),
            const SizedBox(width: 6),
            Text(count > 0 ? '$label ($count)' : label,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _greenDk)),
          ]),
        ),
      );

  Widget _effTable() {
    final rows = [for (var i = 0; i < _s.rows.length; i++) if (_s.rows[i].bundle != null || _s.rows[i].bobbin != null) i];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Table(
        columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(1.3), 2: FlexColumnWidth(1.3)},
        children: [
          _tr(['Row', 'Bundle (s)', 'Bobbin (s)'], head: true),
          for (final i in rows)
            _tr(['R${i + 1}', _s.rows[i].bundle?.toStringAsFixed(1) ?? '–', _s.rows[i].bobbin?.toStringAsFixed(1) ?? '–']),
        ],
      ),
    );
  }

  Widget _delayPill(String k) {
    final n = _s.rows.where((r) => r.delays.containsKey(k)).length;
    return GestureDetector(
      onTap: () => _assignDelay(k),
      onDoubleTap: () => _editValue('$k R${_row + 1}', _cur.delays[k], (v) {
        if (v == null) {
          _cur.delays.remove(k);
        } else {
          _cur.delays[k] = v;
        }
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10), border: Border.all(color: _amber, width: 1.3)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_delayIcons[k], size: 14, color: const Color(0xFF92400E)),
          const SizedBox(width: 5),
          Text(n > 0 ? '$k ($n)' : k, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
        ]),
      ),
    );
  }

  Widget _delayTable() {
    final used = ProductionStudyConfig.delayKeys.where((k) => _s.rows.any((r) => r.delays.containsKey(k))).toList();
    if (used.isEmpty) return const SizedBox.shrink();
    final rows = [for (var i = 0; i < _s.rows.length; i++) if (_s.rows[i].delays.isNotEmpty) i];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: MediaQuery.of(context).size.width - 56),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            children: [
              _tr(['Row', ...used.map((k) => '$k (s)')], head: true),
              for (final i in rows)
                _tr(['R${i + 1}', ...used.map((k) => _s.rows[i].delays[k]?.toStringAsFixed(1) ?? '–')]),
            ],
          ),
        ),
      ),
    );
  }

  TableRow _tr(List<String> cells, {bool head = false}) => TableRow(
        children: [
          for (final c in cells)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              child: Text(c,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: head ? 10 : 11.5, fontWeight: head ? FontWeight.w800 : FontWeight.w700, color: head ? _mute : _ink)),
            )
        ],
      );

  Widget _timerBottomBar() => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _line))),
        child: Row(children: [
          Expanded(flex: 10, child: _barBtn('Stop Study', 'Stop timer', const Color(0xFFFDECEA), _redDk, _stopStudy)),
          const SizedBox(width: 8),
          Expanded(flex: 12, child: _barBtn('Save & Next', 'Next step', null, Colors.white, _saveNext)),
          const SizedBox(width: 8),
          Expanded(flex: 10, child: _barBtn('Reset Row', 'Clear cycles', const Color(0xFFEEF2F8), const Color(0xFF374151), _resetRow)),
        ]),
      );

  Widget _barBtn(String t, String sub, Color? bg, Color fg, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
              color: bg,
              gradient: bg == null ? const LinearGradient(colors: [_blue, _blueDk]) : null,
              borderRadius: BorderRadius.circular(10)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(children: [
              Text(t, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: fg)),
              Text(sub, maxLines: 1, style: TextStyle(fontSize: 9, color: fg.withValues(alpha: 0.75))),
            ]),
          ),
        ),
      );

  // ═════════════════════════ TAB 2 – Details ═════════════════════════════
  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _s.studyDate, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null) {
      setState(() => _s.studyDate = d);
      _persist();
    }
  }

  Future<void> _pickTime(bool start) async {
    final cur = (start ? _s.startTime : _s.endTime) ?? DateTime.now();
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(cur));
    if (t == null) return;
    final n = DateTime.now();
    final v = DateTime(n.year, n.month, n.day, t.hour, t.minute);
    setState(() => start ? _s.startTime = v : _s.endTime = v);
    _persist();
  }

  Widget _timeBox(String label, DateTime? v, bool start) => GestureDetector(
        onTap: () => _pickTime(start),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: const Color(0xFFF8FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 9.5, color: _mute)),
            Text(v == null ? '--:--' : DateFormat('hh:mm a').format(v),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
          ]),
        ),
      );

  Widget _detailsTab() => ListView(padding: const EdgeInsets.all(10), children: [
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Factory & production line'),
          _field('factory', 'Factory Name', onChanged: (v) => _s.factoryName = v),
          const SizedBox(height: 8),
          _pair(_field('buyer', 'Buyer', onChanged: (v) => _s.buyer = v), _field('style', 'Style', onChanged: (v) => _s.style = v)),
          const SizedBox(height: 8),
          _pair(_field('line', 'Line No', onChanged: (v) => _s.line = v, cap: TextCapitalization.characters),
              _field('unit', 'Unit / Floor', onChanged: (v) => _s.unit = v)),
          const SizedBox(height: 8),
          _pair(
            GestureDetector(
              onTap: _pickDate,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xFFF8FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Study Date', style: TextStyle(fontSize: 9.5, color: _mute)),
                      Text(DateFormat('MM/dd/yyyy').format(_s.studyDate),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
                    ]),
                  ),
                  const Icon(Icons.expand_more_rounded, color: _mute),
                ]),
              ),
            ),
            _field('studyBy', 'Study By', onChanged: (v) => _s.studyBy = v),
          ),
        ])),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Operation & operator details'),
          _pair(_field('operation', 'Operation Name', onChanged: (v) => _s.operation = v),
              _field('operator', 'Operator Name / ID', onChanged: (v) => _s.operatorName = v)),
        ])),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('SMV & target benchmarks'),
          _pair(
            _field('smv', 'SMV', type: const TextInputType.numberWithOptions(decimal: true), onChanged: (v) => _s.smv = double.tryParse(v)),
            _field('target', 'Previous / Target', type: const TextInputType.numberWithOptions(decimal: true), onChanged: (v) => _s.target = double.tryParse(v)),
          ),
        ])),
        _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Study duration & clock'),
          _pair(_timeBox('Start Time', _s.startTime, true), _timeBox('End Time', _s.endTime, false)),
          const SizedBox(height: 10),
          Row(children: [
            const Text('Total Study Duration', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _ink)),
            const Spacer(),
            Text('${_s.durationMinutes.toStringAsFixed(1)} minutes',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _blue)),
          ]),
        ])),
        _gradBtn('Save & Next  →', colors: const [_blue, _blueDk], onTap: () {
          if (_s.operation.trim().isEmpty) {
            _toast('Operation name is required');
            return;
          }
          FocusScope.of(context).unfocus();
          _persist();
          _toast('Study details saved successfully');
          _tabs.animateTo(2);
        }),
        const SizedBox(height: 16),
      ]);

  // ═════════════════════════ TAB 3 – Analysis ════════════════════════════
  Widget _kv(String k, String v, {String? sub, Color? vc}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF374151))),
              if (sub != null) Text(sub, style: const TextStyle(fontSize: 9.5, color: _mute)),
            ]),
          ),
          Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: vc ?? _blue)),
        ]),
      );

  Widget _analysisTab() {
    final c = StudyCalc(_s);
    final err = c.errorPct;
    final imp = c.improvementPct;
    final divider = const Divider(height: 1, color: Color(0xFFEEF2F8));
    final impTxt = imp == null ? null : '${imp >= 0 ? '+' : ''}${imp.toStringAsFixed(0)}% Imp';
    final impCol = (imp ?? 0) >= 0 ? _greenDk : _redDk;
    return ListView(padding: const EdgeInsets.all(10), children: [
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: _blue),
            const SizedBox(width: 5),
            const Expanded(
              child: Text('CAPACITY & PERFORMANCE SUMMARY',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, color: _blue)),
            ),
            if (impTxt != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                    color: impCol.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: impCol)),
                child: Text(impTxt, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: impCol)),
              ),
          ]),
          const SizedBox(height: 8),
          Text('Standard Capacity (SAM: ${c.standardMin.toStringAsFixed(2)}m)',
              style: const TextStyle(fontSize: 12.5, color: _mute, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(c.capacityPerHr.toStringAsFixed(1),
                style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _ink)),
            const SizedBox(width: 6),
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('pcs/Hr', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _mute)),
            ),
          ]),
        ]),
      ),
      _card(
        child: Column(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: _label('Detailed metric calculations'),
          ),
          Row(children: [
            const Text('Rating', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _mute)),
            const SizedBox(width: 8),
            _pctBox('rating', (v) => _s.rating = v ?? 100),
            const SizedBox(width: 12),
            const Text('% Allow', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _mute)),
            const SizedBox(width: 8),
            _pctBox('allowance', (v) => _s.allowance = v ?? 0),
            const SizedBox(width: 6),
            const Text('%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _mute)),
          ]),
          const SizedBox(height: 6),
          divider,
          _kv('Observed Cycle Time (Avg)', '${c.observedAvg.toStringAsFixed(1)} sec/cycle'),
          divider,
          _kv('Basic Time (Rating ${_s.rating.toStringAsFixed(0)}%)', '${c.basicTime.toStringAsFixed(1)} seconds', sub: '(Observed × Rating%)'),
          divider,
          _kv('Standard Time (SAM / SMV)', '${c.standardMin.toStringAsFixed(2)} minutes (${c.standardSec.toStringAsFixed(1)}s)',
              sub: '(Allow ${_s.allowance.toStringAsFixed(0)}%)'),
          divider,
          _kv('Capacity Target (3600 / SAM)', '${c.capacityPerHr.toStringAsFixed(1)} pcs/Hr'),
          divider,
          _kv('Improvement %', imp == null ? '—' : '${imp.toStringAsFixed(2)} %',
              vc: imp == null ? _mute : (imp >= 0 ? _greenDk : _redDk)),
          divider,
          _kv('Effective Time (Bundle+Bob)', '${c.effectiveTime.toStringAsFixed(1)} seconds'),
          divider,
          _kv('Non-Productive Delays', '${c.delayTime.toStringAsFixed(1)} seconds'),
          divider,
          _kv('Total Observed Time', '${c.totalObserved.toStringAsFixed(1)} seconds'),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
                color: (err ?? 0) > 5 ? const Color(0xFFFDECEA) : const Color(0xFFE6F6EC), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Icon((err ?? 0) > 5 ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
                  size: 17, color: (err ?? 0) > 5 ? _redDk : _greenDk),
              const SizedBox(width: 6),
              Text('Error % Tolerance',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: (err ?? 0) > 5 ? _redDk : _greenDk)),
              const Spacer(),
              Text(err == null ? '—' : '${err.toStringAsFixed(1)} %',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: (err ?? 0) > 5 ? _redDk : _greenDk)),
            ]),
          ),
        ]),
      ),
      GestureDetector(
        onTap: _showMatrix,
        child: _card(
          pad: const EdgeInsets.symmetric(vertical: 12),
          child: const Center(
              child: Text('≡  Show 20-Row Matrix', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _blue))),
        ),
      ),
      _gradBtn('AI Detailed Analysis', icon: Icons.auto_awesome_rounded, colors: const [_blueDk, Color(0xFF22D3EE)], onTap: _runAi),
      const SizedBox(height: 10),
      _gradBtn('Save & Next  →', colors: const [_blue, _blueDk], onTap: () {
        _persist();
        _tabs.animateTo(3);
      }),
      const SizedBox(height: 16),
    ]);
  }

  Widget _pctBox(String key, void Function(double?) set) => SizedBox(
        width: 62,
        height: 34,
        child: TextField(
          controller: _ctl(key, ''),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _ink),
          onChanged: (v) {
            set(double.tryParse(v));
            _persist();
            setState(() {});
          },
          decoration: _dec(null).copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6)),
        ),
      );

  Future<void> _runAi() async {
    final txt = await _svc.aiAnalysis(_s);
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.auto_awesome_rounded, color: _blue, size: 20),
          SizedBox(width: 8),
          Text('AI Detailed Analysis', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
        ]),
        content: SingleChildScrollView(child: Text(txt, style: const TextStyle(fontSize: 13, height: 1.45))),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );
  }

  void _showMatrix() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.85, maxChildSize: 0.95,
        builder: (_, sc) => Column(children: [
          const SizedBox(height: 10),
          Container(width: 40, height: 4, decoration: BoxDecoration(color: _line, borderRadius: BorderRadius.circular(2))),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('20-Row Matrix', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: _blue)),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: sc,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 12, headingRowHeight: 34, dataRowMinHeight: 30, dataRowMaxHeight: 32,
                  headingTextStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: _blue),
                  dataTextStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _ink),
                  columns: [
                    const DataColumn(label: Text('Row')),
                    for (var i = 1; i <= ProductionStudyConfig.cellsPerRow; i++) DataColumn(label: Text('C$i')),
                    const DataColumn(label: Text('Avg')),
                    const DataColumn(label: Text('Bundle')),
                    const DataColumn(label: Text('Bobbin')),
                    const DataColumn(label: Text('Delay')),
                  ],
                  rows: [
                    for (var i = 0; i < _s.rows.length; i++)
                      DataRow(cells: [
                        DataCell(Text('R${i + 1}')),
                        for (final v in _s.rows[i].cycles) DataCell(Text(v?.toStringAsFixed(1) ?? '–')),
                        DataCell(Text(_s.rows[i].avg?.toStringAsFixed(1) ?? '–')),
                        DataCell(Text(_s.rows[i].bundle?.toStringAsFixed(1) ?? '–')),
                        DataCell(Text(_s.rows[i].bobbin?.toStringAsFixed(1) ?? '–')),
                        DataCell(Text(_s.rows[i].delaySum == 0 ? '–' : _s.rows[i].delaySum.toStringAsFixed(1))),
                      ]),
                  ],
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ═════════════════════════ TAB 4 – Report ══════════════════════════════
  Widget _reportTab() {
    final c = StudyCalc(_s);
    return ListView(padding: const EdgeInsets.all(10), children: [
      _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _label('Hourly production post-study')),
          Text('Total: ${c.hourlyTotal} pcs', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF5A6B85))),
        ]),
        LayoutBuilder(builder: (_, bc) {
          final perRow = bc.maxWidth >= 480 ? 8 : 4;
          final w = (bc.maxWidth - 6.0 * (perRow - 1)) / perRow;
          return Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < ProductionStudyConfig.hours; i++)
            SizedBox(
              width: w.floorToDouble(),
              child: Padding(
                padding: EdgeInsets.zero,
                child: TextField(
                  controller: _ctl('hr$i', ''),
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  onChanged: (v) {
                    _s.hourly[i] = int.tryParse(v);
                    _persist();
                    setState(() {});
                  },
                  decoration: _dec('Hr ${i + 1}').copyWith(
                      labelStyle: const TextStyle(fontSize: 9, color: _mute),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9)),
                ),
              ),
            ),
          ]);
        }),
      ])),
      _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Legal signature authorizations'),
        LayoutBuilder(builder: (_, bc) {
          final cols = bc.maxWidth < 300 ? 2 : 3;
          return GridView.count(
            crossAxisCount: cols, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 6, crossAxisSpacing: 6,
            childAspectRatio: bc.maxWidth / cols / 70,
            children: [for (final r in ProductionStudyConfig.signatureRoles) _sigTile(r)],
          );
        }),
      ])),
      _card(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Field study remarks / action plan'),
        TextField(
          controller: _ctl('remarks', ''),
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(fontSize: 13),
          onChanged: (v) {
            _s.remarks = v;
            _persist();
          },
          decoration: _dec(null, hint: 'Write observations, machine status, rework bottlenecks, or IE action plan…'),
        ),
      ])),
      _gradBtn(_busy ? 'Preparing…' : 'Generate Report  →', icon: Icons.description_outlined, colors: const [_blue, _blueDk],
          dim: _busy, onTap: _generate),
      const SizedBox(height: 8),
      const Center(child: Text('OR EXPORT DIRECTLY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _mute))),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _outBtn('Export PDF', Icons.picture_as_pdf_outlined, _blue, () => _export('pdf'))),
        const SizedBox(width: 8),
        Expanded(child: _outBtn('Export Excel', Icons.grid_on_rounded, _greenDk, () => _export('csv'))),
      ]),
      const SizedBox(height: 8),
      _gradBtn('Share via WhatsApp', icon: Icons.share_rounded, colors: const [_green, _greenDk], dim: _busy, onTap: () => _export('share')),
      if (_pdf != null) ...[
        const SizedBox(height: 8),
        _outBtn('Download prepared PDF', Icons.download_rounded, _blue, () => _export('pdf', reuse: true)),
      ],
      const SizedBox(height: 10),
      Center(
        child: TextButton(
          onPressed: _newStudy,
          child: const Text('Start New Study', style: TextStyle(fontWeight: FontWeight.w800, color: _mute)),
        ),
      ),
      const SizedBox(height: 12),
    ]);
  }

  Widget _outBtn(String t, IconData i, Color col, VoidCallback onTap) => GestureDetector(
        onTap: _busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: col.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12), border: Border.all(color: col.withValues(alpha: 0.35))),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, size: 16, color: col),
            const SizedBox(width: 6),
            Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: col)),
          ]),
        ),
      );

  Widget _sigTile(String role) {
    final b64 = _s.signatures[role];
    return GestureDetector(
      onTap: () => _sign(role),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF3F8FF),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: b64 == null ? const Color(0xFF9DBBEA) : _green, width: 1.4),
        ),
        padding: const EdgeInsets.all(3),
        child: b64 == null
            ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.draw_outlined, size: 15, color: _blue),
                const SizedBox(height: 2),
                Text('Tap to Sign\n$role',
                    textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: _blue)),
              ])
            : Column(children: [
                Expanded(child: Image.memory(base64Decode(b64), fit: BoxFit.contain)),
                Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 8, color: _mute)),
              ]),
      ),
    );
  }

  Future<void> _sign(String role) async {
    final bytes = await showDialog<Uint8List?>(context: context, builder: (_) => _SignatureDialog(role: role));
    if (bytes == null) return;
    setState(() => _s.signatures[role] = base64Encode(bytes));
    _persist();
  }

  Future<void> _generate() async {
    setState(() => _busy = true);
    try {
      _pdf = await ProductionStudyExport.buildPdf(_s);
      _toast('Report ready');
    } catch (e) {
      _toast('Could not build report: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  String get _fileBase {
    final op = _s.operation.trim().isEmpty ? 'study' : _s.operation.trim().replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    return 'ProductionStudy_${op}_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}';
  }

  Future<void> _export(String kind, {bool reuse = false}) async {
    setState(() => _busy = true);
    try {
      final dir = await getTemporaryDirectory();
      late File f;
      if (kind == 'csv') {
        f = File('${dir.path}/$_fileBase.csv');
        await f.writeAsString(ProductionStudyExport.buildCsv(_s));
      } else {
        if (!reuse || _pdf == null) _pdf = await ProductionStudyExport.buildPdf(_s);
        f = File('${dir.path}/$_fileBase.pdf');
        await f.writeAsBytes(_pdf!);
      }
      final prefs = await SharedPreferences.getInstance();
      final err = await _svc.submitStudy(_s, companyId: prefs.getString('selected_company_id') ?? '5');
      if (err != null) _toast(err);
      await Share.shareXFiles([XFile(f.path)],
          text: kind == 'share'
              ? 'Production Study Sheet – ${_s.operation} (${_s.style})'
              : null);
    } catch (e) {
      _toast('Export failed: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _newStudy() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Start new study?', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
        content: const Text('All current readings, details and signatures will be cleared.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Start New')),
        ],
      ),
    );
    if (ok != true) return;
    _stop();
    _sw.reset();
    await _svc.clearDraft();
    setState(() {
      _s = ProductionStudy();
      _row = 0;
      _pending = null;
      _lapNo = 0;
      _lastMark = 0;
      _pdf = null;
      _state = _Sw.idle;
    });
    _syncControllers();
    _tabs.animateTo(0);
  }

  // ═════════════════════════ dialogs ═════════════════════════════════════
  void _showInfo() => showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('How it works', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          content: const Text(
              '1. Start the timer and press LAP after each cycle.\n'
              '2. Tap the slot (C1–C10), Bundle, Bobbin or a delay to save that lap.\n'
              '3. Double-tap a saved value to edit it.\n'
              '4. Save & Next moves to the following row (max 20).\n'
              '5. Fill Details, review Analysis, then sign and export in Report.',
              style: TextStyle(fontSize: 13, height: 1.5)),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Got it'))],
        ),
      );

  void _showSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(builder: (ctx, setM) {
        Widget row(String t, String sub, bool v, ValueChanged<bool> on) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _ink)),
                    const SizedBox(height: 2),
                    Text(sub, style: const TextStyle(fontSize: 11.5, color: _mute)),
                  ]),
                ),
                Switch(value: v, activeColor: Colors.white, activeTrackColor: _blue, onChanged: on),
              ]),
            );
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _line),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('STOPWATCH & AUDIO FEEDBACK',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, color: _blue, letterSpacing: 0.4)),
              const SizedBox(height: 6),
              row('Audio Beep', 'Sound feedback for Start, Lap, and Stop.', _beep, (v) async {
                setState(() => _beep = v);
                setM(() {});
                (await SharedPreferences.getInstance()).setBool('ps_audio_beep', v);
              }),
              const Divider(height: 1, color: Color(0xFFEEF2F8)),
              row('Haptic Vibration', 'Vibrate when a button is pressed.', _haptic, (v) async {
                setState(() => _haptic = v);
                setM(() {});
                (await SharedPreferences.getInstance()).setBool('ps_haptic', v);
                if (v) HapticFeedback.mediumImpact();
              }),
            ]),
          ),
        );
      }),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
//  Signature pad
// ═════════════════════════════════════════════════════════════════════════
class _SignatureDialog extends StatefulWidget {
  final String role;
  const _SignatureDialog({required this.role});
  @override
  State<_SignatureDialog> createState() => _SignatureDialogState();
}

class _SignatureDialogState extends State<_SignatureDialog> {
  final List<List<Offset>> _strokes = [];
  Size _size = const Size(300, 170);

  Future<Uint8List> _png() async {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawRect(Offset.zero & _size, Paint()..color = Colors.white);
    _SigPainter(_strokes).paint(canvas, _size);
    final img = await rec.endRecording().toImage(_size.width.toInt() * 2, _size.height.toInt() * 2);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    return bd!.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) {
    final sw = MediaQuery.of(context).size.width;
    final w = (sw - 110).clamp(180.0, 420.0);
    _size = Size(w, (w * 0.56).clamp(110.0, 240.0));
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Text('Sign here – ${widget.role}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
      content: GestureDetector(
        onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
        onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
        child: Container(
          width: _size.width,
          height: _size.height,
          decoration: BoxDecoration(color: const Color(0xFFEAF2FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: ClipRRect(borderRadius: BorderRadius.circular(10), child: CustomPaint(painter: _SigPainter(_strokes))),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => setState(_strokes.clear), child: const Text('Clear')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: _blue),
          onPressed: () async {
            if (_strokes.isEmpty) return;
            final b = await _png();
            if (context.mounted) Navigator.pop(context, b);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _SigPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  _SigPainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF111827)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawCircle(s.first, 1.4, p..style = PaintingStyle.fill);
        p.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final o in s.skip(1)) {
        path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SigPainter old) => true;
}