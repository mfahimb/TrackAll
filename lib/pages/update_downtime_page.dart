import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'widgets/top_menu_bar.dart';
import 'package:trackall_app/services/downtime/update_downtime_service.dart';

const _bg = Color(0xFFF0F4FA);
const _blue = Color(0xFF1A73E8);
const _green = Color(0xFF0F9D58);
const _orange = Color(0xFFF59E0B);
const _border = Color(0xFFCBD5E1);
const _textPri = Color(0xFF0F172A);
const _textSec = Color(0xFF64748B);

// ── Report list ─────────────────────────────────────────────────────

class UpdateDowntimePage extends StatefulWidget {
  const UpdateDowntimePage({super.key});
  @override
  State<UpdateDowntimePage> createState() => _UpdateDowntimePageState();
}

class _UpdateDowntimePageState extends State<UpdateDowntimePage> {
  List<UpdateDowntimeEntry> _list = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString('userId') ?? '';
    final cid = prefs.getString('selected_company_id') ?? '';
    List<UpdateDowntimeEntry> l = [];
    try {
      l = await UpdateDowntimeService.myEntries(uid, cid);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _list = l;
      _loading = false;
    });
  }

  Future<void> _open(UpdateDowntimeEntry e) async {
    final done = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => DowntimeUpdatePage(entry: e)));
    if (done == true) _load();
  }

  @override
  Widget build(BuildContext context) {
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
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: _list.isEmpty
                          ? ListView(children: const [
                              SizedBox(height: 120),
                              Icon(Icons.inbox_rounded,
                                  size: 56, color: Color(0xFFCBD5E1)),
                              SizedBox(height: 10),
                              Center(
                                  child: Text('No downtime entries',
                                      style: TextStyle(color: _textSec))),
                            ])
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                              itemCount: _list.length + 1,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, i) =>
                                  i == 0 ? _header() : _card(_list[i - 1]),
                            ),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }

  Widget _header() => Container(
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
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Update Downtime',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
            Text('Tap a COMPLETED entry to close it',
                style: TextStyle(color: Color(0xFFCFE3FA), fontSize: 11)),
          ]),
        ]),
      );

  Widget _row(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 14, color: _textSec),
          const SizedBox(width: 6),
          Text('$label: ',
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _textSec)),
          Expanded(
            child: Text(value.isEmpty ? '-' : value,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _textPri)),
          ),
        ]),
      );

  Widget _card(UpdateDowntimeEntry e) {
    final c = e.isClosed
        ? _textSec
        : (e.isCompleted ? _green : (e.isRunning ? _orange : _blue));
    return GestureDetector(
      onTap: e.isCompleted ? () => _open(e) : null,
      child: Opacity(
        opacity: e.isCompleted ? 1 : 0.8,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: e.isCompleted
                    ? _green.withValues(alpha: 0.5)
                    : const Color(0xFFE2E8F0)),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 5, color: c),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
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
                            child: Text(e.label,
                                style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: c)),
                          ),
                        ]),
                        const SizedBox(height: 4),
                        _row(Icons.calendar_today_rounded, 'Date',
                            '${e.date}  ${e.startTime}'),
                        _row(Icons.linear_scale_rounded, 'Line', e.line),
                        _row(Icons.settings_rounded, 'Process', e.process),
                        _row(Icons.report_problem_rounded, 'Cause', e.cause),
                        if (e.isClosed)
                          _row(Icons.inventory_2_rounded, 'Loss qty',
                              e.lossQty.isEmpty ? '-' : e.lossQty),
                      ]),
                ),
              ),
              if (e.isCompleted)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Center(
                      child: Icon(Icons.chevron_right_rounded,
                          color: _green, size: 26)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ── Update form (same layout as entry, read-only, no scanner) ───────

class DowntimeUpdatePage extends StatefulWidget {
  final UpdateDowntimeEntry entry;
  const DowntimeUpdatePage({super.key, required this.entry});
  @override
  State<DowntimeUpdatePage> createState() => _DowntimeUpdatePageState();
}

class _DowntimeUpdatePageState extends State<DowntimeUpdatePage> {
  final _loss = TextEditingController();
  final _endTime = DateTime.now(); // system time when form opens
  bool _saving = false;

  @override
  void dispose() {
    _loss.dispose();
    super.dispose();
  }

  void _snack(String m, Color c) {
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m, style: const TextStyle(fontWeight: FontWeight.w600)),
      backgroundColor: c,
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _update() async {
    final q = _loss.text.trim();
    if (q.isEmpty) {
      _snack('Required: Loss qty', _orange);
      return;
    }
    setState(() => _saving = true);
    final prefs = await SharedPreferences.getInstance();
    final r = await UpdateDowntimeService.update(
      dwId: widget.entry.dwId,
      userId: prefs.getString('userId') ?? '',
      lossQty: q,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (r['success'] == true) {
      _snack('${r['message']}', _green);
      Navigator.pop(context, true);
    } else {
      _snack('${r['message']}'.isEmpty ? 'Update failed' : '${r['message']}',
          const Color(0xFFEF4444));
    }
  }

  Widget _box(String label, Widget child, {bool locked = true}) => Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        decoration: BoxDecoration(
          color: locked ? const Color(0xFFF1F5F9) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: locked ? const Color(0xFFE2E8F0) : _blue),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                  color: _textSec)),
          const SizedBox(height: 3),
          child,
        ]),
      );

  Widget _ro(String label, String text, {bool lock = false}) => _box(
        label,
        Row(children: [
          Expanded(
              child: Text(text.isEmpty ? '-' : text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: _textPri))),
          if (lock) const Icon(Icons.lock_rounded, size: 14, color: _textSec),
        ]),
      );

  Widget _two(Widget a, Widget b) => Row(children: [
        Expanded(child: a),
        const SizedBox(width: 8),
        Expanded(child: b),
      ]);

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    return Scaffold(
      backgroundColor: _bg,
      body: Column(children: [
        const TopMenuBar(),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width >= 700 ? 720 : 480),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A5FB4),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded,
                            color: Colors.white),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Close Downtime',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            Text('Enter loss qty and update',
                                style: TextStyle(
                                    color: Color(0xFFCFE3FA), fontSize: 11)),
                          ]),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(children: [
                      _ro('Machine', e.machine),
                      const SizedBox(height: 8),
                      _two(_ro('Date', e.date), _ro('Start time', e.startTime)),
                      const SizedBox(height: 8),
                      _two(_ro('Building', e.building), _ro('Line no', e.line)),
                      const SizedBox(height: 8),
                      _two(_ro('Process', e.process), _ro('SMV', e.smv)),
                      const SizedBox(height: 8),
                      _ro('Cause', e.cause),
                      const SizedBox(height: 8),
                      _ro('Responsible', e.user),
                      const SizedBox(height: 8),
                      _two(
                        _ro('End time', DateFormat('hh:mm a').format(_endTime),
                            lock: true),
                        _box(
                          'Loss qty',
                          TextField(
                            controller: _loss,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Enter qty',
                              hintStyle: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: _textSec),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: _textPri),
                          ),
                          locked: false,
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _saving ? null : _update,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        backgroundColor: _blue,
                        disabledBackgroundColor: _blue.withValues(alpha: 0.6),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        elevation: 2,
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('UPDATE',
                              style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: 1)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ]),
    );
  }
}