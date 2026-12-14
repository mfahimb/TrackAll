import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class ProductionStudy {
  // Header
  String factoryName = '';
  String buyer = '';
  String style = '';
  String line = '';
  String unit = '';
  DateTime studyDate = DateTime.now();
  String studyBy = 'IE Observer';
  String operation = '';
  String operatorName = '';
  double? smv;
  double? target;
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
        'smv': smv,
        'target': target,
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
    s.studyBy = j['studyBy'] ?? 'IE Observer';
    s.operation = j['operation'] ?? '';
    s.operatorName = j['operator'] ?? '';
    s.smv = (j['smv'] as num?)?.toDouble();
    s.target = (j['target'] as num?)?.toDouble();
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

  /// (capacity – previous/target) / target × 100
  double? get improvementPct {
    final t = s.target;
    if (t == null || t <= 0 || capacityPerHr <= 0) return null;
    return (capacityPerHr - t) / t * 100.0;
  }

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
class ProductionStudyService {
  static const _draftKey = 'production_study_draft_v1';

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
  }

  /// Returns null on success, otherwise an error message.
  /// TODO(api): POST [s.toJson()] to the real endpoint.
  Future<String?> submitStudy(ProductionStudy s,
      {required String companyId}) async {
    debugPrint('[ProductionStudy] submitStudy (stub) company=$companyId');
    return null;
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
          ? '• Capacity is ${imp.toStringAsFixed(1)} % above the target/previous output.'
          : '• Capacity is ${imp.abs().toStringAsFixed(1)} % below the target/previous output.');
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