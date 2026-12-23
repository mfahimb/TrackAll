import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trackall_app/services/line_staff_service.dart';

// ─────────────────────────────────────────────────────────────────────────
//  Config
// ─────────────────────────────────────────────────────────────────────────
class ProductionStudyConfig {
  /// TODO: replace with the real menu id once it is created in Menu Assign.
  static const int menuId = 317;

  /// While true the menu item is visible to everybody (same as the temporary
  /// behaviour of "Time Study"). Set to false before release.
  static const bool showForEveryone = true;

  static const int maxRows = 20;
  static const int cellsPerRow = 10;
  static const int hours = 8;
  static const List<String> delayKeys = [
    'Thread', 'Needle', 'Machine', 'Waiting', 'Rework', 'Fatigue', 'Others'
  ];
  static const List<String> signatureRoles = [
    'Worker Signature',
    'Line Supervisor',
    'Line Chief',
    'APM / Floor In-charge',
    'Production Manager',
    'IE Executive',
  ];
}

// ─────────────────────────────────────────────────────────────────────────
//  Models
// ─────────────────────────────────────────────────────────────────────────
class StudyRow {
  final List<double?> cycles =
      List<double?>.filled(ProductionStudyConfig.cellsPerRow, null);
  double? bundle;
  double? bobbin;
  final Map<String, double> delays = {};

  int get filled => cycles.where((c) => c != null).length;
  bool get isFull => filled >= ProductionStudyConfig.cellsPerRow;
  double get cycleSum => cycles.fold(0.0, (a, c) => a + (c ?? 0));
  double? get avg => filled == 0 ? null : cycleSum / filled;
  double get delaySum => delays.values.fold(0.0, (a, b) => a + b);
  bool get hasData =>
      filled > 0 || bundle != null || bobbin != null || delays.isNotEmpty;

  void clear() {
    for (var i = 0; i < cycles.length; i++) {
      cycles[i] = null;
    }
    bundle = null;
    bobbin = null;
    delays.clear();
  }

  Map<String, dynamic> toJson() => {
        'cycles': cycles,
        'bundle': bundle,
        'bobbin': bobbin,
        'delays': delays,
      };

  static StudyRow fromJson(Map<String, dynamic> j) {
    final r = StudyRow();
    final c = (j['cycles'] as List?) ?? const [];
    for (var i = 0; i < c.length && i < r.cycles.length; i++) {
      r.cycles[i] = (c[i] as num?)?.toDouble();
    }
    r.bundle = (j['bundle'] as num?)?.toDouble();
    r.bobbin = (j['bobbin'] as num?)?.toDouble();
    ((j['delays'] as Map?) ?? const {}).forEach((k, v) {
      r.delays[k.toString()] = (v as num).toDouble();
    });
    return r;
  }
}

String _newUid() {
  final r = math.Random.secure();
  const h = '0123456789abcdef';
  return List.generate(32, (_) => h[r.nextInt(16)]).join();
}

class ProductionStudy {
  /// Created once per study. The server uses it so a retried upload never creates a duplicate.
  String clientUid = _newUid();
  int? serverStudyId;
  String uploadedStage = ''; // '' | ANALYSIS | REPORTED
  double? improvementPct;    // from the database; null = no previous record
  String improvementPrev = ''; // date of the previous study it was compared with

  /// Key used by the server to find this operator's previous study.
  String get operatorKey {
    final id = operatorId.trim().toUpperCase();
    if (id.isNotEmpty) return id;
    return mobile.replaceAll(RegExp(r'\D'), '');
  }
  // Header
  String factoryName = '';
  String buyer = '';
  String style = '';
  String line = '';
  String unit = '';
  String buyerId = '';
  String unitId = '';
  String lineId = '';
  String processId = '';
  bool operatorScanned = false;
  DateTime studyDate = DateTime.now();
  String studyBy = ''; // = logged-in user (fixed)
  String operation = '';
  String operatorName = '';
  String operatorId = '';
  String mobile = '';
  double? smv; // comes from the selected process

  // Timer run time (stopwatch running time only – pauses are not counted)
  int runMsDone = 0; // finished earlier runs
  int runMsCur = 0;  // current run
  int get runMs => runMsDone + runMsCur;
  double get runMinutes => runMs / 60000.0;

  /// Benchmark TARGET = how many pieces should be produced in the timer's
  /// run time at standard speed  →  run time (min) ÷ SMV.   (auto, read-only)
  double? get target => (smv == null || smv! <= 0 || runMs <= 0) ? null : runMinutes / smv!;


  DateTime? startTime;
  DateTime? endTime;

  // Settings
  double rating = 100; // %
  double allowance = 15; // %

  // Data
  final List<StudyRow> rows =
      List.generate(ProductionStudyConfig.maxRows, (_) => StudyRow());
  final List<int?> hourly = List<int?>.filled(ProductionStudyConfig.hours, null);
  String remarks = '';
  final Map<String, String> signatures = {}; // role -> base64 png

  double get durationMinutes {
    if (startTime == null || endTime == null) return 0;
    var d = endTime!.difference(startTime!);
    if (d.isNegative) d += const Duration(days: 1);
    return d.inSeconds / 60.0;
  }

  Map<String, dynamic> toJson() => {
        'factory': factoryName,
        'buyer': buyer,
        'style': style,
        'line': line,
        'unit': unit,
        'studyDate': studyDate.toIso8601String(),
        'studyBy': studyBy,
        'operation': operation,
        'operator': operatorName,
        'operatorId': operatorId,
        'mobile': mobile,
        'smv': smv,
        'buyerId': buyerId,
        'unitId': unitId,
        'lineId': lineId,
        'processId': processId,
        'clientUid': clientUid,
        'serverStudyId': serverStudyId,
        'uploadedStage': uploadedStage,
        'improvementPct': improvementPct,
        'improvementPrev': improvementPrev,
        'runMsDone': runMsDone,
        'runMsCur': runMsCur,
        'operatorScanned': operatorScanned,
        'startTime': startTime?.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'rating': rating,
        'allowance': allowance,
        'rows': rows.map((r) => r.toJson()).toList(),
        'hourly': hourly,
        'remarks': remarks,
        'signatures': signatures,
      };

  static ProductionStudy fromJson(Map<String, dynamic> j) {
    final s = ProductionStudy();
    s.factoryName = j['factory'] ?? '';
    s.buyer = j['buyer'] ?? '';
    s.style = j['style'] ?? '';
    s.line = j['line'] ?? '';
    s.unit = j['unit'] ?? '';
    s.studyDate = DateTime.tryParse(j['studyDate'] ?? '') ?? DateTime.now();
    s.studyBy = j['studyBy'] ?? '';
    s.operation = j['operation'] ?? '';
    s.operatorName = j['operator'] ?? '';
    s.operatorId = j['operatorId'] ?? '';
    s.mobile = j['mobile'] ?? '';
    s.smv = (j['smv'] as num?)?.toDouble();
    s.buyerId = (j['buyerId'] ?? '').toString();
    s.unitId = (j['unitId'] ?? '').toString();
    s.lineId = (j['lineId'] ?? '').toString();
    s.processId = (j['processId'] ?? '').toString();
    s.operatorScanned = j['operatorScanned'] == true;
    if ((j['clientUid'] ?? '').toString().isNotEmpty) s.clientUid = j['clientUid'].toString();
    s.serverStudyId = (j['serverStudyId'] as num?)?.toInt();
    s.uploadedStage = (j['uploadedStage'] ?? '').toString();
    s.improvementPct = (j['improvementPct'] as num?)?.toDouble();
    s.improvementPrev = (j['improvementPrev'] ?? '').toString();
    s.runMsDone = (j['runMsDone'] as num?)?.toInt() ?? 0;
    s.runMsCur = (j['runMsCur'] as num?)?.toInt() ?? 0;
    s.startTime = DateTime.tryParse(j['startTime'] ?? '');
    s.endTime = DateTime.tryParse(j['endTime'] ?? '');
    s.rating = (j['rating'] as num?)?.toDouble() ?? 100;
    s.allowance = (j['allowance'] as num?)?.toDouble() ?? 15;
    final rs = (j['rows'] as List?) ?? const [];
    for (var i = 0; i < rs.length && i < s.rows.length; i++) {
      final r = StudyRow.fromJson(Map<String, dynamic>.from(rs[i]));
      for (var c = 0; c < r.cycles.length; c++) {
        s.rows[i].cycles[c] = r.cycles[c];
      }
      s.rows[i].bundle = r.bundle;
      s.rows[i].bobbin = r.bobbin;
      s.rows[i].delays.addAll(r.delays);
    }
    final h = (j['hourly'] as List?) ?? const [];
    for (var i = 0; i < h.length && i < s.hourly.length; i++) {
      s.hourly[i] = (h[i] as num?)?.toInt();
    }
    s.remarks = j['remarks'] ?? '';
    ((j['signatures'] as Map?) ?? const {}).forEach((k, v) {
      s.signatures[k.toString()] = v.toString();
    });
    return s;
  }
}

// ─────────────────────────────────────────────────────────────────────────
//  Calculations  (formulas reverse-engineered from the demo video and
//  verified against its numbers: 3.2 / 3.2 / 0.06 min / 982.4 / 474.48 % /
//  9.6 / 31.1 / 88.5 / 41.4 %)
// ─────────────────────────────────────────────────────────────────────────
class StudyCalc {
  final ProductionStudy s;
  StudyCalc(this.s);

  List<double> get _all => [
        for (final r in s.rows)
          for (final c in r.cycles)
            if (c != null) c
      ];

  int get n => _all.length;
  double get cycleTotal => _all.fold(0.0, (a, b) => a + b);
  double get observedAvg => n == 0 ? 0 : cycleTotal / n;
  double get basicTime => observedAvg * s.rating / 100.0;
  double get standardSec => basicTime * (1 + s.allowance / 100.0);
  double get standardMin => standardSec / 60.0;
  double get capacityPerHr => standardSec <= 0 ? 0 : 3600.0 / standardSec;

  /// Comes from the database (compares this operator with his/her previous
  /// study). null = no previous record → Improvement is not shown.
  double? get improvementPct => s.improvementPct;

  double get effectiveTime => s.rows
      .fold(0.0, (a, r) => a + (r.bundle ?? 0) + (r.bobbin ?? 0));
  double get delayTime => s.rows.fold(0.0, (a, r) => a + r.delaySum);
  double get totalObserved => cycleTotal + effectiveTime + delayTime;

  /// 95 % confidence error: 1.96·σ / (√n · mean) × 100
  double? get errorPct {
    if (n < 2 || observedAvg <= 0) return null;
    final m = observedAvg;
    final v = _all.fold(0.0, (a, x) => a + (x - m) * (x - m)) / (n - 1);
    return 1.96 * math.sqrt(v) / (math.sqrt(n) * m) * 100.0;
  }

  int get hourlyTotal => s.hourly.fold(0, (a, b) => a + (b ?? 0));
}

// ─────────────────────────────────────────────────────────────────────────
//  Service  (local draft today – swap the TODO(api) parts for the real API)
// ─────────────────────────────────────────────────────────────────────────
class OperatorInfo {
  final String id;
  final String name;
  final String mobile;
  const OperatorInfo({required this.id, required this.name, this.mobile = ''});
}

class UploadResult {
  final bool ok;
  final int? studyId;
  final double? improvement;
  final String? prevDate;
  final String message;
  const UploadResult({required this.ok, this.studyId, this.improvement, this.prevDate, this.message = ''});
}

class ImprovementInfo {
  final double pct;
  final String prevDate;
  final double? prevCapacity;
  const ImprovementInfo(this.pct, this.prevDate, this.prevCapacity);
}

/// One row in a searchable dropdown.
class PickItem {
  final String id;
  final String label;
  final double? smv; // only for processes
  const PickItem(this.id, this.label, {this.smv});
}

class ProductionStudyService {
  static const _root = 'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al';
  static const _base = '$_root/timestudy';
  static const _saveUrl = '$_root/timestudy_save';               // POST
  static const _improvementUrl = '$_root/timestudy_improvement'; // GET

  /// GET with 20 s timeout. Successful lists are cached on the phone so the
  /// dropdowns still work when the connection is lost.
  Future<List<dynamic>> _getList(Map<String, String> q, String cacheKey) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final uri = Uri.parse(_base).replace(queryParameters: q);
      final r = await http.get(uri).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final j = jsonDecode(r.body);
      final list = (j['result'] as List?) ?? const [];
      await prefs.setString('ps_master_$cacheKey', jsonEncode(list));
      return list;
    } catch (e) {
      debugPrint('[ProductionStudy] $cacheKey fetch failed: $e');
      final raw = prefs.getString('ps_master_$cacheKey');
      if (raw != null) return jsonDecode(raw) as List;
      rethrow;
    }
  }

  String _clean(dynamic v) => '$v'.replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<List<PickItem>> fetchUnits(String company) async {
    final l = await _getList({'p_type': 'GET_UNIT', 'login_company': company}, 'unit_$company');
    return [for (final e in l) PickItem('${e['R']}', _clean(e['D']))];
  }

  Future<List<PickItem>> fetchLines(String company, String unitId) async {
    final l = await _getList(
        {'p_type': 'GET_LINE', 'login_company': company, 'p_unit': unitId}, 'line_${company}_$unitId');
    return [for (final e in l) PickItem('${e['R']}', _clean(e['D']))];
  }

  Future<List<PickItem>> fetchBuyers(String company) async {
    final l = await _getList({'p_type': 'GET_BUYER', 'login_company': company}, 'buyer_$company');
    return [for (final e in l) PickItem('${e['BUYR_ID']}', _clean(e['BUYR_NAME']))];
  }

  Future<List<PickItem>> fetchStyles(String buyerId) async {
    final l = await _getList({'p_type': 'GET_STYLE_NO', 'p_buyer': buyerId}, 'style_$buyerId');
    final seen = <String>{};
    final out = <PickItem>[];
    for (final e in l) {
      final v = _clean(e['STYLE_NO']);
      if (v.isNotEmpty && seen.add(v.toLowerCase())) out.add(PickItem(v, v));
    }
    return out;
  }

  Future<List<PickItem>> fetchProcesses(String company) async {
    final l = await _getList({'p_type': 'GET_PROCESS_SMV', 'login_company': company}, 'process_$company');
    return [
      for (final e in l)
        PickItem('${e['PROCESS_ID']}', _clean(e['PROCESS_NAME']), smv: (e['SMV'] as num?)?.toDouble())
    ];
  }

  static const _draftKey = 'production_study_draft_v1';
  static const _sessionKey = 'production_study_session_v1';

  // TODO(api): put the real base URL / query type here.
  // static const _url = 'https://…';

  Future<void> saveDraft(ProductionStudy s) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_draftKey, jsonEncode(s.toJson()));
    } catch (e) {
      debugPrint('[ProductionStudy] saveDraft error: $e');
    }
  }

  Future<ProductionStudy?> loadDraft() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_draftKey);
      if (raw == null) return null;
      return ProductionStudy.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('[ProductionStudy] loadDraft error: $e');
      return null;
    }
  }

  Future<void> clearDraft() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_draftKey);
    await p.remove(_sessionKey);
  }

  /// Stopwatch / screen state (elapsed time, current row, pending lap …)
  Future<void> saveSession(Map<String, dynamic> m) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_sessionKey, jsonEncode(m));
    } catch (e) {
      debugPrint('[ProductionStudy] saveSession error: $e');
    }
  }

  Future<Map<String, dynamic>?> loadSession() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_sessionKey);
      if (raw == null) return null;
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (e) {
      return null;
    }
  }

  /// Look up an operator from a scanned ID-card code.
  /// Currently re-uses the existing staff lookup (GET_STAFF).
  /// TODO(api): replace with the real operator API (also return mobile no.).
  Future<OperatorInfo?> lookupOperator(String code) async {
    try {
      final r = await LineStaffService().fetchStaffByBarcode(code);
      if (r == null) return null;
      return OperatorInfo(
        id: r['STAFF_ID'] ?? code,
        name: r['STAFF_NAME'] ?? '',
      );
    } catch (e) {
      debugPrint('[ProductionStudy] lookupOperator error: $e');
      return null;
    }
  }

  // ── Upload ───────────────────────────────────────────────────────────
  Map<String, dynamic> buildPayload(ProductionStudy s,
      {required String company, required String stage}) {
    final c = StudyCalc(s);
    String two(int v) => v.toString().padLeft(2, '0');
    String d(DateTime x) => '${x.year}-${two(x.month)}-${two(x.day)}';
    String? t(DateTime? x) => x?.toIso8601String().substring(0, 19);
    double? r2(double? v) => v == null ? null : double.parse(v.toStringAsFixed(2));
    const codes = ['WORKER', 'SUPERVISOR', 'LINE_CHIEF', 'APM', 'PROD_MGR', 'IE_EXEC'];

    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < s.rows.length; i++) {
      final r = s.rows[i];
      if (!r.hasData) continue;
      rows.add({
        'row_no': i + 1,
        'cycles': r.cycles, // 10 values, null = empty slot
        'bundle_sec': r.bundle,
        'bobbin_sec': r.bobbin,
        'row_avg_sec': r2(r.avg),
        'row_total_sec': r2(r.cycleSum),
        'delays': [
          for (final e in r.delays.entries) {'type': e.key, 'sec': e.value}
        ],
      });
    }

    final sigs = <Map<String, dynamic>>[];
    for (var i = 0; i < ProductionStudyConfig.signatureRoles.length; i++) {
      final role = ProductionStudyConfig.signatureRoles[i];
      final b64 = s.signatures[role];
      if (b64 == null || b64.isEmpty) continue;
      sigs.add({'role_code': codes[i], 'role': role, 'image_b64': b64});
    }

    return {
      'client_uid': s.clientUid,
      'stage': stage, // ANALYSIS | REPORTED
      'company_id': int.tryParse(company),
      'study_date': d(s.studyDate),
      'study_by': s.studyBy,
      'buyer_id': int.tryParse(s.buyerId),
      'buyer_name': s.buyer,
      'style_no': s.style,
      'unit_id': int.tryParse(s.unitId),
      'unit_name': s.unit,
      'line_id': int.tryParse(s.lineId),
      'line_name': s.line,
      'process_id': int.tryParse(s.processId),
      'operation_name': s.operation,
      'smv': s.smv,
      'operator_name': s.operatorName.trim(),
      'staff_id': s.operatorId.trim(),
      'mobile_no': s.mobile.trim(),
      'operator_scanned': s.operatorScanned ? 'Y' : 'N',
      'start_time': t(s.startTime),
      'end_time': t(s.endTime),
      'duration_min': r2(s.durationMinutes),
      'run_time_sec': r2(s.runMs / 1000.0),
      'rating_pct': s.rating,
      'allowance_pct': s.allowance,
      'remarks': s.remarks,
      'summary': {
        'target_pcs': r2(s.target),
        'cycle_count': c.n,
        'obs_avg_sec': r2(c.observedAvg),
        'basic_time_sec': r2(c.basicTime),
        'std_time_sec': r2(c.standardSec),
        'std_time_min': double.parse(c.standardMin.toStringAsFixed(4)),
        'capacity_pcs_hr': r2(c.capacityPerHr),
        'effective_sec': r2(c.effectiveTime),
        'delay_sec': r2(c.delayTime),
        'total_observed_sec': r2(c.totalObserved),
        'error_pct': r2(c.errorPct),
        'hourly_total': c.hourlyTotal,
      },
      'rows': rows,
      'hourly': s.hourly, // 8 values, null = empty
      'signatures': sigs,
    };
  }

  /// POST the whole study. Safe to call again – the server replaces the
  /// earlier copy (same client_uid), so it never creates duplicates.
    Future<UploadResult> uploadStudy(ProductionStudy s,
      {required String company, required String stage}) async {
    try {
      final body = jsonEncode(buildPayload(s, company: company, stage: stage));
      debugPrint('[ProductionStudy] POST $_saveUrl\n$body');

      final r = await http
          .post(Uri.parse(_saveUrl),
              headers: {'Content-Type': 'application/json'}, body: body)
          .timeout(const Duration(seconds: 40));
      debugPrint('[ProductionStudy] HTTP ${r.statusCode}: ${r.body}');

      // check the status BEFORE decoding, because error pages are not JSON
      if (r.statusCode != 200) {
        final text = r.body.length > 300 ? r.body.substring(0, 300) : r.body;
        return UploadResult(ok: false, message: 'HTTP ${r.statusCode}\n$text');
      }

      final j = jsonDecode(r.body);
      if (j['status'] != 'success') {
        return UploadResult(ok: false, message: '${j['message'] ?? r.body}');
      }

      final l = (j['result'] as List?) ?? const [];
      final e = l.isNotEmpty ? l.first : const {};
      return UploadResult(
        ok: true,
        studyId: (e['STUDY_ID'] as num?)?.toInt(),
        improvement: (e['IMPROVEMENT_PCT'] as num?)?.toDouble(),
        prevDate: e['PREV_DATE']?.toString(),
        message: 'Saved',
      );
    } catch (e) {
      debugPrint('[ProductionStudy] upload failed: $e');
      return UploadResult(ok: false, message: '$e');
    }
  }

  /// Improvement % compared with this operator's previous study.
  /// Returns null when there is no previous record. Throws on network error.
  Future<ImprovementInfo?> fetchImprovement({
    required String company,
    required String operatorKey,
    required String processId,
    required double capacity,
    required String clientUid,
  }) async {
    final uri = Uri.parse(_improvementUrl).replace(queryParameters: {
      'login_company': company,
      'p_operator_key': operatorKey,
      'p_process_id': processId,
      'p_capacity': capacity.toStringAsFixed(2),
      'p_client_uid': clientUid,
    });
    final r = await http.get(uri).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(r.body);
    final l = (j['result'] as List?) ?? const [];
    if (l.isEmpty) return null;
    final e = l.first;
    return ImprovementInfo(
      (e['IMPROVEMENT_PCT'] as num).toDouble(),
      (e['PREV_DATE'] ?? '').toString(),
      (e['PREV_CAPACITY'] as num?)?.toDouble(),
    );
  }

  /// TODO(api): replace with the real AI endpoint. Local rule-based summary
  /// for now so the button works end-to-end.
  Future<String> aiAnalysis(ProductionStudy s) async {
    final c = StudyCalc(s);
    final b = StringBuffer();
    if (c.n == 0) return 'No cycle data recorded yet.';
    b.writeln('Observed average cycle is ${c.observedAvg.toStringAsFixed(1)} s '
        'over ${c.n} cycles; standard time ${c.standardSec.toStringAsFixed(1)} s '
        '(${c.capacityPerHr.toStringAsFixed(0)} pcs/hr capacity).');
    final err = c.errorPct;
    if (err != null) {
      b.writeln(err > 5
          ? '• Sample error is ${err.toStringAsFixed(1)} % (above 5 %). '
              'Take more cycles for a reliable standard time.'
          : '• Sample error is ${err.toStringAsFixed(1)} % – sample size is sufficient.');
    }
    final imp = c.improvementPct;
    if (imp != null) {
b.writeln(imp >= 0
    ? "• Capacity is ${imp.toStringAsFixed(1)} % above this operator's previous study."
    : "• Capacity is ${imp.abs().toStringAsFixed(1)} % below this operator's previous study.");
    }
    if (c.totalObserved > 0) {
      final pct = c.delayTime / c.totalObserved * 100;
      b.writeln('• Non-productive delays take ${pct.toStringAsFixed(1)} % of observed time.');
      if (c.delayTime > 0) {
        final tot = <String, double>{};
        for (final r in s.rows) {
          r.delays.forEach((k, v) => tot[k] = (tot[k] ?? 0) + v);
        }
        final top = tot.entries.reduce((a, b) => a.value >= b.value ? a : b);
        b.writeln('• Biggest delay: ${top.key} (${top.value.toStringAsFixed(1)} s).');
      }
    }
    return b.toString().trim();
  }
}