// Guard: values from your real accounts and messages never reach a tracked
// file. List them, one per line, in `fixtures/raw/private_values.txt`
// (git-ignored; `#` starts a comment): last-4 digits, UPI references, UPI IDs,
// names. A value matches as a whole token (a leading X/x, as in "XX1234",
// still counts). Skipped when the list is absent. Zipped files (.xlsx) are
// not looked inside: regenerate them with
// `packages/statements/tool/make_spreadsheet_fixtures.dart` from synthetic data.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

const _root = '../..';
const _list = '$_root/fixtures/raw/private_values.txt';

void main() {
  final list = File(_list);
  test('no private value is in a tracked file', () {
    final values = [
      for (final l in list.readAsLinesSync())
        if (l.trim().isNotEmpty && !l.trim().startsWith('#')) l.trim(),
    ];
    final patterns = [
      for (final v in values)
        RegExp('(?:(?<=[Xx])|(?<![0-9A-Za-z]))${RegExp.escape(v)}(?![0-9A-Za-z])'),
    ];
    final tracked = Process.runSync('git', ['ls-files', '-z'], workingDirectory: _root).stdout as String;
    final found = <String>[];
    for (final path in tracked.split('\x00').where((p) => p.isNotEmpty)) {
      if (path.endsWith('pubspec.lock')) continue; // package hashes
      final f = File('$_root/$path');
      if (!f.existsSync()) continue;
      final text = latin1.decode(f.readAsBytesSync());
      for (var i = 0; i < values.length; i++) {
        if (patterns[i].hasMatch(text)) found.add('$path: value #${i + 1} in the list');
      }
    }
    expect(found, isEmpty);
  }, skip: list.existsSync() ? false : 'no $_list');
}
