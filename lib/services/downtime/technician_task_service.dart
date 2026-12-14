import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// TEMPORARY MOCK. No backend yet, so tasks live in a local JSON file
/// (a file, not SharedPreferences, because logout calls prefs.clear()).
/// When the API is ready, replace the bodies of the static methods below.
/// The page code does not need to change.

/// TEMP: these user IDs are treated as technicians. Replace with the
/// user-type field from the backend later.
const kMockTechnicianIds = <String>{};

/// TEMP: true = a technician sees ALL tasks (easy testing on one device).
/// false = only tasks whose responsible user == logged-in user id.
const kMockShowAllTasks = true;

/// TEMP: true = seeds 4 demo tasks when the task list is empty.
/// Set to false (or delete the demo block below) before going live.
const kMockSeedDemo = false;

class TechnicianTask {
  final String id;
  final String machineId;
  final String machineName;
  final String building;
  final String line;
  final String process;
  final String cause;
  final String dept;
  final String assignedTo; // responsible user (R value)
  final String createdBy;
  final DateTime createdAt;
  DateTime? startAt;
  DateTime? endAt;

  TechnicianTask({
    required this.id,
    required this.machineId,
    required this.machineName,
    this.building = '',
    required this.line,
    required this.process,
    required this.cause,
    required this.dept,
    required this.assignedTo,
    required this.createdBy,
    required this.createdAt,
    this.startAt,
    this.endAt,
  });

  /// 'pending' | 'running' | 'done'
  String get status =>
      endAt != null ? 'done' : (startAt != null ? 'running' : 'pending');

  Map<String, dynamic> toJson() => {
        'id': id,
        'machineId': machineId,
        'machineName': machineName,
        'building': building,
        'line': line,
        'process': process,
        'cause': cause,
        'dept': dept,
        'assignedTo': assignedTo,
        'createdBy': createdBy,
        'createdAt': createdAt.toIso8601String(),
        'startAt': startAt?.toIso8601String(),
        'endAt': endAt?.toIso8601String(),
      };

  factory TechnicianTask.fromJson(Map<String, dynamic> j) => TechnicianTask(
        id: '${j['id']}',
        machineId: '${j['machineId']}',
        machineName: '${j['machineName']}',
        building: '${j['building'] ?? ''}',
        line: '${j['line']}',
        process: '${j['process']}',
        cause: '${j['cause']}',
        dept: '${j['dept']}',
        assignedTo: '${j['assignedTo']}',
        createdBy: '${j['createdBy']}',
        createdAt: DateTime.parse('${j['createdAt']}'),
        startAt: j['startAt'] == null ? null : DateTime.parse('${j['startAt']}'),
        endAt: j['endAt'] == null ? null : DateTime.parse('${j['endAt']}'),
      );
}

class TechnicianTaskService {
  static const _lovUrl =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/get_lov';
  static const _technicalDeptId = '1039';

  /// Real check: user's department from LOGIN_USER_DEPT is "Technical".
  /// Any failure returns false, so the user gets the normal home page.
  static Future<bool> isTechnician(String? userId) async {
    if (userId == null || userId.trim().isEmpty) return false;
    try {
      final uri = Uri.parse(_lovUrl).replace(queryParameters: {
        'P_QRYTYP': 'LOGIN_USER_DEPT',
        'P_APP_USER': userId.trim(),
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) return false;
      final list = (jsonDecode(resp.body)['LOGIN_USER_DEPT'] as List?) ?? [];
      return list.any((e) =>
          '${e['DEPT_ID']}' == _technicalDeptId ||
          '${e['DEPT_NAME']}'.trim().toLowerCase() == 'technical');
    } catch (_) {
      return false;
    }
  }

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/technician_tasks_mock.json');
  }

   // In-memory copy: works on web (no file system) and as a cache on mobile.
  static List<TechnicianTask>? _mem;

  static Future<List<TechnicianTask>> _readAll() async {
    if (_mem != null) return _mem!;
    try {
      final f = await _file();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List;
        _mem = list
            .map((e) => TechnicianTask.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return _mem ??= [];
  }

  static Future<void> _writeAll(List<TechnicianTask> all) async {
    _mem = all;
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode(all.map((e) => e.toJson()).toList()));
    } catch (_) {} // web: memory only
  }

  /// Called by the downtime page after a successful save. One task per machine.
  static Future<void> addTasks(List<TechnicianTask> tasks) async {
    final all = await _readAll();
    all.addAll(tasks);
    await _writeAll(all);
  }

  /// Tasks to show for [userId]: not finished, newest first.
  static const _dtUrl =
      'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al/CTL_DOWNTIME_NEW';

  /// POST with query params (ORDS reads d_type / P_xxx from the URL).
  static Future<Map<String, dynamic>> _post(Map<String, String> q) async {
    try {
      final uri = Uri.parse(_dtUrl).replace(queryParameters: q);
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

  /// Real list: GET_TECH_DATA. Falls back to local data if the call fails.
  static Future<List<TechnicianTask>> pendingFor(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uri = Uri.parse(_dtUrl).replace(queryParameters: {
        'p_type': 'GET_TECH_DATA',
        'p_user': userId,
        'login_company': prefs.getString('selected_company_id') ?? '',
      });
      final resp = await http.get(uri).timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) return _pendingLocal(userId);
      final body = jsonDecode(resp.body);
      if (body['status'] != 'success') return _pendingLocal(userId);

      // Keep locally recorded start/finish times (until the API exists).
      final local = {for (final t in await _readAll()) t.id: t};
      final out = <TechnicianTask>[];
      for (final e in (body['result'] as List? ?? [])) {
        final m = Map<String, dynamic>.from(e as Map);
        final id = '${m['DW_ID']}';
        final st = '${m['TEC_STATUS']}'.toUpperCase();
        final prev = local[id];
        final t = TechnicianTask(
          id: id,
          machineId: '${m['DWD_AMIM_NAME']}',
          machineName: '${m['DWD_AMIM_NAME']}',
          building: '${m['LCH_NAME']}',
          line: '${m['LINE_NO']}',
          process: '${m['PROCESS_NAME']}',
          cause: '${m['DOWNTIME_CAUSE']}',
          dept: '${m['RESPONSIBLE']}',
          assignedTo: userId,
          createdBy: '${m['CREATED_BY']}',
          createdAt:
              DateTime.tryParse('${m['START_TIME']}') ?? DateTime.now(),
          startAt: prev?.startAt,
          endAt: prev?.endAt,
        );
        // Server status wins when it says started/finished.
        if (t.startAt == null && (st.contains('START') || st.contains('PROGRESS'))) {
          t.startAt = t.createdAt;
        }
        if (st.contains('FINISH') || st.contains('COMPLETE') || st == 'DONE') {
          t.endAt ??= DateTime.now();
        }
        out.add(t);
      }
      await _writeAll(out); // so scanTask can find them by id
      return out.where((t) => t.status != 'done').toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    } catch (_) {
      return _pendingLocal(userId);
    }
  }

  static Future<List<TechnicianTask>> _pendingLocal(String userId) async {
    var all = await _readAll();
    if (kMockSeedDemo && all.isEmpty) {
      final now = DateTime.now();
      TechnicianTask d(int i, String m, String line, String proc, String cause,
              String dept, int agoMin,
              {int? startedAgoMin}) =>
          TechnicianTask(
            id: 'demo_$i',
            machineId: m,
            machineName: m,
            line: line,
            process: proc,
            cause: cause,
            dept: dept,
            assignedTo: userId,
            createdBy: '552181',
            createdAt: now.subtract(Duration(minutes: agoMin)),
            startAt: startedAgoMin == null
                ? null
                : now.subtract(Duration(minutes: startedAgoMin)),
          );
      all = [
        d(1, 'SNLS-0412', 'L-05', 'Collar Attach', 'Machine breakdown',
            'Maintenance', 8),
        d(2, 'BTH-0087', 'L-05', 'Button Hole', 'Needle break', 'Maintenance',
            25),
        d(3, 'OVL-0231', 'L-02', 'Side Seam Overlock', 'Tension problem',
            'Maintenance', 55,
            startedAgoMin: 12),
        d(4, 'SNLS-0399', 'L-07', 'Cuff Run Stitch', 'Motor noise',
            'Maintenance', 120),
      ];
      await _writeAll(all);
    }
    final mine = all.where((t) =>
        t.status != 'done' && (kMockShowAllTasks || t.assignedTo == userId));
    return mine.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Scan logic: 1st scan of a machine = start, 2nd scan = finish.
  /// Returns {ok: bool, msg: String}.
  static Future<Map<String, dynamic>> scan({
    required String userId,
    required String oid,
    required String name,
  }) async {
    final all = await _readAll();
    final cands = all.where((t) =>
        t.status != 'done' &&
        (kMockShowAllTasks || t.assignedTo == userId) &&
        (t.machineId == oid || t.machineId == name || t.machineName == name));
    if (cands.isEmpty) {
      return {'ok': false, 'msg': 'No pending work for $name'};
    }
    final list = cands.toList();
    final t = list.firstWhere((e) => e.status == 'running',
        orElse: () => list.first);
    final now = DateTime.now();
    String msg;
    if (t.startAt == null) {
      t.startAt = now;
      msg = '$name: work STARTED';
    } else {
      t.endAt = now;
      final m = now.difference(t.startAt!).inMinutes;
      msg = '$name: work FINISHED ($m min)';
    }
    await _writeAll(all);
    return {'ok': true, 'msg': msg};
  }
    /// Scan for ONE specific task. 1st scan = start, 2nd = finish.
  /// [skipMatch] is for demo tasks only (their machine names are fake).
  static Future<Map<String, dynamic>> scanTask({
    required String taskId,
    required String oid,
    required String name,
    bool skipMatch = false,
    String remarks = 'Working Done',
  }) async {
    final all = await _readAll();
    final found = all.where((e) => e.id == taskId).toList();
    if (found.isEmpty) return {'ok': false, 'msg': 'Task not found'};
    final t = found.first;
    if (t.status == 'done') return {'ok': false, 'msg': 'Already finished'};
    final match = t.machineId == oid ||
        t.machineId == name ||
        t.machineName == name;
    if (!skipMatch && !match) {
      return {
        'ok': false,
        'msg': 'Wrong machine. This task is for ${t.machineName}'
      };
    }
    final starting = t.startAt == null;
    String msg;
    if (t.id.startsWith('demo_')) {
      msg = starting ? 'Working Started' : 'Machine Problem Solved';
    } else {
      final prefs = await SharedPreferences.getInstance();
      final r = await _post({
        'd_type': starting ? 'TECH_START' : 'TECH_COMPLETE',
        'P_DW_AMIM_ID': oid, // scanned machine's OID
        'P_USER': prefs.getString('userId') ?? '',
        if (!starting) 'P_REMARKS': remarks,
      });
      if (r['success'] != true) {
        return {
          'ok': false,
          'msg': '${r['message']}'.isEmpty ? 'Failed' : '${r['message']}'
        };
      }
      msg = '${r['message']}';
    }
    final now = DateTime.now();
    if (starting) {
      t.startAt = now;
    } else {
      t.endAt = now;
    }
    await _writeAll(all);
    return {'ok': true, 'msg': msg};
  }
}