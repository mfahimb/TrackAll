import 'dart:convert';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'simple_xlsx.dart';
import 'production_study_service.dart';

class ProductionStudyExport {
  static String _f(double? v, [int d = 1]) => v == null ? '' : v.toStringAsFixed(d);

  // ── PDF ────────────────────────────────────────────────────────────────
  // One landscape A4 page. The content is scaled to fit, so it can never
  // overflow into extra pages (this was the "more than 20 pages" error).
  static Future<Uint8List> buildPdf(ProductionStudy s) async {
    final c = StudyCalc(s);
    final doc = pw.Document();
    const blue = PdfColor.fromInt(0xFF1A73E8);
    const grey = PdfColor.fromInt(0xFFE3E8F0);
    final fmt = PdfPageFormat.a4.landscape;
    const margin = 20.0;
    final contentW = fmt.width - margin * 2;

    pw.Widget kv(String k, String v) => pw.Container(
          padding: const pw.EdgeInsets.all(4),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: grey)),
          child: pw.Row(children: [
            pw.Text('$k: ', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            pw.Expanded(child: pw.Text(v, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
          ]),
        );

    // info boxes: rows of 4
    final info = <pw.Widget>[
      kv('Buyer', s.buyer),
      kv('Style', s.style),
      kv('Unit', s.unit),
      kv('Line', s.line),
      kv('Date', DateFormat('dd-MMM-yyyy').format(s.studyDate)),
      kv('Study by', s.studyBy),
      kv('Operation', s.operation),
      kv('SMV', _f(s.smv, 2)),
      kv('Operator', s.operatorName),
      kv('Staff ID', s.operatorId),
      kv('Mobile', s.mobile),
      kv('Duration', '${s.durationMinutes.toStringAsFixed(1)} min'),
      kv('Run time', '${s.runMinutes.toStringAsFixed(1)} min'),
      kv('Target (pcs)', _f(s.target, 0)),
    ];
    final infoRows = <pw.Widget>[];
    for (var i = 0; i < info.length; i += 4) {
      infoRows.add(pw.Row(children: [
        for (var j = i; j < i + 4; j++) pw.Expanded(child: j < info.length ? info[j] : pw.SizedBox()),
      ]));
    }

    final head = <String>[
      'Row', for (var i = 1; i <= ProductionStudyConfig.cellsPerRow; i++) 'C$i',
      'Avg', 'Bundle', 'Bobbin', ...ProductionStudyConfig.delayKeys,
    ];
    final data = <List<String>>[];
    for (var i = 0; i < s.rows.length; i++) {
      final r = s.rows[i];
      data.add([
        'R${i + 1}',
        for (final x in r.cycles) _f(x),
        _f(r.avg),
        _f(r.bundle),
        _f(r.bobbin),
        for (final k in ProductionStudyConfig.delayKeys) _f(r.delays[k]),
      ]);
    }

    final sigs = <pw.Widget>[];
    for (final role in ProductionStudyConfig.signatureRoles) {
      final b64 = s.signatures[role];
      sigs.add(pw.Expanded(
        child: pw.Container(
          height: 58,
          margin: const pw.EdgeInsets.only(right: 4),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: grey)),
          child: pw.Column(children: [
            pw.Expanded(
              child: b64 == null
                  ? pw.SizedBox()
                  : pw.Image(pw.MemoryImage(base64Decode(b64)), fit: pw.BoxFit.contain),
            ),
            pw.Text(role, style: const pw.TextStyle(fontSize: 6.5)),
          ]),
        ),
      ));
    }

    final remarks = s.remarks.length > 300 ? '${s.remarks.substring(0, 300)}…' : s.remarks;

    final content = pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Center(
        child: pw.Text('PRODUCTION STUDY SHEET',
            style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: blue)),
      ),
      pw.SizedBox(height: 6),
      ...infoRows,
      pw.SizedBox(height: 6),
      pw.TableHelper.fromTextArray(
        headers: head,
        data: data,
        cellStyle: const pw.TextStyle(fontSize: 6.5),
        headerStyle: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: blue),
        cellAlignment: pw.Alignment.center,
        cellPadding: const pw.EdgeInsets.symmetric(vertical: 1.5, horizontal: 1),
        border: pw.TableBorder.all(color: grey, width: .4),
      ),
      pw.SizedBox(height: 8),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(children: [
            kv('Observed cycle time (avg)', '${c.observedAvg.toStringAsFixed(1)} sec'),
            kv('Basic time (rating ${s.rating.toStringAsFixed(0)}%)', '${c.basicTime.toStringAsFixed(1)} sec'),
            kv('Standard time (allow ${s.allowance.toStringAsFixed(0)}%)',
                '${c.standardMin.toStringAsFixed(2)} min (${c.standardSec.toStringAsFixed(1)} s)'),
            kv('Capacity (3600 / SAM)', '${c.capacityPerHr.toStringAsFixed(1)} pcs/hr'),
          ]),
        ),
        pw.SizedBox(width: 6),
        pw.Expanded(
          child: pw.Column(children: [
            kv('Improvement %', c.improvementPct == null ? '-' : '${c.improvementPct!.toStringAsFixed(2)} %'),
            kv('Effective time', '${c.effectiveTime.toStringAsFixed(1)} sec'),
            kv('Non-productive delays', '${c.delayTime.toStringAsFixed(1)} sec'),
            kv('Total observed time', '${c.totalObserved.toStringAsFixed(1)} sec'),
            kv('Error % tolerance', c.errorPct == null ? '-' : '${c.errorPct!.toStringAsFixed(1)} %'),
          ]),
        ),
        pw.SizedBox(width: 6),
        pw.Expanded(
          child: pw.Column(children: [
            kv('Hourly', s.hourly.map((e) => e?.toString() ?? '-').join(' | ')),
            kv('Total', '${c.hourlyTotal} pcs'),
            pw.Container(
              height: 40,
              alignment: pw.Alignment.topLeft,
              padding: const pw.EdgeInsets.all(4),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: grey)),
              child: pw.Text('Remarks: $remarks', style: const pw.TextStyle(fontSize: 8), maxLines: 3),
            ),
          ]),
        ),
      ]),
      pw.SizedBox(height: 10),
      pw.Row(children: sigs),
    ]);

    doc.addPage(pw.Page(
      pageFormat: fmt,
      margin: const pw.EdgeInsets.all(margin),
      build: (_) => pw.FittedBox(
        fit: pw.BoxFit.scaleDown,
        alignment: pw.Alignment.topCenter,
        child: pw.SizedBox(width: contentW, child: content),
      ),
    ));
    return doc.save();
  }

  // ── real Excel file (.xlsx) – no extra package needed ───────────────────
  static Uint8List buildXlsx(ProductionStudy s) {
    final c = StudyCalc(s);
    double? n(double? v, [int d = 1]) => v == null ? null : double.parse(v.toStringAsFixed(d));
    String clock(DateTime? t) => t == null ? '' : DateFormat('hh:mm a').format(t);

    // ---- sheet 1 : study ----
    final info = XlsxSheet('Study', widths: {0: 32, 1: 28}, boldCols: {0});
    info.add(['PRODUCTION STUDY SHEET'], bold: true);
    info.add(['Date', DateFormat('dd-MMM-yyyy').format(s.studyDate)]);
    info.add(['Study by', s.studyBy]);
    info.add(['Buyer', s.buyer]);
    info.add(['Style', s.style]);
    info.add(['Unit / Floor', s.unit]);
    info.add(['Line', s.line]);
    info.add(['Operation', s.operation]);
    info.add(['SMV', n(s.smv, 2)]);
    info.add(['Operator name', s.operatorName]);
    info.add(['Staff ID', s.operatorId]);
    info.add(['Mobile no', s.mobile]);
    info.add(['Start time', clock(s.startTime)]);
    info.add(['End time', clock(s.endTime)]);
    info.add(['Study duration (min)', n(s.durationMinutes)]);
    info.add(['Timer run time (min)', n(s.runMinutes)]);
    info.add(['Target (pcs in run time)', n(s.target, 0)]);
    info.add(['Rating %', n(s.rating, 0)]);
    info.add(['Allowance %', n(s.allowance, 0)]);
    info.add([]);
    info.add(['Observed cycle time avg (sec)', n(c.observedAvg)]);
    info.add(['Basic time (sec)', n(c.basicTime)]);
    info.add(['Standard time (sec)', n(c.standardSec)]);
    info.add(['Standard time (min)', n(c.standardMin, 3)]);
    info.add(['Capacity (pcs/hr)', n(c.capacityPerHr)]);
    info.add(['Improvement %', n(c.improvementPct, 2)]);
    info.add(['Effective time (sec)', n(c.effectiveTime)]);
    info.add(['Non-productive delays (sec)', n(c.delayTime)]);
    info.add(['Total observed time (sec)', n(c.totalObserved)]);
    info.add(['Error % tolerance', n(c.errorPct)]);
    info.add([]);
    info.add(['Hourly production', ...s.hourly, 'Total', c.hourlyTotal]);
    info.add(['Remarks', s.remarks]);

    // ---- sheet 2 : cycles ----
    final cyc = XlsxSheet('Cycles', widths: {0: 8});
    cyc.add([
      'Row',
      for (var i = 1; i <= ProductionStudyConfig.cellsPerRow; i++) 'C$i',
      'Avg', 'Bundle', 'Bobbin', ...ProductionStudyConfig.delayKeys,
    ], bold: true);
    for (var i = 0; i < s.rows.length; i++) {
      final row = s.rows[i];
      if (!row.hasData) continue;
      cyc.add([
        'R${i + 1}',
        for (final x in row.cycles) n(x),
        n(row.avg, 2),
        n(row.bundle),
        n(row.bobbin),
        for (final k in ProductionStudyConfig.delayKeys) n(row.delays[k]),
      ]);
    }

    return XlsxBuilder.build([info, cyc]);
  }

  // ── "Excel" (CSV – opens directly in Excel / Sheets) ───────────────────
  static String buildCsv(ProductionStudy s) {
    String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final c = StudyCalc(s);
    final b = StringBuffer()
      ..writeln('PRODUCTION STUDY SHEET')
      ..writeln([
        'Buyer', s.buyer, 'Style', s.style, 'Line', s.line,
        'Unit', s.unit, 'Date', DateFormat('yyyy-MM-dd').format(s.studyDate),
        'Study by', s.studyBy, 'Operation', s.operation, 'Operator', s.operatorName, 'Staff ID', s.operatorId, 'Mobile', s.mobile,
        'SMV', s.smv ?? '', 'Run time (min)', _f(s.runMinutes), 'Target (pcs)', _f(s.target, 0)
      ].map(q).join(','))
      ..writeln()
      ..writeln([
        'Row', for (var i = 1; i <= ProductionStudyConfig.cellsPerRow; i++) 'C$i',
        'Avg', 'Bundle', 'Bobbin', ...ProductionStudyConfig.delayKeys
      ].map(q).join(','));
    for (var i = 0; i < s.rows.length; i++) {
      final r = s.rows[i];
      b.writeln([
        'R${i + 1}', ...r.cycles.map((e) => e ?? ''), _f(r.avg), r.bundle ?? '',
        r.bobbin ?? '', ...ProductionStudyConfig.delayKeys.map((k) => r.delays[k] ?? '')
      ].map(q).join(','));
    }
    b
      ..writeln()
      ..writeln(['Observed avg (s)', _f(c.observedAvg)].map(q).join(','))
      ..writeln(['Basic time (s)', _f(c.basicTime)].map(q).join(','))
      ..writeln(['Standard time (s)', _f(c.standardSec)].map(q).join(','))
      ..writeln(['Standard time (min)', _f(c.standardMin, 2)].map(q).join(','))
      ..writeln(['Capacity (pcs/hr)', _f(c.capacityPerHr)].map(q).join(','))
      ..writeln(['Improvement %', _f(c.improvementPct, 2)].map(q).join(','))
      ..writeln(['Effective time (s)', _f(c.effectiveTime)].map(q).join(','))
      ..writeln(['Delays (s)', _f(c.delayTime)].map(q).join(','))
      ..writeln(['Total observed (s)', _f(c.totalObserved)].map(q).join(','))
      ..writeln(['Error %', _f(c.errorPct)].map(q).join(','))
      ..writeln(['Hourly', ...s.hourly.map((e) => e ?? '')].map(q).join(','))
      ..writeln(['Remarks', s.remarks].map(q).join(','));
    return b.toString();
  }
}