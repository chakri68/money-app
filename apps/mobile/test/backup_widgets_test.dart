// All values in this file are synthetic test data.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/backup/backup_section.dart';
import 'package:money_app/app/backup/backup_service.dart';
import 'package:money_app/app/backup/backup_state.dart';
import 'package:money_app/app/backup/restore_page.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/security/app_lock.dart';
import 'package:money_app/app/security/lock_screen.dart';
import 'package:money_app/app/setup_actions.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/setup/first_run_page.dart';
import 'package:money_app/preview/sample_setup.dart';

import 'app_lock_test.dart' show FakeLockPlatform;

/// Records what the screens asked for; answers from fields.
class _Service implements BackupService {
  BackupStatus state = const BackupStatus();
  BackupPlace? picked = const BackupPlace(
    a: BackupDestination(uri: 'content://x/1', name: 'Money backup A.moneybackup'),
    b: BackupDestination(uri: 'content://x/2', name: 'Money backup B.moneybackup'),
  );
  final calls = <String>[];
  String? passphrase;
  RestoreRun? restore;

  @override
  Future<BackupStatus> status() async => state;
  @override
  Future<BackupPlace?> choosePlace() async {
    calls.add('place');
    return picked;
  }

  @override
  Future<void> backUpNow({String? passphrase}) async {
    calls.add('backup');
    this.passphrase = passphrase;
  }

  @override
  Future<void> setAuto(bool on, {String? passphrase}) async {
    calls.add('auto:$on');
    this.passphrase = passphrase;
  }

  @override
  Future<void> setIncludeMessages(bool on) async => calls.add('messages:$on');
  @override
  Future<void> setIncludeReceipts(bool on) async => calls.add('receipts:$on');
  @override
  Future<List<PickedBackup>> pickBackups() async => const [
    PickedBackup(path: '/a', name: 'Money backup A.moneybackup', bytes: 2048),
    PickedBackup(path: '/b', name: 'Money backup B.moneybackup', bytes: 2000),
  ];
  @override
  Future<InspectedBackup> inspect(List<PickedBackup> files, String passphrase) async {
    if (passphrase != 'orange river quiet lamp') throw const BackupProblem(BackupError.wrongPassphrase);
    BackupSummary at(DateTime d) =>
        BackupSummary(createdAt: d, payments: 231, people: 6, splits: 14, groups: 2, settings: 18);
    // B is the newer one.
    return newestBackup([(files[0], at(DateTime(2026, 11, 14))), (files[1], at(DateTime(2026, 11, 21)))], const []);
  }

  @override
  Future<void> startRestore(PickedBackup file, String passphrase, BackupSummary summary) async {
    calls.add('restore');
    restore = RestoreRun(phase: RestorePhase.done, file: file.path, updatedAt: DateTime(2026, 12, 4), summary: summary);
  }

  @override
  Future<RestoreRun?> restoreStatus() async => restore;
  @override
  Future<void> clearRestore() async => restore = null;

  @override
  Future<void> resumeRestore() async => calls.add('resume');
}

/// The sample setup, remembering where an import started.
class _Setup extends SampleSetup {
  _Setup() : super(pause: Duration.zero);
  DateTime? since;

  @override
  Future<SetupImport> importMessages({DateTime? since}) {
    this.since = since;
    return super.importMessages(since: since);
  }
}

Widget _app(Widget home) => MaterialApp(theme: buildTheme(Brightness.dark), home: home);

void main() {
  late _Service service;
  setUp(() => service = _Service());

  Future<void> pumpSection(WidgetTester t) async {
    await t.pumpWidget(
      _app(
        Scaffold(
          body: ListView(children: [BackupSection(service: service)]),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('Include receipts: on by default with their size; turned off', (t) async {
    service.state = BackupStatus(place: service.picked, receipts: (count: 3, bytes: 1394000));
    await pumpSection(t);
    final tile = find.byKey(const ValueKey('backup-receipts'));
    await t.scrollUntilVisible(tile, 200);
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    expect(find.textContaining('3 receipts, 1.3 MB.'), findsOneWidget);
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(service.calls, ['receipts:false']);

    service.state = const BackupStatus(includeReceipts: false, receipts: (count: 0, bytes: 0));
    await t.pumpWidget(const SizedBox());
    await pumpSection(t);
    expect(find.textContaining('No receipts yet. Off: backups are smaller'), findsOneWidget);
  });

  testWidgets('a backup summary counts its receipts', (t) async {
    expect(BackupSummary(createdAt: DateTime(2026, 12, 1), payments: 12, receipts: 3).line, contains('3 receipts'));
    final back = BackupSummary.fromJson(BackupSummary(createdAt: DateTime(2026, 12, 1), receipts: 2).toJson());
    expect(back?.receipts, 2);
  });

  testWidgets('never backed up: Back up now picks a place, then asks a passphrase twice', (t) async {
    await pumpSection(t);
    expect(find.text('Not backed up yet'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('backup-now')));
    await t.pumpAndSettle();
    expect(service.calls, ['place']);
    expect(find.text('Choose a passphrase'), findsOneWidget);
    expect(find.textContaining("can't recover a lost passphrase"), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('passphrase')), 'short');
    await t.pump();
    expect(find.text('At least 8 characters'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('passphrase')), 'orange river quiet lamp');
    await t.enterText(find.byKey(const ValueKey('passphrase-again')), 'orange river quiet');
    await t.pump();
    expect(find.text("Doesn't match"), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Back up')).onPressed, isNull);

    await t.enterText(find.byKey(const ValueKey('passphrase-again')), 'orange river quiet lamp');
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Back up'));
    await t.pumpAndSettle();
    expect(service.calls, ['place', 'backup']);
    expect(service.passphrase, 'orange river quiet lamp');
  });

  testWidgets('weekly backups on: Back up now uses the kept passphrase; last backup and errors shown', (t) async {
    final now = DateTime(2026, 12, 4, 10);
    service.state = BackupStatus(
      place: service.picked,
      auto: true,
      now: now,
      a: BackupRecord(
        at: DateTime(2026, 11, 24, 9),
        bytes: 1200000,
        summary: BackupSummary(createdAt: DateTime(2026, 11, 24), payments: 10, people: 2),
        place: 'Money backup A.moneybackup',
      ),
      b: BackupRecord(
        at: DateTime(2026, 12, 1, 9),
        bytes: 1288490,
        summary: BackupSummary(createdAt: DateTime(2026, 12, 1), payments: 12, people: 2),
        place: 'Money backup B.moneybackup',
        slot: BackupSlot.b,
      ),
      run: BackupRun(phase: BackupPhase.failed, updatedAt: now, error: BackupError.placeGone),
    );
    await pumpSection(t);
    expect(find.text('Backed up 3 days ago'), findsOneWidget);
    expect(find.text('1.2 MB · Money backup B.moneybackup'), findsOneWidget, reason: 'the newer one');
    expect(find.text('12 payments · 2 people'), findsOneWidget);
    // Both files with their dates; the older (A) is replaced next.
    expect(
      find.descendant(of: find.byKey(const ValueKey('backup-slot-a')), matching: find.text('10 days ago')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('backup-slot-a')), matching: find.text('· next')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('backup-slot-b')), matching: find.text('3 days ago')),
      findsOneWidget,
    );
    expect(find.text(BackupError.placeGone.message), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('backup-now')));
    await t.pumpAndSettle();
    expect(service.calls, ['backup']);
    expect(service.passphrase, isNull);

    await t.tap(find.byKey(const ValueKey('backup-auto')));
    await t.pumpAndSettle();
    expect(service.calls.last, 'auto:false');
  });

  testWidgets('restore: wrong passphrase said; confirm shows what is in it and warns; then done', (t) async {
    var done = false;
    await t.pumpWidget(_app(RestorePage(service: service, onDone: (_) => done = true)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-choose')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('restore-passphrase')), 'not it');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('restore-open')));
    await t.pumpAndSettle();
    expect(find.text(BackupError.wrongPassphrase.message), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('restore-passphrase')), 'orange river quiet lamp');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('restore-open')));
    await t.pumpAndSettle();
    expect(find.text('Backup from 21 Nov 2026'), findsOneWidget, reason: 'the newer of the two picked');
    expect(find.text('Money backup B.moneybackup'), findsOneWidget);
    expect(find.byKey(const ValueKey('restore-others')), findsOneWidget);
    expect(find.text('231'), findsOneWidget);
    expect(find.textContaining('This replaces everything in Money on this phone'), findsOneWidget);
    expect(service.calls, isEmpty, reason: 'nothing changes before the confirm');

    await t.scrollUntilVisible(find.byKey(const ValueKey('restore-confirm')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-confirm')));
    await t.pumpAndSettle();
    expect(service.calls, ['restore']);
    expect(find.text('Restored'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('restore-done')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-done')));
    await t.pumpAndSettle();
    expect(done, isTrue);
  });

  testWidgets('the restore page is behind the app lock like every page', (t) async {
    final prefs = Prefs(MemoryKeyValueStore({Prefs.lock.key: Prefs.lock.encode(const LockPref(on: true))!}));
    final platform = FakeLockPlatform();
    final lock = AppLock(prefs: prefs, platform: platform, autoPrompt: false);
    addTearDown(lock.dispose);
    await lock.start();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => LockGate(lock: lock, child: child!),
        home: RestorePage(service: service),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('The Money App is locked'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('restore-choose')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('restore-passphrase')), findsNothing, reason: 'taps never reach it');
  });

  testWidgets('a restore that stopped part way says so and can carry on now; a running one says edits wait', (t) async {
    final now = DateTime(2026, 12, 4, 10);
    service.restore = RestoreRun(phase: RestorePhase.writing, file: '/x', updatedAt: now);
    await t.pumpWidget(_app(RestorePage(service: service, now: () => now)));
    await t.pump();
    expect(find.text('Restoring…'), findsOneWidget);
    expect(find.byKey(const ValueKey('restore-wait')), findsOneWidget);
    expect(find.textContaining('you can leave'), findsNothing);

    service.restore = RestoreRun(
      phase: RestorePhase.writing,
      file: '/x',
      updatedAt: now.subtract(const Duration(hours: 1)),
    );
    await t.pumpWidget(_app(RestorePage(key: const ValueKey(2), service: service, now: () => now)));
    await t.pump();
    expect(find.text('Restore interrupted'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('restore-resume')));
    await t.pump();
    expect(service.calls, ['resume']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a restore that skipped some records says so when done', (t) async {
    service.restore = RestoreRun(phase: RestorePhase.done, file: '/x', updatedAt: DateTime(2026, 12, 4), skipped: 2);
    await t.pumpWidget(_app(RestorePage(service: service)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('restore-skipped')), findsOneWidget);
    expect(find.textContaining('set on each phone'), findsOneWidget);
  });

  testWidgets('a restore from a phone whose app lock was on suggests turning it on here', (t) async {
    service.restore = RestoreRun(
      phase: RestorePhase.done,
      file: '/x',
      updatedAt: DateTime(2026, 12, 4),
      lockWasOn: true,
    );
    await t.pumpWidget(_app(RestorePage(service: service)));
    await t.pumpAndSettle();
    expect(find.textContaining('App lock was on in your backup'), findsOneWidget);
  });

  testWidgets('first-run restore: setup carries on with SMS access, the import since the backup, the model', (t) async {
    var restored = 0;
    var done = false;
    final actions = _Setup();
    await t.pumpWidget(
      _app(FirstRunPage(actions: actions, backup: service, onDone: () => done = true, onRestored: () => restored++)),
    );
    await t.pumpAndSettle();
    expect(find.text('Set up Money · step 1 of 5'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('setup-restore')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('setup-restore')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-choose')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('restore-passphrase')), 'orange river quiet lamp');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('restore-open')));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.byKey(const ValueKey('restore-confirm')), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-confirm')));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('restore-done')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('restore-done')));
    await t.pumpAndSettle();

    expect(restored, 1);
    expect(done, isFalse, reason: 'setup is not over: SMS access and the model come next');
    expect(find.text('Set up Money · step 1 of 4'), findsOneWidget);
    expect(find.textContaining('Restored from your backup'), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-restore')), findsNothing);
    await t.tap(find.text('Allow SMS access'));
    await t.pumpAndSettle();
    expect(find.text('Set up Money · step 2 of 4'), findsOneWidget);
    expect(find.text('Past messages'), findsOneWidget, reason: 'Track from is skipped');
    expect(find.textContaining('Your backup is from 21 Nov 2026'), findsOneWidget);
    await t.tap(find.text('Import'));
    await t.pumpAndSettle();
    expect(actions.since, DateTime(2026, 11, 21), reason: 'from the backup\'s day');
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(find.text('Local model'), findsOneWidget);
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pump();
    expect(done, isTrue);
    await t.pumpWidget(const SizedBox());
  });
}
