import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// TEMPORARY MOCK. No backend yet, so tasks live in a local JSON file
/// (a file, not SharedPreferences, because logout calls prefs.clear()).
/// When the API is ready, replace the bodies of the static methods below.
/// The page code does not need to change.

/// TEMP: these user IDs are treated as technicians. Replace with the
/// user-type field from the backend later.
const kMockTechnicianIds = <String>{'540150'};

/// TEMP: true = a technician sees ALL tasks (easy testing on one device).
/// false = only tasks whose responsible user == logged-in user id.
const kMockShowAllTasks = true;

/// TEMP: true = seeds 4 demo tasks when the task list is empty.
/// Set to false (or delete the demo block below) before going live.
const kMockSeedDemo = true;

class TechnicianTask {
  final String id;
  final String machineId;
  final String machineName;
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
  static bool isTechnician(String? userId) =>
      userId != null && kMockTechnicianIds.contains(userId.trim());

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
  static Future<List<TechnicianTask>> pendingFor(String userId) async {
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
    final now = DateTime.now();
    String msg;
    if (t.startAt == null) {
      t.startAt = now;
      msg = '${t.machineName}: work STARTED';
    } else {
      t.endAt = now;
      msg = '${t.machineName}: work FINISHED '
          '(${now.difference(t.startAt!).inMinutes} min)';
    }
    await _writeAll(all);
    return {'ok': true, 'msg': msg};
  }
}