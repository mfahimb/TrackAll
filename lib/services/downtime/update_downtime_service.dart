import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

class UpdateDowntimeEntry {
  final String dwId;
  final String machine;
  final String date;
  final String startTime;
  final String endTime;
  final String building;
  final String line;
  final String process;
  final String smv;
  final String cause;
  final String user; // RESPONSIBLE (department)
  final String status; // TEC_STATUS
  final String lossQty; // empty until closed

  const UpdateDowntimeEntry({
    required this.dwId,
    required this.machine,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.building,
    required this.line,
    required this.process,
    required this.smv,
    required this.cause,
    required this.user,
    required this.status,
    required this.lossQty,
  });

  /// Already updated (loss qty / end time saved).
  bool get isClosed => lossQty.isNotEmpty || endTime.isNotEmpty;

  /// Technician finished, waiting for the loss qty update.
  bool get isCompleted =>
      status.toUpperCase().contains('COMPLETE') && !isClosed;

  bool get isRunning {
    final s = status.toUpperCase();
    return !isClosed && (s.contains('START') || s.contains('PROGRESS'));
  }

  String get label => isClosed
      ? 'CLOSED'
      : (isCompleted ? 'COMPLETED' : (isRunning ? 'IN PROGRESS' : 'PENDING'));
}

class UpdateDowntimeService {
  static const _url =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/CTL_DOWNTIME_NEW';

  static String _fmt(dynamic v, String f) {
    final t = DateTime.tryParse('$v');
    return t == null ? '' : DateFormat(f).format(t); // shown as-is, no tz shift
  }

  static String _s(dynamic v) => (v == null || '$v' == 'null') ? '' : '$v';

  /// GET_IE_DATA: my downtime entries, newest first.
  static Future<List<UpdateDowntimeEntry>> myEntries(
      String userId, String company) async {
    try {
      final uri = Uri.parse(_url).replace(queryParameters: {
        'p_type': 'GET_IE_DATA',
        'p_user': userId,
        'login_company': company,
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return [];
      final body = jsonDecode(resp.body);
      if (body['status'] != 'success') return [];
      final out = <UpdateDowntimeEntry>[];
      for (final e in (body['result'] as List? ?? [])) {
        final m = Map<String, dynamic>.from(e as Map);
        out.add(UpdateDowntimeEntry(
          dwId: _s(m['DW_ID']),
          machine: _s(m['DWD_AMIM_NAME']),
          date: _fmt(m['TRUNC(DW_DATE)'], 'dd/MM/yyyy'),
          startTime: _fmt(m['START_TIME'], 'hh:mm a'),
          endTime: _fmt(m['END_TIME'], 'hh:mm a'),
          building: _s(m['LCH_NAME']),
          line: _s(m['LINE_NO']),
          process: _s(m['PROCESS_NAME']),
          smv: _s(m['DW_SMV']),
          cause: _s(m['DOWNTIME_CAUSE']),
          user: _s(m['RESPONSIBLE']),
          status: _s(m['TEC_STATUS']),
          lossQty: _s(m['DW_GMT_LOSS_QTY']),
        ));
      }
      // Only COMPLETED entries that still need the loss qty update.
      final pending = out.where((e) => e.isCompleted).toList()
        ..sort((a, b) => (int.tryParse(b.dwId) ?? 0)
            .compareTo(int.tryParse(a.dwId) ?? 0));
      return pending;
    } catch (_) {
      return [];
    }
  }

  /// Update = IE_CLOSE (sets loss qty and closes the downtime).
  /// Returns {success, message}.
  static Future<Map<String, dynamic>> update({
    required String dwId,
    required String userId,
    required String lossQty,
  }) async {
    try {
      final uri = Uri.parse(_url).replace(queryParameters: {
        'd_type': 'IE_CLOSE',
        'P_USER': userId,
        'P_DW_ID': dwId,
        'P_LOS_QTY': lossQty,
      });
      final resp = await http.post(uri).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        return {'success': false, 'message': 'Server error (${resp.statusCode})'};
      }
      final j = jsonDecode(resp.body);
      return {'success': j['success'] == true, 'message': '${j['message'] ?? ''}'};
    } catch (_) {
      return {'success': false, 'message': 'Network error'};
    }
  }
}