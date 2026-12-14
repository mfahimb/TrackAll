import 'dart:convert';
import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'production_study_service.dart';

class ProductionStudyExport {
  static String _f(double? v, [int d = 1]) => v == null ? '' : v.toStringAsFixed(d);

  // ── PDF ────────────────────────────────────────────────────────────────
  static Future<Uint8List> buildPdf(ProductionStudy s) async {
    final c = StudyCalc(s);
    final doc = pw.Document();
    const blue = PdfColor.fromInt(0xFF1A73E8);
    const grey = PdfColor.fromInt(0xFFE3E8F0);

    pw.Widget kv(String k, String v) => pw.Container(
          padding: const pw.EdgeInsets.all(4),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: grey)),
          child: pw.Row(children: [
            pw.Text('$k: ', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            pw.Expanded(
                child: pw.Text(v,
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
          ]),
        );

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
                  : pw.Image(pw.MemoryImage(base64Decode(b64)), fit: pw.BoxFit.contain)),
          pw.Text(role, style: const pw.TextStyle(fontSize: 6.5)),
        ]),
      )));
    }

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(20),
      build: (_) => [
        pw.Center(
            child: pw.Text('PRODUCTION STUDY SHEET',
                style: pw.TextStyle(
                    fontSize: 15, fontWeight: pw.FontWeight.bold, color: blue))),
        pw.SizedBox(height: 6),
        pw.GridView(crossAxisCount: 4, childAspectRatio: 7, children: [
          kv('Factory', s.factoryName),
          kv('Buyer', s.buyer),
          kv('Style', s.style),
          kv('Line', s.line),
          kv('Unit', s.unit),
          kv('Date', DateFormat('dd-MMM-yyyy').format(s.studyDate)),
          kv('Study by', s.studyBy),
          kv('Operation', s.operation),
          kv('Operator', s.operatorName),
          kv('SMV', _f(s.smv, 2)),
          kv('Target', _f(s.target, 0)),
          kv('Duration', '${s.durationMinutes.toStringAsFixed(1)} min'),
        ]),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: head,
          data: data,
          cellStyle: const pw.TextStyle(fontSize: 6.5),
          headerStyle: pw.TextStyle(
              fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: blue),
          cellAlignment: pw.Alignment.center,
          cellPadding: const pw.EdgeInsets.symmetric(vertical: 2, horizontal: 1),
          border: pw.TableBorder.all(color: grey, width: .4),
        ),
        pw.SizedBox(height: 8),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
              child: pw.Column(children: [
            kv('Observed cycle time (avg)', '${c.observedAvg.toStringAsFixed(1)} sec'),
            kv('Basic time (rating ${s.rating.toStringAsFixed(0)}%)',
                '${c.basicTime.toStringAsFixed(1)} sec'),
            kv('Standard time (allow ${s.allowance.toStringAsFixed(0)}%)',
                '${c.standardMin.toStringAsFixed(2)} min (${c.standardSec.toStringAsFixed(1)} s)'),
            kv('Capacity target (3600 / SAM)', '${c.capacityPerHr.toStringAsFixed(1)} pcs/hr'),
          ])),
          pw.SizedBox(width: 6),
          pw.Expanded(
              child: pw.Column(children: [
            kv('Improvement %',
                c.improvementPct == null ? '-' : '${c.improvementPct!.toStringAsFixed(2)} %'),
            kv('Effective time', '${c.effectiveTime.toStringAsFixed(1)} sec'),
            kv('Non-productive delays', '${c.delayTime.toStringAsFixed(1)} sec'),
            kv('Total observed time', '${c.totalObserved.toStringAsFixed(1)} sec'),
            kv('Error % tolerance',
                c.errorPct == null ? '-' : '${c.errorPct!.toStringAsFixed(1)} %'),
          ])),
          pw.SizedBox(width: 6),
          pw.Expanded(
              child: pw.Column(children: [
            kv('Hourly production',
                s.hourly.map((e) => e?.toString() ?? '-').join(' | ')),
            kv('Total', '${c.hourlyTotal} pcs'),
            pw.Container(
                height: 40,
                width: double.infinity,
                padding: const pw.EdgeInsets.all(4),
                decoration: pw.BoxDecoration(border: pw.Border.all(color: grey)),
                child: pw.Text('Remarks: ${s.remarks}',
                    style: const pw.TextStyle(fontSize: 8))),
          ])),
        ]),
        pw.SizedBox(height: 10),
        pw.Row(children: sigs),
      ],
    ));
    return doc.save();
  }

  // ── "Excel" (CSV – opens directly in Excel / Sheets) ───────────────────
  static String buildCsv(ProductionStudy s) {
    String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final c = StudyCalc(s);
    final b = StringBuffer()
      ..writeln('PRODUCTION STUDY SHEET')
      ..writeln([
        'Factory', s.factoryName, 'Buyer', s.buyer, 'Style', s.style, 'Line', s.line,
        'Unit', s.unit, 'Date', DateFormat('yyyy-MM-dd').format(s.studyDate),
        'Study by', s.studyBy, 'Operation', s.operation, 'Operator', s.operatorName,
        'SMV', s.smv ?? '', 'Target', s.target ?? ''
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
