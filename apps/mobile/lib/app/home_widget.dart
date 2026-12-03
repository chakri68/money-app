import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:money_domain/money_domain.dart' show formatInr;

import 'jobs/job_plan.dart' show dayKey;
import 'jobs/job_runner.dart';
import 'jobs/saved_insights.dart';
import 'kv.dart';
import 'prefs.dart';

/// The home-screen widget (T5, capture build). What it shows is one small
/// saved figure, [HomeWidgetFigure.key], derived from saved state only: the
/// insights job's today's spend ([SavedInsights.todaySpentMinor]) and the
/// settings that hide it. [HomeWidget.publish] writes it after each insights
/// run and when those settings change; Kotlin's `MoneyWidget` only reads it,
/// and shows "—" when its day is not today (stale-safe after midnight).
/// Nothing here computes a figure: insights did (ADR-005).
@immutable
class HomeWidgetFigure {
  const HomeWidgetFigure({required this.day, this.text});

  /// The encrypted store's key (plain text, no values in it).
  static const key = 'widget:today';

  /// The local day the figure is for (`2026-12-03`).
  final String day;

  /// Today's spend as shown ("₹1,250"); null when hidden (the setting or
  /// privacy mode): the amount is then not saved at all.
  final String? text;

  /// Read by Kotlin `TodayFigure.parse`: keep the two in step.
  Map<String, Object?> toJson() => {'v': 1, 'day': day, 'text': ?text};

  /// What the widget shows for [insights] under [prefs]; null before the
  /// first insights run (the widget shows "—").
  static HomeWidgetFigure? of(SavedInsights? insights, PrefValues prefs) {
    if (insights == null) return null;
    final shows = prefs.get(Prefs.widgetShowsAmount) && !prefs.get(Prefs.privacyMode);
    return HomeWidgetFigure(
      day: dayKey(insights.computedAt),
      // Whole rupees, as Activity's day totals.
      text: shows ? formatInr(insights.todaySpentMinor).replaceFirst(RegExp(r'\.\d\d$'), '') : null,
    );
  }
}

/// Keeps [HomeWidgetFigure.key] in step with saved state and asks the
/// widget to redraw ([refresh]: Kotlin `MoneyWidget.refresh` on the phone).
class HomeWidget {
  const HomeWidget({required this.store, required this.prefs, required this.refresh});
  final KeyValueStore store;
  final Prefs prefs;
  final Future<void> Function() refresh;

  /// Writes the figure from the saved insights and settings, and redraws
  /// the widget when it changed. Never throws (no widget in tests or the
  /// core build).
  Future<void> publish() async {
    try {
      final figure = HomeWidgetFigure.of(await JobLog(store).insights(), await prefs.readAll());
      const key = HomeWidgetFigure.key;
      final before = (await store.read(key))[key];
      final now = figure == null ? null : jsonEncode(figure.toJson());
      if (before == now) return;
      if (now == null) {
        await store.delete(key);
      } else {
        await store.write(key, now);
      }
      await refresh();
    } on Object catch (e) {
      debugPrint('Home widget not updated: ${e.runtimeType}');
    }
  }
}
