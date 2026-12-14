import 'dart:convert';
import 'package:http/http.dart' as http;

/// Every list returns [{D: display, R: value, ...extras}].
class NewCtlDowntimeService {
  static const _base =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/CTL_DOWNTIME_NEW';

  static Future<List<Map<String, dynamic>>> _get(
      Map<String, String> params) async {
    try {
      final uri = Uri.parse(_base).replace(queryParameters: params);
      final resp = await http.get(uri).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return [];
      final decoded = jsonDecode(resp.body);
      if (decoded['status'] != 'success') return [];
      return ((decoded['result'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static List<Map<String, String>> _pairs(
          List<Map<String, dynamic>> rows, String d, String r) =>
      rows.map((e) => {'D': '${e[d]}', 'R': '${e[r]}'}).toList();

  static Future<List<Map<String, String>>> buildings(String company) async =>
      _pairs(
          await _get({'p_type': 'GET_BUILDING', 'login_company': company}),
          'D',
          'R');

  static Future<List<Map<String, String>>> lines(
          String building, String company) async =>
      _pairs(
          await _get({
            'p_type': 'GET_LINE',
            'building_id': building,
            'login_company': company,
          }),
          'LINE_NAME',
          'LINE_ID');

  /// Extras: SMV, ML_ID (MR_ML_ID), LAYOUT (ML_LAYOUT_NO)
  static Future<List<Map<String, String>>> processes(
      String line, String company) async {
    final rows = await _get({
      'p_type': 'GET_PROCESS',
      'line_id': line,
      'login_company': company,
    });
    return rows
        .map((e) => {
              'D': '${e['PROCESS_NAME']}',
              'R': '${e['PROCESS_ID']}',
              'SMV': '${e['SMV'] ?? ''}',
              'ML_ID': '${e['MR_ML_ID'] ?? ''}',
              'LAYOUT': '${e['ML_LAYOUT_NO'] ?? ''}',
            })
        .toList();
  }

  static Future<List<Map<String, String>>> machines(
          String mlId, String processId, String company) async =>
      _pairs(
          await _get({
            'p_type': 'GET_MACHINE_NO',
            'ml_id': mlId,
            'process_id': processId,
            'login_company': company,
          }),
          'D',
          'R');

  static Future<List<Map<String, String>>> departments(String company) async =>
      _pairs(
          await _get({'p_type': 'GET_RES_DEPT', 'login_company': company}),
          'DEPT_NAME',
          'DEPT_ID');

  static Future<List<Map<String, String>>> users(
          String dept, String company) async =>
      _pairs(
          await _get({
            'p_type': 'GET_RES_USER',
            'dept_id': dept,
            'login_company': company,
          }),
          'D',
          'R');

  static Future<List<Map<String, String>>> causes(String company) async =>
      _pairs(await _get({'p_type': 'GET_CAUSES', 'login_company': company}),
          'D', 'R');

            /// GET_DATA: building/line/process/SMV for a scanned machine. Null if none.
  static Future<Map<String, String>?> machineData(
      String machineId, String company) async {
    final rows = await _get({
      'p_type': 'GET_DATA',
      'machine_id': machineId,
      'login_company': company,
    });
    if (rows.isEmpty) return null;
    final e = rows.first;
    return {
      'BUILDING_ID': '${e['BUILDING_ID'] ?? ''}',
      'BUILDING_NAME': '${e['BUILDING_NAME'] ?? ''}',
      'LINE_ID': '${e['LINE_ID'] ?? ''}',
      'LINE_NAME': '${e['LINE_NAME'] ?? ''}',
      'PROCESS_ID': '${e['PROCESS_ID'] ?? ''}',
      'PROCESS_NAME': '${e['PROCESS_NAME'] ?? ''}',
      'SMV': '${e['SMV'] ?? ''}',
      'MACHINE_NAME': '${e['MACHINE_NAME'] ?? ''}',
      'MACHINE_ID': '${e['MACHINE_ID'] ?? machineId}',
    };
  }

  /// GET_RES_USER without dept. Extra: DEPT (RES_DEPT_ID).
  static Future<List<Map<String, String>>> resUsers(String company) async {
    final rows = await _get({'p_type': 'GET_RES_USER', 'login_company': company});
    return rows
        .map((e) => {
              'D': '${e['D']}',
              'R': '${e['R']}',
              'DEPT': '${e['RES_DEPT_ID'] ?? ''}',
            })
        .toList();
  }

  static Future<List<Map<String, String>>> categories(String company) async =>
      _pairs(
          await _get({'p_type': 'GET_OP_CATEGORY', 'login_company': company}),
          'D',
          'R');

            static String _errText(String body) {
    try {
      final j = jsonDecode(body);
      final m = '${j['message'] ?? ''}';
      final d = '${j['detail'] ?? j['errorDetails'] ?? ''}';
      return d.isEmpty ? m : '$m | $d';
    } catch (_) {
      return body;
    }
  }

  /// POSTs JSON; ORDS binds each key to the :P_xxx bind of the same name.
  static Future<Map<String, dynamic>> save(Map<String, String> data) async {
    try {
      final resp = await http
          .post(
            Uri.parse(_base),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(data),
          )
          .timeout(const Duration(seconds: 30));
      final ok = resp.statusCode == 200 || resp.statusCode == 201;
      if (!ok) {
        // ignore: avoid_print
        print('SAVE ERROR ${resp.statusCode}: ${resp.body}');
      }
      return {
        'success': ok,
        'message': ok ? 'Saved successfully' : 'Save failed',
        'error': ok ? '' : '(${resp.statusCode}) ${_errText(resp.body)}',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Network error',
        'error': 'Network error: $e',
      };
    }
  }
}