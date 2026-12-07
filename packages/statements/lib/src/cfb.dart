/// A reader for Compound File Binary files (MS-CFB): the container of
/// `.xls` workbooks and of password-protected `.xlsx` files. Read only;
/// every chain and size is bounds-checked, so a damaged file is
/// [StatementError.corrupt], never a hang or a huge allocation.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'grid.dart';

const _freeSect = 0xFFFFFFFF;
const _endOfChain = 0xFFFFFFFE;

/// The CFB signature, `D0 CF 11 E0 A1 B1 1A E1`.
const cfbSignature = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];

bool isCfb(List<int> b) {
  if (b.length < 8) return false;
  for (var i = 0; i < 8; i++) {
    if (b[i] != cfbSignature[i]) return false;
  }
  return true;
}

const _corrupt = StatementException(StatementError.corrupt);

final class _Entry {
  final String name;
  final int type; // 1 storage, 2 stream, 5 root
  final int start;
  final int size;
  const _Entry(this.name, this.type, this.start, this.size);
}

/// A parsed compound file: its streams by name.
final class CompoundFile {
  final Uint8List _b;
  final int _sectorSize;
  final List<int> _fat;
  final List<int> _miniFat;
  final int _miniCutoff;
  final List<_Entry> _entries;
  Uint8List? _miniStream;

  CompoundFile._(this._b, this._sectorSize, this._fat, this._miniFat, this._miniCutoff, this._entries);

  /// Parses [bytes]. Throws [StatementException] (`corrupt`) when the
  /// header, FAT or directory is damaged.
  factory CompoundFile.parse(List<int> bytes) {
    final b = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    if (!isCfb(b) || b.length < 512) throw _corrupt;
    final d = ByteData.sublistView(b);
    if (d.getUint16(28, Endian.little) != 0xFFFE) throw _corrupt;
    final shift = d.getUint16(30, Endian.little);
    if (shift != 9 && shift != 12) throw _corrupt;
    final sectorSize = 1 << shift;
    final miniShift = d.getUint16(32, Endian.little);
    if (miniShift != 6) throw _corrupt;
    final numFat = d.getUint32(44, Endian.little);
    final firstDir = d.getUint32(48, Endian.little);
    final miniCutoff = d.getUint32(56, Endian.little);
    final firstMiniFat = d.getUint32(60, Endian.little);
    final firstDifat = d.getUint32(68, Endian.little);
    final numDifat = d.getUint32(72, Endian.little);
    final sectors = (b.length - sectorSize) ~/ sectorSize + ((b.length - sectorSize) % sectorSize == 0 ? 0 : 1);
    if (sectors <= 0 || numFat > sectors || numDifat > sectors) throw _corrupt;

    int sectorOffset(int s) {
      if (s < 0 || s >= sectors) throw _corrupt;
      return (s + 1) * sectorSize;
    }

    int u32At(int off) => off + 4 <= b.length ? d.getUint32(off, Endian.little) : throw _corrupt;

    // FAT sector numbers: 109 in the header, the rest in the DIFAT chain.
    final fatSectors = <int>[];
    for (var i = 0; i < 109 && fatSectors.length < numFat; i++) {
      fatSectors.add(d.getUint32(76 + 4 * i, Endian.little));
    }
    var difat = firstDifat;
    final perDifat = sectorSize ~/ 4 - 1;
    for (var k = 0; k < numDifat && fatSectors.length < numFat; k++) {
      if (difat == _endOfChain || difat == _freeSect) break;
      final off = sectorOffset(difat);
      for (var i = 0; i < perDifat && fatSectors.length < numFat; i++) {
        fatSectors.add(u32At(off + 4 * i));
      }
      difat = u32At(off + 4 * perDifat);
    }
    if (fatSectors.length != numFat) throw _corrupt;
    final fat = <int>[];
    for (final s in fatSectors) {
      final off = sectorOffset(s);
      for (var i = 0; i < sectorSize ~/ 4; i++) {
        fat.add(u32At(off + 4 * i));
      }
    }

    Uint8List chain(int start, {int? size}) => _readChain(b, fat, start, sectorSize, sectors, size: size);

    final dir = chain(firstDir);
    final dd = ByteData.sublistView(dir);
    final entries = <_Entry>[];
    for (var off = 0; off + 128 <= dir.length; off += 128) {
      final nameLen = dd.getUint16(off + 64, Endian.little);
      final type = dir[off + 66];
      if (type == 0 || nameLen < 2 || nameLen > 64) {
        entries.add(const _Entry('', 0, 0, 0));
        continue;
      }
      final units = <int>[];
      for (var i = 0; i < nameLen - 2; i += 2) {
        units.add(dd.getUint16(off + i, Endian.little));
      }
      final name = String.fromCharCodes(units);
      final start = dd.getUint32(off + 116, Endian.little);
      // Version 3 files keep only the low 32 bits of the size.
      final size = shift == 9 ? dd.getUint32(off + 120, Endian.little) : dd.getUint32(off + 120, Endian.little) + dd.getUint32(off + 124, Endian.little) * 0x100000000;
      entries.add(_Entry(name, type, start, size));
    }
    if (entries.isEmpty || entries.first.type != 5) throw _corrupt;

    final miniFat = <int>[];
    if (firstMiniFat != _endOfChain && firstMiniFat != _freeSect) {
      final mf = chain(firstMiniFat);
      final md = ByteData.sublistView(mf);
      for (var i = 0; i + 4 <= mf.length; i += 4) {
        miniFat.add(md.getUint32(i, Endian.little));
      }
    }
    return CompoundFile._(b, sectorSize, fat, miniFat, miniCutoff, entries);
  }

  /// Names of the streams in the file.
  Iterable<String> get streamNames => _entries.where((e) => e.type == 2).map((e) => e.name);

  bool has(String name) => _find(name) != null;

  _Entry? _find(String name) {
    final want = name.toLowerCase();
    for (final e in _entries) {
      if (e.type == 2 && e.name.toLowerCase() == want) return e;
    }
    return null;
  }

  /// The stream named [name] (case ignored), or null.
  Uint8List? stream(String name) {
    final e = _find(name);
    if (e == null) return null;
    final sectors = (_b.length - _sectorSize) ~/ _sectorSize + ((_b.length - _sectorSize) % _sectorSize == 0 ? 0 : 1);
    if (e.size > _b.length) throw _corrupt;
    if (e.size < _miniCutoff) {
      final root = _entries.first;
      _miniStream ??= _readChain(_b, _fat, root.start, _sectorSize, sectors, size: root.size);
      return _readChain(_miniStream!, _miniFat, e.start, 64, _miniStream!.length ~/ 64, size: e.size, base: 0);
    }
    return _readChain(_b, _fat, e.start, _sectorSize, sectors, size: e.size);
  }
}

/// The bytes of the chain starting at [start] in [table], sectors of
/// [sectorSize] in [b] (offset by one sector for the header unless [base]
/// is 0), cut to [size]. Cycles and out-of-range sectors are corrupt.
Uint8List _readChain(Uint8List b, List<int> table, int start, int sectorSize, int sectors, {int? size, int? base}) {
  final out = BytesBuilder(copy: false);
  final headerSkip = base ?? sectorSize;
  var s = start;
  var steps = 0;
  while (s != _endOfChain) {
    if (s == _freeSect || s < 0 || s >= table.length || s >= sectors || ++steps > sectors) throw _corrupt;
    final off = headerSkip + s * sectorSize;
    final end = off + sectorSize <= b.length ? off + sectorSize : b.length;
    if (off >= b.length) throw _corrupt;
    out.add(Uint8List.sublistView(b, off, end));
    if (size != null && out.length >= size) break;
    s = table[s];
  }
  final all = out.takeBytes();
  if (size != null) {
    if (all.length < size) throw _corrupt;
    return Uint8List.sublistView(all, 0, size);
  }
  return all;
}

/// [s] as UTF-16LE bytes (CFB names, passwords).
Uint8List utf16le(String s) {
  final out = Uint8List(s.length * 2);
  for (var i = 0; i < s.length; i++) {
    final u = s.codeUnitAt(i);
    out[2 * i] = u & 0xFF;
    out[2 * i + 1] = u >> 8;
  }
  return out;
}

/// Latin-1 text of [b] (BIFF8 compressed strings).
String latin1Of(List<int> b) => latin1.decode(b, allowInvalid: true);
