import 'dart:convert';
import 'dart:typed_data';

/// Tiny dependency-free .xlsx writer (text + numbers, bold, column widths).
/// Needed because the `excel` package conflicts with `pdf` (xml version clash).
class XlsxSheet {
  final String name;
  final Map<int, double> widths;
  final Set<int> boldCols;
  final List<List<Object?>> rows = [];
  final Set<int> _boldRows = {};

  XlsxSheet(this.name, {this.widths = const {}, this.boldCols = const {}});

  /// Cell values: String, num or null (empty).
  void add(List<Object?> row, {bool bold = false}) {
    if (bold) _boldRows.add(rows.length);
    rows.add(row);
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  static String _col(int i) {
    var n = i + 1;
    var s = '';
    while (n > 0) {
      final r = (n - 1) % 26;
      s = String.fromCharCode(65 + r) + s;
      n = (n - 1) ~/ 26;
    }
    return s;
  }

  String toXml() {
    final b = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    if (widths.isNotEmpty) {
      b.write('<cols>');
      final keys = widths.keys.toList()..sort();
      for (final k in keys) {
        b.write('<col min="${k + 1}" max="${k + 1}" width="${widths[k]}" customWidth="1"/>');
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    for (var r = 0; r < rows.length; r++) {
      b.write('<row r="${r + 1}">');
      for (var c = 0; c < rows[r].length; c++) {
        final v = rows[r][c];
        if (v == null) continue;
        final ref = '${_col(c)}${r + 1}';
        final st = (_boldRows.contains(r) || boldCols.contains(c)) ? ' s="1"' : '';
        if (v is num) {
          b.write('<c r="$ref"$st><v>$v</v></c>');
        } else {
          b.write('<c r="$ref"$st t="inlineStr"><is><t xml:space="preserve">${_esc(v.toString())}</t></is></c>');
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }
}

class XlsxBuilder {
  static const _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

  static Uint8List build(List<XlsxSheet> sheets) {
    final files = <String, List<int>>{};
    List<int> u(String s) => utf8.encode(s);

    final overrides = StringBuffer();
    final wbSheets = StringBuffer();
    final wbRels = StringBuffer();
    for (var i = 0; i < sheets.length; i++) {
      final n = i + 1;
      overrides.write('<Override PartName="/xl/worksheets/sheet$n.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
      wbSheets.write('<sheet name="${XlsxSheet._esc(sheets[i].name)}" sheetId="$n" r:id="rId$n"/>');
      wbRels.write('<Relationship Id="rId$n" Type="$_rel/worksheet" Target="worksheets/sheet$n.xml"/>');
      files['xl/worksheets/sheet$n.xml'] = u(sheets[i].toXml());
    }
    final styleId = sheets.length + 1;
    wbRels.write('<Relationship Id="rId$styleId" Type="$_rel/styles" Target="styles.xml"/>');

    files['[Content_Types].xml'] = u(
        '$_head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '$overrides'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>');
    files['_rels/.rels'] = u(
        '$_head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/></Relationships>');
    files['xl/workbook.xml'] = u(
        '$_head<workbook xmlns="$_ns" xmlns:r="$_rel"><sheets>$wbSheets</sheets></workbook>');
    files['xl/_rels/workbook.xml.rels'] = u(
        '$_head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">$wbRels</Relationships>');
    files['xl/styles.xml'] = u(
        '$_head<styleSheet xmlns="$_ns">'
        '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>');

    return _zipStore(files);
  }

  // ── minimal ZIP writer (stored, no compression) ──────────────────────
  static final List<int> _crcTable = () {
    final t = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
      }
      t[n] = c;
    }
    return t;
  }();

  static int _crc32(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static Uint8List _zipStore(Map<String, List<int>> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();
    void w16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
    void w32(BytesBuilder b, int v) =>
        b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
    const dosDate = ((2026 - 1980) << 9) | (1 << 5) | 1;
    var count = 0;

    files.forEach((name, data) {
      final nameB = utf8.encode(name);
      final crc = _crc32(data);
      final offset = out.length;

      // local file header
      w32(out, 0x04034b50);
      w16(out, 20);
      w16(out, 0x0800);
      w16(out, 0); // stored
      w16(out, 0); // time
      w16(out, dosDate);
      w32(out, crc);
      w32(out, data.length);
      w32(out, data.length);
      w16(out, nameB.length);
      w16(out, 0);
      out.add(nameB);
      out.add(data);

      // central directory entry
      w32(central, 0x02014b50);
      w16(central, 20);
      w16(central, 20);
      w16(central, 0x0800);
      w16(central, 0);
      w16(central, 0);
      w16(central, dosDate);
      w32(central, crc);
      w32(central, data.length);
      w32(central, data.length);
      w16(central, nameB.length);
      w16(central, 0); // extra
      w16(central, 0); // comment
      w16(central, 0); // disk
      w16(central, 0); // internal attrs
      w32(central, 0); // external attrs
      w32(central, offset);
      central.add(nameB);
      count++;
    });

    final cdOffset = out.length;
    final cd = central.toBytes();
    out.add(cd);
    w32(out, 0x06054b50);
    w16(out, 0);
    w16(out, 0);
    w16(out, count);
    w16(out, count);
    w32(out, cd.length);
    w32(out, cdOffset);
    w16(out, 0);
    return out.toBytes();
  }
}
