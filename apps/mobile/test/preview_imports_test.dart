import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The web preview must not reach the ledger: packages/storage pulls in Drift
/// and sqlite3 (dart:ffi), which does not compile for the web. Device-only code
/// lives in lib/app/device_pages.dart, lib/capture/ and lib/features/settings/
/// (the device Settings page), reached only from lib/main.dart.
void main() {
  test('main_preview.dart does not import storage, statements, ffi or capture code', () {
    final seen = <String>{};
    final bad = <String>[];
    final directive = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);
    // Device-only files, by path under lib/ (relative imports included).
    const deviceOnly = ['lib/capture/', 'lib/features/settings/', 'lib/app/device_pages.dart', 'lib/main.dart'];
    final lib = Directory('lib').absolute.uri;
    const forbidden = [
      'dart:ffi',
      'package:money_storage',
      // Statement files are read on the phone only (F4e).
      'package:money_statements',
      'package:drift',
      'package:sqlite3',
      'package:money_app/capture/',
      'package:money_app/main.dart',
    ];

    void walk(File f, List<String> chain) {
      if (!seen.add(f.path)) return;
      for (final m in directive.allMatches(f.readAsStringSync())) {
        final uri = m.group(1)!;
        final here = [...chain, uri];
        if (forbidden.any(uri.startsWith) || uri.contains('capture/') || uri.endsWith('/main.dart')) {
          bad.add(here.join(' -> '));
          continue;
        }
        File? next;
        if (uri.startsWith('package:money_app/')) {
          next = File('lib/${uri.substring('package:money_app/'.length)}');
        } else if (!uri.contains(':')) {
          next = File.fromUri(f.uri.resolve(uri));
        }
        if (next != null) {
          final abs = next.absolute.uri.normalizePath().path;
          final rel = abs.startsWith(lib.path) ? 'lib/${abs.substring(lib.path.length)}' : abs;
          if (deviceOnly.any(rel.startsWith)) {
            bad.add(here.join(' -> '));
            continue;
          }
          if (next.existsSync()) walk(next, here);
        }
      }
    }

    walk(File('lib/main_preview.dart'), ['main_preview.dart']);
    expect(seen.length, greaterThan(5), reason: 'the walk found no files');
    expect(bad, isEmpty);
  });
}
