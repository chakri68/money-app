import 'package:flutter/foundation.dart';

import '../insights.dart';

/// What the insights job saved (F6): today's spend (the home-screen widget,
/// T5) and recurrences now, budget state (T8) and
/// anomalies (T17) as their tasks add them, with when it was computed. The
/// screens and the other jobs read this; nothing recomputes it on screen.
/// Kept in the job's run (`job:insights`, encrypted), so it stays under the
/// store's 20 000 characters: at most [maxRecurrences], soonest first.
@immutable
class SavedInsights {
  const SavedInsights({required this.computedAt, this.todaySpentMinor = 0, this.recurrences = const []});

  /// Bump when the saved shape changes: an older one reads as none, and the
  /// next insights run saves the new shape.
  static const version = 2;

  static const maxRecurrences = 40;

  final DateTime computedAt;

  /// Spent on [computedAt]'s local day, in paise: insights' day total, as
  /// Activity shows it for that day. Only for that day: after midnight it is
  /// yesterday's, so a reader checks the day first.
  final int todaySpentMinor;
  final List<SavedRecurrence> recurrences;

  Map<String, Object?> toJson() => {
    'v': version,
    'at': computedAt.millisecondsSinceEpoch,
    'today': todaySpentMinor,
    'recurrences': [for (final r in recurrences.take(maxRecurrences)) r.toJson()],
  };

  static SavedInsights? fromJson(Object? j) => switch (j) {
    {'v': version, 'at': final int at, 'today': final int today, 'recurrences': final List rs} => SavedInsights(
      computedAt: DateTime.fromMillisecondsSinceEpoch(at),
      todaySpentMinor: today,
      recurrences: [for (final r in rs) ?SavedRecurrence.fromJson(r)],
    ),
    _ => null,
  };
}

/// A recurrence as saved: insights' [Recurrence] facts without its payment
/// ids (only how many), so many fit.
@immutable
class SavedRecurrence {
  const SavedRecurrence({
    required this.payeeKey,
    this.payee,
    required this.category,
    required this.flow,
    required this.cadence,
    required this.currentMinor,
    this.previousMinor,
    required this.lastMinor,
    required this.lastAt,
    required this.nextAt,
    required this.priceChanged,
    required this.spreadPercent,
    required this.mandate,
    required this.lapsed,
    required this.confidence,
    required this.count,
  });

  factory SavedRecurrence.of(Recurrence r) => SavedRecurrence(
    payeeKey: r.payeeKey,
    payee: r.payee,
    category: r.category,
    flow: r.flow,
    cadence: r.cadence,
    currentMinor: r.currentMinor,
    previousMinor: r.previousMinor,
    lastMinor: r.lastMinor,
    lastAt: r.lastAt,
    nextAt: r.nextAt,
    priceChanged: r.priceChanged,
    spreadPercent: r.spreadPercent,
    mandate: r.mandate,
    lapsed: r.lapsed,
    confidence: r.confidence,
    count: r.paymentIds.length,
  );

  final String payeeKey;
  final String? payee;
  final String category;
  final MoneyFlow flow;
  final Cadence cadence;
  final int currentMinor;
  final int? previousMinor;
  final int lastMinor;
  final DateTime lastAt;
  final DateTime nextAt;
  final bool priceChanged;
  final int spreadPercent;
  final bool mandate;
  final bool lapsed;
  final int confidence;
  final int count;

  Map<String, Object?> toJson() => {
    'key': payeeKey,
    'payee': ?payee,
    'cat': category,
    'flow': flow.name,
    'cadence': cadence.name,
    'cur': currentMinor,
    'prev': ?previousMinor,
    'last': lastMinor,
    'lastAt': lastAt.millisecondsSinceEpoch,
    'next': nextAt.millisecondsSinceEpoch,
    'changed': priceChanged,
    'spread': spreadPercent,
    'mandate': mandate,
    'lapsed': lapsed,
    'conf': confidence,
    'n': count,
  };

  static SavedRecurrence? fromJson(Object? j) {
    if (j is! Map) return null;
    final flow = MoneyFlow.values.asNameMap()[j['flow']];
    final cadence = Cadence.values.asNameMap()[j['cadence']];
    final (key, cat, cur, last, lastAt, next) = (j['key'], j['cat'], j['cur'], j['last'], j['lastAt'], j['next']);
    if (flow == null ||
        cadence == null ||
        key is! String ||
        cat is! String ||
        cur is! int ||
        last is! int ||
        lastAt is! int ||
        next is! int) {
      return null;
    }
    final payee = j['payee'];
    final prev = j['prev'];
    return SavedRecurrence(
      payeeKey: key,
      payee: payee is String ? payee : null,
      category: cat,
      flow: flow,
      cadence: cadence,
      currentMinor: cur,
      previousMinor: prev is int ? prev : null,
      lastMinor: last,
      lastAt: DateTime.fromMillisecondsSinceEpoch(lastAt),
      nextAt: DateTime.fromMillisecondsSinceEpoch(next),
      priceChanged: j['changed'] == true,
      spreadPercent: j['spread'] is int ? j['spread'] as int : 0,
      mandate: j['mandate'] == true,
      lapsed: j['lapsed'] == true,
      confidence: j['conf'] is int ? j['conf'] as int : 0,
      count: j['n'] is int ? j['n'] as int : 0,
    );
  }
}
