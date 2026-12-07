// The pay-link hand-off page (F6, `web/pay/index.html` at the repo root).
// Every UPI id, name, note and amount here is synthetic test data.
//
// Three kinds of check:
// - The file itself (no JavaScript engine needed): one inline style and
//   one inline script, each allowed by its exact sha256 in the CSP; no
//   external request of any kind; no HTML injection or storage APIs; it
//   reads only the URL fragment and never navigates by itself.
// - Its JavaScript (`payFromHash`, `clean`), run as is in Node: for
//   Money's own links (built here with `UpiLink` and `PayPage.link`) it
//   builds exactly the `upi://pay` link Money builds; for anything invalid
//   it builds nothing; its name cleaning equals `PayPage.clean`. Skipped
//   when `node` is not installed, unless `CI` or `MONEY_REQUIRE_NODE` is
//   set (then it fails).
// - What it shows (headless Chrome's `--dump-dom`; skipped without Chrome).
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

bool get _nodeRequired =>
    Platform.environment.containsKey('CI') || Platform.environment.containsKey('MONEY_REQUIRE_NODE');

/// Runs the page's `payFromHash` over [hashes] and its `clean` over
/// [cleans] in Node; null when Node is not installed (a failure when it is
/// required).
Future<({List<Object?> pays, List<Object?> cleaned})?> _runPage(
  List<String> hashes, {
  List<String> cleans = const [],
}) async {
  const harness = r'''
const fs = require("fs"), vm = require("vm");
const html = fs.readFileSync(process.argv[1], "utf8");
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1];
const ctx = {};
vm.createContext(ctx);
vm.runInContext(script, ctx);
const input = JSON.parse(fs.readFileSync(0, "utf8"));
process.stdout.write(JSON.stringify({
  pays: input.hashes.map((h) => ctx.payFromHash(h)),
  cleaned: input.cleans.map((s) => ctx.clean(s)),
}));
''';
  final Process p;
  try {
    p = await Process.start('node', ['-e', harness, _file.absolute.path]);
  } on ProcessException {
    if (_nodeRequired) fail('node is required (CI or MONEY_REQUIRE_NODE is set) but not installed');
    return null;
  }
  p.stdin.write(jsonEncode({'hashes': hashes, 'cleans': cleans}));
  await p.stdin.close();
  final out = await p.stdout.transform(utf8.decoder).join();
  final err = await p.stderr.transform(utf8.decoder).join();
  expect(await p.exitCode, 0, reason: err);
  final j = jsonDecode(out) as Map<String, Object?>;
  return (pays: (j['pays']! as List).cast<Object?>(), cleaned: (j['cleaned']! as List).cast<Object?>());
}

/// The fragment of a page link (from its `#`).
String _hashOf(String pageLink) => pageLink.substring(pageLink.indexOf('#'));

/// Chrome, when installed.
String? _chrome() {
  for (final c in ['google-chrome', 'chromium', 'chromium-browser']) {
    try {
      if (Process.runSync('which', [c]).exitCode == 0) return c;
    } on ProcessException {
      return null;
    }
  }
  return null;
}

/// The page's DOM after its script ran with [hash].
Future<String> _dom(String chrome, String hash, Directory profile) async {
  final r = await Process.run(chrome, [
    '--headless=new',
    '--disable-gpu',
    '--no-sandbox',
    '--user-data-dir=${profile.path}',
    '--dump-dom',
    '${_file.absolute.uri}$hash',
  ]);
  expect(r.exitCode, 0, reason: '${r.stderr}');
  return r.stdout as String;
}

void main() {
  late final String html;
  setUpAll(() => html = _file.readAsStringSync());

  group('the file', () {
    test('a strict CSP allows exactly its inline style and script', () {
      final csp = RegExp(r'<meta http-equiv="Content-Security-Policy" content="([^"]*)">').firstMatch(html)?.group(1);
      expect(csp, isNotNull);
      final style = _only(html, 'style');
      final script = _only(html, 'script');
      // After editing the page, put these in its CSP meta. (A meta CSP
      // ignores frame-ancestors: kept for documentation; the script's
      // frame check does the work.)
      final expected =
          "default-src 'none'; script-src 'sha256-${_hash(script)}'; "
          "style-src 'sha256-${_hash(style)}'; img-src data:; base-uri 'none'; form-action 'none'; "
          "frame-ancestors 'none'";
      expect(csp, expected);
      // The policy comes before anything it governs.
      expect(html.indexOf('Content-Security-Policy'), lessThan(html.indexOf('<style>')));
      expect(html, contains('<meta name="referrer" content="no-referrer">'));
      expect(html, contains('<html lang="en">'));
    });

    test('no external requests, no HTML injection, no storage, only the fragment', () {
      // `//` is allowed only as `upi://` and in script comments.
      final rest = html.replaceAll('upi://', '').split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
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
        'window.open',
        'postMessage',
      ]) {
        expect(rest.contains(banned), isFalse, reason: banned);
      }
      final script = _only(html, 'script');
      expect(RegExp(r'location\.(?!hash\b)').hasMatch(script), isFalse, reason: 'reads location.hash only');
      expect(RegExp(r'"[a-z][a-z0-9+.-]*:').allMatches(script).map((m) => m.group(0)).toSet(), {'"upi:'});
      expect(_only(html, 'style').contains('url('), isFalse);
    });

    test('never opens anything by itself; refuses to run inside a frame (review I2, M4)', () {
      final script = _only(html, 'script');
      // The only way to the UPI app is the payer's tap on the link.
      expect(script, isNot(contains('location.assign')));
      expect(script, isNot(contains('location.replace')));
      expect(RegExp(r'location\s*=|location\.href\s*=').hasMatch(script), isFalse);
      expect(script, isNot(contains('.click()')));
      expect(script, contains('window.top !== window.self'));
    });

    test('the payee is the UPI ID; the name is marked unchecked; a scam warning (review I1, M8)', () {
      expect(html, contains('<h2 id="to">To UPI ID</h2>'));
      expect(html, contains('<p id="vpa" class="id" aria-labelledby="to vpa"></p>'));
      expect(html, contains('Name in this link: <bdi id="name-text"></bdi>. Not checked:'));
      expect(html, contains('For: <bdi id="note-text"></bdi>'));
      expect(html, contains('You never need to pay or enter your PIN to receive money.'));
      expect(html, isNot(contains('aria-label=')));
      // Invisible characters are written as escapes, never raw.
      expect(
        _only(html, 'script').runes.where(
          (r) =>
              r < 0x20 && r != 0x0A ||
              (r >= 0x7F && r <= 0x9F) ||
              r == 0x200B ||
              r == 0x200C ||
              r == 0x200D ||
              r == 0xFEFF ||
              (r >= 0x202A && r <= 0x202E),
        ),
        isEmpty,
      );
    });
  });

  group('its JavaScript', () {
    test('Money\'s links give exactly Money\'s upi:// link', () async {
      final rnd = Random(6);
      const names = [
        'Sam',
        'Sam & co',
        'Asha Rao',
        'राहुल',
        'क्\u{200D}ष Rao', // a ZWJ inside a word: kept
        'José 🙂',
        'A+B=C #1',
        '50% off',
        'Ravi (Goa)',
        "O'Neil",
      ];
      const notes = [
        'Goa trip',
        'Dinner & drinks',
        'our splits, after what I owe you',
        'कमरा #2',
        'a/b?c=d&e',
        '🍕 night',
      ];
      const vpas = ['me@okexample', 'asha.rao-1@okaxis', '9876543210@ybl', 'x_y@paytm', 'me@okexample2'];
      final links = <UpiLink>[
        for (var i = 0; i < 300; i++)
          if (rnd.nextInt(6) == 0)
            // No name given: Money names the UPI ID itself (pn == pa).
            (() {
              final v = vpas[rnd.nextInt(vpas.length)];
              return UpiLink(payee: v, payeeName: v, amountMinor: 1 + rnd.nextInt(100000));
            })()
          else
            UpiLink(
              payee: vpas[rnd.nextInt(vpas.length)],
              payeeName: rnd.nextInt(8) == 0 ? null : names[rnd.nextInt(names.length)],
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
        final got = out.pays[i]! as Map;
        expect(got['url'], l.toString(), reason: pageLinks[i]);
        expect(got['paise'], l.amountMinor);
        expect(got['vpa'], l.payee);
        // The UPI ID as name is not shown twice.
        expect(got['name'], l.payeeName == l.payee ? null : l.payeeName);
        expect(got['note'], l.note);
      }
    });

    test('anything invalid builds nothing; a name that names another account is refused', () async {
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
        // Review I1: the name must not name another account or a site.
        '#pa=scammer@ybl&pn=sam%40okaxis&am=450',
        '#pa=scammer@ybl&pn=Sam%20(sam%40okaxis)&am=450',
        '#pa=scammer@ybl&pn=HDFC%20Bank%20www.example.com&am=1',
        '#pa=scammer@ybl&pn=https%3A%2F%2Fexample.com&am=1',
        '#pa=scammer@ybl&pn=WWW.EXAMPLE&am=1',
        // Blank once invisible characters go (Hangul filler, braille blank,
        // tag characters, a lone joiner).
        '#pa=me@okexample&am=450&pn=%E3%85%A4',
        '#pa=me@okexample&am=450&pn=%E2%A0%80',
        '#pa=me@okexample&am=450&pn=%F3%A0%80%81%F3%A0%81%81',
        '#pa=me@okexample&am=450&pn=%E2%80%8D',
        '#pa=me@okexample&am=450&pn=',
        '#pa=me@okexample&am=450&tn=%0A%0D',
      ];
      final out = await _runPage(bad);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      for (final (i, h) in bad.indexed) {
        expect(out.pays[i], isNull, reason: h);
      }
    });

    test('names and notes: invisible marks dropped, joiners kept in words; the id lower case', () async {
      final out = await _runPage([
        '#pa=Me@OkExample&pn=Sa%00m%E2%80%AE%C2%AD&am=450.5&cu=inr',
        '#pa=me@okexample&am=0450',
        '#pa=me@okexample&pn=ME@OKEXAMPLE&am=1',
        // क ् ZWJ ष: kept; a ZWJ at the start: dropped.
        '#pa=me@okexample&pn=%E2%80%8D%E0%A4%95%E0%A5%8D%E2%80%8D%E0%A4%B7&am=1',
      ]);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      expect((out.pays[0]! as Map)['url'], 'upi://pay?pa=me@okexample&pn=Sam&am=450.50&cu=INR');
      expect((out.pays[1]! as Map)['url'], 'upi://pay?pa=me@okexample&am=450.00&cu=INR');
      final same = out.pays[2]! as Map;
      expect(same['url'], 'upi://pay?pa=me@okexample&pn=ME@OKEXAMPLE&am=1.00&cu=INR');
      expect(same['name'], isNull, reason: 'the UPI ID is shown once, as the payee');
      expect((out.pays[3]! as Map)['name'], 'क्\u{200D}ष');
    });

    test('its cleaning is PayPage.clean, character for character', () async {
      final rnd = Random(11);
      const alphabet = [
        'a',
        'Z',
        ' ',
        'क',
        '्',
        'ष',
        '\u{200C}',
        '\u{200D}',
        '🙂',
        '\u0000',
        '\u001F',
        '\u007F',
        '\u0085',
        '\u{AD}',
        '\u{61C}',
        '\u{115F}',
        '\u{1160}',
        '\u{180E}',
        '\u{200B}',
        '\u{200E}',
        '\u{2028}',
        '\u{202E}',
        '\u{2066}',
        '\u{2800}',
        '\u{3164}',
        '\u{FEFF}',
        '\u{FFA0}',
        '\u{E0041}',
        ' ',
        ' ',
        '́',
        '@',
        '.',
      ];
      final samples = [
        for (var i = 0; i < 400; i++)
          [for (var j = rnd.nextInt(12); j > 0; j--) alphabet[rnd.nextInt(alphabet.length)]].join(),
      ];
      final out = await _runPage(const [], cleans: samples);
      if (out == null) {
        markTestSkipped('node is not installed');
        return;
      }
      for (final (i, s) in samples.indexed) {
        expect(out.cleaned[i], PayPage.clean(s), reason: jsonEncode(s));
      }
    });
  });

  group('what it shows', () {
    final chrome = _chrome();
    late Directory profile;
    setUp(() => profile = Directory.systemTemp.createTempSync('pay-page-'));
    tearDown(() => profile.deleteSync(recursive: true));

    test(
      'the amount, the UPI ID as payee, the name marked unchecked; a broken link',
      () async {
        final dom = await _dom(chrome!, '#pa=me@okexample&pn=Sam&am=1240&tn=Goa%20trip&cu=INR', profile);
        expect(dom, contains('<h1 id="title">Pay ₹1,240</h1>'));
        expect(dom, contains('<p id="vpa" class="id" aria-labelledby="to vpa">me@okexample</p>'));
        expect(dom, contains('Name in this link: <bdi id="name-text">Sam</bdi>'));
        expect(dom, contains('For: <bdi id="note-text">Goa trip</bdi>'));
        expect(
          dom,
          contains('href="upi://pay?pa=me@okexample&amp;pn=Sam&amp;am=1240.00&amp;tn=Goa%20trip&amp;cu=INR"'),
        );
        expect(dom, contains('>Open a UPI app to pay ₹1,240</a>'));
        expect(dom, contains('<section id="broken" hidden="">'));

        final broken = await _dom(chrome, '#pa=scammer@ybl&pn=sam%40okaxis&am=450', profile);
        expect(broken, contains('<section id="pay" hidden="" aria-labelledby="title">'));
        expect(broken, contains('<section id="broken">'));
        expect(broken, isNot(contains('href="upi:')));
      },
      skip: chrome == null ? 'Chrome is not installed' : false,
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
