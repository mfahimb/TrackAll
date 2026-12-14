import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show debugPrint;

// TODO(api): replace every stub below with the real ORDS call.
// All methods currently return mock data so the UI can be tested.

class BundleInfo {
  final String qr, bundleNo, order, color, size;
  final String phId; // production header id returned by the INSERT (scan) call
  final int bundleQty, prodQty;
  final Map<String, dynamic> raw; // full API row (POD_ID, POD_BDL_ID ...) for save
  const BundleInfo({
    required this.qr,
    required this.bundleNo,
    required this.order,
    required this.color,
    required this.size,
    required this.bundleQty,
    required this.prodQty,
    this.phId = '',
    this.raw = const {},
  });
}

class BundleReceiveService {
  static const _base =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/bundleqr/production';

  static Future<void> _wait() =>
      Future.delayed(const Duration(milliseconds: 250));

  /// Generic LOV call: returns [{R, D}] with R as String.
  static Future<List<Map<String, String>>> _lov(
      String pType, String company) async {
    final uri = Uri.parse(_base)
        .replace(queryParameters: {'p_type': pType, 'login_company': company});
    final resp = await http.get(uri).timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception('Server error ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded['status'] != 'success') {
      throw Exception(decoded['message'] ?? 'Failed to load data');
    }
    final list = (decoded['result'] as List?) ?? [];
    // API can return the same row many times (GET_LINE does) -> unique by R.
    final seen = <String>{};
    final out = <Map<String, String>>[];
    for (final e in list) {
      final r = (e['R'] ?? '').toString();
      if (r.isEmpty || !seen.add(r)) continue;
      out.add({'R': r, 'D': (e['D'] ?? '').toString()});
    }
    return out;
  }

  /// GET_DEPT
  static Future<List<Map<String, String>>> fetchDepartments(String company) =>
      _lov('GET_DEPT', company);

  /// GET_LINE (assumes the same {D, R} result shape as GET_DEPT)
  static Future<List<Map<String, String>>> fetchLines(String company) async {
    final l = await _lov('GET_LINE', company);
    l.sort((a, b) => a['D']!.compareTo(b['D']!));
    return l;
  }

  /// ORDS 555 returns an HTML error page, not JSON. Strip it to plain text
  /// and pull out the ORA-xxxxx message if there is one.
  static String _htmlToText(String html) => html
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _serverError(http.Response r, String step) {
    String msg = r.body.trim();
    try {
      final d = jsonDecode(msg);
      if (d is Map) {
        msg = (d['message'] ?? d['error'] ?? d['errorMessage'] ?? msg)
            .toString();
      }
    } catch (_) {
      // not JSON -> HTML error page
      final text = _htmlToText(msg);
      final ora = RegExp(r'ORA-\d+[^<]*').firstMatch(text);
      msg = ora != null ? ora.group(0)!.trim() : text;
    }
    debugPrint('❌ $step HTTP ${r.statusCode} => $msg');
    if (msg.length > 200) msg = msg.substring(0, 200);
    return _clean(msg.isEmpty ? 'Server error ${r.statusCode}' : msg);
  }

  /// "ORA-20006: message" -> "message"
  static String _clean(Object? m) =>
      m.toString().replaceFirst(RegExp(r'^ORA-\d+:\s*'), '');

  static String _url(Map<String, String> q) =>
      '$_base?${q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';

  /// 03-DEC-2026 10:19AM
  static String _phTime(DateTime d) {
    const m = [
      'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
      'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'
    ];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${d.day.toString().padLeft(2, '0')}-${m[d.month - 1]}-${d.year} '
        '${h.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'
        '${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// Search a decoded JSON tree for the first value under any of [keys].
  static String? _find(dynamic node, List<String> keys) {
    if (node is Map) {
      for (final e in node.entries) {
        if (keys.contains(e.key.toString().toLowerCase()) && e.value != null) {
          return e.value.toString();
        }
      }
      for (final v in node.values) {
        final r = _find(v, keys);
        if (r != null) return r;
      }
    } else if (node is List) {
      for (final v in node) {
        final r = _find(v, keys);
        if (r != null) return r;
      }
    }
    return null;
  }

  /// Scan flow: POST INSERT -> p_ph_id -> GET GET_QR_DATA by p_ph_id.
  /// dept / line are the R values (ids) from GET_DEPT / GET_LINE.
  /// Returns null if nothing came back.
  static Future<BundleInfo?> scanBundle({
    required String qr,
    required String dept,
    required String line,
    required String company,
    required String user,
  }) async {
        debugPrint('📡 SCAN INSERT URL => ${_url({
          'd_type': 'INSERT',
          'p_dept': dept,
          'p_bundle_qr': qr,
          'login_company': company,
          'p_line': line,
          'p_user': user,
          'p_ph_id': '',
          'p_ph_no': '',
          'p_ph_prod_tim': _phTime(DateTime.now()),
        })}');
    // 1) INSERT
    final post = await http
        .post(Uri.parse(_url({
          'd_type': 'INSERT',
          'p_dept': dept,
          'p_bundle_qr': qr,
          'login_company': company,
          'p_line': line,
          'p_user': user,
          'p_ph_id': '',
          'p_ph_no': '',
          'p_ph_prod_tim': _phTime(DateTime.now()),
        })))
        .timeout(const Duration(seconds: 30));
    debugPrint('📡 SCAN INSERT => ${post.statusCode}');
    if (post.statusCode != 200) {
      throw Exception(_serverError(post, 'SCAN INSERT'));
    }
    final postBody = post.body.trim();
    dynamic pd;
    if (postBody.isNotEmpty) {
      try {
        pd = jsonDecode(postBody);
      } catch (_) {
        pd = null;
      }
    }
    if (pd is Map && pd['status'] != null && pd['status'] != 'success') {
      throw Exception(_clean(pd['message'] ?? 'Scan failed'));
    }
    // TODO(api): confirm where the INSERT response returns the new ph id
    // (body or response header).
    String? phId = _find(pd, ['p_ph_id', 'ph_id', 'ph_id_out']);
    if (phId == null || phId.isEmpty) {
      for (final e in post.headers.entries) {
        final k = e.key.toLowerCase();
        if (k == 'p_ph_id' || k == 'ph_id' || k == 'x-ph-id') {
          phId = e.value;
          break;
        }
      }
    }
    if (phId == null || phId.isEmpty) {
      throw Exception('Scan saved but p_ph_id not found. '
          'Body: ${postBody.isEmpty ? '(empty)' : postBody}. '
          'Headers: ${post.headers.keys.join(', ')}');
    }

    // 2) GET by ph id
    final resp = await http
        .get(Uri.parse(_url({'p_type': 'GET_QR_DATA', 'p_ph_id': phId})))
        .timeout(const Duration(seconds: 30));
    debugPrint('📡 GET_QR_DATA => ${resp.statusCode}');
    if (resp.statusCode != 200) {
      throw Exception(_serverError(resp, 'GET_QR_DATA'));
    }
    if (resp.body.trim().isEmpty) return null;
    final decoded = jsonDecode(resp.body);
    if (decoded['status'] != 'success') {
      throw Exception(_clean(decoded['message'] ?? 'Failed to load data'));
    }
    final list = (decoded['result'] as List?) ?? [];
    if (list.isEmpty) return null;
    final row = Map<String, dynamic>.from(list.first as Map);

    String str(List<String> keys) {
      for (final k in keys) {
        final v = row[k];
        if (v != null) return v.toString();
      }
      return '';
    }

    int intOf(List<String> keys) =>
        int.tryParse(str(keys).split('.').first) ?? 0;

    return BundleInfo(
      qr: qr,
      bundleNo: str(['PD_NO']),
      order: str(['BPO_PO_NO']),
      color: str(['PD_COLOR']),
      size: str(['PD_SIZE']),
      bundleQty: intOf(['BDL_QTY']),
      prodQty: intOf(['PD_PROD_QTY']),
      phId: phId,
      raw: row,
    );
  }

  static Future<List<Map<String, String>>> _query(
      Map<String, String> q, String labelKey) async {
    final resp = await http
        .get(Uri.parse(_url(q)))
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw Exception('Server error ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded['status'] != 'success') {
      throw Exception(_clean(decoded['message'] ?? 'Failed to load data'));
    }
    final list = (decoded['result'] as List?) ?? [];
    return list
        .map<Map<String, String>>((e) => {
              'R': (e['R'] ?? '').toString(),
              'D': (e[labelKey] ?? '').toString(),
            })
        .toList();
  }

  /// GET_ISSUE_TYPE -> Spot 52, Alter 51, Reject 53
  static Future<List<Map<String, String>>> fetchIssueTypes() =>
      _query({'p_type': 'GET_ISSUE_TYPE'}, 'ISSUE_TYPE_NAME');

  /// GET_ISSUE_NAME (needs LOGIN_GROUP of the selected company)
  static Future<List<Map<String, String>>> fetchIssueNames(
          String issueType, String loginGroup) =>
      _query({
        'p_type': 'GET_ISSUE_NAME',
        'p_issue_type': issueType,
        'login_group': loginGroup,
      }, 'ISSUE_NAME');

  /// Save issue entry for one bundle. Return {success: bool, message: String}.
  /// Issues are kept in memory and sent with saveReceive (p_qc_json).
  static Future<Map<String, dynamic>> saveIssue({
    required String bundleQr,
    required String issueType,
    required String rasQty,
    required List<Map<String, String>> rows,
    required String appUserId,
  }) async {
    return {'success': true, 'message': 'Issue saved'};
  }

  /// One UPDATE call per bundle. Issues go in p_qc_json.
  /// Returns {success, message, saved: [bundle qr, ...]}.
  static Future<Map<String, dynamic>> saveReceive({
    required String dept,
    required String line,
    required bool submit,
    required List<Map<String, dynamic>> bundles,
    required String company,
    required String appUserId,
  }) async {
    final saved = <String>[];
    for (final b in bundles) {
      final raw = Map<String, dynamic>.from((b['raw'] as Map?) ?? {});
      String pick(List<String> keys) {
        for (final k in keys) {
          final v = raw[k];
          if (v != null && v.toString().isNotEmpty) return v.toString();
        }
        return '';
      }

      final pdId = pick(['PD_ID']);
      final issues = ((b['issues'] as List?) ?? [])
          .map((i) => {
                'pd_id': int.tryParse(pdId),
                'qc_type': i['qc_type'],
                'issue_type': i['issue_type'],
                'reject_qty': i['reject_qty'],
              })
          .toList();

      final q = <String, String>{
        'd_type': 'UPDATE',
        'p_ph_id': '${b['ph_id']}',
        'p_ph_submit': submit ? 'Y' : 'N',
        'p_user': appUserId,
        'login_company': company,
        'p_dept': dept,
        'p_pd_id': pdId,
        'p_bpo_id': pick(['PD_BPO_ID', 'BPO_ID']),
        'p_size': '${b['size']}',
        'p_reject_qty': '${b['reject_qty']}',
        'p_prod_qty': '${b['prod_qty']}',
        'p_alter_qty': '${b['alter_qty']}',
        'p_spot_qty': '${b['spot_qty']}',
        'p_replace_qty': '${b['replace_qty']}',
        'p_pd_no': pick(['PD_NO']),
        'p_prod_type': pick(['PD_PROD_TYPE', 'PROD_TYPE']),
        'p_main_qty': pick(['PD_MAIN_QTY', 'BDL_QTY']),
        'p_pod_id': pick(['POD_ID', 'PD_POD_ID']),
        if (issues.isNotEmpty) 'p_qc_json': jsonEncode(issues),
      };
      q.removeWhere((k, v) => v.isEmpty);

      final no = '${b['bundle_no']}';
      debugPrint('📡 SAVE UPDATE URL => ${_url(q)}');
      try {
        final resp = await http
            .post(Uri.parse(_url(q)))
            .timeout(const Duration(seconds: 60));
        debugPrint('📡 SAVE UPDATE => ${resp.statusCode} ${resp.body}');
        if (resp.statusCode != 200) {
          return {
            'success': false,
            'message': 'Bundle $no: ${_serverError(resp, 'SAVE UPDATE')}',
            'saved': saved,
          };
        }
        String? err;
        try {
          final d = jsonDecode(resp.body);
          if (d is Map && d['status']?.toString().toLowerCase() == 'error') {
            err = d['message']?.toString();
          }
        } catch (_) {
          // the handler may build broken JSON when the message has quotes
          if (resp.body.contains('"status":"error"')) err = resp.body;
        }
        if (err != null) {
          return {
            'success': false,
            'message': 'Bundle $no: ${_clean(err)}',
            'saved': saved,
          };
        }
        saved.add('${b['bundle_qr']}');
      } catch (e) {
        return {
          'success': false,
          'message': 'Bundle $no: $e',
          'saved': saved,
        };
      }
    }
    return {'success': true, 'message': 'Saved', 'saved': saved};
  }
}