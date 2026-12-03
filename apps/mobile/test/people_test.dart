// All names, phone numbers, UPI ids and amounts in this file are synthetic
// test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/groups.dart' show Groups;
import 'package:money_app/app/paybacks.dart';
import 'package:money_app/app/people.dart';
import 'package:money_app/app/person_chooser.dart';
import 'package:money_app/app/person_sheet.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/split_actions.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/features/splits/split_editor.dart';
import 'package:money_app/preview/sample_people.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';

import 'ledger_snapshot_test.dart' show message, now, reading;

const _kavya = PickedContact(name: 'Kavya Iyer', phone: '98765-43210');

/// A picker that counts how often it was opened.
class _Picker implements ContactPicker {
  _Picker(this.answer);
  PickedContact? Function() answer;
  var opened = 0;

  @override
  Future<PickedContact?> pick() async {
    opened++;
    return answer();
  }
}

class _Splits implements SplitActions {
  _Splits(this.people);
  @override
  final People? people;
  @override
  Paybacks? get paybacks => null;

  @override
  Groups? get groups => null;
  final saved = <TxnSplit>[];

  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async => saved.add(split);
  @override
  Future<void> deleteSplit(String txnId) async {}
  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async {}

  @override
  Future<ShareChange> payShare(
    String txnId,
    String person,
    int deltaMinor, {
    int? personId,
    int? expectedPaid,
    DateTime? at,
  }) async => throw StateError('no such share');
}

class _Api extends CaptureApi {
  final kv = <String, String>{Prefs.trackFrom.key: Prefs.trackFrom.encode(DateTime(2026, 12))!};

  @override
  Future<List<QueuedMessage>> messages(List<int> ids) async => const [];
  @override
  Future<CaptureStatus> capabilities() async => const CaptureStatus(supported: true);
  @override
  Future<Map<String, String>> aiGet(String prefix) async => {
    for (final e in kv.entries)
      if (e.key.startsWith(prefix)) e.key: e.value,
  };
  @override
  Future<void> aiPut(String key, String json) async => kv[key] = json;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('PersonChooser', () {
    late SamplePeople book;
    late _Picker picker;
    late List<String> chosen;
    late List<KnownPerson?> persons;
    setUp(() {
      book = SamplePeople(const ['Asha', 'Ravi'], onChanged: () {});
      picker = _Picker(() => _kavya);
      chosen = [];
      persons = [];
    });

    Future<void> host(WidgetTester t, {People? people, List<String> taken = const []}) => t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: PersonChooser(
            known: const ['Asha', 'Ravi'],
            chosen: taken,
            people: people,
            onChosen: (name, person) {
              chosen.add(name);
              persons.add(person);
            },
          ),
        ),
      ),
    );

    testWidgets('from contacts: the picked person, found again by number, never duplicated', (t) async {
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(chosen, ['Kavya Iyer']);
      final kavya = (await book.allPeople()).firstWhere((p) => p.name == 'Kavya Iyer');
      expect(kavya.phone, '+919876543210');
      expect(persons, [kavya], reason: 'the chooser gives the person');

      // The same number written another way, under another name: the same person.
      picker.answer = () => const PickedContact(name: 'K Iyer (work)', phone: '+91 98765 43210');
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(chosen, ['Kavya Iyer', 'Kavya Iyer']);
      expect(await book.allPeople(), hasLength(3));
    });

    testWidgets('a contact that may be someone typed by a shorter name: asked; [Asha] gives her the number', (t) async {
      picker.answer = () => const PickedContact(name: 'Asha Rao', phone: '98765 43210');
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(find.text('Is Asha Rao the Asha you split with?'), findsOneWidget);
      expect(chosen, isEmpty, reason: 'nothing until answered');
      expect(await book.allPeople(), hasLength(2));
      await t.tap(find.widgetWithText(FilledButton, 'Asha'));
      await t.pumpAndSettle();
      expect(chosen, ['Asha']);
      expect(persons.single!.phone, '+919876543210');
      expect([for (final p in await book.allPeople()) (p.name, p.phone)], [('Asha', '+919876543210'), ('Ravi', null)]);
      expect(find.textContaining('Is Asha Rao'), findsNothing);
    });

    testWidgets('the same question: [New person] remembers the contact as someone new', (t) async {
      picker.answer = () => const PickedContact(name: 'Asha Rao', phone: '98765 43210');
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      await t.tap(find.text('New person'));
      await t.pumpAndSettle();
      expect(chosen, ['Asha Rao']);
      expect(
        [for (final p in await book.allPeople()) (p.name, p.phone)],
        [('Asha', null), ('Asha Rao', '+919876543210'), ('Ravi', null)],
      );
      // Picked again: known by the number, so not asked.
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(find.textContaining('Is Asha Rao'), findsNothing);
      expect(chosen, ['Asha Rao', 'Asha Rao']);
    });

    testWidgets('a contact without a number says so; the contacts app\'s own number is the fallback', (t) async {
      picker.answer = () => throw const ContactWithoutNumber();
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(find.textContaining('has no number'), findsOneWidget);
      picker.answer = () => const PickedContact(name: 'Meera', phone: '*99#', normalized: '+919123456789');
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(chosen, ['Meera']);
      expect(persons.single!.phone, '+919123456789');
    });

    testWidgets('a long press on a remembered person opens their sheet; a rename there updates the chips', (t) async {
      await host(t, people: People(book, picker));
      await t.longPress(find.widgetWithText(ActionChip, 'Ravi'));
      await t.pumpAndSettle();
      expect(find.text('Same person as'), findsOneWidget);
      expect(chosen, isEmpty);
      await t.enterText(find.byKey(const ValueKey('person-name')), 'Ravi K');
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      Navigator.of(t.element(find.text('Same person as'))).pop();
      await t.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'Ravi'), findsNothing, reason: 'the old name cannot be chosen again');
      await t.tap(find.widgetWithText(ActionChip, 'Ravi K'));
      await t.pumpAndSettle();
      expect(chosen, ['Ravi K']);
      expect(persons.single!.name, 'Ravi K', reason: 'a remembered person comes with their id');
    });

    testWidgets('a merge from the sheet drops the merged person\'s chip', (t) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await host(t, people: People(book, picker));
      await t.longPress(find.widgetWithText(ActionChip, 'Ravi'));
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: find.byType(PersonSheet), matching: find.widgetWithText(ActionChip, 'Asha')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Merge'));
      await t.pumpAndSettle();
      expect(find.byType(PersonSheet), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Ravi'), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Asha'), findsOneWidget);
    });

    testWidgets('a contact whose exact name is remembered without a number: not asked, that person gains it', (
      t,
    ) async {
      await book.personNamed('Asha Rao');
      picker.answer = () => const PickedContact(name: 'Asha Rao', phone: '98765 43210');
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(find.textContaining('Is Asha Rao'), findsNothing);
      expect(chosen, ['Asha Rao']);
      expect(
        [for (final p in await book.allPeople()) (p.name, p.phone)],
        [('Asha', null), ('Asha Rao', '+919876543210'), ('Ravi', null)],
      );
    });

    testWidgets('a contact whose name is remembered without a number gains it', (t) async {
      picker.answer = () => const PickedContact(name: 'asha', phone: '09123456789');
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(chosen, ['Asha']);
      final asha = (await book.allPeople()).firstWhere((p) => p.name == 'Asha');
      expect(asha.phone, '+919123456789');
    });

    testWidgets('cancel adds nobody; no picker says so; typing a name still works', (t) async {
      picker.answer = () => null;
      await host(t, people: People(book, picker));
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(picker.opened, 1);
      expect(chosen, isEmpty);
      expect(await book.allPeople(), hasLength(2));

      picker.answer = () => throw const ContactsUnavailable();
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(find.textContaining('No contacts app'), findsOneWidget);

      await t.enterText(find.byType(TextField), '  Meera   K ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(chosen, ['Meera K']);
      expect(find.textContaining('No contacts app'), findsNothing);
    });

    testWidgets('suggests remembered people not chosen yet; without people, no contacts', (t) async {
      await host(t, taken: const ['asha']);
      expect(find.text('From contacts'), findsNothing);
      expect(find.widgetWithText(ActionChip, 'Asha'), findsNothing);
      await t.tap(find.widgetWithText(ActionChip, 'Ravi'));
      expect(chosen, ['Ravi']);
    });
  });

  testWidgets('split editor: a person from contacts is split with by name', (t) async {
    final book = SamplePeople(const [], onChanged: () {});
    final splits = _Splits(People(book, const FixedContactPicker(_kavya)));
    final txn = Txn(
      id: 'txn-1',
      at: DateTime(2026, 12, 3, 20),
      title: 'Dinner',
      amountMinor: 1001,
      category: Category.food,
    );
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSplitEditor(context, txn, actions: splits),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('From contacts'));
    await t.pumpAndSettle();
    expect(find.text('Kavya Iyer'), findsOneWidget);
    await t.tap(find.text('Save split'));
    await t.pumpAndSettle();
    expect([for (final x in splits.saved.single.shares) (x.name, x.amountMinor)], [('Kavya Iyer', 500)]);
  });

  group('person sheet', () {
    late SamplePeople book;
    setUp(() => book = SamplePeople(const ['Asha', 'Ravi'], onChanged: () {}));

    Future<void> open(WidgetTester t, String name, {PeopleActions? actions}) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPersonSheet(
                  context,
                  people: People(actions ?? book, const FixedContactPicker(null)),
                  name: name,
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

    testWidgets('rename, change and clear the phone, a UPI id not theirs', (t) async {
      final asha = await book.personWithPhone('9876543210', name: 'Asha');
      await book.addVpa(asha.id, '9876543210@ybl');
      await book.addVpa(asha.id, 'asha@okaxis');
      await open(t, 'asha');
      await t.enterText(find.byKey(const ValueKey('person-name')), 'Asha Rao');
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      expect((await book.allPeople()).first.name, 'Asha Rao');

      await t.enterText(find.byKey(const ValueKey('person-phone')), '91234 56789');
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      var a = (await book.allPeople()).first;
      expect(a.phone, '+919123456789');
      expect(a.vpas, {'asha@okaxis'}, reason: 'the UPI id learned from the old number went with it');

      await t.tap(find.text('Not theirs'));
      await t.pumpAndSettle();
      expect((await book.allPeople()).first.vpas, isEmpty);
      expect(await book.personOfVpa('asha@okaxis'), isNull);

      await t.tap(find.byTooltip('Clear'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      a = (await book.allPeople()).first;
      expect(a.phone, isNull);

      await t.enterText(find.byKey(const ValueKey('person-phone')), 'abc');
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.text("That isn't a phone number."), findsOneWidget);

      await t.enterText(find.byKey(const ValueKey('person-name')), 'ravi');
      await t.pumpAndSettle();
      await t.tap(find.text('Rename'));
      await t.pumpAndSettle();
      expect(find.textContaining('Someone else is called that'), findsOneWidget);
    });

    testWidgets('merge into someone else, after a confirm', (t) async {
      final r = await book.personWithPhone('9123456789', name: 'Ravi');
      await open(t, 'Asha');
      await t.tap(find.widgetWithText(ActionChip, 'Ravi'));
      await t.pumpAndSettle();
      expect(find.text('Merge Asha into Ravi?'), findsOneWidget);
      await t.tap(find.widgetWithText(TextButton, 'Merge'));
      await t.pumpAndSettle();
      expect([for (final p in await book.allPeople()) p.id], [r.id]);
      expect(find.text('Same person as'), findsNothing, reason: 'the sheet closed');
    });
  });

  group('on the ledger', () {
    late LedgerStore store;
    late LedgerMoneySource source;
    late _Picker picker;
    late int told;
    setUp(() {
      store = LedgerStore.open(NativeDatabase.memory());
      picker = _Picker(() => _kavya);
      source = LedgerMoneySource(_Api(), now: () => now, ledger: store, contacts: picker);
      told = 0;
      source.addListener(() => told++);
    });
    tearDown(() => store.close());

    test('from contacts: stored with the number; the same number again is the same person', () async {
      final a = (await source.people.fromContacts())!;
      expect((a.name, a.phone), ('Kavya Iyer', '+919876543210'));
      expect(told, 1, reason: 'the screens reload');
      picker.answer = () => const PickedContact(name: 'Kavya', phone: '+91 98765 43210');
      expect((await source.people.fromContacts())!.id, a.id);
      expect(await source.allPeople(), [a]);
      expect((await source.load()).knownPeople, ['Kavya Iyer']);
      picker.answer = () => null;
      expect(await source.people.fromContacts(), isNull);
    });

    test('a split with a contact keeps their number; their phone-number UPI id is remembered on load', () async {
      final a = (await source.people.fromContacts())!;
      final o = reading(amount: 50000, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place');
      await store.record(message('sms:1', o), o);
      final txn = (await store.observation('sms:1'))!.txnId!;
      await source.saveSplit(
        txn,
        const TxnSplit(
          totalMinor: 50000,
          method: SplitMethod.equal,
          yourMinor: 25000,
          shares: [SplitShare('Kavya Iyer', 25000)],
        ),
      );
      expect((await store.split(txn))!.shares.single.person.phone, '+919876543210');

      final paid = reading(
        amount: 25000,
        at: DateTime(2026, 12, 14, 21),
        payee: '9876543210@ybl',
        direction: Direction.credit,
      );
      await store.record(message('sms:2', paid), paid);
      await source.load();
      expect((await source.personOfVpa('9876543210@ybl'))?.id, a.id);
      expect((await store.person(a.id))!.vpas, {'9876543210@ybl'});
    });

    testWidgets('a merge where one part is settled and one open adds them up (T14)', (t) async {
      late String txn;
      await t.runAsync(() async {
        final o = reading(amount: 1000, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place');
        await store.record(message('sms:1', o), o);
        txn = (await store.observation('sms:1'))!.txnId!;
        await store.saveSplit(
          txn,
          method: SplitMethod.amounts,
          yourMinor: 600,
          shares: const [ShareInput('Asha', 200), ShareInput('A Rao', 200)],
        );
        final a = (await store.people()).firstWhere((p) => p.name == 'Asha');
        await store.settleShare(txn, a.id, settled: true);
      });
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPersonSheet(context, people: source.people, name: 'A Rao'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ActionChip, 'Asha'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'Merge'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      expect(await t.runAsync(() => store.people()), hasLength(1));
      final share = (await t.runAsync(() => store.split(txn)))!.shares.single;
      expect((share.amountMinor, share.paidMinor, share.settled), (400, 200, false));
    });

    group('split editor rows follow the person', () {
      late String txn;
      late Txn shown;

      Future<void> settle(WidgetTester t) async {
        for (var i = 0; i < 3; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await t.pumpAndSettle();
        }
      }

      Future<void> openEditor(WidgetTester t) async {
        await t.runAsync(() async {
          final o = reading(amount: 1000, at: DateTime(2026, 12, 14, 20), payee: 'Dinner Place');
          await store.record(message('sms:1', o), o);
          txn = (await store.observation('sms:1'))!.txnId!;
          await store.personNamed('Asha');
          await store.personNamed('Ravi');
          shown = (await source.load()).txns.single;
        });
        t.view.physicalSize = const Size(412 * 2, 915 * 2);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showSplitEditor(context, shown, actions: source, knownPeople: const ['Asha', 'Ravi']),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open'));
        await settle(t);
        await t.tap(find.widgetWithText(ActionChip, 'Asha'));
        await settle(t);
        expect(find.byTooltip('Remove Asha'), findsOneWidget);
        // Her sheet, from her row.
        await t.tap(find.descendant(of: find.byType(SplitEditor), matching: find.text('Asha')));
        await settle(t);
        expect(find.byType(PersonSheet), findsOneWidget);
      }

      Future<void> save(WidgetTester t) async {
        await t.tap(find.text('Save split'));
        await settle(t);
      }

      testWidgets('renamed from the sheet: the row follows; saved as her, no new person', (t) async {
        await openEditor(t);
        await t.enterText(find.byKey(const ValueKey('person-name')), 'Asha Rao');
        await settle(t);
        await t.tap(find.text('Rename'));
        await settle(t);
        Navigator.of(t.element(find.byType(PersonSheet))).pop();
        await settle(t);
        expect(find.byTooltip('Remove Asha Rao'), findsOneWidget);
        await save(t);
        final people = await t.runAsync(() => store.people());
        expect([for (final p in people!) p.name], ['Asha Rao', 'Ravi']);
        final split = await t.runAsync(() => store.split(txn));
        expect([for (final x in split!.shares) (x.person.id, x.person.name)], [(people.first.id, 'Asha Rao')]);
      });

      testWidgets('merged into Ravi from the sheet: the row shows Ravi; saved, no new person', (t) async {
        await openEditor(t);
        await t.tap(find.descendant(of: find.byType(PersonSheet), matching: find.widgetWithText(ActionChip, 'Ravi')));
        await settle(t);
        await t.tap(find.widgetWithText(TextButton, 'Merge'));
        await settle(t);
        expect(find.byType(PersonSheet), findsNothing);
        expect(find.byTooltip('Remove Ravi'), findsOneWidget);
        expect(find.byTooltip('Remove Asha'), findsNothing);
        await save(t);
        final people = await t.runAsync(() => store.people());
        expect([for (final p in people!) p.name], ['Ravi']);
        final split = await t.runAsync(() => store.split(txn));
        expect([for (final x in split!.shares) x.person.name], ['Ravi']);
      });
    });

    test('rename, UPI ids and merge go through the ledger', () async {
      final a = await source.personNamed('Asha');
      final b = await source.personWithVpa('asha.r@okaxis', name: 'A Rao');
      expect(b.vpas, {'asha.r@okaxis'});
      final merged = await source.mergePeople(b.id, into: a.id);
      expect(merged.id, a.id);
      expect(merged.vpas, {'asha.r@okaxis'});
      expect((await source.renamePerson(a.id, 'Asha Rao')).name, 'Asha Rao');
      expect((await source.removeVpa(a.id, 'asha.r@okaxis')).vpas, isEmpty);
      expect((await source.addVpa(a.id, 'asha@ybl')).vpas, {'asha@ybl'});
    });
  });
}
