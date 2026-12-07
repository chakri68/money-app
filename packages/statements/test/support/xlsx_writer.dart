/// A small `.xlsx` writer for synthetic test workbooks: shared or inline
/// strings, numbers, dates as styled serials, formula strings, several
/// sheets (hidden ones too), merged ranges.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:money_statements/money_statements.dart';

/// A formula cell whose cached result is text.
final class FormulaText {
  final String value;
  const FormulaText(this.value);
}

/// A number shown in a custom date format (`dd-mmm-yyyy`).
final class CustomDate {
  final Day day;
  const CustomDate(this.day);
}

final class XSheet {
  final String name;
  final List<List<Object?>> rows;
  final bool hidden;
  final List<String> merges;
  const XSheet(this.name, this.rows, {this.hidden = false, this.merges = const []});
}

String _col(int c) {
  var s = '';
  c++;
  while (c > 0) {
    final r = (c - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    c = (c - 1) ~/ 26;
  }
  return s;
}

String _esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);

/// The serial of [d] in the 1900 system (or 1904).
int serialOf(Day d, {bool date1904 = false}) {
  final base = date1904 ? DateTime.utc(1904, 1, 1) : DateTime.utc(1899, 12, 30);
  return DateTime.utc(d.year, d.month, d.day).difference(base).inDays;
}

Uint8List buildXlsx(
  List<XSheet> sheets, {
  bool inlineStrings = false,
  bool date1904 = false,
  bool doctype = false,
  bool prefixed = false,
  bool stored = false,
  String Function(int sheet, String xml)? editSheetXml,
}) {
  final sst = <String>[];
  final sstIndex = <String, int>{};
  final p = prefixed ? 'x:' : '';
  final ns = prefixed ? 'xmlns:x' : 'xmlns';
  String sheetXml(XSheet s) {
    final b = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    if (doctype) b.write('<!DOCTYPE x [<!ENTITY a "aaaaaaaaaa">]>');
    b.write('<${p}worksheet $ns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><${p}sheetData>');
    for (var r = 0; r < s.rows.length; r++) {
      final row = s.rows[r];
      if (row.every((v) => v == null)) continue;
      b.write('<${p}row r="${r + 1}">');
      for (var c = 0; c < row.length; c++) {
        final v = row[c];
        if (v == null) continue;
        final ref = '${_col(c)}${r + 1}';
        switch (v) {
          case String() when inlineStrings:
            b.write('<${p}c r="$ref" t="inlineStr"><${p}is><${p}t>${_esc(v)}</${p}t></${p}is></${p}c>');
          case String():
            final i = sstIndex.putIfAbsent(v, () {
              sst.add(v);
              return sst.length - 1;
            });
            b.write('<${p}c r="$ref" t="s"><${p}v>$i</${p}v></${p}c>');
          case int() || double():
            b.write('<${p}c r="$ref"><${p}v>$v</${p}v></${p}c>');
          case Day():
            b.write('<${p}c r="$ref" s="1"><${p}v>${serialOf(v, date1904: date1904)}</${p}v></${p}c>');
          case CustomDate(:final day):
            b.write('<${p}c r="$ref" s="2"><${p}v>${serialOf(day, date1904: date1904)}</${p}v></${p}c>');
          case FormulaText(:final value):
            b.write('<${p}c r="$ref" t="str"><${p}f>A1</${p}f><${p}v>${_esc(value)}</${p}v></${p}c>');
          default:
            throw ArgumentError(v.runtimeType);
        }
      }
      b.write('</${p}row>');
    }
    b.write('</${p}sheetData>');
    if (s.merges.isNotEmpty) {
      b.write('<${p}mergeCells count="${s.merges.length}">');
      for (final m in s.merges) {
        b.write('<${p}mergeCell ref="$m"/>');
      }
      b.write('</${p}mergeCells>');
    }
    b.write('</${p}worksheet>');
    return b.toString();
  }

  final sheetXmls = [
    for (var i = 0; i < sheets.length; i++) editSheetXml == null ? sheetXml(sheets[i]) : editSheetXml(i, sheetXml(sheets[i])),
  ];
  final a = Archive();
  void add(String name, String text) {
    final f = ArchiveFile.bytes(name, utf8.encode(text));
    if (stored) f.compression = CompressionType.none;
    a.addFile(f);
  }
  add('[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>');
  add('_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>');
  final wb = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<workbookPr${date1904 ? ' date1904="1"' : ''}/><sheets>');
  final rels = StringBuffer('<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < sheets.length; i++) {
    wb.write('<sheet name="${_esc(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"${sheets[i].hidden ? ' state="hidden"' : ''}/>');
    rels.write('<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>');
    add('xl/worksheets/sheet${i + 1}.xml', sheetXmls[i]);
  }
  wb.write('</sheets></workbook>');
  rels.write('<Relationship Id="rS" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>');
  rels.write('<Relationship Id="rT" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
  rels.write('</Relationships>');
  add('xl/workbook.xml', wb.toString());
  add('xl/_rels/workbook.xml.rels', rels.toString());
  final ss = StringBuffer('<?xml version="1.0" encoding="UTF-8"?><sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${sst.length}" uniqueCount="${sst.length}">');
  for (final s in sst) {
    // Rich text runs and a phonetic hint, to be read as plain text.
    if (s.length > 6 && s.startsWith('UPI')) {
      ss.write('<si><r><t>${_esc(s.substring(0, 3))}</t></r><r><rPr><b/></rPr><t xml:space="preserve">${_esc(s.substring(3))}</t></r><rPh sb="0" eb="1"><t>IGNORED</t></rPh></si>');
    } else {
      ss.write('<si><t xml:space="preserve">${_esc(s)}</t></si>');
    }
  }
  ss.write('</sst>');
  add('xl/sharedStrings.xml', ss.toString());
  add('xl/styles.xml',
      '<?xml version="1.0" encoding="UTF-8"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd\\-mmm\\-yyyy"/></numFmts>'
          '<cellStyleXfs count="1"><xf numFmtId="14"/></cellStyleXfs>'
          '<cellXfs count="3"><xf numFmtId="0"/><xf numFmtId="14" applyNumberFormat="1"/><xf numFmtId="164" applyNumberFormat="1"/></cellXfs>'
          '</styleSheet>');
  return ZipEncoder().encodeBytes(a);
}
