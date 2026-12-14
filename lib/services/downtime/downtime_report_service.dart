import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

class DowntimeReportItem {
  final String dwId, date, location, line, process, category, cause, dept;
  final String machine, technician, ie;
  final String machineOff, techStart, techEnd, machineOn; // formatted, '' if none
  final double? response, repair, ieDelay, total; // minutes
  final String lossQty, smv, cpm, status, sms;

  const DowntimeReportItem({
    required this.dwId,
    required this.date,
    required this.location,
    required this.line,
    required this.process,
    required this.category,
    required this.cause,
    required this.dept,
    required this.machine,
    required this.technician,
    required this.ie,
    required this.machineOff,
    required this.techStart,
    required this.techEnd,
    required this.machineOn,
    required this.response,
    required this.repair,
    required this.ieDelay,
    required this.total,
    required this.lossQty,
    required this.smv,
    required this.cpm,
    required this.status,
    required this.sms,
  });

  bool get isCompleted => status.toUpperCase().contains('COMPLETE');
  bool get isNotStarted => status.toUpperCase().contains('NOT');
  bool get isRunning => !isCompleted && !isNotStarted;
}

class DowntimeReportService {
  static const _url =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/CTL_DOWNTIME_NEW';

  static String _s(dynamic v) => (v == null || '$v' == 'null') ? '' : '$v';
  static double? _d(dynamic v) => v == null ? null : double.tryParse('$v');
  static String _t(dynamic v, String f) {
    final t = DateTime.tryParse(_s(v));
    return t == null ? '' : DateFormat(f).format(t); // as-is, no tz shift
  }

  /// GET_REPORT_DATA (all users of the company).
  static Future<List<DowntimeReportItem>> fetch(
      String company, DateTime date) async {
    try {
      final uri = Uri.parse(_url).replace(queryParameters: {
        'p_type': 'GET_REPORT_DATA',
        'login_company': company,
        'p_dates': DateFormat('MM/dd/yyyy').format(date),
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) return [];
      final body = jsonDecode(resp.body);
      if (body['status'] != 'success') return [];
      const dt = 'dd/MM hh:mm a';
      return (body['result'] as List? ?? []).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return DowntimeReportItem(
          dwId: _s(m['DW_ID']),
          date: _t(m['DW_DATE'], 'dd/MM/yyyy'),
          location: _s(m['LOCATIONS']),
          line: _s(m['LINE_NO']),
          process: _s(m['PROCESS_NAME']),
          category: _s(m['OPERATION_CATEGORY']),
          cause: _s(m['DOWNTIME_CAUSE']),
          dept: _s(m['RESPONSIBLE_DEPT']),
          machine: _s(m['MACHINE_NAME']),
          technician: _s(m['TECHNICIAN_NAME']),
          ie: _s(m['IE_NAME']),
          machineOff: _t(m['MACHINE_OFF'], dt),
          techStart: _t(m['TECH_START'], dt),
          techEnd: _t(m['TECH_END'], dt),
          machineOn: _t(m['MACHINE_ON'], dt),
          response: _d(m['RESPONSE_MINUTES']),
          repair: _d(m['REPAIR_MINUTES']),
          ieDelay: _d(m['IE_DELAY_MINUTES']),
          total: _d(m['TOTAL_DOWNTIME_MINUTES']),
          lossQty: _s(m['LOSS_QTY']),
          smv: _s(m['SMV']),
          cpm: _s(m['CPM']),
          status: _s(m['TECH_STATUS']),
          sms: _s(m['SMS_STATUS']),
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }
}