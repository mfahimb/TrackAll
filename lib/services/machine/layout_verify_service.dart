import 'dart:convert';
import 'package:http/http.dart' as http;

class LayoutVerifyService {
  static const _base =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/machine_management';

  static Future<List<Map<String, dynamic>>> _get(
      Map<String, String> params) async {
    try {
      final uri = Uri.parse(_base).replace(queryParameters: params);
      final resp = await http.get(uri).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return [];
      final d = jsonDecode(resp.body);
      if (d['status'] != 'success') return [];
      return ((d['result'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String _pick(Map<String, dynamic> e, List<String> keys) {
    for (final k in keys) {
      final v = e[k];
      if (v != null && '$v'.isNotEmpty) return '$v';
    }
    return '';
  }

  /// Maps rows to {D: display, R: value}. Tries common key names, then
  /// falls back to the first value (id) and second value (name).
  static List<Map<String, String>> _pairsAuto(List<Map<String, dynamic>> rows,
      List<String> idKeys, List<String> nameKeys) {
    return rows
        .map((e) {
          var id = _pick(e, ['R', ...idKeys]);
          var name = _pick(e, ['D', ...nameKeys]);
          if (id.isEmpty && e.isNotEmpty) id = '${e.values.first}';
          if (name.isEmpty && e.length > 1) name = '${e.values.elementAt(1)}';
          return {'D': name.isEmpty ? id : name, 'R': id};
        })
        .where((e) => e['R']!.isNotEmpty)
        .toList();
  }

  static Future<List<Map<String, String>>> buyers(String company) async {
    final rows = await _get({'p_type': 'BUYER', 'login_company': company});
    // ignore: avoid_print
    print('BUYER rows=${rows.length} first=${rows.isEmpty ? '' : rows.first}');
    return _pairsAuto(rows, ['BUYER_ID', 'ID'], ['BUYER_NAME', 'NAME']);
  }

  static Future<List<Map<String, String>>> styles(
      String buyer, String company) async {
    final rows = await _get(
        {'p_type': 'STYLE', 'p_buyer': buyer, 'login_company': company});
    // ignore: avoid_print
    print('STYLE rows=${rows.length} first=${rows.isEmpty ? '' : rows.first}');
    return _pairsAuto(
        rows, ['STYLE_ID', 'ID'], ['STYLE_NO', 'STYLE_NAME', 'NAME']);
  }

  static Future<List<Map<String, String>>> layouts(String style) async {
    final rows = await _get({'p_type': 'LAYOUT_LIST', 'p_style': style});
    // ignore: avoid_print
    print('LAYOUT_LIST rows=${rows.length} first=${rows.isEmpty ? '' : rows.first}');
    return _pairsAuto(rows, ['MR_ML_ID', 'ML_ID', 'LAYOUT_ID', 'ID'],
        ['ML_LAYOUT_NO', 'LAYOUT_NO', 'LAYOUT', 'NAME']);
  }

    /// Returns {status, message}. Statuses seen so far: NOT_APPLICABLE, UPDATE_READY.
  static Future<Map<String, String>> verifyMachine({
    required String layoutId,
    required String mrId,
    required String processSl,
    required String machineQr,
  }) async {
    try {
      final uri = Uri.parse(_base).replace(queryParameters: {
        'p_type': 'MACHINE_VERIFY',
        'layout_id': layoutId,
        'mr_id': mrId,
        'process_sl': processSl,
        'machine_qr': machineQr,
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 30));
      // ignore: avoid_print
      print('MACHINE_VERIFY ${resp.statusCode}: ${resp.body}');
      try {
        final d = jsonDecode(resp.body);
        return {
          'status': '${d['status'] ?? ''}',
          'message': '${d['message'] ?? ''}',
        };
      } catch (_) {
        // Backend sent invalid JSON (unescaped quotes). Parse manually.
        final body = resp.body;
        final st = RegExp(r'"status"\s*:\s*"([^"]*)"').firstMatch(body);
        final mi = body.indexOf('"message"');
        var msg = '';
        if (mi != -1) {
          final c = body.indexOf(':', mi);
          final e = body.lastIndexOf('"');
          final s = body.indexOf('"', c + 1);
          if (s != -1 && e > s) msg = body.substring(s + 1, e);
        }
        return {'status': st?.group(1) ?? '', 'message': msg};
      }
    } catch (e) {
      return {'status': 'ERROR', 'message': 'Network error: $e'};
    }
  }

    /// POST d_type=LAYOUT_UPDATE_MACHINE. Returns {ok, message}.
  static Future<Map<String, dynamic>> updateMachine({
    required String mrId,
    required String machineId,
  }) async {
    try {
      final uri = Uri.parse(_base).replace(queryParameters: {
        'd_type': 'LAYOUT_UPDATE_MACHINE',
        'machine_id': machineId,
        'mr_id': mrId,
      });
      final resp = await http.post(uri).timeout(const Duration(seconds: 30));
      // ignore: avoid_print
      print('LAYOUT_UPDATE_MACHINE ${resp.statusCode}: ${resp.body}');
      String status = '', message = '';
      try {
        final d = jsonDecode(resp.body);
        status = '${d['status'] ?? ''}';
        message = '${d['message'] ?? ''}';
      } catch (_) {
        status = RegExp(r'"status"\s*:\s*"([^"]*)"')
                .firstMatch(resp.body)
                ?.group(1) ??
            '';
        message = resp.body;
      }
      final ok = resp.statusCode == 200 && status.toLowerCase() == 'success';
      return {'ok': ok, 'message': message};
    } catch (e) {
      return {'ok': false, 'message': 'Network error: $e'};
    }
  }

  static Future<List<Map<String, String>>> rows(String layoutId) async {
    final rows =
        await _get({'p_type': 'LAYOUT_VERIFY', 'layout_id': layoutId});
    // ignore: avoid_print
    print('LAYOUT_VERIFY layout_id=$layoutId rows=${rows.length}');
    return rows
        .map((e) => {
              'MR_ID': '${e['MR_ID']}',
              'ID': '${e['MR_MACHINE_ID']}',
              'SL': '${e['MR_PROCESS_SL']}',
              'OP': '${e['OP_NAME'] ?? ''}',
              'TYPE': '${e['MANUFACTURER_NAME'] ?? ''}',
            })
        .toList();
  }
}