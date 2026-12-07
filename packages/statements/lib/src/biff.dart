/// `.xls` workbooks (BIFF8, Excel 97–2003) read into [Grid]s: the
/// `Workbook` stream of a compound file, its shared strings (with the
/// `CONTINUE` records that split them), labels, numbers, RK and MULRK
/// values, cached formula results, and the formats that make a number a
/// date. Older workbooks (BIFF5 and below) and RC4/XOR-protected ones are
/// refused with their own errors. Merged cells keep their value in the
/// top-left cell only: copying it would duplicate amounts.
library;

import 'dart:typed_data';

import 'cfb.dart';
import 'grid.dart';
import 'numfmt.dart';
import 'values.dart' show dayFromSerial;

const _corrupt = StatementException(StatementError.corrupt);

// Record types.
const _bof = 0x0809, _eof = 0x000A, _filePass = 0x002F, _dateMode = 0x0022;
const _format = 0x041E, _xf = 0x00E0, _boundSheet = 0x0085, _sstRecord = 0x00FC, _continue = 0x003C;
const _labelSst = 0x00FD, _label = 0x0204, _rString = 0x00D6, _number = 0x0203, _rk = 0x027E;
const _mulRk = 0x00BD, _formula = 0x0006, _string = 0x0207, _boolErr = 0x0205;

final class _Record {
  final int type;
  final int offset; // of the record header in the stream
  final Uint8List data;
  const _Record(this.type, this.offset, this.data);
}

Iterable<_Record> _records(Uint8List s, int from) sync* {
  var pos = from;
  while (pos + 4 <= s.length) {
    final type = s[pos] | (s[pos + 1] << 8);
    final len = s[pos + 2] | (s[pos + 3] << 8);
    if (pos + 4 + len > s.length) throw _corrupt;
    yield _Record(type, pos, Uint8List.sublistView(s, pos + 4, pos + 4 + len));
    pos += 4 + len;
  }
}

int _u16(Uint8List d, int o) => o + 2 <= d.length ? d[o] | (d[o + 1] << 8) : throw _corrupt;
int _u32(Uint8List d, int o) => o + 4 <= d.length ? ByteData.sublistView(d).getUint32(o, Endian.little) : throw _corrupt;

/// A string of [cch] characters at [o] in [d], one byte each (Latin-1)
/// or two (UTF-16LE) by [high]; returns the text and the end offset.
(String, int) _chars(Uint8List d, int o, int cch, bool high) {
  final n = high ? cch * 2 : cch;
  if (o + n > d.length) throw _corrupt;
  if (!high) return (latin1Of(Uint8List.sublistView(d, o, o + n)), o + n);
  final units = Uint16List(cch);
  for (var i = 0; i < cch; i++) {
    units[i] = d[o + 2 * i] | (d[o + 2 * i + 1] << 8);
  }
  return (String.fromCharCodes(units), o + n);
}

/// An XLUnicodeString (`cch` u16, flags, characters) at [o].
String _xlString(Uint8List d, int o) {
  final cch = _u16(d, o);
  if (o + 2 >= d.length) return '';
  final flags = d[o + 2];
  var p = o + 3;
  if (flags & 0x08 != 0) p += 2; // rich text runs count
  if (flags & 0x04 != 0) p += 4; // extended data size
  return _chars(d, p, cch, flags & 0x01 != 0).$1;
}

/// Reads bytes across the SST record and the CONTINUE records after it.
/// Characters split by a CONTINUE restart with a fresh flags byte (the
/// classic bug: the second part may switch between 8- and 16-bit).
final class _SegmentReader {
  final List<Uint8List> segs;
  int s = 0, o = 0;
  _SegmentReader(this.segs);

  void _advance() {
    while (s < segs.length && o >= segs[s].length) {
      s++;
      o = 0;
    }
    if (s >= segs.length) throw _corrupt;
  }

  int u8() {
    _advance();
    return segs[s][o++];
  }

  int u16() => u8() | (u8() << 8);
  int u32() => u16() | (u16() << 16);

  void skip(int n) {
    while (n > 0) {
      _advance();
      final take = segs[s].length - o < n ? segs[s].length - o : n;
      o += take;
      n -= take;
    }
  }

  String chars(int cch, bool high) {
    final units = Uint16List(cch);
    for (var i = 0; i < cch; i++) {
      if (s >= segs.length || o >= segs[s].length) {
        // A CONTINUE boundary inside the characters: a new flags byte.
        s++;
        o = 0;
        if (s >= segs.length || segs[s].isEmpty) throw _corrupt;
        high = segs[s][o++] & 0x01 != 0;
      }
      final seg = segs[s];
      if (high) {
        if (o + 2 > seg.length) throw _corrupt;
        units[i] = seg[o] | (seg[o + 1] << 8);
        o += 2;
      } else {
        units[i] = seg[o++];
      }
    }
    return String.fromCharCodes(units);
  }
}

List<String> _readSst(List<Uint8List> segs) {
  if (segs.isEmpty || segs.first.length < 8) throw _corrupt;
  final unique = _u32(segs.first, 4);
  if (unique > maxCells) throw const StatementException(StatementError.tooLarge);
  final r = _SegmentReader([Uint8List.sublistView(segs.first, 8), ...segs.skip(1)]);
  final out = <String>[];
  for (var i = 0; i < unique; i++) {
    final cch = r.u16();
    final flags = r.u8();
    final runs = flags & 0x08 != 0 ? r.u16() : 0;
    final ext = flags & 0x04 != 0 ? r.u32() : 0;
    out.add(r.chars(cch, flags & 0x01 != 0));
    if (runs > 0) r.skip(4 * runs);
    if (ext > 0) r.skip(ext);
  }
  return out;
}

double _rkValue(int rk) {
  double v;
  if (rk & 0x02 != 0) {
    v = (rk.toSigned(32) >> 2).toDouble();
  } else {
    final b = ByteData(8)..setUint32(4, rk & 0xFFFFFFFC, Endian.little);
    v = b.getFloat64(0, Endian.little);
  }
  return rk & 0x01 != 0 ? v / 100 : v;
}

/// Records between a FORMULA and the STRING holding its text result
/// (shared formulas, arrays, data tables).
const _shrFmla = 0x04BC, _array = 0x0221, _table = 0x0236;

/// An opened BIFF8 workbook: the globals read once (formats, shared
/// strings, the sheet list), each sheet parsed on demand, a preview of
/// its first rows for choosing or the whole of the chosen one.
final class BiffBook {
  final Uint8List _wb;
  final bool _date1904;
  final Map<int, String> _formats;
  final List<int> _xfFormat;
  final List<String> _sst;
  final List<(String name, int offset, bool visible)> sheets;

  BiffBook._(this._wb, this._date1904, this._formats, this._xfFormat, this._sst, this.sheets);

  /// Throws [StatementException]: `unsupportedFormat` (BIFF5 or older),
  /// `unsupportedEncryption` (FILEPASS), `corrupt`, `tooLarge`.
  factory BiffBook(Uint8List wb) {
    final it = _records(wb, 0).iterator;
    if (!it.moveNext() || it.current.type != _bof) {
      // BIFF2–4 BOF records have other type codes.
      if (wb.length >= 2 && (wb[0] == 0x09 && (wb[1] == 0x00 || wb[1] == 0x02 || wb[1] == 0x04))) {
        throw const StatementException(StatementError.unsupportedFormat);
      }
      throw _corrupt;
    }
    final version = _u16(it.current.data, 0);
    if (version != 0x0600) throw const StatementException(StatementError.unsupportedFormat);

    var date1904 = false;
    final formats = <int, String>{};
    final xfFormat = <int>[];
    final sheets = <(String, int, bool)>[];
    List<Uint8List>? sstSegs;
    var inSst = false;
    while (it.moveNext()) {
      final r = it.current;
      if (r.type == _continue && inSst) {
        sstSegs!.add(r.data);
        continue;
      }
      inSst = false;
      switch (r.type) {
        case _eof:
          break;
        case _filePass:
          throw const StatementException(StatementError.unsupportedEncryption);
        case _dateMode:
          date1904 = _u16(r.data, 0) == 1;
        case _format:
          formats[_u16(r.data, 0)] = _xlString(r.data, 2);
        case _xf:
          xfFormat.add(_u16(r.data, 2));
        case _boundSheet:
          final offset = _u32(r.data, 0);
          final state = r.data.length > 4 ? r.data[4] & 0x03 : 0;
          final type = r.data.length > 5 ? r.data[5] : 0;
          var name = '';
          if (r.data.length > 7) {
            final cch = r.data[6];
            name = _chars(r.data, 8, cch, r.data[7] & 0x01 != 0).$1;
          }
          if (type == 0) sheets.add((name, offset, state == 0));
        case _sstRecord:
          sstSegs = [r.data];
          inSst = true;
      }
      if (r.type == _eof) break;
    }
    final sst = sstSegs == null ? const <String>[] : _readSst(sstSegs);
    return BiffBook._(wb, date1904, formats, xfFormat, sst, sheets);
  }

  bool _isDate(int ixfe) {
    if (ixfe < 0 || ixfe >= _xfFormat.length) return false;
    final id = _xfFormat[ixfe];
    return isDateFormat(id, _formats[id]);
  }

  Cell _numberCell(double v, int ixfe) {
    if (_isDate(ixfe)) {
      final d = dayFromSerial(v, date1904: _date1904);
      if (d != null) return DateCell(d.year, d.month, d.day);
    }
    return NumberCell(v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt() : v);
  }

  /// Sheet [i]'s cells; with [previewRows], only the rows above it.
  Grid read(int i, {int? previewRows}) {
    final offset = sheets[i].$2;
    if (offset >= _wb.length) throw _corrupt;
    final b = GridBuilder();
    void set(int row, int col, Cell c) {
      if (previewRows == null || row < previewRows) b.set(row, col, c);
    }

    final rs = _records(_wb, offset).iterator;
    if (!rs.moveNext() || rs.current.type != _bof) throw _corrupt;
    (int, int)? pendingString; // a FORMULA whose string result follows
    while (rs.moveNext()) {
      final r = rs.current;
      final d = r.data;
      if (r.type == _eof) break;
      if (pendingString != null) {
        if (r.type == _string) {
          set(pendingString.$1, pendingString.$2, TextCell(_xlString(d, 0)));
          pendingString = null;
          continue;
        }
        // Shared-formula, array and table records may sit in between.
        if (r.type == _shrFmla || r.type == _array || r.type == _table) continue;
        pendingString = null;
      }
      switch (r.type) {
        case _labelSst:
          final k = _u32(d, 6);
          if (k >= _sst.length) throw _corrupt;
          set(_u16(d, 0), _u16(d, 2), TextCell(_sst[k]));
        case _label || _rString:
          set(_u16(d, 0), _u16(d, 2), TextCell(_xlString(d, 6)));
        case _number:
          if (d.length < 14) throw _corrupt;
          set(_u16(d, 0), _u16(d, 2), _numberCell(ByteData.sublistView(d).getFloat64(6, Endian.little), _u16(d, 4)));
        case _rk:
          set(_u16(d, 0), _u16(d, 2), _numberCell(_rkValue(_u32(d, 6)), _u16(d, 4)));
        case _mulRk:
          final row = _u16(d, 0), first = _u16(d, 2);
          final n = (d.length - 6) ~/ 6;
          for (var k = 0; k < n; k++) {
            set(row, first + k, _numberCell(_rkValue(_u32(d, 4 + 6 * k + 2)), _u16(d, 4 + 6 * k)));
          }
        case _formula:
          if (d.length < 14) throw _corrupt;
          final row = _u16(d, 0), col = _u16(d, 2);
          if (d[12] == 0xFF && d[13] == 0xFF) {
            switch (d[6]) {
              case 0:
                pendingString = (row, col);
              case 1:
                set(row, col, TextCell(d[8] != 0 ? 'TRUE' : 'FALSE'));
            }
          } else {
            set(row, col, _numberCell(ByteData.sublistView(d).getFloat64(6, Endian.little), _u16(d, 4)));
          }
        case _boolErr:
          if (d.length >= 8 && d[7] == 0) set(_u16(d, 0), _u16(d, 2), TextCell(d[6] != 0 ? 'TRUE' : 'FALSE'));
      }
    }
    return b.build(StatementFileKind.xls, date1904: _date1904);
  }
}

/// Every worksheet of a BIFF8 `Workbook` stream read in full, with
/// whether each is visible (tests and tools; the app reads one sheet
/// through [BiffBook]).
List<(Grid, bool visible)> readBiffSheets(Uint8List wb) {
  final book = BiffBook(wb);
  return [for (var i = 0; i < book.sheets.length; i++) (book.read(i), book.sheets[i].$3)];
}

/// A compound file's workbook (`Workbook`, BIFF8). A `Book` stream alone
/// is Excel 5/95 (BIFF5): unsupported.
BiffBook openXls(CompoundFile cf) {
  final wb = cf.stream('Workbook');
  if (wb == null) {
    if (cf.has('Book')) throw const StatementException(StatementError.unsupportedFormat);
    throw _corrupt;
  }
  return BiffBook(wb);
}

/// Every worksheet of a compound file's workbook, read in full.
List<(Grid, bool visible)> readXlsSheets(CompoundFile cf) {
  final book = openXls(cf);
  return [for (var i = 0; i < book.sheets.length; i++) (book.read(i), book.sheets[i].$3)];
}
