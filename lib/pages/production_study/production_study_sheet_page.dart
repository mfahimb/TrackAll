import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:cross_file/cross_file.dart'; // XFile (flutter pub add cross_file)
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trackall_app/services/production_study/production_study_export.dart';
import 'package:trackall_app/services/production_study/production_study_service.dart';
import 'operator_history_button.dart';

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
const _violet = Color(0xFF7C3AED);
const _indigo = Color(0xFF4F46E5);
const _teal   = Color(0xFF0D9488);
const _orange = Color(0xFFEA580C);
const _pink   = Color(0xFFDB2777);
const _sky    = Color(0xFF0EA5E9);
const _rose   = Color(0xFFF43F5E);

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

const _delayFg = <String, Color>{
  'Thread': Color(0xFFA855F7), 'Needle': Color(0xFFEC4899), 'Machine': Color(0xFF3B82F6), 'Waiting': Color(0xFFF59E0B),
  'Rework': Color(0xFFEF4444), 'Fatigue': Color(0xFF14B8A6), 'Others': Color(0xFF64748B),
};
const _delayBg = <String, Color>{
  'Thread': Color(0xFFF3E8FF), 'Needle': Color(0xFFFCE7F3), 'Machine': Color(0xFFDBEAFE), 'Waiting': Color(0xFFFEF3C7),
  'Rework': Color(0xFFFEE2E2), 'Fatigue': Color(0xFFCCFBF1), 'Others': Color(0xFFE2E8F0),
};
const _delayDk = <String, Color>{
  'Thread': Color(0xFF7E22CE), 'Needle': Color(0xFFBE185D), 'Machine': Color(0xFF1D4ED8), 'Waiting': Color(0xFFB45309),
  'Rework': Color(0xFFB91C1C), 'Fatigue': Color(0xFF0F766E), 'Others': Color(0xFF334155),
};

class ProductionStudySheetPage extends StatefulWidget {
  const ProductionStudySheetPage({super.key});
  @override
  State<ProductionStudySheetPage> createState() => _ProductionStudySheetPageState();
}

class _ProductionStudySheetPageState extends State<ProductionStudySheetPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _svc = ProductionStudyService();
  late final TabController _tabs;
  ProductionStudy _s = ProductionStudy();

  // stopwatch
  final Stopwatch _sw = Stopwatch();
  int _baseMs = 0; // elapsed time restored after an app restart
  int _tick = 0;
  int get _ms => _baseMs + _sw.elapsedMilliseconds;
  Timer? _ticker;
  _Sw _state = _Sw.idle;
  int _lastMark = 0;
  int _lapNo = 0;
  double? _pending;
  int _row = 0;

  final Map<String, TextEditingController> _c = {};
  bool _loading = true;
  Timer? _impDebounce;
  String _company = '';
  String _userId = '';
  bool _beep = true;
  bool _haptic = true;
  bool _busy = false;
  String _uploadError = '';
  Uint8List? _pdf;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabs = TabController(length: 4, vsync: this)..addListener(_onTab);
    _init();
  }

  Future<void> _init() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _beep = sp.getBool('ps_audio_beep') ?? true;
      _haptic = sp.getBool('ps_haptic') ?? true;
      _company = sp.getString('selected_company_id') ?? '';
      _userId = sp.getString('userId') ?? '';
    } catch (_) {}
    final d = await _svc.loadDraft();
    if (d != null) _s = d;
    if (_userId.isNotEmpty) _s.studyBy = _userId;
    final sess = await _svc.loadSession();
    _syncControllers();
    if (mounted) setState(() => _loading = false);
    final meaningful = _s.rows.any((r) => r.hasData) ||
        _s.operation.trim().isNotEmpty ||
        ((sess?['elapsedMs'] as num?) ?? 0) > 0;
    if (meaningful && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _offerResume(sess);
      });
    }
  }

  TextEditingController _ctl(String k, String v) =>
      _c.putIfAbsent(k, () => TextEditingController(text: v));

  String _numTxt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  void _syncControllers() {
    for (final e in {
      'operator': _s.operatorName, 'staffId': _s.operatorId, 'mobile': _s.mobile,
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
    WidgetsBinding.instance.removeObserver(this);
    _saveAll(); // last-chance save when leaving the page
    _ticker?.cancel();
    _debounce?.cancel();
    _impDebounce?.cancel();
    _tabs.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _persist() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _saveAll);
  }

  /// Saves the whole study + stopwatch state to the phone right now.
  Future<void> _saveAll() async {
    _debounce?.cancel();
    if (_state != _Sw.idle || _ms > 0) _s.runMsCur = _ms;
    final session = <String, dynamic>{
      'row': _row,
      'lapNo': _lapNo,
      'lastMark': _lastMark,
      'pending': _pending,
      'elapsedMs': _ms,
      'state': _state.name,
      'tab': _tabs.index,
      'savedAt': DateTime.now().toIso8601String(),
    };
    await _svc.saveDraft(_s);
    await _svc.saveSession(session);
  }

  void _onTab() {
    if (!mounted) return;
    setState(() {});
    if (_tabs.index == 2 && !_tabs.indexIsChanging) _loadImprovement();
  }

  // ── improvement % comes from the database (previous study of this operator) ──
  Future<void> _loadImprovement() async {
    final cap = StudyCalc(_s).capacityPerHr;
    final key = _s.operatorKey;
    if (key.isEmpty || _s.processId.isEmpty || cap <= 0) {
      if (_s.improvementPct != null) setState(() => _s.improvementPct = null);
      return;
    }
    try {
      final info = await _svc.fetchImprovement(
        company: _company,
        operatorKey: key,
        processId: _s.processId,
        capacity: cap,
        clientUid: _s.clientUid,
      );
      if (!mounted) return;
      setState(() {
        _s.improvementPct = info?.pct; // null = no previous record → hidden
        _s.improvementPrev = info?.prevDate ?? '';
      });
    } catch (_) {
      // offline: keep whatever was known before
    }
  }

  // ── upload to the Oracle database ──
  Future<bool> _uploadStudy(String stage) async {
    final res = await _svc.uploadStudy(_s, company: _company, stage: stage);
    _uploadError = res.ok ? '' : res.message;
    if (!mounted) return res.ok;
    if (res.ok) {
      setState(() {
        _s.serverStudyId = res.studyId;
        _s.uploadedStage = stage;
        _s.improvementPct = res.improvement;
        _s.improvementPrev = res.improvement == null ? '' : (res.prevDate ?? '');
      });
      _persist();
      _toast(stage == 'REPORTED' ? 'Report saved to server' : 'Study saved to server');
    } else {
      _toast('Upload failed – kept on this phone');
    }
    return res.ok;
  }

  Future<void> _analysisNext() async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    var ok = await _uploadStudy('ANALYSIS');
    while (!ok && mounted) {
      final retry = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          title: const Text('Could not upload', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          content: SingleChildScrollView(
            child: Text('Your study is safe on this phone.\n\nError: $_uploadError',
                style: const TextStyle(fontSize: 13, height: 1.45)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continue')),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _blue),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Retry')),
          ],
        ),
      );
      if (retry != true) break;
      ok = await _uploadStudy('ANALYSIS');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _persist();
    _tabs.animateTo(3);
  }

   Widget _uploadBanner() {
    final done = _s.uploadedStage == 'REPORTED';
    final col = done ? _greenDk : _amberDk;
    final text = done
        ? 'Report saved on server (ID ${_s.serverStudyId ?? '-'})'
        : (_s.uploadedStage == 'ANALYSIS'
            ? 'Analysis saved on server. Hourly output, signatures & remarks not uploaded yet.'
            : 'Not uploaded to the server yet.');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
          color: col.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: col.withValues(alpha: 0.4))),
      child: Row(children: [
        Icon(done ? Icons.cloud_done_rounded : Icons.cloud_upload_outlined, size: 18, color: col),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: col))),
        if (!done)
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    await _uploadStudy('REPORTED');
                    if (mounted) setState(() => _busy = false);
                  },
            child: Text('Upload', style: TextStyle(fontWeight: FontWeight.w900, color: col)),
          )
        else
          const SizedBox(height: 40),
      ]),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _saveAll();
  }

  String _ago(Duration d) {
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} day(s) ago';
  }

  Future<void> _offerResume(Map<String, dynamic>? sess) async {
    final saved = DateTime.tryParse((sess?['savedAt'] ?? '').toString());
    final rows = _s.rows.where((r) => r.hasData).length;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Row(children: [
          Icon(Icons.restore_rounded, color: _blue, size: 22),
          SizedBox(width: 8),
          Expanded(child: Text('Unfinished study found', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900))),
        ]),
        content: Text(
          'Operation: ${_s.operation.trim().isEmpty ? '—' : _s.operation}\n'
          '$rows row(s) recorded'
          '${saved == null ? '' : ' · saved ${_ago(DateTime.now().difference(saved))}'}.\n\n'
          'Resume where you left off?',
          style: const TextStyle(fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Discard', style: TextStyle(color: _red))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _blue),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Resume')),
        ],
      ),
    );
    if (!mounted) return;
    if (ok == true) {
      setState(() {
        _row = ((sess?['row'] as num?)?.toInt() ?? 0).clamp(0, ProductionStudyConfig.maxRows - 1);
        _lapNo = (sess?['lapNo'] as num?)?.toInt() ?? 0;
        _lastMark = (sess?['lastMark'] as num?)?.toInt() ?? 0;
        _pending = (sess?['pending'] as num?)?.toDouble();
        _baseMs = (sess?['elapsedMs'] as num?)?.toInt() ?? 0;
        _sw.reset();
        final st = (sess?['state'] ?? 'idle').toString();
        _state = (st == 'running' || st == 'paused')
            ? _Sw.paused
            : (st == 'stopped' ? _Sw.stopped : _Sw.idle);
      });
      final tab = ((sess?['tab'] as num?)?.toInt() ?? 0).clamp(0, 3);
      _tabs.index = tab;
      _toast(_state == _Sw.paused ? 'Study restored – press START to continue' : 'Study restored');
    } else {
      await _svc.clearDraft();
      setState(() {
        _s = ProductionStudy()..studyBy = _userId;
        _row = 0; _lapNo = 0; _lastMark = 0; _pending = null; _baseMs = 0;
        _state = _Sw.idle;
      });
      _syncControllers();
    }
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
    final ms = _ms;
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
    if (_missingDetails.isNotEmpty) {
      _toast('Required: ${_missingDetails.join(', ')}');
      _tabs.animateTo(0);
      return;
    }
    if (_state == _Sw.stopped || _state == _Sw.idle && _ms > 0) {
      _s.runMsDone += _s.runMsCur; // keep earlier runs in the total
      _s.runMsCur = 0;
      _sw.reset();
      _baseMs = 0;
      _lastMark = 0;
      _lapNo = 0;
    }
    _s.startTime ??= DateTime.now();
    _sw.start();
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      if (++_tick % 50 == 0) _saveAll(); // heartbeat every 5 s while running
      _s.runMsCur = _ms;
      setState(() {});
    });
    _fx(sound: true);
    setState(() => _state = _Sw.running);
    _saveAll();
  }

  void _push() {
    if (_state != _Sw.running) return;
    _sw.stop();
    _s.runMsCur = _ms;
    _fx();
    setState(() => _state = _Sw.paused);
    _saveAll();
  }

  void _stop() {
    if (_state == _Sw.idle || _state == _Sw.stopped) return;
    _sw.stop();
    _s.runMsCur = _ms;
    _ticker?.cancel();
    _s.endTime = DateTime.now();
    _fx(sound: true, strong: true);
    _saveAll();
    setState(() => _state = _Sw.stopped);
  }

  void _lap() {
    if (_state != _Sw.running) return;
    final now = _ms;
    _pending = (now - _lastMark) / 1000.0;
    _lastMark = now;
    _lapNo++;
    _fx(sound: true, strong: true);
    setState(() {});
    _saveAll();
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
    _saveAll();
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

  /// Step 1 must be filled before the timer can be used.
  List<String> get _missingDetails => [
        if (_s.buyerId.isEmpty) 'Buyer',
        if (_s.style.isEmpty) 'Style',
        if (_s.unitId.isEmpty) 'Unit / Floor',
        if (_s.lineId.isEmpty) 'Line No',
        if (_s.processId.isEmpty) 'Operation',
        if (_s.operatorName.trim().isEmpty) 'Operator Name',
        if (!_s.operatorScanned && _s.mobile.replaceAll(RegExp(r'\D'), '').length < 10) 'Mobile No',
      ];

  void _goTab(int i) {
    if (i != 0 && _missingDetails.isNotEmpty) {
      _toast('Required: ${_missingDetails.join(', ')}');
      _tabs.animateTo(0);
      return;
    }
    FocusScope.of(context).unfocus();
    _tabs.animateTo(i);
  }

  Future<void> _stopStudy() async {
    final had = _s.rows.any((r) => r.filled > 0);
    _stop();
    if (had) {
      _toast('Study stopped – enter SMV & target in Analysis');
      _tabs.animateTo(2);
    }
  }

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
                    children: [_detailsTab(), _timerTab(), _analysisTab(), _reportTab()],
                  )),
                ),
                if (_tabs.index == 1) _cap(_timerBottomBar()),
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
          gradient: LinearGradient(colors: [_blue, Color(0xFF5B5BE0), Color(0xFF9333EA)], begin: Alignment.centerLeft, end: Alignment.centerRight),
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
              Text('Measure · Analyze · Improve', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFFDE68A))),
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

  static const _tabColors = <List<Color>>[
    [_teal, Color(0xFF2DD4BF)],
    [_blue, Color(0xFF4F8DF5)],
    [_orange, Color(0xFFFB923C)],
    [_violet, Color(0xFFA78BFA)],
  ];

  Widget _tabBar() {
    const icons = [Icons.assignment_outlined, Icons.timer_outlined, Icons.bar_chart_rounded, Icons.description_outlined];
    const names = ['1 Details', '2 Timer', '3 Analysis', '4 Report'];
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
      child: Row(children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => _goTab(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  gradient: _tabs.index == i ? LinearGradient(colors: _tabColors[i]) : null,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icons[i], size: 19, color: _tabs.index == i ? Colors.white : _tabColors[i][0].withValues(alpha: 0.75)),
                  const SizedBox(height: 2),
                  Text(names[i],
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _tabs.index == i ? Colors.white : _mute)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  // ─────────────────────────── shared widgets ────────────────────────────
  Widget _card({required Widget child, EdgeInsets? pad, Color accent = _blue, Gradient? grad, bool strip = true}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: grad == null ? Colors.white : null,
          gradient: grad,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 6, offset: const Offset(0, 2))],
        ),
        child: Stack(children: [
          Padding(
            padding: (pad ?? const EdgeInsets.all(12)).add(EdgeInsets.only(left: strip ? 4 : 0)),
            child: child,
          ),
          if (strip) Positioned(left: 0, top: 0, bottom: 0, width: 4, child: ColoredBox(color: accent)),
        ]),
      );

  Widget _label(String t, {Color color = _blue, IconData? icon}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null)
            Container(
              width: 20, height: 20,
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7)),
              child: Icon(icon, size: 12, color: Colors.white),
            ),
          Flexible(
            child: Text(t.toUpperCase(),
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color, letterSpacing: 0.6)),
          ),
        ]),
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
      {TextInputType type = TextInputType.text, required ValueChanged<String> onChanged, TextCapitalization cap = TextCapitalization.words,
      List<TextInputFormatter>? fmt, Widget? suffix, Color lc = _mute}) {
    return TextField(
      controller: _ctl(key, ''),
      keyboardType: type,
      textCapitalization: cap,
      inputFormatters: fmt,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ink),
      onChanged: (v) {
        onChanged(v);
        _persist();
        setState(() {});
      },
      decoration: _dec(label, lc: lc).copyWith(suffixIcon: suffix),
    );
  }

  InputDecoration _dec(String? label, {String? hint, Color lc = _mute}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFF8FAFD),
        labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: lc),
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
        strip: false,
        grad: const LinearGradient(colors: [Color(0xFFEEF4FF), Color(0xFFF3EDFF)]),
        child: Column(children: [
          Row(children: [
            Icon(Icons.circle, size: 9, color: statusColor),
            const SizedBox(width: 5),
            Text(statusText, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: statusColor)),
            const Spacer(),
            Flexible(child: Text(subText, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: _mute))),
          ]),
          const SizedBox(height: 8),
          ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [_blue, _violet]).createShader(r),
            child: Text(_elapsed,
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 1,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
                color: _pending != null ? const Color(0xFFDCFCE7) : Colors.white.withValues(alpha: 0.7),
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
              ? _gradBtn('LAP', icon: Icons.timer_outlined, colors: const [_blue, _indigo], onTap: _lap)
              : _gradBtn('START', icon: Icons.play_arrow_rounded, colors: const [_blue, _indigo], onTap: _start),
        ),
        const SizedBox(width: 8),
        Expanded(child: _gradBtn('PUSH', icon: Icons.pause_rounded, colors: const [_amber, _orange], onTap: _push, dim: !running)),
        const SizedBox(width: 8),
        Expanded(
            child: _gradBtn('STOP', icon: Icons.stop_rounded, colors: const [_rose, _redDk], onTap: _stop,
                dim: _state == _Sw.idle || _state == _Sw.stopped)),
      ]),
      const SizedBox(height: 10),
      _rowSelector(),
      const SizedBox(height: 10),
      _card(
        accent: _blue,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Process time (C1 – C10)', icon: Icons.timer_outlined),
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
        accent: _green,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Effective time (bundle & bobbin)', color: _green, icon: Icons.layers_outlined),
          Row(children: [
            Expanded(child: _effPill('Bundle', Icons.layers_outlined, _green, _greenDk, const Color(0xFFDCFCE7), _s.rows.where((r) => r.bundle != null).length,
                _assignBundle, () => _editValue('Bundle R${_row + 1}', _cur.bundle, (v) => _cur.bundle = v))),
            const SizedBox(width: 8),
            Expanded(child: _effPill('Bobbin', Icons.album_outlined, _teal, const Color(0xFF0F766E), const Color(0xFFCCFBF1), _s.rows.where((r) => r.bobbin != null).length,
                _assignBobbin, () => _editValue('Bobbin R${_row + 1}', _cur.bobbin, (v) => _cur.bobbin = v))),
          ]),
          _effTable(),
        ]),
      ),
      _card(
        accent: _orange,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Non-effective delays & downtime', color: _orange, icon: Icons.warning_amber_rounded),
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
                  gradient: on ? const LinearGradient(colors: [_blue, _violet]) : null,
                  color: on ? null : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: on ? _blue : (_s.rows[i].isFull ? const Color(0xFF86EFAC) : const Color(0xFFDBE3EF))),
                ),
                child: Text(_s.rows[i].isFull ? 'R${i + 1} ✓' : (n > 0 ? 'R${i + 1} ($n)' : 'R${i + 1}'),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800,
                        color: on ? Colors.white : (_s.rows[i].isFull ? _green : const Color(0xFF5A6B85)))),
              ),
            );
          },
        ),
      );

  Widget _cell(int i) {
    final v = _cur.cycles[i];
    Color bg = const Color(0xFFEAF1FD), bd = const Color(0xFFC9D8F3);
    Color lab = const Color(0xFF475569), val = const Color(0xFF94A3B8);
    if (v != null) {
      bg = _blue; bd = _blue; lab = Colors.white70; val = Colors.white;
    }
    return GestureDetector(
      onTap: () => v != null ? null : _assignCell(i),
      onDoubleTap: v != null ? () => _editValue('C${i + 1}', v, (x) => _cur.cycles[i] = x) : null,
      child: Container(
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: bd, width: 1.2)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('C${i + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: lab)),
          Text(v != null ? v.toStringAsFixed(1) : '--',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: val)),
        ]),
      ),
    );
  }

  Widget _effPill(String label, IconData icon, Color bd, Color fg, Color bgc, int count, VoidCallback onTap, VoidCallback onDouble) => GestureDetector(
        onTap: onTap,
        onDoubleTap: onDouble,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
              color: bgc, borderRadius: BorderRadius.circular(10), border: Border.all(color: bd, width: 1.4)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(count > 0 ? '$label ($count)' : label,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: fg)),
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
            color: _delayBg[k], borderRadius: BorderRadius.circular(10), border: Border.all(color: _delayFg[k]!, width: 1.3)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(_delayIcons[k], size: 14, color: _delayDk[k]),
          const SizedBox(width: 5),
          Text(n > 0 ? '$k ($n)' : k, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _delayDk[k])),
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
          Expanded(flex: 10, child: _barBtn('Stop Study', 'Stop timer', const [_rose, _redDk], _stopStudy)),
          const SizedBox(width: 8),
          Expanded(flex: 12, child: _barBtn('Save & Next', 'Next step', const [_blue, _indigo], _saveNext)),
          const SizedBox(width: 8),
          Expanded(flex: 10, child: _barBtn('Reset Row', 'Clear cycles', const [Color(0xFF64748B), Color(0xFF475569)], _resetRow)),
        ]),
      );

  Widget _barBtn(String t, String sub, List<Color> cols, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
              gradient: LinearGradient(colors: cols),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [BoxShadow(color: cols.first.withValues(alpha: 0.3), blurRadius: 6, offset: const Offset(0, 2))]),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(children: [
              Text(t, maxLines: 1, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.white)),
              Text(sub, maxLines: 1, style: const TextStyle(fontSize: 9, color: Colors.white70)),
            ]),
          ),
        ),
      );

  // ═════════════════════════ TAB 2 – Details ═════════════════════════════
  Future<void> _pickTime(bool start) async {
    final cur = (start ? _s.startTime : _s.endTime) ?? DateTime.now();
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(cur));
    if (t == null) return;
    final n = DateTime.now();
    final v = DateTime(n.year, n.month, n.day, t.hour, t.minute);
    setState(() => start ? _s.startTime = v : _s.endTime = v);
    _persist();
  }

  Widget _timeBox(String label, DateTime? v, bool start, {Color lc = _mute}) => GestureDetector(
        onTap: () => _pickTime(start),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: const Color(0xFFF8FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: lc)),
            Text(v == null ? '--:--' : DateFormat('hh:mm a').format(v),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
          ]),
        ),
      );

  Future<void> _scanOperator() async {
    FocusScope.of(context).unfocus();
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ScanIdSheet(),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    _toast('Looking up operator…');
    final info = await _svc.lookupOperator(code.trim());
    if (!mounted) return;
    final id = info?.id.isNotEmpty == true ? info!.id : code.trim();
    final name = info?.name ?? '';
    _s.operatorScanned = name.isNotEmpty; // scanned + found → mobile not needed
    if (name.isNotEmpty) {
      _c['operator']?.text = name;
      _s.operatorName = name;
    }
    _c['staffId']?.text = id;
    _s.operatorId = id;
    if (info != null && info.mobile.isNotEmpty) {
      _c['mobile']?.text = info.mobile;
      _s.mobile = info.mobile;
    }
    _persist();
    setState(() {});
    _toast(name.isNotEmpty ? 'Operator: $name ($id)' : 'Staff ID filled – enter name manually');
  }

  // ── searchable select-only dropdown ───────────────────────────────────
  Future<PickItem?> _openPicker(String title, Future<List<PickItem>> Function() loader, String selected) =>
      showModalBottomSheet<PickItem>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _PickerSheet(title: title, loader: loader, selectedId: selected),
      );

  Widget _pickField(String label, String value, Color lc, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
          decoration: BoxDecoration(color: const Color(0xFFF8FAFD), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: lc)),
                Text(value.isEmpty ? 'Select' : value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: value.isEmpty ? _mute : _ink)),
              ]),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: lc, size: 24),
          ]),
        ),
      );

  Widget _roField(String label, String value, Color lc) => Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
        decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(10), border: Border.all(color: _line)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: lc)),
              Text(value.isEmpty ? '—' : value,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
            ]),
          ),
          const Icon(Icons.lock_outline_rounded, size: 14, color: _mute),
        ]),
      );

  Future<void> _pickBuyer() async {
    final it = await _openPicker('Select Buyer', () => _svc.fetchBuyers(_company), _s.buyerId);
    if (it == null) return;
    setState(() {
      if (it.id != _s.buyerId) _s.style = ''; // style depends on buyer
      _s.buyerId = it.id;
      _s.buyer = it.label;
    });
    _persist();
  }

  Future<void> _pickStyle() async {
    if (_s.buyerId.isEmpty) return _toast('Select Buyer first');
    final it = await _openPicker('Select Style', () => _svc.fetchStyles(_s.buyerId), _s.style);
    if (it == null) return;
    setState(() => _s.style = it.label);
    _persist();
  }

  Future<void> _pickUnit() async {
    final it = await _openPicker('Select Unit / Floor', () => _svc.fetchUnits(_company), _s.unitId);
    if (it == null) return;
    setState(() {
      if (it.id != _s.unitId) {
        _s.line = '';
        _s.lineId = '';
      }
      _s.unitId = it.id;
      _s.unit = it.label;
    });
    _persist();
  }

  Future<void> _pickLine() async {
    if (_s.unitId.isEmpty) return _toast('Select Unit / Floor first');
    final it = await _openPicker('Select Line', () => _svc.fetchLines(_company, _s.unitId), _s.lineId);
    if (it == null) return;
    setState(() {
      _s.lineId = it.id;
      _s.line = it.label;
    });
    _persist();
  }

  Future<void> _pickProcess() async {
    final it = await _openPicker('Select Operation', () => _svc.fetchProcesses(_company), _s.processId);
    if (it == null) return;
    setState(() {
      _s.processId = it.id;
      _s.operation = it.label;
      _s.smv = it.smv; // SMV comes from the process
    });
    _persist();
  }

  Widget _detailsTab() => ListView(padding: const EdgeInsets.all(10), children: [
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
              color: const Color(0xFFE6FFFA), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFF99F6E4))),
          child: const Row(children: [
            Icon(Icons.info_outline_rounded, size: 16, color: _teal),
            SizedBox(width: 8),
            Expanded(
              child: Text('Step 1 of 4 – select buyer, style, unit, line & operation, then add the operator. SMV & target come after the timer.',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E))),
            ),
          ]),
        ),
        _card(accent: _blue, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Buyer & production line', color: _blue, icon: Icons.factory_outlined),
          _pair(_pickField('Buyer', _s.buyer, _blue, _pickBuyer), _pickField('Style', _s.style, _blue, _pickStyle)),
          const SizedBox(height: 8),
          _pair(_pickField('Unit / Floor', _s.unit, _blue, _pickUnit), _pickField('Line No', _s.line, _blue, _pickLine)),
          const SizedBox(height: 8),
          _pair(_roField('Study Date', DateFormat('dd MMM yyyy').format(_s.studyDate), _blue),
              _roField('Study By', _s.studyBy, _blue)),
        ])),
        _card(accent: _teal, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Operation & operator details', color: _teal, icon: Icons.badge_outlined),
          _pair(
            _pickField('Operation Name', _s.operation, _teal, _pickProcess),
            _field(lc: _teal, 'operator', 'Operator Name', onChanged: (v) {
              _s.operatorName = v;
              _s.operatorScanned = false;
            }),
          ),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              flex: 11,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: _field(lc: _teal, 'staffId', 'Staff ID', cap: TextCapitalization.characters, onChanged: (v) {
                    _s.operatorId = v.trim();
                    _s.operatorScanned = false;
                  }),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: _scanOperator,
                  child: Container(
                    width: 44, height: 44,
                    decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [_teal, Color(0xFF14B8A6)]),
                        borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.qr_code_scanner_rounded, size: 22, color: Colors.white),
                  ),
                ),
              ]),
            ),
            if (!_s.operatorScanned) ...[
              const SizedBox(width: 8),
              Expanded(
                flex: 10,
                child: _field(lc: _teal, 'mobile', 'Mobile No *', type: TextInputType.phone, cap: TextCapitalization.none,
                    fmt: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\- ]'))],
                    onChanged: (v) => _s.mobile = v),
              ),
            ],
          ]),
          if (_s.operatorScanned)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Icons.verified_rounded, size: 15, color: _green),
                SizedBox(width: 5),
                Expanded(
                  child: Text('Operator verified by ID scan – mobile no. not needed',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _greenDk)),
                ),
              ]),
            ),
        ])),
        _gradBtn('Save & Start Timer  →', colors: const [_blue, _indigo], onTap: () {
          if (_missingDetails.isNotEmpty) {
            _toast('Required: ${_missingDetails.join(', ')}');
            return;
          }
          FocusScope.of(context).unfocus();
          _persist();
          _toast('Details saved – start the timer');
          _tabs.animateTo(1);
        }),
        const SizedBox(height: 16),
      ]);

  // ═════════════════════════ TAB 3 – Analysis ════════════════════════════
  Widget _tile(String k, String v, Color c, IconData ic, double w, {String? sub}) => SizedBox(
        width: w,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: _line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(height: 3, color: c),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(ic, size: 13, color: c),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(k, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _mute)),
                  ),
                ]),
                const SizedBox(height: 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(v, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c)),
                ),
                if (sub != null) Text(sub, style: const TextStyle(fontSize: 9, color: _mute)),
              ]),
            ),
          ]),
        ),
      );

  List<Widget> _benchCards() => [
        _card(accent: _orange, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('SMV & target benchmarks', color: _orange, icon: Icons.flag_outlined),
          _pair(
            _roField('SMV (from process)', _s.smv == null ? '' : _s.smv!.toStringAsFixed(2), _orange),
            _roField('Target (pcs in run time)', _s.target == null ? '' : '${_s.target!.round()} pcs', _orange),
          ),
          const SizedBox(height: 6),
          Text(
              _s.smv == null
                  ? 'Select an operation to get the SMV.'
                  : 'Target = timer run time ÷ SMV  →  ${_s.runMinutes.toStringAsFixed(1)} min ÷ ${_s.smv!.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 10, color: _mute)),
        ])),
        _card(accent: _violet, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Study duration & clock', color: _violet, icon: Icons.schedule_rounded),
          _pair(_timeBox(lc: _violet, 'Start Time', _s.startTime, true), _timeBox(lc: _violet, 'End Time', _s.endTime, false)),
          const SizedBox(height: 10),
          Row(children: [
            const Text('Total Study Duration', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _ink)),
            const Spacer(),
            Text('${_s.durationMinutes.toStringAsFixed(1)} minutes',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _violet)),
          ]),
        ])),
      ];

  Widget _analysisTab() {
    final c = StudyCalc(_s);
    final err = c.errorPct;
    final imp = c.improvementPct;
    final impTxt = imp == null ? null : '${imp >= 0 ? '+' : ''}${imp.toStringAsFixed(0)}% Imp';
    final impCol = (imp ?? 0) >= 0 ? _green : _red;
    final bad = (err ?? 0) > 5;
    return ListView(padding: const EdgeInsets.all(10), children: [
      ..._benchCards(),
      _card(
        strip: false,
        grad: const LinearGradient(colors: [_blue, _sky, Color(0xFF22D3EE)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.speed_rounded, size: 15, color: Colors.white),
            const SizedBox(width: 5),
            const Expanded(
              child: Text('CAPACITY & PERFORMANCE SUMMARY',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, color: Colors.white)),
            ),
            if (impTxt != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                child: Text(impTxt, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: impCol)),
              ),
          ]),
          const SizedBox(height: 8),
          Text('Standard Capacity (SAM: ${c.standardMin.toStringAsFixed(2)}m)',
              style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(c.capacityPerHr.toStringAsFixed(1),
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, color: Colors.white)),
            const SizedBox(width: 6),
            const Padding(
              padding: EdgeInsets.only(bottom: 7),
              child: Text('pcs/Hr', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white70)),
            ),
          ]),
        ]),
      ),
      _card(
        accent: _orange,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _label('Detailed metric calculations', color: _orange, icon: Icons.tune_rounded),
          Row(children: [
            const Text('Rating', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _blue)),
            const SizedBox(width: 8),
            _pctBox('rating', (v) => _s.rating = v ?? 100),
            const SizedBox(width: 12),
            const Text('% Allow', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _violet)),
            const SizedBox(width: 8),
            _pctBox('allowance', (v) => _s.allowance = v ?? 0),
            const SizedBox(width: 6),
            const Text('%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _violet)),
          ]),
        ]),
      ),
      LayoutBuilder(builder: (_, bc) {
        final w = ((bc.maxWidth - 8) / 2).floorToDouble();
        return Wrap(spacing: 8, runSpacing: 8, children: [
          _tile('Observed Cycle Time (Avg)', '${c.observedAvg.toStringAsFixed(1)} sec/cycle', _blue, Icons.timer_outlined, w),
          _tile('Basic Time (Rating ${_s.rating.toStringAsFixed(0)}%)', '${c.basicTime.toStringAsFixed(1)} seconds', _teal, Icons.hourglass_bottom_rounded, w),
          _tile('Standard Time (SAM / SMV)', '${c.standardMin.toStringAsFixed(2)} min (${c.standardSec.toStringAsFixed(1)}s)', _violet, Icons.av_timer_rounded, w,
              sub: 'Allow ${_s.allowance.toStringAsFixed(0)}%'),
          _tile('Capacity Target (3600 / SAM)', '${c.capacityPerHr.toStringAsFixed(1)} pcs/Hr', _green, Icons.speed_rounded, w),
          if (imp != null) // only when the database found a previous study of this operator
            _tile('Improvement %', '${imp.toStringAsFixed(2)} %', imp >= 0 ? _green : _red, Icons.trending_up_rounded, w,
                sub: _s.improvementPrev.isEmpty ? null : 'vs study on ${_s.improvementPrev}'),
          _tile('Effective Time (Bundle+Bob)', '${c.effectiveTime.toStringAsFixed(1)} seconds', _sky, Icons.layers_outlined, w),
          _tile('Non-Productive Delays', '${c.delayTime.toStringAsFixed(1)} seconds', _orange, Icons.warning_amber_rounded, w),
          _tile('Total Observed Time', '${c.totalObserved.toStringAsFixed(1)} seconds', _indigo, Icons.functions_rounded, w),
        ]);
      }),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
            color: bad ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: bad ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC))),
        child: Row(children: [
          Icon(bad ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded, size: 18, color: bad ? _redDk : _greenDk),
          const SizedBox(width: 6),
          Text('Error % Tolerance',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: bad ? _redDk : _greenDk)),
          const Spacer(),
          Text(err == null ? '—' : '${err.toStringAsFixed(1)} %',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: bad ? _redDk : _greenDk)),
        ]),
      ),
      const SizedBox(height: 10),
      GestureDetector(
        onTap: _showMatrix,
        child: _card(
          strip: false,
          pad: const EdgeInsets.symmetric(vertical: 12),
          child: const Center(
              child: Text('≡  Show 20-Row Matrix', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: _indigo))),
        ),
      ),
      _gradBtn('AI Detailed Analysis', icon: Icons.auto_awesome_rounded, colors: const [_indigo, _sky, Color(0xFF22D3EE)], onTap: _runAi),
      const SizedBox(height: 10),
      _gradBtn(_busy ? 'Saving…' : 'Save & Next  →', colors: const [_blue, _indigo], dim: _busy, onTap: _analysisNext),
      const SizedBox(height: 16),
    ]);
  }

  Widget _pctBox(String key, void Function(double?) set) => SizedBox(
        width: 62,
        height: 34,
        child: TextField(
          controller: _ctl(key, key == 'rating' ? _numTxt(_s.rating) : _numTxt(_s.allowance)),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: _ink),
          onChanged: (v) {
            set(double.tryParse(v));
            _persist();
            setState(() {});
            _impDebounce?.cancel();
            _impDebounce = Timer(const Duration(milliseconds: 700), _loadImprovement);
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
      _card(accent: _sky, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _label('Hourly production post-study', color: _sky, icon: Icons.schedule_rounded)),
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
      _card(accent: _violet, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Legal signature authorizations', color: _violet, icon: Icons.draw_outlined),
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
      _card(accent: _orange, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label('Field study remarks / action plan', color: _orange, icon: Icons.edit_note_rounded),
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
      OperatorHistoryButton(key: ValueKey(_s.operatorKey), study: _s, company: _company),
      _uploadBanner(),
      _gradBtn(_busy ? 'Preparing…' : 'Generate Report  →', icon: Icons.description_outlined, colors: const [_blue, _blueDk],
          dim: _busy, onTap: _generate),
      const SizedBox(height: 8),
      const Center(child: Text('OR EXPORT DIRECTLY', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _mute))),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _outBtn('Export PDF', Icons.picture_as_pdf_outlined, _rose, () => _export('pdf'))),
        const SizedBox(width: 8),
        Expanded(child: _outBtn('Export Excel', Icons.grid_on_rounded, _greenDk, () => _export('xlsx'))),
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
    final sc = const [_blue, _teal, _orange, _violet, _pink, _green][ProductionStudyConfig.signatureRoles.indexOf(role) % 6];
    return GestureDetector(
      onTap: () => _sign(role),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF3F8FF),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: b64 == null ? sc : _green, width: 1.4),
        ),
        padding: const EdgeInsets.all(3),
        child: b64 == null
            ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.draw_outlined, size: 15, color: sc),
                const SizedBox(height: 2),
                Text('Tap to Sign\n$role',
                    textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: sc)),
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
      await _uploadStudy('REPORTED');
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

  /// pdf / xlsx  -> saved to the phone ("Save as" dialog, choose Downloads)
  /// share       -> system share sheet (WhatsApp etc.)
  Future<void> _export(String kind, {bool reuse = false}) async {
    setState(() => _busy = true);
    try {
      await _uploadStudy('REPORTED');

      late Uint8List bytes;
      late String name;
      if (kind == 'xlsx') {
        bytes = ProductionStudyExport.buildXlsx(_s);
        name = '$_fileBase.xlsx';
      } else {
        if (!reuse || _pdf == null) _pdf = await ProductionStudyExport.buildPdf(_s);
        bytes = _pdf!;
        name = '$_fileBase.pdf';
      }

      if (kind == 'share') {
        await _shareBytes(name, bytes, 'Production Study Sheet – ${_s.operation} (${_s.style})');
      } else {
        await _saveToDevice(name, bytes);
      }
    } catch (e) {
      _toast('Export failed: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _shareBytes(String name, Uint8List bytes, String? text) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: text));
  }

  Future<void> _saveToDevice(String name, Uint8List bytes) async {
    try {
      // file_picker 13: static API, returns the saved location (null = cancelled)
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save $name',
        fileName: name,
        bytes: bytes,
      );
      _toast(saved == null ? 'Save cancelled' : 'Saved: $name');
    } catch (e) {
      // very old file_picker / no save dialog: fall back to the share sheet
      await _shareBytes(name, bytes, null);
      _toast('Pick "Save to device" in the share sheet');
    }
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
    _baseMs = 0;
    await _svc.clearDraft();
    setState(() {
      _s = ProductionStudy()..studyBy = _userId;
      _row = 0;
      _pending = null;
      _lapNo = 0;
      _lastMark = 0;
      _pdf = null;
      _state = _Sw.idle;
    });
    _syncControllers();
    await _saveAll(); // overwrite old draft with the fresh blank study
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
//  Searchable select-only picker
// ═════════════════════════════════════════════════════════════════════════
class _PickerSheet extends StatefulWidget {
  final String title;
  final Future<List<PickItem>> Function() loader;
  final String selectedId;
  const _PickerSheet({required this.title, required this.loader, required this.selectedId});
  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  List<PickItem>? _all;
  String? _err;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _all = null;
      _err = null;
    });
    try {
      final l = await widget.loader();
      if (mounted) setState(() => _all = l);
    } catch (_) {
      if (mounted) setState(() => _err = 'Could not load the list.\nCheck your connection and try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final shown = (_all ?? const <PickItem>[])
        .where((e) => _q.isEmpty || e.label.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Container(
          height: h * 0.72,
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
              child: Row(children: [
                Expanded(
                  child: Text(widget.title.toUpperCase(),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _blue, letterSpacing: 0.5)),
                ),
                IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: _mute)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  hintText: 'Search…',
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF3F6FB),
                  prefixIcon: const Icon(Icons.search_rounded, color: _blue),
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
            Expanded(child: _body(shown)),
          ]),
        ),
      ),
    );
  }

  Widget _body(List<PickItem> shown) {
    if (_err != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.wifi_off_rounded, color: _mute, size: 30),
          const SizedBox(height: 8),
          Text(_err!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: _mute)),
          const SizedBox(height: 8),
          TextButton.icon(onPressed: _load, icon: const Icon(Icons.refresh_rounded), label: const Text('Retry')),
        ]),
      );
    }
    if (_all == null) return const Center(child: CircularProgressIndicator());
    if (shown.isEmpty) {
      return const Center(child: Text('Nothing found', style: TextStyle(fontSize: 13, color: _mute)));
    }
    return ListView.separated(
      itemCount: shown.length,
      separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFEEF2F8)),
      itemBuilder: (_, i) {
        final it = shown[i];
        final sel = it.id == widget.selectedId;
        return ListTile(
          dense: true,
          title: Text(it.label,
              style: TextStyle(fontSize: 13.5, fontWeight: sel ? FontWeight.w900 : FontWeight.w700, color: sel ? _blue : _ink)),
          trailing: sel ? const Icon(Icons.check_circle_rounded, color: _blue, size: 20) : null,
          onTap: () => Navigator.pop(context, it),
        );
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
//  ID-card scanner sheet
// ═════════════════════════════════════════════════════════════════════════
class _ScanIdSheet extends StatefulWidget {
  const _ScanIdSheet();
  @override
  State<_ScanIdSheet> createState() => _ScanIdSheetState();
}

class _ScanIdSheetState extends State<_ScanIdSheet> {
  final MobileScannerController _ctrl = MobileScannerController(
    facing: CameraFacing.back,
    detectionSpeed: DetectionSpeed.normal,
    returnImage: false,
    formats: [
      BarcodeFormat.qrCode, BarcodeFormat.code128, BarcodeFormat.code39,
      BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE,
    ],
  );
  bool _done = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture cap) {
    if (_done) return;
    for (final b in cap.barcodes) {
      final v = b.rawValue;
      if (v != null && v.isNotEmpty) {
        _done = true;
        HapticFeedback.mediumImpact();
        Navigator.pop(context, v);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('SCAN OPERATOR ID CARD',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: _blue, letterSpacing: 0.5)),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 240,
              width: double.infinity,
              child: Stack(fit: StackFit.expand, children: [
                MobileScanner(controller: _ctrl, onDetect: _onDetect),
                Center(
                  child: Container(
                    width: 220, height: 120,
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 2), borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          const Text('Point the camera at the ID-card barcode / QR code',
              style: TextStyle(fontSize: 11.5, color: _mute)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ),
        ]),
      ),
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