// PERF-1: the work moved off the UI isolate or done less often, and the
// frame telemetry's privacy. All data here is synthetic.
import 'dart:isolate';

import 'package:flutter/services.dart' show RootIsolateToken;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/money_source.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/perf/perf_log.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/capture/off_ui.dart';
import 'package:money_app/features/activity/transactions_page.dart';
import 'package:money_app/features/activity/txn_row.dart';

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
    // What Kotlin logs (PerfLog.kt): anything else is dropped there too.
    final timing = RegExp(r'^[a-z0-9_=. /]{1,300}$');

    test('a frame summary carries timings, counts and a screen name only', () {
      final w = FrameWindow();
      for (final (b, r) in [(2100, 3000), (4000, 5200), (18000, 9000), (1000, 40000)]) {
        w.add(b, r);
      }
      final line = frameLine('activity/sheet', w);
      expect(
        line,
        'screen=activity/sheet frames=4 build_p50=4.0 build_p90=18.0 build_max=18.0 '
        'raster_p50=9.0 raster_p90=40.0 raster_max=40.0 jank8=2 jank16=2 jank33=1',
      );
      expect(line, matches(timing));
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
        'jank8',
        'jank16',
        'jank33',
      ]);
    });

    test('a screen name outside the fixed set never reaches a line', () {
      final w = FrameWindow()..add(1000, 1000);
      // A payee's name, an amount, a message's words: "other".
      expect(frameLine('Acme Stores/₹460', w), startsWith('screen=other/other '));
      expect(perfScreenName('Overview'), 'overview');
      expect(perfScreenName('ramesh@upi'), 'other');
      expect(startupLine('Sent Rs 460 to Acme', sinceMainMs: 1), 'startup mark=other main_ms=1 process_ms=na');
    });

    test('startup and snapshot lines', () {
      expect(startupLine('first_frame', sinceMainMs: 420, sinceProcessMs: 910), matches(timing));
      expect(
        startupLine('first_frame', sinceMainMs: 420, sinceProcessMs: 910),
        'startup mark=first_frame main_ms=420 process_ms=910',
      );
      expect(snapshotLine(230, txns: 2000, worker: true), 'snapshot load_ms=230 txns=2000 worker=1');
      expect(snapshotLine(230, txns: 2000, worker: true), matches(timing));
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
      log.snapshot(9, txns: 3, worker: true);
      await pumpEventQueue();
      expect(lines.where((l) => l.startsWith('snapshot ')), hasLength(2));
      expect(lines.where((l) => l.startsWith('startup mark=snapshot ')), hasLength(1));
      for (final l in lines) {
        expect(l, matches(timing));
      }
    });
  });
}
