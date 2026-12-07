// F5: the owner's note on any payment. All payees, notes and readings in
// this file are synthetic test data.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/entry_actions.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart';
import 'package:money_app/features/activity/activity_filters.dart';
import 'package:money_app/features/activity/filter_sheet.dart' show showActivityFilters;
import 'package:money_app/features/activity/note_sheet.dart';
import 'package:money_app/features/activity/txn_row.dart';
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/entry/entry_sheet.dart' show showEntrySheet;
import 'package:money_app/preview/sample_source.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show cashAccountId;
import 'package:money_storage/money_storage.dart';

import 'entry_widgets_test.dart' show FakeEntries;
import 'ledger_snapshot_test.dart' show message, now, reading;

const _secret = 'SYNTHETIC-NOTE-MARKER-Z9';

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

/// Entries that keep what each edit saved.
class _EditRecorder extends FakeEntries {
  final edited = <EntryInput>[];

  @override
  Future<EntrySaved> editEntry(String entryId, EntryInput input) async {
    edited.add(input);
    return EntrySaved(entryId);
  }
}

/// Entries whose note write fails (the note's text in the error).
class _FailingEntries extends FakeEntries {
  @override
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false}) async =>
      throw StateError('failed: $note');
}

Txn _txn({String? note, String? id = 'txn:1', TxnSource source = TxnSource.ai}) => Txn(
  id: id,
  at: DateTime(2026, 12, 3, 9),
  title: 'Swiggy',
  amountMinor: 64800,
  category: Category.food,
  account: 'Card ••2391',
  source: source,
  note: note,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  void phone(WidgetTester t, {double text = 1}) {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 2.625;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> openSheet(WidgetTester t, Txn txn, {EntryActions? entries}) async {
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTxnSheet(context, txn, entries: entries),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  group('payment sheet', () {
    testWidgets('a payment read from a message: "Add note", typed, saved; shown on the sheet', (t) async {
      phone(t);
      final entries = FakeEntries();
      await openSheet(t, _txn(), entries: entries);
      expect(find.byKey(const ValueKey('txn-note')), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('txn-note-add')));
      await t.tap(find.byKey(const ValueKey('txn-note-add')));
      await t.pumpAndSettle();
      expect(find.text('Add note'), findsWidgets);
      final save = find.byKey(const ValueKey('note-save'));
      expect(t.widget<FilledButton>(save).onPressed, isNull, reason: 'nothing typed');
      await t.enterText(find.byKey(const ValueKey('note-text')), '  Dinner with the team  ');
      await t.pump();
      expect(find.text('24 / 500'), findsOneWidget, reason: 'counted as typed, spaces too');
      await t.tap(save);
      await t.pumpAndSettle();
      expect(entries.notes, [('txn:1', 'Dinner with the team')]);
      expect(find.byKey(const ValueKey('txn-note')), findsOneWidget);
      expect(find.text('Dinner with the team'), findsOneWidget);
    });

    testWidgets('an existing note: edited in place, removed with Undo', (t) async {
      phone(t);
      final entries = FakeEntries();
      await openSheet(t, _txn(note: 'Old note'), entries: entries);
      await t.ensureVisible(find.byKey(const ValueKey('txn-note')));
      await t.tap(find.byKey(const ValueKey('txn-note')));
      await t.pumpAndSettle();
      expect(find.text('Edit note'), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const ValueKey('note-text'))).controller!.text, 'Old note');
      // Unchanged: Save does nothing new.
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('note-save'))).onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('note-text')), 'New note');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('note-save')));
      await t.pumpAndSettle();
      expect(entries.notes.last, ('txn:1', 'New note'));
      expect(find.text('New note'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('txn-note')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('note-remove')));
      await t.pumpAndSettle();
      expect(entries.notes.last, ('txn:1', null));
      // M2: the Undo is in the sheet, not a snackbar under it.
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byKey(const ValueKey('txn-note-removed')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('txn-note-undo')));
      await t.pumpAndSettle();
      expect(entries.notes.last, ('txn:1', 'New note'));
      expect(find.byKey(const ValueKey('txn-note')), findsOneWidget);
      expect(find.text('New note'), findsOneWidget);
      expect(find.byKey(const ValueKey('txn-note-removed')), findsNothing);
    });

    testWidgets('large text (2×) with the keyboard up: the editor\'s Save stays above it', (t) async {
      phone(t, text: 2);
      t.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(t.view.resetViewInsets);
      final entries = FakeEntries();
      await openSheet(t, _txn(note: 'Old note'), entries: entries);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('txn-note')),
        200,
        scrollable: find.descendant(of: find.byKey(const ValueKey('txn-sheet-list')), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-note')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final save = find.byKey(const ValueKey('note-save'));
      final screen = t.view.physicalSize / t.view.devicePixelRatio;
      final keyboardTop = screen.height - 900 / t.view.devicePixelRatio;
      expect(t.getRect(save).bottom, lessThanOrEqualTo(keyboardTop));
      expect(t.getSize(save).height, greaterThanOrEqualTo(48));
    });

    testWidgets('R1: removing a note over 500, then Undo, puts the whole note back', (t) async {
      phone(t);
      final entries = FakeEntries();
      final long = 'N' * 600;
      await openSheet(t, _txn(note: long), entries: entries);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('txn-note')),
        200,
        scrollable: find.descendant(of: find.byKey(const ValueKey('txn-sheet-list')), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-note')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('note-remove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-note-undo')));
      await t.pumpAndSettle();
      expect(entries.restored, [('txn:1', long)]);
      expect(find.text(long), findsOneWidget);
    });

    testWidgets('a hand entry shows one note: the payment\'s, not again as the entry\'s text', (t) async {
      phone(t);
      final entries = FakeEntries();
      final txn = Txn(
        id: 'txn:2',
        at: DateTime(2026, 12, 3, 9),
        title: 'Chai stall',
        amountMinor: 4000,
        category: Category.food,
        source: TxnSource.manual,
        verified: false,
        account: 'Cash',
        entry: const TxnEntry(id: 'manual:1', payee: 'Chai stall', accountId: 'acct:cash'),
        note: 'Two teas',
      );
      await openSheet(t, txn, entries: entries);
      expect(find.text('Two teas'), findsOneWidget);
      expect(find.byKey(const ValueKey('txn-note')), findsOneWidget);
    });

    testWidgets('without a way to save, the note shows and is not editable; no "Add note"', (t) async {
      phone(t);
      await openSheet(t, _txn(note: 'Read only'));
      expect(find.text('Read only'), findsOneWidget);
      expect(find.byKey(const ValueKey('txn-note-add')), findsNothing);
    });

    testWidgets('a payment without an id (sample data) offers no "Add note"', (t) async {
      phone(t);
      await openSheet(t, _txn(id: null), entries: FakeEntries());
      expect(find.byKey(const ValueKey('txn-note-add')), findsNothing);
    });

    testWidgets('a failed save says so and never logs the note', (t) async {
      phone(t);
      final logs = <String>[];
      final old = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) => logs.add(m ?? '');
      addTearDown(() => debugPrint = old);
      await openSheet(t, _txn(), entries: _FailingEntries());
      await t.ensureVisible(find.byKey(const ValueKey('txn-note-add')));
      await t.tap(find.byKey(const ValueKey('txn-note-add')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('note-text')), _secret);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('note-save')));
      await t.pumpAndSettle();
      expect(find.text("Couldn't save the note. Try again."), findsOneWidget);
      expect(logs, isNotEmpty);
      expect(logs.join('\n'), isNot(contains(_secret)));
      expect(find.byKey(const ValueKey('txn-note-add')), findsOneWidget, reason: 'not shown as saved');
    });

    testWidgets('large text (2×): the sheet and the editor fit, Save is in reach and 48 px', (t) async {
      phone(t, text: 2);
      final entries = FakeEntries();
      await openSheet(t, _txn(note: 'A note long enough to wrap over more than one line at large text sizes'), entries: entries);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('txn-note')),
        200,
        scrollable: find.descendant(of: find.byKey(const ValueKey('txn-sheet-list')), matching: find.byType(Scrollable)).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-note')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final save = find.byKey(const ValueKey('note-save'));
      expect(t.getSize(save).height, greaterThanOrEqualTo(48));
      expect(t.getSize(find.byKey(const ValueKey('note-remove'))).height, greaterThanOrEqualTo(48));
      final screen = t.view.physicalSize / t.view.devicePixelRatio;
      expect(t.getRect(save).bottom, lessThanOrEqualTo(screen.height));
      await t.enterText(find.byKey(const ValueKey('note-text')), 'Changed at large text');
      await t.pump();
      await t.tap(save);
      await t.pumpAndSettle();
      expect(entries.notes.last, ('txn:1', 'Changed at large text'));
    });
  });

  group('note text', () {
    test('at most 500 characters: an edit over is refused whole; an emoji counts once', () {
      const f = NoteLengthFormatter();
      final full = TextEditingValue(text: 'a' * 500);
      expect(f.formatEditUpdate(full, TextEditingValue(text: 'a' * 501)), full);
      // I2: a note already over the limit can be shortened (or kept), not lengthened.
      final over = TextEditingValue(text: 'b' * 600);
      final shorter = TextEditingValue(text: 'b' * 599);
      expect(f.formatEditUpdate(over, shorter), shorter);
      expect(f.formatEditUpdate(over, TextEditingValue(text: 'b' * 601)), over);
      expect(f.formatEditUpdate(over, TextEditingValue(text: '${'b' * 599}c')), TextEditingValue(text: '${'b' * 599}c'));
      final emoji = TextEditingValue(text: '🍵' * 500);
      expect(f.formatEditUpdate(const TextEditingValue(), emoji), emoji);
      expect(cleanNote('   '), isNull);
      expect(cleanNote(' x '), 'x');
    });

    test('the app\'s limit is the ledger\'s', () => expect(maxNoteLength, paymentNoteMaxLength));
  });

  group('entry sheet (I3)', () {
    testWidgets('the note field keeps line breaks and shows the counter', (t) async {
      phone(t);
      final entries = _EditRecorder();
      final txn = Txn(
        id: 'txn:2',
        at: DateTime(2026, 12, 3, 9),
        title: 'Chai stall',
        amountMinor: 4000,
        category: Category.food,
        source: TxnSource.manual,
        verified: false,
        account: 'Cash',
        entry: const TxnEntry(id: 'manual:1', payee: 'Chai stall', accountId: 'acct:cash'),
        note: 'Dinner\nTaxi home',
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showEntrySheet(
                  context,
                  actions: entries,
                  editing: txn,
                  accounts: const [AccountChoice('acct:cash', 'Cash')],
                  now: () => DateTime(2026, 12, 3, 9),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final field = find.byKey(const ValueKey('entry-note'));
      expect(t.widget<TextField>(field).controller!.text, 'Dinner\nTaxi home');
      await t.enterText(field, 'Dinner\nTaxi home!');
      await t.pump();
      expect(t.widget<TextField>(field).controller!.text, 'Dinner\nTaxi home!');
      expect(find.text('17 / 500'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('entry-save')));
      await t.pumpAndSettle();
      expect(entries.edited.single.note, 'Dinner\nTaxi home!');
    });
  });

  group('Activity', () {
    testWidgets('"Has note" is offered only when some payment has a note', (t) async {
      phone(t);
      Future<void> open(List<Txn> txns) async {
        await t.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showActivityFilters(context, current: ActivityFilters.none, txns: txns, today: DateTime(2026, 12, 3)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      }

      await open([_txn()]);
      expect(find.byKey(const ValueKey('filter-toggle-note'), skipOffstage: false), findsNothing);
      await t.pumpWidget(const SizedBox());
      await open([_txn(note: 'Noted')]);
      expect(find.byKey(const ValueKey('filter-toggle-note'), skipOffstage: false), findsOneWidget);
    });

    testWidgets('a row marks a note, never shows its text', (t) async {
      phone(t);
      Future<void> row(Txn txn) => t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: TxnRow(txn)),
        ),
      );
      await row(_txn(note: _secret));
      expect(find.byIcon(Icons.notes), findsOneWidget);
      expect(find.textContaining(_secret), findsNothing);
      await row(_txn());
      expect(find.byIcon(Icons.notes), findsNothing);
    });

    test('search matches the note; "Has note" keeps only noted payments', () {
      final today = DateTime(2026, 12, 3);
      final noted = _txn(note: 'Birthday gift for Meera');
      final plain = _txn(id: 'txn:2');
      expect(ActivityFilters.none.apply([noted, plain], query: 'meera', today: today), [noted]);
      expect(ActivityFilters.none.apply([noted, plain], query: 'swiggy', today: today), [noted, plain]);
      const has = ActivityFilters(hasNote: true);
      expect(has.apply([noted, plain], today: today), [noted]);
      expect(has.activeCount, 1);
      expect(has, ActivityFilters.none.copyWith(hasNote: true));
      expect(has == ActivityFilters.none, isFalse);
    });
  });

  group('the ledger source', () {
    late LedgerStore store;
    late LedgerMoneySource source;
    setUp(() async {
      store = LedgerStore.open(NativeDatabase.memory());
      final o = reading(amount: 64800, at: DateTime(2026, 12, 14, 20), payee: 'Swiggy');
      await store.record(message('sms:1', o), o);
      source = LedgerMoneySource(_Api(), now: () => now, ledger: store, jobs: MemoryJobScheduler());
    });
    tearDown(() => store.close());

    test('a note on a payment read from a message: saved, loaded, cleared', () async {
      final id = (await source.load()).txns.single.id!;
      var told = 0;
      source.addListener(() => told++);
      await source.setPaymentNote(id, ' Team dinner ');
      expect(told, 1);
      expect((await source.load()).txns.single.note, 'Team dinner');
      await source.setPaymentNote(id, null);
      expect((await source.load()).txns.single.note, isNull);
      // R1: Undo of a removal restores stored text of any length.
      final long = 'Q' * 600;
      expect(() => source.setPaymentNote(id, long), throwsArgumentError);
      await source.setPaymentNote(id, long, restoring: true);
      expect((await source.load()).txns.single.note, long);
    });

    test('a hand entry\'s note is its payment\'s; the sheet\'s edit and the entry\'s edit are one note', () async {
      EntryInput cash(String? note) => EntryInput(
        amountMinor: 4000,
        credit: false,
        at: DateTime(2026, 12, 15, 9),
        payee: 'Chai stall',
        accountId: cashAccountId,
        note: note,
      );
      final saved = await source.addEntry(cash('Two teas'));
      var t = (await source.load()).txns.firstWhere((t) => t.entry?.id == saved.entryId);
      expect(t.note, 'Two teas');
      await source.setPaymentNote(t.id!, 'Three teas');
      t = (await source.load()).txns.firstWhere((t) => t.entry?.id == saved.entryId);
      expect(t.note, 'Three teas');
      await source.editEntry(saved.entryId, cash(t.note));
      expect((await source.load()).txns.firstWhere((x) => x.id == t.id).note, 'Three teas');
      // Deleted: gone with its payment; Undo brings it back.
      await source.deleteEntry(saved.entryId);
      expect((await source.load()).txns.where((x) => x.note != null), isEmpty);
      await source.restoreEntry(saved.entryId);
      expect((await source.load()).txns.firstWhere((x) => x.entry?.id == saved.entryId).note, 'Three teas');
    });
  });

  test('the preview\'s source keeps notes in memory, an entry\'s as its payment\'s', () async {
    final s = SampleMoneySource();
    var snap = await s.load();
    expect(snap.txns.firstWhere((t) => t.id == 'sample-1').note, isNotNull);
    expect(snap.txns.firstWhere((t) => t.entry != null).note, 'Two teas');
    await s.setPaymentNote('sample-2', 'Late ride home');
    snap = await s.load();
    expect(snap.txns.firstWhere((t) => t.id == 'sample-2').note, 'Late ride home');
    expect(() => s.setPaymentNote('sample-2', 'x' * 501), throwsArgumentError);
  });
}
