import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widgets/top_menu_bar.dart';
import 'package:trackall_app/services/downtime/downtime_report_service.dart';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _orange = Color(0xFFF59E0B);
const _red = Color(0xFFEF4444);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);

String _mins(double? m) {
  if (m == null) return '-';
  final t = m.round();
  if (t < 60) return '${t}m';
  final h = t ~/ 60;
  if (h < 24) return '${h}h ${t % 60}m';
  return '${h ~/ 24}d ${h % 24}h';
}

class DowntimeReportPage extends StatefulWidget {
  const DowntimeReportPage({super.key});
  @override
  State<DowntimeReportPage> createState() => _DowntimeReportPageState();
}

class _DowntimeReportPageState extends State<DowntimeReportPage> {
  List<DowntimeReportItem> _all = [];
  bool _loading = true;
  String _filter = 'ALL'; // ALL | DONE | RUN | NOT
  String _q = '';
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final cid = prefs.getString('selected_company_id') ?? '';
    List<DowntimeReportItem> l = [];
    try {
      l = await DowntimeReportService.fetch(cid, _date);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _all = l;
      _loading = false;
    });
  }

  Future<void> _setDate(DateTime d) async {
    setState(() {
      _date = d;
      _loading = true;
    });
    await _load();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (d != null) _setDate(d);
  }

  Widget _arrow(IconData icon, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Icon(icon,
              color: onTap == null ? const Color(0xFFCBD5E1) : _textPri),
        ),
      );

  Widget _dateBar() {
    final n = DateTime.now();
    final isToday =
        _date.year == n.year && _date.month == n.month && _date.day == n.day;
    return Row(children: [
      _arrow(Icons.chevron_left_rounded,
          () => _setDate(_date.subtract(const Duration(days: 1)))),
      const SizedBox(width: 8),
      Expanded(
        child: GestureDetector(
          onTap: _pickDate,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.calendar_month_rounded, size: 18, color: _blue),
              const SizedBox(width: 8),
              Text(DateFormat('dd MMM yyyy').format(_date),
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: _textPri)),
              if (isToday) ...[
                const SizedBox(width: 8),
                const Text('TODAY',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: _blue)),
              ],
            ]),
          ),
        ),
      ),
      const SizedBox(width: 8),
      _arrow(
          Icons.chevron_right_rounded,
          isToday ? null : () => _setDate(_date.add(const Duration(days: 1)))),
    ]);
  }

  List<DowntimeReportItem> get _shown {
    final q = _q.trim().toLowerCase();
    return _all.where((e) {
      final okF = _filter == 'ALL' ||
          (_filter == 'DONE' && e.isCompleted) ||
          (_filter == 'RUN' && e.isRunning) ||
          (_filter == 'NOT' && e.isNotStarted);
      if (!okF) return false;
      if (q.isEmpty) return true;
      return [e.machine, e.technician, e.ie, e.process, e.cause, e.location]
          .any((s) => s.toLowerCase().contains(q));
    }).toList();
  }

  int _count(String f) => f == 'ALL'
      ? _all.length
      : _all
          .where((e) =>
              (f == 'DONE' && e.isCompleted) ||
              (f == 'RUN' && e.isRunning) ||
              (f == 'NOT' && e.isNotStarted))
          .length;

  Widget _chip(String key, String label, Color c) {
    final sel = _filter == key;
    return GestureDetector(
      onTap: () => setState(() => _filter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: sel ? c : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: sel ? c : const Color(0xFFE2E8F0)),
        ),
        child: Text('$label  ${_count(key)}',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: sel ? Colors.white : _textSec)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const TopMenuBar(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: _blue))
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxWidth:
                            MediaQuery.of(context).size.width >= 700 ? 720 : 480),
                    child: Column(children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                        child: Column(children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A5FB4),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(10)),
                                child: const Icon(Icons.assignment_rounded,
                                    color: Colors.white, size: 20),
                              ),
                              const SizedBox(width: 10),
                              const Text('Downtime Report',
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700)),
                            ]),
                          ),
                          const SizedBox(height: 10),
                          _dateBar(),
                          const SizedBox(height: 10),
                          TextField(
                            onChanged: (v) => setState(() => _q = v),
                            decoration: InputDecoration(
                              hintText: 'Search machine, technician, cause...',
                              hintStyle: const TextStyle(
                                  fontSize: 13, color: _textSec),
                              prefixIcon:
                                  const Icon(Icons.search_rounded, size: 20),
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 11),
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                      color: Color(0xFFE2E8F0))),
                              enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                      color: Color(0xFFE2E8F0))),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(children: [
                              _chip('ALL', 'All', _blue),
                              const SizedBox(width: 8),
                              _chip('DONE', 'Completed', _green),
                              const SizedBox(width: 8),
                              _chip('RUN', 'In progress', _orange),
                              const SizedBox(width: 8),
                              _chip('NOT', 'Not started', _red),
                            ]),
                          ),
                        ]),
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: _load,
                          child: list.isEmpty
                              ? ListView(children: const [
                                  SizedBox(height: 100),
                                  Icon(Icons.inbox_rounded,
                                      size: 56, color: Color(0xFFCBD5E1)),
                                  SizedBox(height: 10),
                                  Center(
                                      child: Text('No records',
                                          style: TextStyle(color: _textSec))),
                                ])
                              : ListView.separated(
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 6, 14, 24),
                                  itemCount: list.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 10),
                                  itemBuilder: (_, i) =>
                                      _ReportCard(item: list[i]),
                                ),
                        ),
                      ),
                    ]),
                  ),
                ),
        ),
      ]),
    );
  }
}

class _ReportCard extends StatefulWidget {
  final DowntimeReportItem item;
  const _ReportCard({required this.item});
  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  bool _open = false;

  Widget _kv(IconData icon, String k, String v, {Color? vc}) {
    if (v.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 14, color: _textSec),
        const SizedBox(width: 6),
        Text('$k: ',
            style: const TextStyle(
                fontSize: 12.5, fontWeight: FontWeight.w600, color: _textSec)),
        Expanded(
          child: Text(v,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: vc ?? _textPri)),
        ),
      ]),
    );
  }

  Widget _metric(String label, double? m, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(children: [
            Text(_mins(m),
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w900, color: c)),
            const SizedBox(height: 1),
            Text(label,
                style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: _textSec)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = widget.item;
    final c = e.isCompleted ? _green : (e.isNotStarted ? _red : _orange);
    return GestureDetector(
      onTap: () => setState(() => _open = !_open),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 5, color: c),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: Text(e.machine,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: _textPri)),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: c.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20)),
                          child: Text(
                              e.status.isEmpty ? '-' : e.status.toUpperCase(),
                              style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w900,
                                  color: c)),
                        ),
                        const Spacer(),
                        Icon(
                            _open
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: _textSec),
                      ]),
                      const SizedBox(height: 4),
                      _kv(Icons.calendar_today_rounded, 'Date', e.date),
                      _kv(Icons.apartment_rounded, 'Location', e.location),
                      _kv(Icons.settings_rounded, 'Process', e.process),
                      _kv(Icons.report_problem_rounded, 'Cause', e.cause,
                          vc: const Color(0xFFDC2626)),
                      const SizedBox(height: 8),
                      Row(children: [
                        _metric('Response', e.response, _blue),
                        const SizedBox(width: 6),
                        _metric('Repair', e.repair, _green),
                        const SizedBox(width: 6),
                        _metric('IE delay', e.ieDelay, _orange),
                        const SizedBox(width: 6),
                        _metric('Total', e.total, _red),
                      ]),
                      if (_open) ...[
                        const Divider(height: 18),
                        _kv(Icons.engineering_rounded, 'Technician',
                            e.technician),
                        _kv(Icons.badge_rounded, 'IE', e.ie),
                        _kv(Icons.groups_rounded, 'Resp. dept', e.dept),
                        _kv(Icons.category_rounded, 'Category', e.category),
                        _kv(Icons.linear_scale_rounded, 'Line', e.line),
                        _kv(Icons.power_off_rounded, 'Machine off',
                            e.machineOff),
                        _kv(Icons.play_arrow_rounded, 'Tech start',
                            e.techStart),
                        _kv(Icons.stop_rounded, 'Tech end', e.techEnd),
                        _kv(Icons.power_rounded, 'Machine on', e.machineOn),
                        _kv(Icons.inventory_2_rounded, 'Loss qty', e.lossQty),
                        _kv(Icons.speed_rounded, 'SMV / CPM',
                            '${e.smv} / ${e.cpm}'),
                        _kv(Icons.sms_rounded, 'SMS', e.sms),
                      ],
                    ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}