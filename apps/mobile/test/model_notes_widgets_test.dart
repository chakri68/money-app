// Notes for the model (F3), the page and its sheet. Every note, payee and
// amount here is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/controls.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/model_notes.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/model_notes/model_notes_page.dart';
import 'package:money_app/app/nudges/nudge_center.dart';
import 'package:money_app/preview/sample_settings.dart';
import 'package:money_app/preview/sample_model_notes.dart';

import 'model_notes_test.dart' show FakeNotesJobs;

const _notes = ['Payments to Acme Mart are groceries', 'Treat NORTHWIND LABS as my salary'];

const _change = NotesTryChange(
  eventId: 1,
  amountMinor: 64000,
  credit: false,
  nameBefore: 'Acme Mart',
  nameAfter: 'Acme Mart',
  categoryBefore: 'shopping',
  categoryAfter: 'groceries',
);
const _same = NotesTryChange(
  eventId: 2,
  amountMinor: 12000,
  credit: false,
  nameBefore: 'Beta Cafe',
  nameAfter: 'Beta Cafe',
  categoryBefore: 'food',
  categoryAfter: 'food',
);

void main() {
  late MemoryKeyValueStore kv;
  late FakeNotesJobs jobs;
  late ModelNotes model;

  setUp(() {
    kv = MemoryKeyValueStore();
    jobs = FakeNotesJobs();
    model = ModelNotes(prefs: Prefs(kv), store: kv, jobs: jobs, clock: () => DateTime(2026, 12, 7, 10));
  });

  Future<void> open(WidgetTester t, {double text = 1, Brightness theme = Brightness.dark, bool privacy = false}) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(theme),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: PrivacyMode(notifier: ValueNotifier(privacy), child: child!),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showModelNotes(context, notes: model),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  /// Brings [f] to the middle of the page (clear of the top bar), with
  /// [settle] frames or a few pumps while something animates.
  Future<void> scrollTo(WidgetTester t, Finder f, {bool settle = true, bool up = false}) async {
    final page = find.byType(Scrollable).first;
    if (f.evaluate().isEmpty) await t.scrollUntilVisible(f, up ? -200 : 200, scrollable: page);
    await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
    if (settle) {
      await t.pumpAndSettle();
    } else {
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('no notes: examples, what notes can and cannot do and cost, nothing to try or re-read', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('model-notes-empty')), findsOneWidget);
    expect(find.text('“Payments to Zepto are groceries”'), findsOneWidget);
    expect(find.text('0 of 20 notes · 0 of 2,000 characters'), findsOneWidget);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try')));
    expect(t.widget<TonalButton>(find.byKey(const ValueKey('model-notes-try'))).onPressed, isNull);
    // Never had notes: nothing to undo, no re-read offered.
    expect(find.byKey(const ValueKey('model-notes-reread'), skipOffstage: false), findsNothing);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-rules')));
    expect(find.textContaining("They can't change amounts"), findsOneWidget);
    expect(
      find.text(
        'With notes, Money asks the model one more short question per payment message, so reading takes a '
        'little longer.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Money you receive always shows as Income'), findsOneWidget);
    expect(find.textContaining('Your own choices win'), findsOneWidget);
  });

  testWidgets('notes removed: a re-read without notes undoes what they did', (t) async {
    await model.save(_notes);
    await model.save(const []);
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-reread')));
    expect(find.text('Re-read the last 30 days without notes'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('model-notes-reread')));
    await t.pumpAndSettle();
    expect(jobs.rereads, 1);
    expect((await model.rereads.current(''))!.notes, '');
  });

  testWidgets('add a note in the sheet, cleaned; it is a draft until saved', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('model-note-add')));
    await t.pumpAndSettle();
    expect(find.text('New note'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('model-note-text')), 'Payments to Acme Mart\nare {groceries}');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('model-note-done')));
    await t.pumpAndSettle();
    expect(find.text('Payments to Acme Mart are groceries'), findsOneWidget);
    expect(find.byKey(const ValueKey('model-notes-unsaved')), findsOneWidget);
    expect(await model.saved(), isEmpty, reason: 'not saved yet');
    await t.tap(find.byKey(const ValueKey('model-notes-save')));
    await t.pumpAndSettle();
    expect(await model.saved(), ['Payments to Acme Mart are groceries']);
    expect(find.text('Saved. New payments are read with these notes.'), findsOneWidget);
    expect(find.byKey(const ValueKey('model-notes-save')), findsNothing);
  });

  testWidgets('edit and delete a note; a repeat or too many characters is refused', (t) async {
    await model.save(_notes);
    await open(t);
    expect(find.text('2 of 20 notes · 68 of 2,000 characters'), findsOneWidget);
    await t.tap(find.text(_notes.first));
    await t.pumpAndSettle();
    expect(find.text('Edit note'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('model-note-text')), 'treat northwind labs as my salary');
    await t.pump();
    expect(find.text('You have this note already.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('model-note-done'))).onPressed, isNull);
    await t.tap(find.byKey(const ValueKey('model-note-delete')));
    await t.pumpAndSettle();
    expect(find.text(_notes.first), findsNothing);
    expect(find.byKey(const ValueKey('model-notes-save')), findsOneWidget);
  });

  testWidgets('the sheet refuses a note past the 2,000 characters in all', (t) async {
    await model.save([for (var i = 0; i < 10; i++) '$i${'n' * 189}']);
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-note-add')));
    await t.tap(find.byKey(const ValueKey('model-note-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('model-note-text')), 'x' * 150);
    await t.pump();
    expect(find.text('All notes together can have 2,000 characters; this makes 2,050.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('model-note-done'))).onPressed, isNull);
  });

  testWidgets('try the draft: progress and Stop while it reads, then only what changes', (t) async {
    await model.save(_notes);
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try')));
    await t.tap(find.byKey(const ValueKey('model-notes-try')));
    // A progress bar runs meanwhile: pumps, not settling.
    await t.pump(const Duration(milliseconds: 500));
    expect(jobs.starts, 1);
    // The job saves its progress; the page reads it every two seconds.
    final run = (await model.tries.current())!;
    await model.tries.replace(run, run.running(total: 2).withResult(_change));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Read 1 of 2 payments…'), findsOneWidget);
    expect(find.byKey(const ValueKey('model-notes-try-stop')), findsOneWidget);
    final mid = (await model.tries.current())!;
    await model.tries.replace(mid, mid.withResult(_same).done());
    jobs.isRunning = false;
    model.changed();
    await t.pumpAndSettle();
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-results')));
    expect(find.text('1 of your last 2 payments would change.'), findsOneWidget);
    expect(find.text('Acme Mart'), findsOneWidget);
    expect(find.textContaining('Shopping'), findsOneWidget);
    expect(find.textContaining('Groceries'), findsOneWidget);
    expect(find.text('Beta Cafe'), findsNothing, reason: 'unchanged payments are not listed');
    expect(find.byType(Amount), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('Stop on a try stops it; a later edit marks the results as from earlier notes', (t) async {
    await model.save(_notes);
    await model.tries.save(
      NotesTryRun(notes: _notes, at: DateTime(2026, 12, 7), status: NotesTryStatus.running, total: 4),
    );
    jobs.isRunning = true;
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-stop')), settle: false);
    await t.tap(find.byKey(const ValueKey('model-notes-try-stop')));
    await t.pumpAndSettle();
    expect(jobs.cancels, 1);
    expect(find.text('Stopped before it read any payment.'), findsOneWidget);
    await scrollTo(t, find.text(_notes.first), up: true);
    await t.tap(find.text(_notes.first));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('model-note-delete')));
    await t.pumpAndSettle();
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-stale')));
    expect(find.byKey(const ValueKey('model-notes-try-stale')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('model-notes-try')), matching: find.text('Try on recent messages')),
      findsOneWidget,
    );
  });

  testWidgets('re-read the last 30 days: only with saved notes and no unsaved change', (t) async {
    await model.save(_notes);
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-reread')));
    await t.tap(find.byKey(const ValueKey('model-notes-reread')));
    await t.pumpAndSettle();
    expect(jobs.rereads, 1);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-message')), up: true);
    expect(find.textContaining('The last 30 days are read again'), findsOneWidget);
  });

  testWidgets('leaving with unsaved changes asks first', (t) async {
    await open(t);
    await t.tap(find.byKey(const ValueKey('model-note-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('model-note-text')), 'Acme is food');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('model-note-done')));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await t.tap(find.text('Keep editing'));
    await t.pumpAndSettle();
    expect(find.text('Acme is food'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(await model.saved(), isEmpty);
  });

  testWidgets('large text and light theme: everything fits, targets stay 48 px', (t) async {
    await model.save(_notes);
    await model.tries.save(
      NotesTryRun(
        notes: _notes,
        at: DateTime(2026, 12, 7),
        status: NotesTryStatus.done,
        total: 2,
        results: const [_change, _same],
      ),
    );
    await open(t, text: 2, theme: Brightness.light);
    expect(t.takeException(), isNull);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-results')));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byKey(const ValueKey('model-notes-try'))).height, greaterThanOrEqualTo(48));
    await scrollTo(t, find.byKey(const ValueKey('model-notes-rules')));
    expect(t.takeException(), isNull);
  });

  testWidgets('privacy mode masks the amounts of tried payments', (t) async {
    await model.save(_notes);
    await model.tries.save(
      NotesTryRun(
        notes: _notes,
        at: DateTime(2026, 12, 7),
        status: NotesTryStatus.done,
        total: 1,
        results: const [_change],
      ),
    );
    await open(t, privacy: true);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-results')));
    expect(find.descendant(of: find.byType(Amount), matching: find.byType(ImageFiltered)), findsOneWidget);
  });

  testWidgets('without capture the page edits notes only', (t) async {
    model = ModelNotes(prefs: Prefs(kv), store: kv);
    await open(t);
    expect(find.byKey(const ValueKey('model-notes-try')), findsNothing);
    expect(find.byKey(const ValueKey('model-notes-reread')), findsNothing);
    expect(find.byKey(const ValueKey('model-note-add')), findsOneWidget);
  });

  testWidgets('the Settings row counts the saved notes and opens the page', (t) async {
    await model.save(_notes);
    var opened = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: ModelNotesRow(notes: model, onOpen: () => opened++),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('2 notes'), findsOneWidget);
    await t.tap(find.text('Notes for the model'));
    expect(opened, 1);
  });

  testWidgets('M5: at 2x text the note sheet keeps Done in reach, pinned under the text', (t) async {
    await model.save(_notes);
    await open(t, text: 2);
    await scrollTo(t, find.byKey(const ValueKey('model-note-add')));
    await t.tap(find.byKey(const ValueKey('model-note-add')));
    await t.pumpAndSettle();
    await t.enterText(
      find.byKey(const ValueKey('model-note-text')),
      'Payments to Acme Mart are food and nothing else ' * 3,
    );
    await t.pumpAndSettle();
    final done = find.byKey(const ValueKey('model-note-done'));
    final view = t.view.physicalSize / t.view.devicePixelRatio;
    final rect = t.getRect(done);
    expect(rect.bottom, lessThanOrEqualTo(view.height), reason: 'on screen without scrolling');
    expect(rect.height, greaterThanOrEqualTo(48));
    expect(t.takeException(), isNull);
    await t.tap(done);
    await t.pumpAndSettle();
    expect(find.textContaining('Payments to Acme Mart are food and nothing else'), findsOneWidget);
  });

  testWidgets('M4: payments the model could not answer for are counted, never listed as changes', (t) async {
    await model.save(_notes);
    await model.tries.save(
      NotesTryRun(
        notes: _notes,
        at: DateTime(2026, 12, 7),
        status: NotesTryStatus.done,
        total: 2,
        results: [
          _change,
          NotesTryChange.unchecked(3, 5000, credit: false, name: 'Gamma Store', category: 'shopping'),
        ],
      ),
    );
    await open(t);
    await scrollTo(t, find.byKey(const ValueKey('model-notes-try-results')));
    expect(find.text('1 of your last 2 payments would change.'), findsOneWidget);
    expect(find.text("1 payment couldn't be checked: the model didn't answer."), findsOneWidget);
    expect(find.text('Gamma Store'), findsNothing);
  });

  testWidgets('the preview: Settings → Reading → Notes for the model, with the sample notes; Try reads them', (
    t,
  ) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final store = MemoryKeyValueStore(sampleModelNotesEntries(null, DateTime(2026, 12, 7)));
    final prefs = Prefs(store);
    late final ModelNotes notes;
    notes = ModelNotes(
      prefs: prefs,
      store: store,
      jobs: SampleNotesJobs(store, done: () => notes.changed()),
    );
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: SampleSettingsPage(
          prefs: prefs,
          nudges: NudgeCenter(prefs: prefs, store: store, notifier: MemoryNudgeNotifier()),
          modelNotes: notes,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Notes for the model'), 300, scrollable: find.byType(Scrollable).last);
    expect(find.text('3 notes'), findsOneWidget);
    await Scrollable.ensureVisible(t.element(find.text('Notes for the model')), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(find.text('Notes for the model'));
    await t.pumpAndSettle();
    for (final n in sampleModelNotes) {
      expect(find.text(n), findsOneWidget);
    }
    final page = find.byType(Scrollable).last;
    await t.scrollUntilVisible(find.byKey(const ValueKey('model-notes-try')), 200, scrollable: page);
    await Scrollable.ensureVisible(t.element(find.byKey(const ValueKey('model-notes-try'))), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('model-notes-try')));
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('model-notes-try-results')), 200, scrollable: page);
    expect(find.text('3 of your last 4 payments would change.'), findsOneWidget);
    expect(find.textContaining('salary'), findsNothing);
  });
}
