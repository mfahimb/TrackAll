import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:trackall_app/services/production_study/production_study_export.dart';
import 'package:trackall_app/services/production_study/production_study_service.dart';

const _root = 'https://trackall.rflgroupbd.com/ords/rpro/xxtrac_al';

/// Shows nothing unless this operator has earlier studies on the server.
class OperatorHistoryButton extends StatefulWidget {
  final ProductionStudy study;
  final String company;
  const OperatorHistoryButton({super.key, required this.study, required this.company});

  @override
  State<OperatorHistoryButton> createState() => _OperatorHistoryButtonState();
}

class _OperatorHistoryButtonState extends State<OperatorHistoryButton> {
  List<dynamic> _items = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, dynamic>> _get(String type, Map<String, String> q) async {
    final uri = Uri.parse('$_root/timestudy').replace(queryParameters: {
      'p_type': type,
      'login_company': widget.company,
      ...q,
    });
    final r = await http.get(uri).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<void> _load() async {
    if (widget.study.operatorKey.isEmpty) return;
    try {
      final j = await _get('TIMESTUDY_HISTORY', {
        'p_operator_key': widget.study.operatorKey,
        'p_client_uid': widget.study.clientUid,
      });
      if (mounted) setState(() => _items = (j['result'] as List?) ?? []);
    } catch (e) {
      debugPrint('[History] $e');
    }
  }

  /// Rebuilds the full study so the existing PDF / Excel code can be reused.
  Future<ProductionStudy> _fetchStudy(Object id) async {
    final j = await _get('TIMESTUDY_GET', {'p_study_id': '$id'});
    final s = ProductionStudy.fromJson(Map<String, dynamic>.from(j['study']));
    List<dynamic> list(String k) => (j[k] as List?) ?? const [];
    int at(dynamic v) => (v as num).toInt() - 1;
    double? num_(dynamic v) => (v as num?)?.toDouble();

    for (final e in list('rows')) {
      s.rows[at(e['row'])].bundle = num_(e['bundle']);
      s.rows[at(e['row'])].bobbin = num_(e['bobbin']);
    }
    for (final e in list('cycles')) {
      s.rows[at(e['row'])].cycles[at(e['cell'])] = num_(e['sec']);
    }
    for (final e in list('delays')) {
      s.rows[at(e['row'])].delays['${e['type']}'] = num_(e['sec'])!;
    }
    for (final e in list('hourly')) {
      s.hourly[at(e['hour'])] = (e['pcs'] as num).toInt();
    }
    for (final e in list('signs')) {
      s.signatures['${e['role']}'] = '${e['image']}'.replaceAll(RegExp(r'\s'), '');
    }
    return s;
  }

  Future<void> _download(Map<dynamic, dynamic> item, bool pdf) async {
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final s = await _fetchStudy(item['id']);
      final Uint8List bytes = pdf
          ? await ProductionStudyExport.buildPdf(s)
          : ProductionStudyExport.buildXlsx(s);
      await FilePicker.saveFile(
        fileName: 'ProductionStudy_${item['id']}.${pdf ? 'pdf' : 'xlsx'}',
        bytes: bytes,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Download failed: $e')));
    } finally {
      _busy = false;
    }
  }

  void _open() {
    showModalBottomSheet(
      context: context,
      builder: (sheet) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Previous reports', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final e in _items)
            ListTile(
              title: Text('${e['date']}: ${e['operation']}'),
              subtitle: Text('Style ${e['style'] ?? '-'}, ${e['capacity'] ?? '-'} pcs/hr'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Download PDF',
                  icon: const Icon(Icons.picture_as_pdf_outlined, color: Colors.red),
                  onPressed: () {
                    Navigator.pop(sheet);
                    _download(e, true);
                  },
                ),
                IconButton(
                  tooltip: 'Download Excel',
                  icon: const Icon(Icons.grid_on_rounded, color: Colors.green),
                  onPressed: () {
                    Navigator.pop(sheet);
                    _download(e, false);
                  },
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        onPressed: _open,
        icon: const Icon(Icons.history_rounded),
        label: Text('History (${_items.length})'),
      ),
    );
  }
}