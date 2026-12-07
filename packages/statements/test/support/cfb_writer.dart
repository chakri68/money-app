/// A small compound-file (MS-CFB, version 3, 512-byte sectors) writer for
/// synthetic test files: streams under 4096 bytes go in the mini stream,
/// like Office writes them.
library;

import 'dart:typed_data';

const _end = 0xFFFFFFFE, _free = 0xFFFFFFFF, _fatSect = 0xFFFFFFFD;

Uint8List buildCfb(Map<String, List<int>> streams) {
  const ss = 512;
  final names = streams.keys.toList();
  // Mini stream: small streams in 64-byte mini sectors.
  final mini = BytesBuilder();
  final miniFat = <int>[];
  final start = <String, int>{};
  for (final n in names) {
    final data = streams[n]!;
    if (data.length >= 4096) continue;
    if (data.isEmpty) {
      start[n] = _end;
      continue;
    }
    final first = mini.length ~/ 64;
    final count = (data.length + 63) ~/ 64;
    start[n] = first;
    for (var i = 0; i < count; i++) {
      miniFat.add(i == count - 1 ? _end : first + i + 1);
    }
    mini.add(data);
    mini.add(Uint8List((count * 64) - data.length));
  }
  final miniBytes = mini.takeBytes();

  int sectorsFor(int bytes) => (bytes + ss - 1) ~/ ss;
  final dirEntries = 1 + names.length;
  final dirSectors = sectorsFor(dirEntries * 128);
  final miniFatSectors = sectorsFor(miniFat.length * 4);
  final miniStreamSectors = sectorsFor(miniBytes.length);
  final bigSectors = {
    for (final n in names)
      if (streams[n]!.length >= 4096) n: sectorsFor(streams[n]!.length),
  };
  final dataSectors = dirSectors + miniFatSectors + miniStreamSectors + bigSectors.values.fold(0, (a, b) => a + b);
  var fatSectors = 1;
  while (fatSectors * (ss ~/ 4) < fatSectors + dataSectors) {
    fatSectors++;
  }
  if (fatSectors > 109) throw UnsupportedError('test files only');

  final fat = <int>[];
  for (var i = 0; i < fatSectors; i++) {
    fat.add(_fatSect);
  }
  int chain(int count) {
    if (count == 0) return _end;
    final first = fat.length;
    for (var i = 0; i < count; i++) {
      fat.add(i == count - 1 ? _end : first + i + 1);
    }
    return first;
  }

  final dirStart = chain(dirSectors);
  final miniFatStart = chain(miniFatSectors);
  final miniStreamStart = chain(miniStreamSectors);
  for (final n in bigSectors.keys) {
    start[n] = chain(bigSectors[n]!);
  }
  while (fat.length < fatSectors * (ss ~/ 4)) {
    fat.add(_free);
  }

  final out = BytesBuilder();
  final h = ByteData(512);
  const sig = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1];
  for (var i = 0; i < 8; i++) {
    h.setUint8(i, sig[i]);
  }
  h.setUint16(24, 0x003E, Endian.little);
  h.setUint16(26, 3, Endian.little);
  h.setUint16(28, 0xFFFE, Endian.little);
  h.setUint16(30, 9, Endian.little);
  h.setUint16(32, 6, Endian.little);
  h.setUint32(44, fatSectors, Endian.little);
  h.setUint32(48, dirStart, Endian.little);
  h.setUint32(56, 4096, Endian.little);
  h.setUint32(60, miniFat.isEmpty ? _end : miniFatStart, Endian.little);
  h.setUint32(64, miniFatSectors, Endian.little);
  h.setUint32(68, _end, Endian.little);
  h.setUint32(72, 0, Endian.little);
  for (var i = 0; i < 109; i++) {
    h.setUint32(76 + 4 * i, i < fatSectors ? i : _free, Endian.little);
  }
  out.add(h.buffer.asUint8List());

  final fatBytes = ByteData(fat.length * 4);
  for (var i = 0; i < fat.length; i++) {
    fatBytes.setUint32(4 * i, fat[i], Endian.little);
  }
  out.add(fatBytes.buffer.asUint8List());

  void pad() {
    final over = (out.length - 512) % ss;
    if (over != 0) out.add(Uint8List(ss - over));
  }

  // Directory: the root, then each stream as a right sibling of the last.
  final dir = ByteData(dirSectors * ss);
  void entry(int i, String name, int type, int child, int right, int startSector, int size) {
    final o = i * 128;
    for (var k = 0; k < name.length; k++) {
      dir.setUint16(o + 2 * k, name.codeUnitAt(k), Endian.little);
    }
    dir.setUint16(o + 64, (name.length + 1) * 2, Endian.little);
    dir.setUint8(o + 66, type);
    dir.setUint8(o + 67, 1); // black
    dir.setUint32(o + 68, _free, Endian.little);
    dir.setUint32(o + 72, right, Endian.little);
    dir.setUint32(o + 76, child, Endian.little);
    dir.setUint32(o + 116, startSector, Endian.little);
    dir.setUint32(o + 120, size, Endian.little);
  }

  entry(0, 'Root Entry', 5, names.isEmpty ? _free : 1, _free, miniBytes.isEmpty ? _end : miniStreamStart, miniBytes.length);
  for (var i = 0; i < names.length; i++) {
    entry(i + 1, names[i], 2, _free, i + 1 < names.length ? i + 2 : _free, start[names[i]]!, streams[names[i]]!.length);
  }
  for (var i = dirEntries; i < dirSectors * 4; i++) {
    final o = i * 128;
    dir.setUint32(o + 68, _free, Endian.little);
    dir.setUint32(o + 72, _free, Endian.little);
    dir.setUint32(o + 76, _free, Endian.little);
  }
  out.add(dir.buffer.asUint8List());
  final mf = ByteData(miniFatSectors * ss);
  for (var i = 0; i < miniFatSectors * ss ~/ 4; i++) {
    mf.setUint32(4 * i, i < miniFat.length ? miniFat[i] : _free, Endian.little);
  }
  out.add(mf.buffer.asUint8List());
  out.add(miniBytes);
  pad();
  for (final n in bigSectors.keys) {
    out.add(streams[n]!);
    pad();
  }
  return out.takeBytes();
}
