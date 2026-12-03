// All amounts here are synthetic test data.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/home_widget.dart';
import 'package:money_app/app/insights.dart';
import 'package:money_app/app/jobs/entries.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';

Payment pay(String id, DateTime at, int minor, {MoneyFlow flow = MoneyFlow.spend}) =>
    Payment(id: id, at: at, amountMinor: minor, flow: flow, category: 'food', payeeKey: 'p', payee: 'p');

void main() {
  final noon = DateTime(2026, 12, 3, 12);

  test("the insights job saves today's spend as Activity's day total", () {
    final payments = [
      pay('a', DateTime(2026, 12, 3, 8), 12000),
      pay('b', DateTime(2026, 12, 3, 9, 30), 5050),
      pay('c', DateTime(2026, 12, 2, 23, 59), 99900), // yesterday
      pay('d', DateTime(2026, 12, 3, 10), 500000, flow: MoneyFlow.income),
    ];
    final c = JobContext(now: noon, prefs: const PrefValues({}), payments: payments);
    final saved = const InsightsEntry().run(c, null).state;
    expect(saved.todaySpentMinor, 17050);
    expect(saved.todaySpentMinor, evaluate(SpendQuery(period: Period.day(noon)), payments).all.totalMinor);
    // And it survives the store.
    expect(SavedInsights.fromJson(jsonDecode(jsonEncode(saved.toJson())))!.todaySpentMinor, 17050);
  });

  group('figure', () {
    final insights = SavedInsights(computedAt: noon, todaySpentMinor: 125050);

    PrefValues prefs([Map<String, String> m = const {}]) => PrefValues(m);

    test('whole rupees for its day; the JSON Kotlin reads (TodayFigureTest uses the same text)', () {
      final f = HomeWidgetFigure.of(insights, prefs())!;
      expect(f.day, '2026-12-03');
      expect(f.text, '₹1,250');
      expect(jsonEncode(f.toJson()), '{"v":1,"day":"2026-12-03","text":"₹1,250"}');
    });

    test('hidden (no amount saved) when the setting is off or privacy mode is on', () {
      final off = prefs({Prefs.widgetShowsAmount.key: Prefs.widgetShowsAmount.encode(false)!});
      final private = prefs({Prefs.privacyMode.key: Prefs.privacyMode.encode(true)!});
      for (final p in [off, private]) {
        final f = HomeWidgetFigure.of(insights, p)!;
        expect(f.text, isNull);
        expect(jsonEncode(f.toJson()), '{"v":1,"day":"2026-12-03"}');
      }
    });

    test('none before the first insights run', () {
      expect(HomeWidgetFigure.of(null, prefs()), isNull);
    });
  });

  test('publish writes the figure from saved state and redraws only when it changed', () async {
    final store = MemoryKeyValueStore();
    final settings = Prefs(store);
    var redraws = 0;
    final widget = HomeWidget(store: store, prefs: settings, refresh: () async => redraws++);

    await widget.publish();
    expect(store.entries.containsKey(HomeWidgetFigure.key), isFalse);
    expect(redraws, 0);

    await JobLog(store).save(
      JobRun(
        kind: JobKind.insights,
        period: 'p',
        startedAt: noon,
        finishedAt: noon,
        state: SavedInsights(computedAt: noon, todaySpentMinor: 4000).toJson(),
      ),
    );
    await widget.publish();
    expect(jsonDecode(store.entries[HomeWidgetFigure.key]!), {'v': 1, 'day': '2026-12-03', 'text': '₹40'});
    expect(redraws, 1);

    await widget.publish();
    expect(redraws, 1, reason: 'unchanged');

    await settings.write(Prefs.widgetShowsAmount, false);
    await widget.publish();
    expect(jsonDecode(store.entries[HomeWidgetFigure.key]!), {'v': 1, 'day': '2026-12-03'});
    expect(redraws, 2);
  });

  test('publish never throws', () async {
    final store = MemoryKeyValueStore();
    final widget = HomeWidget(store: store, prefs: Prefs(store), refresh: () async => throw StateError('no widget'));
    await JobLog(store).save(
      JobRun(
        kind: JobKind.insights,
        period: 'p',
        startedAt: noon,
        state: SavedInsights(computedAt: noon).toJson(),
      ),
    );
    await widget.publish();
  });
}
