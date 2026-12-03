// All names, phone numbers, UPI ids and amounts in this file are synthetic
// test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/people.dart';
import 'package:money_app/app/person_chooser.dart';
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
  final saved = <TxnSplit>[];

  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async => saved.add(split);
  @override
  Future<void> deleteSplit(String txnId) async {}
  @override
  Future<void> settleShare(String txnId, String person, {required bool settled}) async {}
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
    setUp(() {
      book = SamplePeople(const ['Asha', 'Ravi'], onChanged: () {});
      picker = _Picker(() => _kavya);
      chosen = [];
    });

    Future<void> host(WidgetTester t, {People? people, List<String> taken = const []}) => t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: PersonChooser(known: const ['Asha', 'Ravi'], chosen: taken, people: people, onChosen: chosen.add),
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

      // The same number written another way, under another name: the same person.
      picker.answer = () => const PickedContact(name: 'K Iyer (work)', phone: '+91 98765 43210');
      await t.tap(find.text('From contacts'));
      await t.pumpAndSettle();
      expect(chosen, ['Kavya Iyer', 'Kavya Iyer']);
      expect(await book.allPeople(), hasLength(3));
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
