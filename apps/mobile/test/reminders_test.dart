// All names, phone numbers, UPI ids and amounts in this file are synthetic
// test data.
import 'dart:async';
import 'dart:typed_data' show Uint8List;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/links.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/people.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/reminders.dart';
import 'package:money_app/app/route_opener.dart';
import 'package:money_app/app/share.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/splits/remind.dart';
import 'package:money_app/features/splits/splits_page.dart';
import 'package:money_app/preview/sample_people.dart';
import 'package:money_app/preview/sample_source.dart';
import 'package:money_domain/money_domain.dart' show UpiLink;

SplitPayment _payment(String id, String title, List<SplitShare> shares, {bool credit = false, bool orphaned = false}) {
  final others = shares.fold(0, (a, s) => a + s.amountMinor);
  return SplitPayment(
    txnId: id,
    title: title,
    at: DateTime(2026, 11, int.parse(id.substring(1))),
    credit: credit,
    orphaned: orphaned,
    split: TxnSplit(totalMinor: others + 10000, method: SplitMethod.amounts, yourMinor: 10000, shares: shares),
  );
}

const _me = PayTo('me@okexample', name: 'Sam');

void main() {
  group('the message', () {
    const asha = 'Asha Rao';

    test('names them by first name; the amount exact, whole rupees without paise', () {
      final r = SplitReminder.build(
        to: asha,
        what: const ReminderFor(amountMinor: 124000, about: 'Dinner Place', whole: true),
        payTo: _me,
      );
      expect(
        r.text,
        'Hi Asha, ₹1,240 for Dinner Place.\n'
        'UPI: me@okexample (Sam) · ₹1,240\n'
        'Tap to pay: upi://pay?pa=me@okexample&pn=Sam&am=1240.00&tn=Dinner%20Place&cu=INR',
      );
      expect(r.link.amountMinor, 124000);
    });

    test('paise kept exactly; Indian grouping', () {
      final r = SplitReminder.build(
        to: 'Ravi',
        what: const ReminderFor(amountMinor: 12345605, about: 'Trip', whole: true),
        payTo: _me,
      );
      expect(r.text, startsWith('Hi Ravi, ₹1,23,456.05 for Trip.'));
      expect(r.link.toString(), contains('am=123456.05'));
      for (final minor in [1, 99, 100, 101, 1999999, 50]) {
        final link = SplitReminder.build(
          to: 'R',
          what: ReminderFor(amountMinor: minor, about: 'x', whole: true),
          payTo: _me,
        ).link;
        expect(UpiLink.parse(link.toString()).amountMinor, minor, reason: '$minor paise');
      }
    });

    test('the note is cut to 50 characters, whole code points; the text keeps it all', () {
      final long = 'Weekend trip to the hills with everyone, fuel and tolls 🚗 and snacks';
      final r = SplitReminder.build(
        to: 'Ravi',
        what: ReminderFor(amountMinor: 5000, about: long, whole: false),
        payTo: _me,
      );
      expect(r.link.note!.runes.length, lessThanOrEqualTo(SplitReminder.noteMax));
      expect(long, startsWith(r.link.note!));
      expect(r.text, contains(long));
      // An emoji straddling the cut is never split in half.
      final emoji = '${'a' * 49}🚗🚗';
      expect(SplitReminder.shortNote(emoji), '${'a' * 49}🚗');
      expect(SplitReminder.shortNote('  Dinner   Place '), 'Dinner Place');
    });

    test('escaping through UpiLink: & # % + and any script survive a round trip', () {
      const about = 'Chai & toast #2 100% + tip · चाय';
      final r = SplitReminder.build(
        to: 'Meera',
        what: const ReminderFor(amountMinor: 25050, about: about, whole: false),
        payTo: const PayTo('me@okexample', name: 'Sam & Co'),
      );
      final back = UpiLink.parse(r.link.toString());
      expect(back.note, about);
      expect(back.payeeName, 'Sam & Co');
      expect(back.payee, 'me@okexample');
      expect(r.link.toString(), isNot(contains(' ')));
    });

    test('always a payee name: the UPI id when the owner gave none', () {
      final r = SplitReminder.build(
        to: 'Ravi',
        what: const ReminderFor(amountMinor: 100, about: 'x', whole: true),
        payTo: const PayTo('me@okexample'),
      );
      expect(r.link.payeeName, 'me@okexample');
      expect(r.link.toString(), contains('pn=me@okexample'));
      // The plain-text line names the UPI id alone.
      expect(r.text.split('\n')[1], 'UPI: me@okexample · ₹1');
    });
  });

  group('what can be asked', () {
    test('the whole balance, then each open part of a payment you made (several)', () {
      final b = balancesOf([
        _payment('d24', 'Swiggy', const [SplitShare('Ravi', 21600)]),
        _payment('d17', 'PVR Cinemas', const [SplitShare('Ravi', 46000)]),
        _payment('d10', 'Zomato', const [SplitShare('Ravi', 30000, settled: true)]),
        _payment('d05', 'Gone', const [SplitShare('Ravi', 90000)], orphaned: true),
      ]).single;
      final choices = reminderChoices(b);
      expect(choices.first, const ReminderFor(amountMinor: 67600, about: 'Swiggy and PVR Cinemas', whole: true));
      expect(choices.skip(1).map((c) => (c.about, c.amountMinor, c.txnId)), [
        ('Swiggy', 21600, 'd24'),
        ('PVR Cinemas', 46000, 'd17'),
      ]);
    });

    test('the owner owes them some back: only the net, described as such (never a part above it)', () {
      final b = balancesOf([
        _payment('d24', 'Dinner', const [SplitShare('Ravi', 100000)]),
        _payment('d20', 'Cab', const [SplitShare('Ravi', 50000)]),
        _payment('d18', 'Hotel', const [SplitShare('Ravi', 120000)], credit: true),
      ]).single;
      expect(b.amountMinor, 30000);
      expect(reminderChoices(b), [const ReminderFor(amountMinor: 30000, about: netAbout, whole: true)]);
      final text = SplitReminder.build(to: 'Ravi', what: reminderChoices(b).single, payTo: _me).text;
      expect(text, startsWith('Hi Ravi, ₹300 for our splits, after what I owe you.'));
      // A settled part the other way does not count.
      final settled = balancesOf([
        _payment('d24', 'Dinner', const [SplitShare('Ravi', 100000)]),
        _payment('d20', 'Cab', const [SplitShare('Ravi', 50000)]),
        _payment('d18', 'Hotel', const [SplitShare('Ravi', 120000, settled: true)], credit: true),
      ]).single;
      expect(reminderChoices(settled), hasLength(3));
    });

    test('three or more payments: two named, the rest counted', () {
      final b = balancesOf([
        _payment('d24', 'A', const [SplitShare('Ravi', 100)]),
        _payment('d23', 'B', const [SplitShare('Ravi', 100)]),
        _payment('d22', 'C', const [SplitShare('Ravi', 100)]),
        _payment('d21', 'D', const [SplitShare('Ravi', 100)]),
      ]).single;
      expect(reminderChoices(b).first.about, 'A, B and 2 more');
    });

    test('one open part: the balance only, for that payment', () {
      final b = balancesOf([
        _payment('d24', 'Swiggy', const [SplitShare('Asha', 21600)]),
      ]).single;
      expect(reminderChoices(b), [const ReminderFor(amountMinor: 21600, about: 'Swiggy', whole: true)]);
    });

    test('owing them, or settled up: nothing to ask', () {
      final owe = balancesOf([
        _payment('d24', 'Refund', const [SplitShare('Kabir', 5000)], credit: true),
      ]).single;
      expect(owe.amountMinor, -5000);
      expect(reminderChoices(owe), isEmpty);
      expect(reminderChoices(const PersonBalance('Meera', 0)), isEmpty);
    });

    test('balances carry the person id and when they were reminded', () {
      final at = DateTime(2026, 11, 22, 19);
      final b = balancesOf(
        [
          _payment('d24', 'Swiggy', const [SplitShare('Ravi', 21600), SplitShare('Asha', 100)]),
        ],
        ids: {'ravi': 3, 'asha': 1},
        remindedAt: {3: at},
      );
      expect([for (final p in b) (p.name, p.personId, p.remindedAt)], [('Ravi', 3, at), ('Asha', 1, null)]);
    });
  });

  test('reminded labels, by calendar day', () {
    final now = DateTime(2026, 11, 24, 9);
    expect(remindedLabel(DateTime(2026, 11, 24, 8), now), 'Reminded today');
    expect(remindedLabel(DateTime(2026, 11, 23, 23), now), 'Reminded yesterday');
    expect(remindedLabel(DateTime(2026, 11, 22, 19), now), 'Reminded 2 days ago');
    expect(remindedLabel(DateTime(2026, 10, 2), now), 'Reminded on 2 Oct');
    expect(remindedLabel(DateTime(2025, 11, 30), now), 'Reminded on 30 Nov 2025');
  });

  group('the owner\'s UPI id (Prefs)', () {
    test('saved normalised with a name; refused when not a UPI id, nothing written', () async {
      final kv = MemoryKeyValueStore();
      final prefs = Prefs(kv);
      expect(await prefs.read(Prefs.ownerUpiId), isNull);
      for (final bad in ['', 'me', 'me@', '@okaxis', 'me@ok.example.com', 'me@ok axis', '9876543210']) {
        await expectLater(prefs.setOwnerUpi(bad), throwsArgumentError, reason: bad);
      }
      expect(kv.entries, isEmpty);
      expect(await prefs.setOwnerUpi('  Me.Sam@OkExample ', name: '  Sam   K '), 'me.sam@okexample');
      expect(await prefs.read(Prefs.ownerUpiId), 'me.sam@okexample');
      expect(await prefs.read(Prefs.ownerName), 'Sam K');
      expect(Prefs.ownerUpiId.key, 'settings:me.upiId');
      expect(Prefs.ownerName.key, 'settings:me.name');
      await prefs.setOwnerUpi('me@okexample', name: ' ');
      expect(await prefs.read(Prefs.ownerName), isNull);
      await expectLater(prefs.setOwnerUpi('me@okexample', name: 'x' * 51), throwsArgumentError);
    });

    test('a stored value that is not a UPI id reads as unset', () async {
      final prefs = Prefs(MemoryKeyValueStore({'settings:me.upiId': '{"v":"not an id"}'}));
      expect(await prefs.read(Prefs.ownerUpiId), isNull);
    });
  });

  test('the reminder log: by person id, unreadable entries skipped', () async {
    final kv = MemoryKeyValueStore({'reminded:oops': '{}', 'reminded:9': 'nonsense'});
    final log = ReminderLog(kv);
    final at = DateTime(2026, 11, 22, 19);
    await log.mark(3, at);
    expect(await log.all(), {3: at});
    expect(kv.entries.keys, contains('reminded:3'));
  });

  group('sending', () {
    late MemoryKeyValueStore kv;
    late Reminders reminders;
    late MemoryTextSharer sharer;
    var sent = 0;
    final now = DateTime(2026, 11, 24, 21);
    final reminder = SplitReminder.build(
      to: 'Ravi',
      what: const ReminderFor(amountMinor: 100, about: 'x', whole: true),
      payTo: _me,
    );
    setUp(() {
      kv = MemoryKeyValueStore();
      sent = 0;
    });
    Reminders make({bool whatsApp = true}) {
      sharer = MemoryTextSharer(whatsAppInstalled: whatsApp);
      return reminders = Reminders(
        prefs: Prefs(kv),
        log: ReminderLog(kv),
        sharer: sharer,
        now: () => now,
        onSent: () => sent++,
      );
    }

    const ravi = KnownPerson(id: 3, name: 'Ravi', phone: '+919876501234');

    test('WhatsApp at their number; remembered; the screens told', () async {
      make();
      final (via, at) = await reminders.send(reminder, person: ravi, whatsApp: true);
      expect(via, SharedVia.whatsApp);
      expect(at, now);
      expect(sharer.shared.single, (SharedVia.whatsApp, '+919876501234', reminder.text));
      expect(await ReminderLog(kv).all(), {3: now});
      expect(sent, 1);
    });

    test('no WhatsApp: the share sheet; no number: the share sheet', () async {
      make(whatsApp: false);
      expect((await reminders.send(reminder, person: ravi, whatsApp: true)).$1, SharedVia.shareSheet);
      make();
      const noPhone = KnownPerson(id: 4, name: 'Kabir');
      expect((await reminders.send(reminder, person: noPhone, whatsApp: true)).$1, SharedVia.shareSheet);
      expect(sharer.shared.single.$1, SharedVia.shareSheet);
    });

    test('nothing to share with: nothing remembered', () async {
      final r = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: _Broken(), now: () => now);
      await expectLater(r.send(reminder, person: ravi), throwsA(isA<ShareUnavailable>()));
      expect(await ReminderLog(kv).all(), isEmpty);
    });

    test('handed over but not remembered: still sent (no retry that would send it twice)', () async {
      final r = Reminders(prefs: Prefs(kv), log: ReminderLog(_FailingWrites()), sharer: MemoryTextSharer(), now: () => now);
      final (via, at) = await r.send(reminder, person: ravi, whatsApp: true);
      expect((via, at), (SharedVia.whatsApp, now));
    });
  });

  group('the remind flow', () {
    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(412 * 3, 915 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
    }

    late MemoryKeyValueStore kv;
    late MemoryTextSharer sharer;
    late Reminders reminders;
    late SamplePeople book;
    final now = DateTime(2026, 11, 24, 21);
    final balance = balancesOf([
      _payment('d24', 'Swiggy', const [SplitShare('Ravi', 21600)]),
      _payment('d17', 'PVR Cinemas', const [SplitShare('Ravi', 46000)]),
    ]).single;

    setUp(() {
      kv = MemoryKeyValueStore();
      sharer = MemoryTextSharer();
      reminders = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: sharer, now: () => now);
      book = SamplePeople(const ['Ravi'], onChanged: () {});
    });

    Future<void> openSheet(WidgetTester t) async {
      await book.personWithPhone('98765 01234', name: 'Ravi');
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSplitsPerson(
                  context,
                  people: People(book, const FixedContactPicker(null)),
                  name: 'Ravi',
                  balance: balance,
                  reminders: reminders,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    testWidgets('first time: asks for the owner\'s UPI id inline, checks it, then the message; WhatsApp', (t) async {
      phone(t);
      await openSheet(t);
      expect(find.text('Owes you'), findsOneWidget);
      expect(find.text('₹676.00'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('remind')));
      await t.pumpAndSettle();

      expect(find.text('Your UPI ID, so friends can pay you'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing, reason: 'it must be given first');
      await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'sam at okexample');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('payto-save')));
      await t.pumpAndSettle();
      expect(find.textContaining("isn't a UPI ID"), findsOneWidget);
      expect(await Prefs(kv).read(Prefs.ownerUpiId), isNull);

      await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'Me@OkExample');
      await t.enterText(find.byKey(const ValueKey('payto-name')), 'Sam');
      await t.tap(find.byKey(const ValueKey('payto-save')));
      await t.pumpAndSettle();
      expect(await Prefs(kv).read(Prefs.ownerUpiId), 'me@okexample');

      // The whole balance by default; one payment's part can be chosen.
      final whole = 'Hi Ravi, ₹676 for Swiggy and PVR Cinemas.\n'
          'UPI: me@okexample (Sam) · ₹676\n'
          'Tap to pay: upi://pay?pa=me@okexample&pn=Sam&am=676.00&tn=Swiggy%20and%20PVR%20Cinemas&cu=INR';
      expect(find.text(whole), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('remind-for-d17')));
      await t.pump();
      final one = 'Hi Ravi, ₹460 for PVR Cinemas.\n'
          'UPI: me@okexample (Sam) · ₹460\n'
          'Tap to pay: upi://pay?pa=me@okexample&pn=Sam&am=460.00&tn=PVR%20Cinemas&cu=INR';
      expect(find.text(one), findsOneWidget);
      expect(find.text('Paid to me@okexample'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('remind-whatsapp')));
      await t.pumpAndSettle();
      expect(sharer.shared.single, (SharedVia.whatsApp, '+919876501234', one));
      expect(find.text('Reminded today'), findsOneWidget, reason: 'the balance card says so at once');
      expect((await ReminderLog(kv).all()).values.single, now);
    });

    testWidgets('no WhatsApp on the phone: the share sheet, and it says why', (t) async {
      phone(t);
      sharer = MemoryTextSharer(whatsAppInstalled: false);
      reminders = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: sharer, now: () => now);
      await Prefs(kv).setOwnerUpi('me@okexample');
      await openSheet(t);
      await t.tap(find.byKey(const ValueKey('remind')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('remind-whatsapp')));
      await t.pumpAndSettle();
      expect(sharer.shared.single.$1, SharedVia.shareSheet);
      expect(find.text("WhatsApp isn't installed. Pick an app to send it."), findsOneWidget);
    });

    testWidgets('UPI id already given: straight to the message; Change edits it; Other apps shares', (t) async {
      phone(t);
      await Prefs(kv).setOwnerUpi('me@okexample');
      await openSheet(t);
      await t.tap(find.byKey(const ValueKey('remind')));
      await t.pumpAndSettle();
      expect(find.text('Your UPI ID, so friends can pay you'), findsNothing);
      expect(find.textContaining('pn=me@okexample&am=676.00'), findsOneWidget);

      await t.tap(find.text('Change'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'sam.k@okexample');
      await t.tap(find.byKey(const ValueKey('payto-save')));
      await t.pumpAndSettle();
      expect(find.textContaining('pa=sam.k@okexample'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('remind-share')));
      await t.pumpAndSettle();
      expect(sharer.shared.single.$1, SharedVia.shareSheet);
      expect(find.text('Reminded today'), findsOneWidget);
    });

    testWidgets('someone you owe: the balance, no Remind', (t) async {
      phone(t);
      final owe = balancesOf([
        _payment('d24', 'Refund', const [SplitShare('Ravi', 5000)], credit: true),
      ]).single;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: BalanceCard(
              balance: owe,
              person: const KnownPerson(id: 1, name: 'Ravi'),
              reminders: reminders,
            ),
          ),
        ),
      );
      expect(find.text('You owe'), findsOneWidget);
      expect(find.byKey(const ValueKey('remind')), findsNothing);
    });

    testWidgets('the Splits row says when they were reminded', (t) async {
      phone(t);
      final reminded = balancesOf(
        [
          _payment('d24', 'Swiggy', const [SplitShare('Ravi', 21600)]),
        ],
        ids: {'ravi': 1},
        remindedAt: {1: DateTime(2026, 11, 22, 19)},
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: SplitsPage(people: reminded, reminders: reminders)),
        ),
      );
      expect(find.textContaining(RegExp(r'^owes you · (\d+ splits? · )?Reminded 2 days ago$')), findsOneWidget);
    });
  });

  testWidgets('Settings: the UPI id is set or changed in a sheet, checked the same way', (t) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final prefs = Prefs(MemoryKeyValueStore());
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: ListView(children: [PayToSettingsSection(prefs: prefs)])),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Not set. Asked the first time you remind someone.'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('settings-payto')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'me@ok.example.com');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('payto-save')));
    await t.pumpAndSettle();
    expect(find.textContaining("isn't a UPI ID"), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('payto-vpa')), 'me@okexample');
    await t.enterText(find.byKey(const ValueKey('payto-name')), 'Sam');
    await t.tap(find.byKey(const ValueKey('payto-save')));
    await t.pumpAndSettle();
    expect(find.text('me@okexample · Sam'), findsOneWidget);

    // Remove forgets it: the next reminder asks again.
    await t.tap(find.byKey(const ValueKey('settings-payto')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('payto-remove')));
    await t.pumpAndSettle();
    // Asked first (T13 nit): Cancel keeps it.
    expect(find.text('Remove your UPI ID?'), findsOneWidget);
    await t.tap(find.text('Cancel').last);
    await t.pumpAndSettle();
    expect(await prefs.read(Prefs.ownerUpiId), 'me@okexample');
    await t.tap(find.byKey(const ValueKey('payto-remove')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('payto-remove-confirm')));
    await t.pumpAndSettle();
    expect(find.text('Not set. Asked the first time you remind someone.'), findsOneWidget);
    expect(await prefs.read(Prefs.ownerUpiId), isNull);
    expect(await prefs.read(Prefs.ownerName), isNull);
  });

  testWidgets('Remove: busy while it saves (no second tap), and says so when it fails', (t) async {
    final removing = Completer<void>();
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: PayToForm(
            initial: const PayTo('me@okexample', name: 'Sam'),
            save: (vpa, name) async => PayTo(vpa, name: name),
            onRemove: () {
              calls++;
              return removing.future;
            },
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('payto-remove')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('payto-remove-confirm')));
    await t.pump();
    expect(t.widget<TextButton>(find.descendant(of: find.byKey(const ValueKey('payto-remove')), matching: find.byType(TextButton))).onPressed, isNull, reason: 'busy');
    removing.completeError(StateError('store'));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.text("Couldn't remove it. Try again."), findsOneWidget);
    expect(t.widget<TextButton>(find.descendant(of: find.byKey(const ValueKey('payto-remove')), matching: find.byType(TextButton))).onPressed, isNotNull);
  });

  testWidgets('money://splits/<id> opens that person\'s sheet with their balance and Remind', (t) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    addTearDown(money.dispose);
    final kv = MemoryKeyValueStore();
    final reminders = Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: MemoryTextSharer());
    final ravi = (await source.people.actions.allPeople()).firstWhere((p) => p.name == 'Ravi');
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      reminders: reminders,
      openSettings: (_, {section}) {},
    );
    final links = StaticLinks.parse('money://splits/${ravi.id}');
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(
          pages: (_) => [for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n))],
          links: links,
          onRoute: opener.call,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Ravi'), findsWidgets);
    expect(find.text('Owes you'), findsOneWidget);
    expect(find.text('₹676.00'), findsOneWidget);
    expect(find.byKey(const ValueKey('remind')), findsOneWidget);

  });

  testWidgets('money://splits/<unknown id> opens the tab only, no sheet', (t) async {
    final source = SampleMoneySource();
    final money = MoneyModel(source);
    addTearDown(money.dispose);
    final kv = MemoryKeyValueStore();
    final opener = RouteOpener(
      money: money,
      details: source,
      decisions: source,
      splits: source,
      entries: source,
      payees: source,
      reminders: Reminders(prefs: Prefs(kv), log: ReminderLog(kv), sharer: MemoryTextSharer()),
      openSettings: (_, {section}) {},
    );
    final links = StaticLinks.parse('money://splits/999');
    addTearDown(links.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: AppShell(
          pages: (_) => [for (final n in ['T0', 'T1', 'T2', 'T3']) Center(child: Text(n))],
          links: links,
          onRoute: opener.call,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('T2').hitTestable(), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const ValueKey('person-balance')), findsNothing);
  });
}

class _FailingWrites extends MemoryKeyValueStore {
  @override
  Future<void> write(String key, String json) async => throw StateError('disk full');
}

class _Broken implements TextSharer {
  @override
  Future<void> share(String text) async => throw const ShareUnavailable();
  @override
  Future<SharedVia> whatsApp(String phone, String text) async => throw const ShareUnavailable();
  @override
  Future<SharedVia> whatsAppChats(String text) async => throw const ShareUnavailable();
  @override
  Future<SharedVia> whatsAppImage(String text, Uint8List png) async => throw const ShareUnavailable();
  @override
  Future<bool> openWhatsApp() async => false;
}
