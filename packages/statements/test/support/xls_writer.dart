/// A small BIFF8 (`.xls`) writer for synthetic test workbooks: shared
/// strings (optionally split across CONTINUE records mid-string, switching
/// between 8- and 16-bit characters), RK, MULRK, NUMBER, formula strings,
/// date formats, merged cells, several sheets; and broken variants
/// (BIFF5, FILEPASS) for the refusal tests.
library;

import 'dart:typed_data';

import 'package:money_statements/money_statements.dart';

import 'cfb_writer.dart';
import 'xlsx_writer.dart' show CustomDate, FormulaText, XSheet, serialOf;

final class _W {
  final b = BytesBuilder();
  void u8(int v) => b.addByte(v & 0xFF);
  void u16(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  void f64(double v) => b.add((ByteData(8)..setFloat64(0, v, Endian.little)).buffer.asUint8List());
  void bytes(List<int> v) => b.add(v);
  Uint8List take() => b.takeBytes();
}

Uint8List _record(int type, List<int> data) {
  final w = _W()
    ..u16(type)
    ..u16(data.length)
    ..bytes(data);
  return w.take();
}

bool _isLatin1(String s) => s.codeUnits.every((c) => c < 256);

/// An XLUnicodeString: cch u16, flags, characters.
List<int> _xlString(String s) {
  final w = _W()..u16(s.length);
  if (_isLatin1(s)) {
    w
      ..u8(0)
      ..bytes(s.codeUnits);
  } else {
    w.u8(1);
    for (final c in s.codeUnits) {
      w.u16(c);
    }
  }
  return w.take();
}

/// An RK value for [v], or null when it has none.
int? _rk(num v) {
  if (v is int && v >= -(1 << 29) && v < (1 << 29)) return ((v << 2) | 2) & 0xFFFFFFFF;
  final x100 = (v * 100).round();
  if ((v * 100 - x100).abs() < 1e-9 && x100 >= -(1 << 29) && x100 < (1 << 29)) return ((x100 << 2) | 3) & 0xFFFFFFFF;
  return null;
}

/// The SST record and its CONTINUE records, records at most [maxPayload]
/// bytes. A string cut by a record boundary goes on in the next record
/// after a new flags byte; with [switchWidth] that part is written with
/// 16-bit characters even when the first part was 8-bit.
List<Uint8List> _sstRecords(List<String> strings, {int maxPayload = 8224, bool switchWidth = false}) {
  final records = <Uint8List>[];
  var cur = _W()
    ..u32(strings.length)
    ..u32(strings.length);
  var curLen = 8;
  var type = 0x00FC;
  void flush() {
    records.add(_record(type, cur.take()));
    type = 0x003C;
    cur = _W();
    curLen = 0;
  }

  for (final s in strings) {
    var high = !_isLatin1(s);
    if (curLen + 3 > maxPayload) flush();
    cur
      ..u16(s.length)
      ..u8(high ? 1 : 0);
    curLen += 3;
    for (final c in s.codeUnits) {
      final width = high ? 2 : 1;
      if (curLen + width > maxPayload) {
        flush();
        if (switchWidth) high = true;
        cur.u8(high ? 1 : 0);
        curLen += 1;
      }
      if (high) {
        cur.u16(c);
        curLen += 2;
      } else {
        cur.u8(c);
        curLen += 1;
      }
    }
  }
  flush();
  return records;
}

Uint8List _bof(int dt, {int version = 0x0600}) {
  final w = _W()
    ..u16(version)
    ..u16(dt)
    ..u16(0x0DBB)
    ..u16(0x07CC)
    ..u32(0)
    ..u32(0x06);
  return _record(0x0809, w.take());
}

/// A BIFF8 `Workbook` stream for [sheets] (cells as in [XSheet]: String,
/// int/double, [Day], [CustomDate], [FormulaText]).
Uint8List buildBiff8(
  List<XSheet> sheets, {
  bool date1904 = false,
  int sstMaxPayload = 8224,
  bool sstSwitchWidth = false,
  bool filePass = false,
  int version = 0x0600,
  bool sharedFormula = false,
}) {
  final strings = <String>[];
  final index = <String, int>{};
  for (final s in sheets) {
    for (final r in s.rows) {
      for (final v in r) {
        if (v is String) index.putIfAbsent(v, () => (strings..add(v)).length - 1);
      }
    }
  }
  // Globals, with BOUNDSHEET offsets patched once the sheets are placed.
  final globals = <Uint8List>[_bof(0x0005, version: version)];
  if (filePass) globals.add(_record(0x002F, [1, 0, 1, 0, 1, 0, ...List.filled(48, 0x11)]));
  globals.add(_record(0x0022, [date1904 ? 1 : 0, 0]));
  globals.add(_record(0x041E, [164 & 0xFF, 164 >> 8, ..._xlString('dd-mmm-yyyy')]));
  // XF 0 general, 1 built-in date (14), 2 the custom date (164).
  for (final fmt in [0, 14, 164]) {
    globals.add(_record(0x00E0, [0, 0, fmt & 0xFF, fmt >> 8, ...List.filled(16, 0)]));
  }
  final boundSheetAt = <int>[];
  for (final s in sheets) {
    boundSheetAt.add(globals.length);
    final name = s.name.codeUnits;
    globals.add(_record(0x0085, [0, 0, 0, 0, s.hidden ? 1 : 0, 0, name.length, 0, ...name]));
  }
  globals.addAll(_sstRecords(strings, maxPayload: sstMaxPayload, switchWidth: sstSwitchWidth));
  globals.add(_record(0x000A, const []));

  final sheetStreams = <Uint8List>[];
  for (final s in sheets) {
    final recs = <Uint8List>[_bof(0x0010, version: version)];
    for (var r = 0; r < s.rows.length; r++) {
      final row = s.rows[r];
      var c = 0;
      while (c < row.length) {
        final v = row[c];
        // A run of RK numbers: MULRK.
        if (v is num && _rk(v) != null && c + 1 < row.length && row[c + 1] is num && _rk(row[c + 1] as num) != null) {
          final w = _W()
            ..u16(r)
            ..u16(c);
          var k = c;
          while (k < row.length && row[k] is num && _rk(row[k] as num) != null) {
            w
              ..u16(0)
              ..u32(_rk(row[k] as num)!);
            k++;
          }
          w.u16(k - 1);
          recs.add(_record(0x00BD, w.take()));
          c = k;
          continue;
        }
        final head = _W()
          ..u16(r)
          ..u16(c);
        switch (v) {
          case null:
            break;
          case String():
            recs.add(_record(0x00FD, [...head.take(), 0, 0, ...(_W()..u32(index[v]!)).take()]));
          case num():
            final rk = _rk(v);
            if (rk != null) {
              recs.add(_record(0x027E, [...head.take(), 0, 0, ...(_W()..u32(rk)).take()]));
            } else {
              recs.add(_record(0x0203, [...head.take(), 0, 0, ...(_W()..f64(v.toDouble())).take()]));
            }
          case Day():
            recs.add(_record(0x0203, [...head.take(), 1, 0, ...(_W()..f64(serialOf(v, date1904: date1904).toDouble())).take()]));
          case CustomDate(:final day):
            recs.add(_record(0x027E, [...head.take(), 2, 0, ...(_W()..u32(_rk(serialOf(day, date1904: date1904))!)).take()]));
          case FormulaText(:final value):
            recs.add(_record(0x0006, [...head.take(), 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0, 0, 0]));
            // Excel writes SHRFMLA between a shared formula and its STRING.
            if (sharedFormula) recs.add(_record(0x04BC, List.filled(10, 0)));
            recs.add(_record(0x0207, _xlString(value)));
        }
        c++;
      }
    }
    if (s.merges.isNotEmpty) {
      final w = _W()..u16(s.merges.length);
      for (final m in s.merges) {
        final parts = m.split(':');
        final a = cellRef(parts[0])!, b = cellRef(parts[1])!;
        w
          ..u16(a.$1)
          ..u16(b.$1)
          ..u16(a.$2)
          ..u16(b.$2);
      }
      recs.add(_record(0x00E5, w.take()));
    }
    recs.add(_record(0x000A, const []));
    sheetStreams.add(Uint8List.fromList([for (final r in recs) ...r]));
  }

  final globalsLen = globals.fold(0, (n, r) => n + r.length);
  var offset = globalsLen;
  for (var i = 0; i < sheets.length; i++) {
    final rec = globals[boundSheetAt[i]];
    ByteData.sublistView(rec).setUint32(4, offset, Endian.little);
    offset += sheetStreams[i].length;
  }
  return Uint8List.fromList([for (final r in globals) ...r, for (final s in sheetStreams) ...s]);
}

/// A `.xls` file: a compound file with the workbook stream (`Book` for
/// BIFF5).
Uint8List buildXls(List<XSheet> sheets,
    {bool date1904 = false, int sstMaxPayload = 8224, bool sstSwitchWidth = false, bool filePass = false, bool biff5 = false, bool sharedFormula = false}) {
  final wb = buildBiff8(sheets,
      date1904: date1904,
      sstMaxPayload: sstMaxPayload,
      sstSwitchWidth: sstSwitchWidth,
      filePass: filePass,
      version: biff5 ? 0x0500 : 0x0600,
      sharedFormula: sharedFormula);
  return buildCfb({biff5 ? 'Book' : 'Workbook': wb});
}
