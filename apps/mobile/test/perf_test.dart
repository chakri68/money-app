// PERF-1: the work moved off the UI isolate or done less often, and the
// frame telemetry's privacy. All data here is synthetic.
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart' show PlatformException, RootIsolateToken;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/route_focus.dart';
import 'package:money_app/app/routes.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/perf/perf_log.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/ai_jobs.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/off_ui.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';

import 'formats_test.dart' show JobApi;

MoneySnapshot _snap(int spent) => MoneySnapshot(
  month: DateTime(2026, 12),
  spentMinor: spent,
  spentLastMonthMinor: null,
  incomeMinor: 0,
  dailySpendMinor: const [],
  upcoming: const [],
  coverage: null,
  people: const [],
  txns: const [],
  review: const [],
);

class _TxnSource extends ChangeNotifier implements MoneySource {
  final txns = <Txn>[];
  void add(String title) {
    txns.insert(
      0,
      Txn(
        id: title,
        at: DateTime(2026, 12, 7, 10 + txns.length),
        title: title,
        amountMinor: 100,
        category: Category.shopping,
      ),
    );
    notifyListeners();
  }

  @override
  Future<MoneySnapshot> load() async => MoneySnapshot(
    month: DateTime(2026, 12),
    spentMinor: 0,
    spentLastMonthMinor: null,
    incomeMinor: 0,
    dailySpendMinor: const [],
    upcoming: const [],
    coverage: null,
    people: const [],
    txns: [...txns],
    review: const [],
  );
}

/// The native job lanes: starts refused by the platform ([failStarts]) or
/// by a busy lane ([accept] false).
class _JobsApi extends JobApi {
  _JobsApi() : super(const []);
  final starts = <String>[];
  var failStarts = 0;
  var accept = true;

  @override
  Future<AiJobStatus> aiJobStatus() async => AiJobStatus.fromList(const []);

  @override
  Future<bool> aiJobStart(String kind, {bool now = false}) async {
    starts.add(kind);
    if (failStarts > 0) {
      failStarts--;
      throw PlatformException(code: 'FAILED');
    }
    return accept;
  }
}

class _Source extends ChangeNotifier implements MoneySource {
  var spent = 0;
  void bump() {
    spent++;
    notifyListeners();
  }

  @override
  Future<MoneySnapshot> load() async => _snap(spent);
}

/// The isolate [runOffUi] ran its body on. Top-level, so the body carries
/// nothing.
Future<String?> _whereRun({bool? enabled}) => runOffUi(() => Isolate.current.debugName, enabled: enabled);

/// The worker returns something not sendable (a port): the worker fails,
/// not the work. Top-level, so the worker gets nothing else.
Future<Object> _unsendable(bool inWorker) async => inWorker ? ReceivePort() : 'here';

Future<Object> _runUnsendable() => runOffUiOrHere(_unsendable, enabled: true, debugName: 'money-test');

/// The work's own platform error, on the worker.
Future<Object> _platformFails(bool inWorker) async => throw PlatformException(code: 'FAILED');

Future<Object> _runPlatformFails() => runOffUiOrHere(_platformFails, enabled: true, debugName: 'money-test');

/// The work's own error of any kind (a bad stored reading), on the worker.
Future<Object> _badJson(bool inWorker) async => jsonDecode('{"amount":') as Object;

Future<Object> _runBadJson() => runOffUiOrHere(_badJson, enabled: true, debugName: 'money-test');

/// [days] days of [perDay] synthetic payments each, newest first.
List<Txn> _history(int days, int perDay) => [
  for (var d = 0; d < days; d++)
    for (var i = 0; i < perDay; i++)
      Txn(
        id: 't$d-$i',
        at: DateTime(2026, 12, 7, 20 - i).subtract(Duration(days: d)),
        title: 'Shop $d-$i',
        amountMinor: 100 * (i + 1),
        category: Category.shopping,
      ),
];

void main() {
  group('runOffUi', () {
    test('runs here when not enabled (tests, the preview)', () async {
      expect(await _whereRun(), Isolate.current.debugName);
      expect(offUiAvailable, isFalse, reason: 'tests are not the phone');
    });

    test('runs on a worker isolate when enabled', () async {
      if (RootIsolateToken.instance == null) {
        markTestSkipped('no root isolate token in this test runner');
        return;
      }
      expect(await _whereRun(enabled: true), 'money-worker');
    });
  });

  group('runOffUiOrHere', () {
    tearDown(() => offUiFailed = false);

    test('a worker that fails runs the work here, and workers stay off', () async {
      if (RootIsolateToken.instance == null) {
        markTestSkipped('no root isolate token in this test runner');
        return;
      }
      expect(await _runUnsendable(), 'here');
      expect(offUiFailed, isTrue);
      expect(offUiAvailable, isFalse);
    });

    test("the work's own error (a bad stored reading) comes back as it is, workers stay on", () async {
      if (RootIsolateToken.instance == null) {
        markTestSkipped('no root isolate token in this test runner');
        return;
      }
      await expectLater(_runBadJson(), throwsA(isA<FormatException>()));
      expect(offUiFailed, isFalse);
    });

    test("the work's own platform error comes back as it is", () async {
      if (RootIsolateToken.instance == null) {
        markTestSkipped('no root isolate token in this test runner');
        return;
      }
      await expectLater(_runPlatformFails(), throwsA(isA<PlatformException>()));
      expect(offUiFailed, isFalse);
    });
  });

  group('apply at app start (PERF-1 M5)', () {
    test('a start the platform refused is tried once more, promptly', () async {
      final api = _JobsApi()..failStarts = 1;
      final jobs = AiJobs(api);
      addTearDown(jobs.dispose);
      await jobs.requestApply(retryAfter: const Duration(milliseconds: 10));
      expect(api.starts, ['apply']);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(api.starts, ['apply', 'apply']);
    });

    test('a busy lane still queues it after the running job (no retry timer)', () async {
      final api = _JobsApi()..accept = false;
      final jobs = AiJobs(api);
      addTearDown(jobs.dispose);
      await jobs.requestApply(retryAfter: const Duration(milliseconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(api.starts, ['apply']);
    });
  });

  group('tabs out of sight', () {
    Future<(MoneyModel, _Source, List<int>, void Function(int))> shell(WidgetTester t) async {
      final source = _Source();
      final model = MoneyModel(source);
      addTearDown(model.dispose);
      final builds = [0, 0];
      late void Function(int) go;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppShell(
            pages: (g) {
              go = g;
              return [
                for (final i in [0, 1])
                  MoneyView(
                    model: model,
                    title: 'Tab $i',
                    builder: (_, data) {
                      builds[i]++;
                      return ListView(children: [Text('tab $i spent ${data.spentMinor}')]);
                    },
                  ),
              ];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      return (model, source, builds, go);
    }

    testWidgets('a snapshot change rebuilds the tab on screen only', (t) async {
      final (_, source, builds, _) = await shell(t);
      expect(find.text('tab 0 spent 0'), findsOneWidget);
      final before = [...builds];
      source.bump();
      await t.pumpAndSettle();
      expect(find.text('tab 0 spent 1'), findsOneWidget);
      expect(builds[0], before[0] + 1);
      expect(builds[1], before[1], reason: 'the hidden tab waits until it shows');
    });

    testWidgets('a hidden tab shows the latest snapshot when it comes back', (t) async {
      final (_, source, builds, go) = await shell(t);
      source.bump();
      await t.pumpAndSettle();
      source.bump();
      await t.pumpAndSettle();
      final hidden = builds[1];
      go(1);
      await t.pumpAndSettle();
      expect(find.text('tab 1 spent 2'), findsOneWidget);
      expect(builds[1], hidden + 1, reason: 'once, with the latest');
      // The tab left is not rebuilt either.
      final left = builds[0];
      source.bump();
      await t.pumpAndSettle();
      expect(builds[0], left);
      expect(find.text('tab 1 spent 3'), findsOneWidget);
    });

    testWidgets('payments that came while Activity was hidden show without fading', (t) async {
      final source = _TxnSource();
      final model = MoneyModel(source);
      addTearDown(model.dispose);
      late void Function(int) go;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: AppShell(
            pages: (g) {
              go = g;
              return [
                MoneyView(model: model, title: 'Overview', builder: (_, _) => const SizedBox()),
                MoneyView(
                  model: model,
                  title: 'Activity',
                  builder: (_, data) => TransactionsPage(txns: data.txns, now: DateTime(2026, 12, 7, 21)),
                ),
              ];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      go(1);
      await t.pumpAndSettle();
      go(0);
      await t.pumpAndSettle();
      source.add('While Away');
      await t.pumpAndSettle();
      go(1);
      await t.pump();
      expect(
        t.widget<Opacity>(find.ancestor(of: find.text('While Away'), matching: find.byType(Opacity)).first).opacity,
        1,
      );
      // Showing, a new one fades in.
      await t.pumpAndSettle();
      source.add('While Here');
      await t.pump();
      await t.pump();
      expect(
        t.widget<Opacity>(find.ancestor(of: find.text('While Here'), matching: find.byType(Opacity)).first).opacity,
        lessThan(1),
      );
      await t.pumpAndSettle();
    });

    testWidgets("a hidden tab's animations stop", (t) async {
      final ticking = <int, bool>{};
      await t.pumpWidget(
        MaterialApp(
          home: AppShell(
            pages: (_) => [
              for (final i in [0, 1])
                Builder(
                  builder: (context) {
                    ticking[i] = TickerMode.valuesOf(context).enabled;
                    return const SizedBox();
                  },
                ),
            ],
          ),
        ),
      );
      expect(ticking, {0: true, 1: false});
    });
  });

  group('Activity', () {
    Future<void> show(WidgetTester t, List<Txn> txns) async {
      t.view.physicalSize = const Size(412 * 2, 915 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: TransactionsPage(txns: txns, now: DateTime(2026, 12, 7, 21))),
        ),
      );
      await t.pumpAndSettle();
    }

    testWidgets('builds only the days on screen, not the whole history', (t) async {
      await show(t, _history(365, 3));
      final built = find.byType(TxnRow, skipOffstage: false).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThan(60), reason: '1 095 payments, a screenful built');
      // A day far down is still there when scrolled to.
      await t.scrollUntilVisible(find.text('Shop 40-0'), 600, scrollable: find.byType(Scrollable).first);
      expect(find.text('Shop 40-0'), findsOneWidget);
    });

    double opacityOf(WidgetTester t, String title) =>
        t.widget<Opacity>(find.ancestor(of: find.text(title), matching: find.byType(Opacity)).first).opacity;

    testWidgets('a payment that arrives fades in once, not again when scrolled back to', (t) async {
      final before = _history(60, 3);
      await show(t, before);
      final fresh = Txn(
        id: 'new',
        at: DateTime(2026, 12, 7, 20, 30),
        title: 'New Shop',
        amountMinor: 900,
        category: Category.shopping,
      );
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: TransactionsPage(txns: [fresh, ...before], now: DateTime(2026, 12, 7, 21))),
        ),
      );
      expect(opacityOf(t, 'New Shop'), lessThan(1), reason: 'it fades in');
      await t.pumpAndSettle();
      expect(opacityOf(t, 'New Shop'), 1);
      // Far enough that today's group is dropped, then back.
      await t.scrollUntilVisible(find.text('Shop 40-0'), 600, scrollable: find.byType(Scrollable).first);
      expect(find.text('New Shop', skipOffstage: false), findsNothing);
      t.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
      await t.pump();
      expect(opacityOf(t, 'New Shop'), 1, reason: 'no second fade');
    });

    testWidgets('a split link checks the payments as they are when the list builds', (t) async {
      final focus = RouteFocus<ActivityRoute>();
      addTearDown(focus.dispose);
      Widget page(List<Txn> txns) => MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: TransactionsPage(txns: txns, now: DateTime(2026, 12, 7, 21), focus: focus)),
      );
      final plain = _history(3, 2);
      await t.pumpWidget(page(plain));
      await t.pumpAndSettle();
      // The first split is made elsewhere; the link comes before Activity
      // has rebuilt with it (a hidden tab).
      final split = Txn(
        id: 'split',
        at: DateTime(2026, 12, 7, 12),
        title: 'Dinner',
        amountMinor: 3000,
        category: Category.food,
        split: const TxnSplit(
          totalMinor: 3000,
          method: SplitMethod.equal,
          yourMinor: 1500,
          shares: [SplitShare('Asha', 1500)],
        ),
      );
      focus.open(ActivityRoute(filter: ActivityFilter.split.name));
      await t.pumpWidget(page([split, ...plain]));
      await t.pumpAndSettle();
      expect(find.text('Dinner'), findsOneWidget);
      expect(find.text('Shop 0-0'), findsNothing, reason: 'Split is on');
      expect(find.widgetWithText(ActiveFilterChip, 'Split'), findsOneWidget, reason: 'Split is on');
    });

    testWidgets('search still finds a payment from any day', (t) async {
      await show(t, _history(365, 3));
      await t.enterText(find.byType(TextField), 'shop 300-2');
      await t.pumpAndSettle();
      expect(find.text('Shop 300-2'), findsOneWidget);
      expect(find.byType(TxnRow), findsOneWidget);
      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      expect(find.text('Shop 0-0'), findsOneWidget);
    });
  });

  group('MoneyPerf lines', () {
    // The exact formats Kotlin logs (PerfLog.kt): anything else is dropped
    // there too.
    const name = '(?:start|overview|activity|spaces|review|sheet|dialog|page|other)';
    const ms = r'\d{1,6}\.\d';
    const n = r'\d{1,9}';
    final formats = [
      RegExp(
        '^screen=$name(?:/$name){0,6} frames=$n build_p50=$ms build_p90=$ms build_max=$ms '
        'raster_p50=$ms raster_p90=$ms raster_max=$ms total_p90=$ms jank8=$n jank16=$n jank33=$n\$',
      ),
      RegExp('^startup mark=(?:first_frame|snapshot|other) main_ms=$n process_ms=(?:$n|na)\$'),
      RegExp('^snapshot load_ms=$n txns=$n worker=[01]\$'),
      RegExp(r'^snapshot worker=0 fallback=1$'),
    ];
    final timing = predicate<String>((l) => l.length <= 300 && formats.any((f) => f.hasMatch(l)), 'a MoneyPerf line');

    test('a frame summary carries timings, counts and a screen name only', () {
      final w = FrameWindow();
      for (final (b, r, total) in [(2100, 3000, 6000), (4000, 5200, 10000), (18000, 9000, 30000), (1000, 40000, 45000)]) {
        w.add(b, r, total);
      }
      final line = frameLine('activity/sheet', w);
      expect(
        line,
        'screen=activity/sheet frames=4 build_p50=4.0 build_p90=18.0 build_max=18.0 '
        'raster_p50=9.0 raster_p90=40.0 raster_max=40.0 total_p90=45.0 jank8=3 jank16=2 jank33=1',
      );
      expect(line, timing);
      final keys = [for (final kv in line.split(' ')) kv.split('=').first];
      expect(keys, [
        'screen',
        'frames',
        'build_p50',
        'build_p90',
        'build_max',
        'raster_p50',
        'raster_p90',
        'raster_max',
        'total_p90',
        'jank8',
        'jank16',
        'jank33',
      ]);
    });

    test('a screen name outside the fixed set never reaches a line', () {
      final w = FrameWindow()..add(1000, 1000, 2000);
      // A payee's name, an amount, a message's words: "other".
      expect(frameLine('Acme Stores/₹460', w), startsWith('screen=other/other '));
      expect(perfScreenName('Overview'), 'overview');
      expect(perfScreenName('ramesh@upi'), 'other');
      expect(startupLine('Sent Rs 460 to Acme', sinceMainMs: 1), 'startup mark=other main_ms=1 process_ms=na');
      expect(frameLine('Acme Stores/₹460', w), timing);
      // Lower-case words and numbers are not a line.
      expect('screen=acme stores 460', isNot(timing));
    });

    test('startup and snapshot lines', () {
      expect(startupLine('first_frame', sinceMainMs: 420, sinceProcessMs: 910), timing);
      expect(
        startupLine('first_frame', sinceMainMs: 420, sinceProcessMs: 910),
        'startup mark=first_frame main_ms=420 process_ms=910',
      );
      expect(snapshotLine(230, txns: 2000, worker: true), 'snapshot load_ms=230 txns=2000 worker=1');
      expect(snapshotLine(230, txns: 2000, worker: true), timing);
    });

    test('off (release, debug, tests): nothing is logged', () {
      final lines = <String>[];
      final log = PerfLog(enabled: false, sink: lines.add)
        ..start()
        ..tab = 'activity'
        ..snapshot(12, txns: 3, worker: true)
        ..mark('first_frame');
      log.dispose();
      expect(lines, isEmpty);
      expect(PerfLog.instance.enabled, isFalse, reason: 'tests are not a profile build');
    });

    test('on: a snapshot load is one line, and the first one marks startup', () async {
      final lines = <String>[];
      final log = PerfLog(enabled: true, sink: lines.add)..snapshot(12, txns: 3, worker: true);
      log
        ..snapshot(9, txns: 3, worker: true)
        ..fallback();
      await pumpEventQueue();
      expect(lines.where((l) => l.startsWith('snapshot load_ms=')), hasLength(2));
      expect(lines, contains('snapshot worker=0 fallback=1'));
      expect(lines.where((l) => l.startsWith('startup mark=snapshot ')), hasLength(1));
      for (final l in lines) {
        expect(l, timing);
      }
    });
  });
}
