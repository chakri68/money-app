// The pay-link hand-off page (F6, `web/pay/index.html` at the repo root).
// Every UPI id, name, note and amount here is synthetic test data.
//
// Two kinds of check:
// - The file itself (no JavaScript engine needed): one inline style and
//   one inline script, each allowed by its exact sha256 in the CSP; no
//   external request of any kind; no HTML injection or storage APIs; it
//   reads only the URL fragment.
// - Its JavaScript (`payFromHash`), run as is in Node (skipped when `node`
//   is not installed): for Money's own links (built here with `UpiLink` and
//   `PayPage.link`) it builds exactly the `upi://pay` link Money builds; for
//   anything invalid it builds nothing.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/pay_page.dart';
import 'package:money_app/app/reminders.dart';
import 'package:money_domain/money_domain.dart' show UpiLink;

final _file = File('../../web/pay/index.html');

String _only(String html, String tag) {
  final all = RegExp('<$tag>(.*?)</$tag>', dotAll: true).allMatches(html).toList();
  expect(all, hasLength(1), reason: 'one inline <$tag>');
  return all.single.group(1)!;
}

String _hash(String body) => base64.encode(sha256.convert(utf8.encode(body)).bytes);

/// Runs the page's `payFromHash` over [hashes] in Node; null when Node is
/// not installed.
Future<List<Object?>?> _runPage(List<String> hashes) async {
  const harness = r'''
const fs = require("fs"), vm = require("vm");
const html = fs.readFileSync(process.argv[1], "utf8");
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
const ctx = {};
vm.createContext(ctx);
vm.runInContext(script, ctx);
const hashes = JSON.parse(fs.readFileSync(0, "utf8"));
process.stdout.write(JSON.stringify(hashes.map((h) => ctx.payFromHash(h))));
''';
  final Process p;
  try {
    p = await Process.start('node', ['-e', harness, _file.absolute.path]);
  } on ProcessException {
    return null;
  }
  p.stdin.write(jsonEncode(hashes));
  await p.stdin.close();
  final out = await p.stdout.transform(utf8.decoder).join();
  final err = await p.stderr.transform(utf8.decoder).join();
  expect(await p.exitCode, 0, reason: err);
  return (jsonDecode(out) as List).cast<Object?>();
}

/// The fragment of a page link (after the `#`).
String _hashOf(String pageLink) => pageLink.substring(pageLink.indexOf('#'));

void main() {
  late final String html;
  setUpAll(() => html = _file.readAsStringSync());

  group('the file', () {
    test('a strict CSP allows exactly its inline style and script', () {
      final csp = RegExp(r'<meta http-equiv="Content-Security-Policy" content="([^"]*)">').firstMatch(html)?.group(1);
      expect(csp, isNotNull);
      final style = _only(html, 'style');
      final script = _only(html, 'script');
      // After editing the page, put these in its CSP meta.
      final expected =
          "default-src 'none'; script-src 'sha256-${_hash(script)}'; "
          "style-src 'sha256-${_hash(style)}'; base-uri 'none'; form-action 'none'";
      expect(csp, expected);
      // The policy comes before anything it governs.
      expect(html.indexOf('Content-Security-Policy'), lessThan(html.indexOf('<style>')));
      expect(html, contains('<meta name="referrer" content="no-referrer">'));
      expect(html, contains('<html lang="en">'));
    });

    test('no external requests, no HTML injection, no storage, only the fragment', () {
      for (final banned in [
        'http://',
        'https://',
        '//',
        ' src=',
        'url(',
        '@import',
        'style=',
        'innerHTML',
        'outerHTML',
        'insertAdjacentHTML',
        'document.write',
        'eval(',
        'Function(',
        'fetch(',
        'XMLHttpRequest',
        'sendBeacon',
        'WebSocket',
        'localStorage',
        'sessionStorage',
        'indexedDB',
        'cookie',
        'location.search',
        'location.href',
        'window.open',
        'postMessage',
      ]) {
        // `//` is allowed only as `upi://` and in script comments.
        final rest = html
            .replaceAll('upi://', '')
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        expect(rest.contains(banned), isFalse, reason: banned);
      }
      final script = _only(html, 'script');
      expect(RegExp('location\\.(?!hash|assign)').hasMatch(script), isFalse, reason: 'reads location.hash only');
      expect(RegExp(r'"[a-z][a-z0-9+.-]*:').allMatches(script).map((m) => m.group(0)).toSet(), {'"upi:'});
      expect(_only(html, 'style').contains('url('), isFalse);
    });
  });

  group('its JavaScript', () {
    test('Money\'s links give exactly Money\'s upi:// link', () async {
      final rnd = Random(6);
      const names = ['Sam', 'Sam & co', 'Asha Rao', 'राहुल', 'José 🙂', 'A+B=C #1', '50% off', 'Ravi (Goa)', "O'Neil"];
      const notes = ['Goa trip', 'Dinner & drinks', 'our splits, after what I owe you', 'कमरा #2', 'a/b?c=d&e', '🍕 night'];
      const vpas = ['me@okexample', 'asha.rao-1@okaxis', '9876543210@ybl', 'x_y@paytm', 'me@okexample2'];
      final links = <UpiLink>[
        for (var i = 0; i < 300; i++)
          UpiLink(
            payee: vpas[rnd.nextInt(vpas.length)],
            payeeName: rnd.nextInt(6) == 0 ? null : names[rnd.nextInt(names.length)],
            amountMinor: switch (i % 4) {
              0 => 1 + rnd.nextInt(99),
              1 => 100 * (1 + rnd.nextInt(100000)),
              2 => 1 + rnd.nextInt(PayPage.maxMinor),
              _ => PayPage.maxMinor - rnd.nextInt(3),
            },
            note: rnd.nextInt(5) == 0 ? null : SplitReminder.shortNote(notes[rnd.nextInt(notes.length)]),
          ),
      ];
      final pageLinks = [for (final l in links) PayPage.link('https://pay.example.com/', l)!];
      final out = await _runPage([for (final l in pageLinks) _hashOf(l)]);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      for (final (i, l) in links.indexed) {
        final got = out[i]! as Map;
        expect(got['url'], l.toString(), reason: pageLinks[i]);
        expect(got['paise'], l.amountMinor);
        expect(got['vpa'], l.payee);
        expect(got['name'], l.payeeName);
        expect(got['note'], l.note);
      }
    });

    test('anything invalid builds nothing', () async {
      final bad = [
        '',
        '#',
        '#pa=',
        '#pa=me@okexample',
        '#am=450',
        '#pa=me@okexample&am=0',
        '#pa=me@okexample&am=0.00',
        '#pa=me@okexample&am=-1',
        '#pa=me@okexample&am=1.234',
        '#pa=me@okexample&am=12345678',
        '#pa=me@okexample&am=1e3',
        '#pa=me@okexample&am=%201',
        '#pa=me@okexample&am=450&cu=USD',
        '#pa=me@okexample&am=450&pa=you@okexample',
        '#pa=me@okexample&am=450&url=https%3A%2F%2Fpay.example.com',
        '#pa=me@okexample&am=450&PA=x@y',
        '#pa=me@okexample&am=450&&tn=x',
        '#pa=me@okexample&am=450&tn',
        '#pa=me@okexample&am=450&tn=%E0%A4',
        '#pa=me@okexample&am=450&tn=%zz',
        '#pa=me@okexample&am=450&pn=${'n' * (PayPage.maxText + 1)}',
        '#pa=me@okexample&am=450&tn=${'%F0%9F%8D%95' * (PayPage.maxText + 1)}',
        '#pa=javascript:alert(1)@okexample&am=450',
        '#pa=me%40okexample%26am%3D1@x&am=450',
        '#pa=me@ok example&am=450',
        '#pa=me&am=450',
        '#pa=@okexample&am=450',
        '#pa=me@1bank&am=450',
        '#pa=me@okexample&am=450&tn=${'x' * 2100}',
      ];
      final out = await _runPage(bad);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      for (final (i, h) in bad.indexed) {
        expect(out[i], isNull, reason: h);
      }
    });

    test('names and notes: control and direction marks dropped, blank left out; the id lower case', () async {
      final out = await _runPage([
        '#pa=Me@OkExample&pn=Sa%00m%E2%80%AE&am=450.5&tn=%0A%0D&cu=inr',
        '#pa=me@okexample&am=0450',
      ]);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      expect((out[0]! as Map)['url'], 'upi://pay?pa=me@okexample&pn=Sam&am=450.50&cu=INR');
      expect((out[1]! as Map)['url'], 'upi://pay?pa=me@okexample&am=450.00&cu=INR');
    });
  });
}
