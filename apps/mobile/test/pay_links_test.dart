// Pay links, group reminders and "Split on WhatsApp" (F6). Every name, UPI
// id, address and amount in this file is synthetic test data.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/groups.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/pay_page.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/reminders.dart';
import 'package:money_app/app/share.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/splits/group_page.dart';
import 'package:money_app/features/splits/remind.dart';
import 'package:money_app/preview/sample_source.dart';
import 'package:money_domain/money_domain.dart' show SplitMethod, UpiLink;

const _me = PayTo('me@okexample', name: 'Sam');
const _page = 'https://pay.example.com/';

void main() {
  group('the page address', () {
    test('https with a host name; returned as Uri writes it', () {
      expect(PayPage.normalise(' https://pay.example.com/ '), 'https://pay.example.com/');
      expect(PayPage.normalise('https://Someone.Example.io/money/pay/'), 'https://someone.example.io/money/pay/');
      // An empty path gets its `/`: a linkifier stops `https://host#…` at the
      // host, cutting the payment off (review I3).
      expect(PayPage.normalise('https://example.com'), 'https://example.com/');
      expect(PayPage.normalise('https://someone.example.io'), 'https://someone.example.io/');
      expect(PayPage.normalise('https://example.com:8443/pay'), 'https://example.com:8443/pay');
    });

    test('anything else is refused', () {
      for (final bad in [
        '',
        'http://pay.example.com/',
        'upi://pay?pa=me@okexample',
        'javascript:alert(1)',
        'https://',
        'https://localhost/',
        'https://user:pw@pay.example.com/',
        'https://pay.example.com/?x=1',
        'https://pay.example.com/#pa=me@okexample',
        'https://pay.example.com/a b',
        'https://pay.exam_ple.com/',
        'https://-pay.example.com/',
        'https://päy.example.com/',
        'https://pay.example.com/\\evil',
        'https://pay.example.com/${'a' * PayPage.maxLength}',
      ]) {
        expect(PayPage.normalise(bad), isNull, reason: bad);
      }
    });
  });

  group('the setting', () {
    test('off by default; set, checked, and turned off with blank', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      expect(await prefs.read(Prefs.payPage), isNull);
      expect(await prefs.setPayPage('https://Pay.Example.com/'), _page);
      expect(await prefs.read(Prefs.payPage), _page);
      await expectLater(prefs.setPayPage('http://pay.example.com/'), throwsArgumentError);
      expect(await prefs.read(Prefs.payPage), _page, reason: 'nothing written on a refusal');
      expect(await prefs.setPayPage('  '), isNull);
      expect(await prefs.read(Prefs.payPage), isNull);
    });

    test('a stored value that is not a page address reads as off', () async {
      final kv = MemoryKeyValueStore({Prefs.payPage.key: '{"v":"http://pay.example.com/"}'});
      expect(await Prefs(kv).read(Prefs.payPage), isNull);
    });
  });

  group('the link', () {
    test('the page with the upi:// link\'s fields in the fragment, encoded the same', () {
      final link = UpiLink(payee: 'me@okexample', payeeName: 'Sam & co', amountMinor: 45050, note: 'Goa trip #2');
      expect(
        PayPage.link(_page, link),
        'https://pay.example.com/#pa=me@okexample&pn=Sam%20%26%20co&am=450.50&tn=Goa%20trip%20%232&cu=INR',
      );
      expect(PayPage.link(_page, link)!.substring(_page.length + 1), link.toString().substring('upi://pay?'.length));
    });

    test('a name the page would refuse or change keeps the upi:// link (review I1, M2, M6)', () {
      UpiLink named(String? name, {String? note, String payee = 'me@okexample'}) =>
          UpiLink(payee: payee, payeeName: name, amountMinor: 45000, note: note);
      // Refused there: a name naming another account or a site.
      for (final n in ['sam@okaxis', 'Sam (sam@okaxis)', 'www.example.com', 'a://b', 'WWW.EXAMPLE']) {
        expect(PayPage.link(_page, named(n)), isNull, reason: n);
      }
      // The UPI ID paid as its own name (no name given) is fine.
      expect(PayPage.link(_page, named('me@okexample')), isNotNull);
      // Changed there: invisible or direction marks, a stray joiner.
      for (final n in ['Sa\u00ADm', 'Sam\u202E', '\u3164Sam', '\u200DSam']) {
        final name = n;
        expect(PayPage.link(_page, named(name)), isNull, reason: name);
      }
      expect(PayPage.link(_page, named('Sam', note: 'Goa\u2800')), isNull);
      // A joiner inside a word (Indic conjunct) is kept.
      expect(PayPage.link(_page, named('क्\u200Dष')), isNotNull);
      // Over the page's fragment limit: a long legal UPI ID, name and note.
      final long = UpiLink(
        payee: '${'a' * 250}@${'b' * 60}',
        payeeName: '🙂' * 100,
        amountMinor: 100,
        note: '🍕' * 50,
      );
      expect('#${long.toString().substring(10)}'.length, greaterThan(PayPage.maxHash));
      expect(PayPage.link(_page, long), isNull);
      expect(SplitReminder.tapLinkFor(long, _page), long.toString());
    });

    test('what the page could not read stays a upi:// link', () {
      expect(PayPage.link(_page, UpiLink(payee: 'me@okexample')), isNull, reason: 'no amount');
      expect(PayPage.link(_page, UpiLink(payee: 'me@okexample', amountMinor: PayPage.maxMinor + 1)), isNull);
      expect(PayPage.link(_page, UpiLink(payee: 'me@okexample', amountMinor: PayPage.maxMinor)), isNotNull);
      final long = UpiLink(payee: 'me@okexample', amountMinor: 100, note: 'n' * (PayPage.maxText + 1));
      expect(PayPage.link(_page, long), isNull);
      expect(SplitReminder.tapLinkFor(long, _page), long.toString());
    });

    test('a reminder links to the page and keeps the UPI id as text', () {
      final r = SplitReminder.build(
        to: 'Asha Rao',
        what: const ReminderFor(amountMinor: 124000, about: 'Dinner Place', whole: true),
        payTo: _me,
        page: _page,
      );
      expect(
        r.text,
        'Hi Asha, ₹1,240 for Dinner Place.\n'
        'UPI: me@okexample (Sam) · ₹1,240\n'
        'Tap to pay: https://pay.example.com/#pa=me@okexample&pn=Sam&am=1240.00&tn=Dinner%20Place&cu=INR',
      );
      expect(r.link.toString(), 'upi://pay?pa=me@okexample&pn=Sam&am=1240.00&tn=Dinner%20Place&cu=INR');
      expect(r.tapLink, startsWith(_page));
    });

    test('off: the upi:// link, as before', () {
      final r = SplitReminder.build(
        to: 'Asha',
        what: const ReminderFor(amountMinor: 124000, about: 'Dinner Place', whole: true),
        payTo: _me,
      );
      expect(r.text, endsWith('Tap to pay: upi://pay?pa=me@okexample&pn=Sam&am=1240.00&tn=Dinner%20Place&cu=INR'));
      expect(r.tapLink, r.link.toString());
    });
  });

  group('the group reminder', () {
    const neha = GroupAsk(
      personId: 7,
      name: 'Neha',
      what: ReminderFor(amountMinor: 80000, about: 'Goa trip', whole: true),
    );
    const arjun = GroupAsk(
      personId: 8,
      name: 'Arjun Mehta',
      what: ReminderFor(amountMinor: 50025, about: netAbout, whole: true),
    );

    const zoya = GroupAsk(
      personId: 9,
      name: 'Zoya',
      what: ReminderFor(amountMinor: 37662, about: 'Goa trip', whole: true),
    );

    test('each member\'s own amount and link, then the UPI id; netted members left out (review I4)', () {
      final r = GroupReminder.build(group: 'Goa trip', asks: const [neha, arjun, zoya], payTo: _me, page: _page)!;
      expect(
        r.text,
        'Goa trip: settling up. Tap your link to pay me.\n'
        'Neha, ₹800: https://pay.example.com/#pa=me@okexample&pn=Sam&am=800.00&tn=Goa%20trip&cu=INR\n'
        'Zoya, ₹376.62: https://pay.example.com/#pa=me@okexample&pn=Sam&am=376.62&tn=Goa%20trip&cu=INR\n'
        'Or pay to UPI ID me@okexample (Sam).',
      );
      // Arjun's amount is netted against the owner's other dealings with
      // him: the group must not learn of them, so not a word of him.
      expect(r.text, isNot(contains('Arjun')));
      expect(r.text, isNot(contains('owe you')));
      expect(r.links.map((l) => l.amountMinor), [80000, 37662]);
      expect(r.asks.map((a) => a.personId), [7, 9]);
      expect(GroupReminder.apart(const [neha, arjun, zoya]), [arjun]);
      // Only netted members: no group message at all.
      expect(GroupReminder.build(group: 'Goa trip', asks: const [arjun], payTo: _me), isNull);
    });

    test('too long for one message: said, never handed over (review M1)', () async {
      final many = [
        for (var i = 0; i < 40; i++)
          GroupAsk(
            personId: 100 + i,
            name: 'मित्र $i',
            what: const ReminderFor(amountMinor: 12345, about: 'गोवा यात्रा', whole: true),
          ),
      ];
      final r = GroupReminder.build(group: 'गोवा यात्रा', asks: many, payTo: _me, page: _page)!;
      expect(r.tooLong, isTrue);
      expect(GroupReminder.maxText, 4000, reason: 'Kotlin Share.MAX_TEXT (ShareTest)');
      final kv = MemoryKeyValueStore();
      final sharer = MemoryTextSharer();
      final reminders = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: sharer);
      await expectLater(reminders.sendGroup(r, whatsApp: true), throwsArgumentError);
      expect(sharer.shared, isEmpty);
      expect(await ReminderLog(kv).all(), isEmpty);
      expect(GroupReminder.build(group: 'Goa trip', asks: const [neha, zoya], payTo: _me, page: _page)!.tooLong, isFalse);
    });

    test('without the page: upi:// links; nobody to ask: none', () {
      final r = GroupReminder.build(group: 'Goa trip', asks: const [neha], payTo: const PayTo('me@okexample'))!;
      expect(r.text, contains('Neha, ₹800: upi://pay?pa=me@okexample&pn=me@okexample&am=800.00&tn=Goa%20trip&cu=INR'));
      expect(r.text, endsWith('Or pay to UPI ID me@okexample.'));
      expect(GroupReminder.build(group: 'Goa trip', asks: const [], payTo: _me), isNull);
    });

    test('asks: the lines paying the owner, never more than each owes overall', () async {
      final source = SampleMoneySource();
      final data = await source.load();
      final trip = data.groups.firstWhere((g) => !g.archived);
      final lines = {
        for (final l in trip.figures.lines)
          if (l.youGet) l.from!.personId: l.amountMinor,
      };
      final asks = Groups.asks(trip, data.people);
      expect(asks.map((a) => a.personId).toSet(), lines.keys.toSet());
      for (final a in asks) {
        final overall = data.people.where((b) => b.personId == a.personId).firstOrNull?.amountMinor;
        expect(a.what, Groups.reminderFor(trip, trip.figures.lines.firstWhere((l) => l.from?.personId == a.personId && l.youGet), overallMinor: overall ?? lines[a.personId]));
      }
      // Someone who owes less overall is asked their net, said so.
      final zoya = asks.firstWhere((a) => a.name == 'Zoya');
      final fewer = [
        for (final b in data.people)
          b.personId == zoya.personId ? PersonBalance(b.name, 1000, personId: b.personId) : b,
      ];
      expect(
        Groups.asks(trip, fewer).firstWhere((a) => a.personId == zoya.personId).what,
        const ReminderFor(amountMinor: 1000, about: netAbout, whole: true),
      );
      // Owing nothing overall: left out.
      final none = [
        for (final b in data.people)
          b.personId == zoya.personId ? PersonBalance(b.name, -500, personId: b.personId) : b,
      ];
      expect(Groups.asks(trip, none).map((a) => a.personId), isNot(contains(zoya.personId)));
    });

    test('sent: WhatsApp\'s chat picker or the share sheet; each member remembered', () async {
      final kv = MemoryKeyValueStore();
      final sharer = MemoryTextSharer();
      var sent = 0;
      final now = DateTime(2026, 12, 7, 20);
      final reminders = Reminders(
        prefs: Prefs(kv),
        log: ReminderLog(kv),
        sharer: sharer,
        now: () => now,
        onSent: () => sent++,
      );
      final r = GroupReminder.build(group: 'Goa trip', asks: const [neha, zoya], payTo: _me)!;
      expect(await reminders.sendGroup(r, whatsApp: true), (SharedVia.whatsApp, now));
      expect(sharer.shared.single, (SharedVia.whatsApp, null, r.text));
      expect(await ReminderLog(kv).all(), {7: now, 9: now});
      expect(sent, 1);
      expect((await reminders.sendGroup(r)).$1, SharedVia.shareSheet);
      final noWhatsApp = MemoryTextSharer(whatsAppInstalled: false);
      final r2 = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: noWhatsApp, now: () => now);
      expect((await r2.sendGroup(r, whatsApp: true)).$1, SharedVia.shareSheet);
    });

    test('nothing to share with: nobody remembered', () async {
      final kv = MemoryKeyValueStore();
      final reminders = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: _Broken());
      final r = GroupReminder.build(group: 'Goa trip', asks: const [neha], payTo: _me)!;
      await expectLater(reminders.sendGroup(r, whatsApp: true), throwsA(isA<ShareUnavailable>()));
      expect(await ReminderLog(kv).all(), isEmpty);
    });
  });

  group('Split on WhatsApp', () {
    Txn txn({
      SplitMethod method = SplitMethod.equal,
      bool credit = false,
      bool transfer = false,
      bool settled = false,
      String? note,
    }) => Txn(
      id: 't1',
      at: DateTime(2026, 12, 6, 21),
      title: 'Dinner Place',
      amountMinor: 120050,
      category: Category.food,
      credit: credit,
      transfer: transfer,
      note: note,
      split: TxnSplit(
        totalMinor: 120050,
        method: method,
        yourMinor: 40018,
        shares: [SplitShare('Asha', 40016, settled: settled), SplitShare('Ravi', 40016, settled: settled)],
      ),
    );

    test('equal splits of a payment you made, someone still owing', () {
      expect(offersWhatsAppSplit(txn()), isTrue);
      expect(offersWhatsAppSplit(txn(method: SplitMethod.amounts)), isFalse, reason: 'by items or amounts');
      expect(offersWhatsAppSplit(txn(method: SplitMethod.shares)), isFalse);
      expect(offersWhatsAppSplit(txn(credit: true)), isFalse);
      expect(offersWhatsAppSplit(txn(transfer: true)), isFalse);
      expect(offersWhatsAppSplit(txn(settled: true)), isFalse);
    });

    test('not once anyone paid some back: WhatsApp would ask them again (review M5)', () {
      final t = txn();
      final paidSome = Txn(
        id: t.id,
        at: t.at,
        title: t.title,
        amountMinor: t.amountMinor,
        category: t.category,
        split: TxnSplit(
          totalMinor: 120050,
          method: SplitMethod.equal,
          yourMinor: 40018,
          shares: [SplitShare('Asha', 40016, paidMinor: 100), SplitShare('Ravi', 40016)],
        ),
      );
      expect(offersWhatsAppSplit(paidSome), isFalse);
    });

    test('copies "<note> ₹<total>": the note, else the name; exact', () {
      expect(whatsAppSplitText(txn()), 'Dinner Place ₹1,200.50');
      expect(whatsAppSplitText(txn(note: '  Friday   dinner ')), 'Friday dinner ₹1,200.50');
    });

    testWidgets('the sheet copies it and opens WhatsApp, with the hint', (t) async {
      final copied = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      t.view.physicalSize = const Size(412 * 3, 1400 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final sharer = MemoryTextSharer();
      final reminders = Reminders(prefs: Prefs(MemoryKeyValueStore()), log: ReminderLog(MemoryKeyValueStore()), sharer: sharer);
      Future<void> open(Txn x, {Reminders? with_}) async {
        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showTxnSheet(context, x, reminders: with_),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      }

      await open(txn(note: 'Friday dinner'), with_: reminders);
      final button = find.byKey(const ValueKey('txn-split-whatsapp'));
      await t.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).last);
      expect(find.textContaining("Paste in WhatsApp's Payments → Split"), findsOneWidget);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(copied, ['Friday dinner ₹1,200.50']);
      expect(sharer.whatsAppOpened, 1);
      // Said in the sheet (a snackbar would sit under it).
      expect(find.text("Copied. Paste it in WhatsApp's Payments → Split."), findsOneWidget);

      // Uneven: not offered (Remind the group instead).
      await open(txn(method: SplitMethod.amounts), with_: reminders);
      expect(find.byKey(const ValueKey('txn-split-whatsapp')), findsNothing);
      // No reminders (nothing to open WhatsApp with): not offered.
      await open(txn());
      expect(find.byKey(const ValueKey('txn-split-whatsapp')), findsNothing);
    });
  });

  group('screens', () {
    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(412 * 3, 1400 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
    }

    testWidgets('Remind the group: one message, sent on WhatsApp, every member remembered', (t) async {
      phone(t);
      final prefs = Prefs(MemoryKeyValueStore());
      await prefs.setOwnerUpi('me@okexample', name: 'Sam');
      await prefs.setPayPage(_page);
      final source = SampleMoneySource(SampleState.data, prefs);
      final money = MoneyModel(source);
      await money.refresh();
      final trip = money.snapshot!.groups.firstWhere((g) => !g.archived);
      final asks = Groups.asks(trip, money.snapshot!.people);
      expect(asks, isNotEmpty);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: GroupPage(money: money, groups: source.groups, groupId: trip.id),
        ),
      );
      await t.pumpAndSettle();
      final remind = find.byKey(const ValueKey('group-remind-all'));
      await t.scrollUntilVisible(remind, 200, scrollable: find.byType(Scrollable).first);
      await t.tap(remind);
      await t.pumpAndSettle();
      final built = GroupReminder.build(group: trip.name, asks: asks, payTo: _me, page: _page)!;
      final message = built.text;
      expect(_selectable(message), findsOneWidget);
      for (final a in built.asks) {
        expect(message, contains('${a.name}, ${SplitReminder.rupees(a.what.amountMinor)}'));
      }
      await t.tap(find.byKey(const ValueKey('group-remind-whatsapp')));
      await t.pumpAndSettle();
      expect(source.sharer.shared.single, (SharedVia.whatsApp, null, message));
      final reminded = await source.reminders.log.all();
      // (The sample had reminded someone else before.)
      for (final a in built.asks) {
        expect(reminded[a.personId], source.reminders.now());
      }
    });

    testWidgets('a netted member is listed apart with their own Remind, never in the message', (t) async {
      phone(t);
      final prefs = Prefs(MemoryKeyValueStore());
      await prefs.setOwnerUpi('me@okexample', name: 'Sam');
      final reminders = Reminders(prefs: prefs, log: ReminderLog(MemoryKeyValueStore()), sharer: MemoryTextSharer());
      final asked = <int>[];
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: GroupRemindSheet(
              reminders: reminders,
              group: 'Goa trip',
              asks: const [
                GroupAsk(personId: 1, name: 'Neha', what: ReminderFor(amountMinor: 80000, about: 'Goa trip', whole: true)),
                GroupAsk(personId: 2, name: 'Arjun', what: ReminderFor(amountMinor: 50000, about: netAbout, whole: true)),
              ],
              remindOne: (a) async => asked.add(a.personId),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Arjun: you owe each other elsewhere. Remind them on their own.'), findsOneWidget);
      expect(_selectable('Neha, ₹800'), findsOneWidget);
      expect(_selectable('Arjun'), findsNothing);
      await t.tap(find.byKey(const ValueKey('group-remind-one-2')));
      await t.pumpAndSettle();
      expect(asked, [2]);
    });

    testWidgets('the first time, it asks for the owner\'s UPI id', (t) async {
      phone(t);
      final reminders = Reminders(
        prefs: Prefs(MemoryKeyValueStore()),
        log: ReminderLog(MemoryKeyValueStore()),
        sharer: MemoryTextSharer(),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: GroupRemindSheet(
              reminders: reminders,
              group: 'Goa trip',
              asks: const [
                GroupAsk(personId: 1, name: 'Neha', what: ReminderFor(amountMinor: 100, about: 'Goa trip', whole: true)),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('payto-vpa')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'me@okexample');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('payto-save')));
      await t.pumpAndSettle();
      expect(_selectable('Neha, ₹1: upi://pay?pa=me@okexample'), findsOneWidget);
    });

    testWidgets('Settings: the pay page is set, checked, and turned off', (t) async {
      phone(t);
      final prefs = Prefs(MemoryKeyValueStore());
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: ListView(children: [PayToSettingsSection(prefs: prefs)])),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Off. Reminders carry a upi:// link'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('settings-paypage')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('paypage-url')), 'http://pay.example.com/');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('paypage-save')));
      await t.pumpAndSettle();
      expect(find.textContaining('https:// address'), findsOneWidget);
      expect(await prefs.read(Prefs.payPage), isNull);
      await t.enterText(find.byKey(const ValueKey('paypage-url')), 'https://pay.example.com/');
      await t.tap(find.byKey(const ValueKey('paypage-save')));
      await t.pumpAndSettle();
      expect(await prefs.read(Prefs.payPage), _page);
      expect(find.text(_page), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('settings-paypage')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('paypage-off')));
      await t.pumpAndSettle();
      expect(await prefs.read(Prefs.payPage), isNull);
      expect(find.textContaining('Off. Reminders carry a upi:// link'), findsOneWidget);
    });

    testWidgets('the person reminder uses the page when set', (t) async {
      phone(t);
      final prefs = Prefs(MemoryKeyValueStore());
      await prefs.setOwnerUpi('me@okexample', name: 'Sam');
      await prefs.setPayPage(_page);
      final source = SampleMoneySource(SampleState.data, prefs);
      final data = await source.load();
      final ravi = (await source.people.actions.allPeople()).firstWhere((p) => p.name == 'Ravi');
      final balance = data.people.firstWhere((b) => b.personId == ravi.id);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: RemindSheet(reminders: source.reminders, balance: balance, person: ravi)),
        ),
      );
      await t.pumpAndSettle();
      expect(_selectable('Tap to pay: https://pay.example.com/#pa=me@okexample&pn=Sam&am='), findsOneWidget);
      expect(_selectable('UPI: me@okexample (Sam)'), findsOneWidget);
    });
  });
}

/// A message shown as selectable text containing [text].
Finder _selectable(String text) =>
    find.byWidgetPredicate((w) => w is SelectableText && (w.data?.contains(text) ?? false));

class _Broken implements TextSharer {
  @override
  Future<void> share(String text) async => throw const ShareUnavailable();
  @override
  Future<SharedVia> whatsApp(String phone, String text) async => throw const ShareUnavailable();
  @override
  Future<SharedVia> whatsAppChats(String text) async => throw const ShareUnavailable();
  @override
  Future<bool> openWhatsApp() async => false;
}
