/// `.xlsx` workbooks (Office Open XML) read into [Grid]s: our own small
/// zip reader with a hard cap on what it inflates (a zip bomb stops at
/// the cap, whatever the headers claim), then `workbook.xml` (sheets, the
/// 1904 flag), `sharedStrings.xml`, `styles.xml` (which number formats are
/// dates) and each sheet's XML read as a stream of events. A `<!DOCTYPE`
/// anywhere is refused (no entity expansion).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart'
    show Inflate, InputMemoryStream, OutputMemoryStream, InputStream, getCrc32;
import 'package:xml/xml_events.dart';

import 'csv.dart' show decodeStatementText;
import 'grid.dart';
import 'numfmt.dart';
import 'values.dart' show dayFromSerial, parseDateText;

const _corrupt = StatementException(StatementError.corrupt);
const _tooLarge = StatementException(StatementError.tooLarge);

/// The `PK\x03\x04` zip signature.
bool isZip(List<int> b) =>
    b.length >= 4 &&
    b[0] == 0x50 &&
    b[1] == 0x4B &&
    b[2] == 0x03 &&
    b[3] == 0x04;

final class _CapReached implements Exception {
  const _CapReached();
}

/// Inflated output that stops at [cap] bytes.
final class _CappedOutput extends OutputMemoryStream {
  final int cap;
  _CappedOutput(this.cap);

  void _room(int n) {
    if (length + n > cap) throw const _CapReached();
  }

  @override
  void writeByte(int value) {
    _room(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    _room(length ?? bytes.length);
    super.writeBytes(bytes, length: length);
  }

  @override
  void writeStream(InputStream stream) {
    _room(stream.length);
    super.writeStream(stream);
  }

  @override
  void writeBackReference(int distance, int count) {
    _room(count);
    super.writeBackReference(distance, count);
  }
}

final class _ZipEntry {
  final int method, compressedSize, size, localOffset, flags, crc;
  const _ZipEntry(
    this.method,
    this.compressedSize,
    this.size,
    this.localOffset,
    this.flags,
    this.crc,
  );
}

/// A zip read from its central directory; entries inflate on demand, all
/// of them together never past [budget] bytes.
final class ZipReader {
  final Uint8List _b;
  final Map<String, _ZipEntry> _entries;
  int _budget;

  /// What previews of sheets may inflate in all; past it a sheet's
  /// preview is empty (it scores 0 but can still be asked for).
  int _previewBudget = maxPreviewBytes;

  /// Bytes inflated so far, failed attempts included (how much work a
  /// file made us do; a size that lies stops one byte past its claim).
  int inflatedBytes = 0;

  ZipReader._(this._b, this._entries, this._budget);

  /// Throws [StatementException]: `corrupt` for a damaged or encrypted
  /// zip (zip-level encryption; protected workbooks are compound files),
  /// `tooLarge` when an entry claims more than [budget] bytes.
  factory ZipReader(List<int> bytes, {int budget = maxUncompressedBytes}) {
    final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final d = ByteData.sublistView(b);
    // The end-of-central-directory record, within the last 64 KiB + 22.
    var eocd = -1;
    for (var i = b.length - 22; i >= 0 && i >= b.length - 22 - 0xFFFF; i--) {
      if (d.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw _corrupt;
    final count = d.getUint16(eocd + 10, Endian.little);
    final cdOffset = d.getUint32(eocd + 16, Endian.little);
    if (cdOffset >= b.length) throw _corrupt;
    final entries = <String, _ZipEntry>{};
    var p = cdOffset;
    for (var k = 0; k < count; k++) {
      if (p + 46 > b.length || d.getUint32(p, Endian.little) != 0x02014b50)
        throw _corrupt;
      final flags = d.getUint16(p + 8, Endian.little);
      final method = d.getUint16(p + 10, Endian.little);
      final crc = d.getUint32(p + 16, Endian.little);
      final compressed = d.getUint32(p + 20, Endian.little);
      final size = d.getUint32(p + 24, Endian.little);
      final nameLen = d.getUint16(p + 28, Endian.little);
      final extraLen = d.getUint16(p + 30, Endian.little);
      final commentLen = d.getUint16(p + 32, Endian.little);
      final local = d.getUint32(p + 42, Endian.little);
      if (p + 46 + nameLen > b.length) throw _corrupt;
      // Zip64 sizes (0xFFFFFFFF) are far past any statement.
      if (compressed == 0xFFFFFFFF || size == 0xFFFFFFFF) throw _tooLarge;
      final name = utf8.decode(
        Uint8List.sublistView(b, p + 46, p + 46 + nameLen),
        allowMalformed: true,
      );
      // Each entry must fit the budget at open; what is actually inflated
      // in full (the parts read and the chosen sheet) is charged as it is
      // read, so a workbook of many small sheets opens, previews them all
      // and reads one.
      if (size > budget) throw _tooLarge;
      entries[name] = _ZipEntry(method, compressed, size, local, flags, crc);
      p += 46 + nameLen + extraLen + commentLen;
    }
    return ZipReader._(b, entries, budget);
  }

  bool has(String name) => _entries.containsKey(name);
  Iterable<String> get names => _entries.keys;

  /// The entry's compressed bytes.
  Uint8List _raw(_ZipEntry e) {
    if (e.flags & 0x01 != 0) throw _corrupt; // zip encryption
    final d = ByteData.sublistView(_b);
    final p = e.localOffset;
    if (p + 30 > _b.length || d.getUint32(p, Endian.little) != 0x04034b50)
      throw _corrupt;
    final start =
        p +
        30 +
        d.getUint16(p + 26, Endian.little) +
        d.getUint16(p + 28, Endian.little);
    if (start + e.compressedSize > _b.length) throw _corrupt;
    return Uint8List.sublistView(_b, start, start + e.compressedSize);
  }

  /// The inflated entry [name], or null when there is none. Inflating
  /// stops one byte past the size the entry declares (a size that lies is
  /// `corrupt` at once, never inflated in full), and the declared sizes of
  /// everything read stay within the budget (`tooLarge`). The CRC-32 must
  /// match.
  Uint8List? read(String name) {
    final e = _entries[name];
    if (e == null) return null;
    if (e.size > _budget) throw _tooLarge;
    final data = _raw(e);
    final Uint8List out;
    switch (e.method) {
      case 0:
        out = data;
      case 8:
        final sink = _CappedOutput(e.size + 1);
        try {
          Inflate.stream(
            InputMemoryStream(data),
            output: sink,
            throwOnError: true,
          );
        } on _CapReached {
          inflatedBytes += sink.length;
          throw _corrupt;
        } catch (_) {
          inflatedBytes += sink.length;
          throw _corrupt;
        }
        out = sink.getBytes();
        inflatedBytes += out.length;
      default:
        throw _corrupt;
    }
    if (out.length != e.size) throw _corrupt;
    if (getCrc32(out) != e.crc) throw _corrupt;
    _budget -= out.length;
    return out;
  }

  /// About the first [maxBytes] bytes of entry [name] (whole deflate
  /// blocks, so possibly more, never past [maxBytes] + 64 KiB): enough to
  /// score a sheet without inflating it all. Not CRC-checked (the chosen
  /// sheet is read in full with [read]); counted against the budget.
  Uint8List? readPrefix(String name, int maxBytes) {
    final e = _entries[name];
    if (e == null) return null;
    // The preview budget spent: no inflation at all (F4b re-review Minor;
    // thousands of sheets would otherwise each still inflate ~576 KB).
    if (_previewBudget <= 0) return Uint8List(0);
    final data = _raw(e);
    Uint8List out;
    switch (e.method) {
      case 0:
        out = Uint8List.sublistView(
          data,
          0,
          data.length < maxBytes ? data.length : maxBytes,
        );
      case 8:
        final sink = _CappedOutput(
          maxBytes + 65536 < e.size + 1 ? maxBytes + 65536 : e.size + 1,
        );
        try {
          final inflate = Inflate.lazy(InputMemoryStream(data), output: sink);
          while (sink.length < maxBytes && inflate.inflateBlock()) {}
        } on _CapReached {
          // Enough for a preview.
        } catch (_) {
          // Damaged deflate data in a preview: score what was read, like
          // damaged XML (the sheet, if chosen, is read in full and fails
          // there).
        }
        out = sink.getBytes();
        inflatedBytes += out.length;
      default:
        return Uint8List(0);
    }
    // Previews have their own budget, apart from the full reads': many
    // small sheets must not use up the 32 MB (F4b re-review Minor 4).
    if (out.length > _previewBudget) {
      // Spent: later previews inflate nothing.
      _previewBudget = 0;
      return Uint8List(0);
    }
    _previewBudget -= out.length;
    return out;
  }
}

String _localName(String qname) {
  final i = qname.indexOf(':');
  return i < 0 ? qname : qname.substring(i + 1);
}

String? _attr(XmlStartElementEvent e, String name) {
  for (final a in e.attributes) {
    if (_localName(a.name) == name) return a.value;
  }
  return null;
}

/// The XML text of [bytes], refusing a DOCTYPE.
String _xmlText(Uint8List bytes) {
  final text = decodeStatementText(bytes);
  if (text.contains(RegExp('<!DOCTYPE', caseSensitive: false))) throw _corrupt;
  return text;
}

/// Events of [bytes]' XML; malformed XML is corrupt.
Iterable<XmlEvent> _events(Uint8List bytes, {bool complete = true}) sync* {
  // A whole part must be well formed (tags closed, one root): XML cut
  // short is damage. A preview reads a prefix, so it cannot ask that.
  final it = parseEvents(_xmlText(bytes), validateNesting: complete, validateDocument: complete).iterator;
  while (true) {
    try {
      if (!it.moveNext()) return;
    } on Exception {
      throw _corrupt;
    }
    final e = it.current;
    if (e is XmlDoctypeEvent) throw _corrupt;
    yield e;
  }
}

/// Relationship id → target path (resolved against [base]'s folder).
Map<String, (String type, String target)> _rels(
  ZipReader zip,
  String relsPath,
  String baseDir,
) {
  final bytes = zip.read(relsPath);
  if (bytes == null) return const {};
  final out = <String, (String, String)>{};
  for (final e in _events(bytes)) {
    if (e is XmlStartElementEvent && _localName(e.name) == 'Relationship') {
      final id = _attr(e, 'Id'),
          target = _attr(e, 'Target'),
          type = _attr(e, 'Type') ?? '';
      if (id == null || target == null) continue;
      out[id] = (type, _resolve(baseDir, target));
    }
  }
  return out;
}

String _resolve(String baseDir, String target) {
  if (target.startsWith('/')) return target.substring(1);
  final parts = [...baseDir.split('/').where((p) => p.isNotEmpty)];
  for (final seg in target.split('/')) {
    if (seg == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (seg.isNotEmpty && seg != '.') {
      parts.add(seg);
    }
  }
  return parts.join('/');
}

List<String> _sharedStrings(Uint8List bytes) {
  final out = <String>[];
  StringBuffer? si;
  var inT = false, phonetic = 0;
  for (final e in _events(bytes)) {
    if (e is XmlStartElementEvent) {
      final n = _localName(e.name);
      if (n == 'si') {
        si = StringBuffer();
        if (e.isSelfClosing) {
          out.add('');
          si = null;
        }
      } else if (n == 'rPh') {
        if (!e.isSelfClosing) phonetic++;
      } else if (n == 't' && !e.isSelfClosing) {
        inT = true;
      }
    } else if (e is XmlEndElementEvent) {
      final n = _localName(e.name);
      if (n == 'si' && si != null) {
        out.add(si.toString());
        if (out.length > maxCells) throw _tooLarge;
        si = null;
      } else if (n == 'rPh') {
        phonetic--;
      } else if (n == 't') {
        inT = false;
      }
    } else if (inT && phonetic == 0 && si != null) {
      if (e is XmlTextEvent) si.write(e.value);
      if (e is XmlCDATAEvent) si.write(e.value);
    }
  }
  return out;
}

/// Per cell style index: whether its number format is a date.
List<bool> _dateStyles(Uint8List bytes) {
  final codes = <int, String>{};
  final xfs = <int>[];
  var inCellXfs = false;
  for (final e in _events(bytes)) {
    if (e is XmlStartElementEvent) {
      final n = _localName(e.name);
      if (n == 'numFmt') {
        final id = int.tryParse(_attr(e, 'numFmtId') ?? '');
        final code = _attr(e, 'formatCode');
        if (id != null && code != null) codes[id] = code;
      } else if (n == 'cellXfs' && !e.isSelfClosing) {
        inCellXfs = true;
      } else if (n == 'xf' && inCellXfs) {
        xfs.add(int.tryParse(_attr(e, 'numFmtId') ?? '0') ?? 0);
      }
    } else if (e is XmlEndElementEvent && _localName(e.name) == 'cellXfs') {
      inCellXfs = false;
    }
  }
  return [for (final id in xfs) isDateFormat(id, codes[id])];
}

/// "AB12" → (row 11, column 27); null when not a reference.
(int, int)? cellRef(String ref) {
  var col = 0, i = 0;
  while (i < ref.length) {
    final c = ref.codeUnitAt(i) | 0x20;
    if (c < 0x61 || c > 0x7A) break;
    col = col * 26 + (c - 0x60);
    if (col > 16384) return null;
    i++;
  }
  if (i == 0 || i == ref.length) return null;
  final row = int.tryParse(ref.substring(i));
  if (row == null || row < 1) return null;
  return (row - 1, col - 1);
}

/// A sheet's cells. With [previewRows], only rows above that index are
/// kept, reading stops past them, and XML cut short (a prefix) ends the
/// preview instead of failing.
Grid _sheet(
  Uint8List bytes,
  List<String> sst,
  List<bool> dateStyle,
  bool date1904, {
  int? previewRows,
}) {
  final b = GridBuilder();
  var row = -1, col = -1;
  // The cell being read.
  String? type;
  var style = 0;
  var cellRow = 0, cellCol = 0;
  StringBuffer? value;
  var inV = false, inIs = false, inT = false, phonetic = 0;
  final inline = StringBuffer();

  void finish() {
    final v = value?.toString();
    Cell? cell;
    switch (type) {
      case 's':
        final i = int.tryParse(v?.trim() ?? '');
        if (i == null || i < 0 || i >= sst.length) throw _corrupt;
        cell = TextCell(sst[i]);
      case 'inlineStr':
        cell = TextCell(inline.toString());
      case 'str':
        cell = TextCell(v ?? '');
      case 'b':
        cell = TextCell(v?.trim() == '1' ? 'TRUE' : 'FALSE');
      case 'e':
        cell = null;
      case 'd':
        final d = v == null ? null : parseDateText(v.trim());
        cell = d == null ? TextCell(v ?? '') : DateCell(d.year, d.month, d.day);
      default:
        final n = v == null ? null : num.tryParse(v.trim());
        if (n == null) {
          cell = null;
        } else if (style < dateStyle.length && dateStyle[style]) {
          final d = dayFromSerial(n, date1904: date1904);
          cell = d == null ? NumberCell(n) : DateCell(d.year, d.month, d.day);
        } else {
          cell = NumberCell(n);
        }
    }
    if (cell != null && (previewRows == null || cellRow < previewRows))
      b.set(cellRow, cellCol, cell);
  }

  try {
    for (final e in _events(bytes, complete: previewRows == null)) {
      if (previewRows != null && row >= previewRows) break;
      if (e is XmlStartElementEvent) {
        switch (_localName(e.name)) {
          case 'row':
            final r = int.tryParse(_attr(e, 'r') ?? '');
            row = r != null && r >= 1 ? r - 1 : row + 1;
            col = -1;
          case 'c':
            final ref = _attr(e, 'r');
            final rc = ref == null ? null : cellRef(ref);
            if (rc != null) {
              cellRow = rc.$1;
              cellCol = rc.$2;
            } else {
              cellRow = row < 0 ? 0 : row;
              cellCol = col + 1;
            }
            col = cellCol;
            type = _attr(e, 't');
            style = int.tryParse(_attr(e, 's') ?? '0') ?? 0;
            value = null;
            inline.clear();
            if (e.isSelfClosing) type = 'e'; // an empty, styled cell
          case 'v':
            if (!e.isSelfClosing) {
              inV = true;
              value = StringBuffer();
            }
          case 'is':
            if (!e.isSelfClosing) inIs = true;
          case 'rPh':
            if (!e.isSelfClosing) phonetic++;
          case 't':
            if (inIs && !e.isSelfClosing) inT = true;
        }
      } else if (e is XmlEndElementEvent) {
        switch (_localName(e.name)) {
          case 'c':
            finish();
          case 'v':
            inV = false;
          case 'is':
            inIs = false;
          case 'rPh':
            phonetic--;
          case 't':
            inT = false;
        }
      } else if (e is XmlTextEvent || e is XmlCDATAEvent) {
        final text = e is XmlTextEvent ? e.value : (e as XmlCDATAEvent).value;
        if (inV) value?.write(text);
        if (inT && phonetic == 0) inline.write(text);
      }
    }
  } on StatementException catch (e) {
    // A preview reads a prefix of the XML: its cut end is not damage.
    if (previewRows == null || e.error != StatementError.corrupt) rethrow;
  }
  return b.build(StatementFileKind.xlsx, date1904: date1904);
}

/// Bytes of a sheet's XML read to score it: about its first 100 rows.
const _previewBytes = 128 * 1024;

/// What all previews of one workbook may inflate together.
const maxPreviewBytes = 8 * 1024 * 1024;

/// Rows of a sheet read to score it.
const previewRows = 100;

/// An opened `.xlsx`: its worksheets' names and visibility, a cheap
/// preview of each (its first [previewRows] rows, from a prefix of its
/// XML) for choosing, and the full read of the one chosen. Only that one
/// is inflated and parsed in full (F4b review I3).
final class XlsxBook {
  final ZipReader _zip;
  final List<(String name, String target, bool visible)> sheets;
  final List<String> _sst;
  final List<bool> _dateStyle;
  final bool _date1904;

  XlsxBook._(
    this._zip,
    this.sheets,
    this._sst,
    this._dateStyle,
    this._date1904,
  );

  /// Opens [bytes]. Throws [StatementException].
  factory XlsxBook(List<int> bytes, {int budget = maxUncompressedBytes}) {
    final zip = ZipReader(bytes, budget: budget);
    var workbookPath = 'xl/workbook.xml';
    for (final r in _rels(zip, '_rels/.rels', '').values) {
      if (r.$1.endsWith('/officeDocument')) workbookPath = r.$2;
    }
    final wbBytes = zip.read(workbookPath);
    if (wbBytes == null) throw _corrupt;
    final dir = workbookPath.contains('/')
        ? workbookPath.substring(0, workbookPath.lastIndexOf('/'))
        : '';
    final relsPath =
        '${dir.isEmpty ? '' : '$dir/'}_rels/${workbookPath.split('/').last}.rels';
    final rels = _rels(zip, relsPath, dir);

    var date1904 = false;
    final sheets = <(String, String, bool)>[];
    for (final e in _events(wbBytes)) {
      if (e is! XmlStartElementEvent) continue;
      final n = _localName(e.name);
      if (n == 'workbookPr') {
        final v = _attr(e, 'date1904');
        date1904 = v == '1' || v == 'true';
      } else if (n == 'sheet') {
        final id = _attr(e, 'id');
        final rel = id == null ? null : rels[id];
        if (rel == null || !rel.$1.endsWith('/worksheet'))
          continue; // chart sheets and the like
        final state = _attr(e, 'state');
        sheets.add((
          _attr(e, 'name') ?? '',
          rel.$2,
          state == null || state == 'visible',
        ));
      }
    }
    String? partOf(String typeSuffix) {
      for (final r in rels.values) {
        if (r.$1.endsWith(typeSuffix)) return r.$2;
      }
      return null;
    }

    final sstPath = partOf('/sharedStrings');
    final stylesPath = partOf('/styles');
    final sst = sstPath == null
        ? const <String>[]
        : _sharedStrings(zip.read(sstPath) ?? Uint8List(0));
    final dateStyle = stylesPath == null
        ? const <bool>[]
        : _dateStyles(zip.read(stylesPath) ?? Uint8List(0));
    return XlsxBook._(zip, sheets, sst, dateStyle, date1904);
  }

  Grid preview(int i) => _sheet(
    _zip.readPrefix(sheets[i].$2, _previewBytes) ?? (throw _corrupt),
    _sst,
    _dateStyle,
    _date1904,
    previewRows: previewRows,
  );

  Grid read(int i) => _sheet(
    _zip.read(sheets[i].$2) ?? (throw _corrupt),
    _sst,
    _dateStyle,
    _date1904,
  );
}

/// Every worksheet of an `.xlsx` read in full, with whether each is
/// visible (tests and tools; the app reads one sheet through [XlsxBook]).
List<(Grid, bool visible)> readXlsxSheets(
  List<int> bytes, {
  int budget = maxUncompressedBytes,
}) {
  final book = XlsxBook(bytes, budget: budget);
  return [
    for (var i = 0; i < book.sheets.length; i++)
      (book.read(i), book.sheets[i].$3),
  ];
}
