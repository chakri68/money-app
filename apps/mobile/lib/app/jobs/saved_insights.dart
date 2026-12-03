import 'package:flutter/foundation.dart';

import '../insights.dart';

/// What the insights job saved (F6): today's spend (the home-screen widget,
/// T5) and recurrences now, budget state (T8) and
/// anomalies (T17) as their tasks add them, with when it was computed. The
/// screens and the other jobs read this; nothing recomputes it on screen.
/// Kept in the job's run (`job:insights`, encrypted), so it stays under the
/// store's 20 000 characters: at most [maxRecurrences]: live subscriptions,
/// other live series, lapsed subscriptions, other lapsed series (each soonest
/// first), so the cap never drops a subscription for a weekly habit.
@immutable
class SavedInsights {
  const SavedInsights({required this.computedAt, this.todaySpentMinor = 0, this.recurrences = const []});

  /// Bump when the saved shape changes: an older one reads as none, and the
  /// next insights run saves the new shape (3: subscriptions, T10; 4: price
  /// steps within a band and the mandate hint read from messages, so a
  /// subscription a small rise dropped comes back at once).
  static const version = 4;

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

/// How long after a price went up the Subscriptions screen still says so.
const priceRiseShownDays = 35;

/// A recurrence as saved: insights' [Recurrence] facts without its payment
/// ids (only how many and the newest), so many fit, and whether insights
/// calls it a subscription ([isSubscription], T10).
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
    this.lastId,
    required this.nextAt,
    required this.priceChanged,
    this.priceChangedAt,
    required this.spreadPercent,
    required this.mandate,
    required this.lapsed,
    required this.confidence,
    required this.count,
    this.subscription = false,
  });

  /// [r] as saved; [subscription]: insights' [isSubscription] of it.
  factory SavedRecurrence.of(Recurrence r, {bool subscription = false}) => SavedRecurrence(
    payeeKey: r.payeeKey,
    payee: r.payee,
    category: r.category,
    flow: r.flow,
    cadence: r.cadence,
    currentMinor: r.currentMinor,
    previousMinor: r.previousMinor,
    lastMinor: r.lastMinor,
    lastAt: r.lastAt,
    lastId: r.paymentIds.last,
    nextAt: r.nextAt,
    priceChanged: r.priceChanged,
    priceChangedAt: r.priceChangedAt,
    spreadPercent: r.spreadPercent,
    mandate: r.mandate,
    lapsed: r.lapsed,
    confidence: r.confidence,
    count: r.paymentIds.length,
    subscription: subscription,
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

  /// The newest payment's id (its sheet opens from the subscription).
  final String? lastId;
  final DateTime nextAt;

  /// The newest payment shows a new price: the first at it (or the second,
  /// for a step beyond half to twice: insights' `Recurrence.priceChanged`).
  final bool priceChanged;

  /// When the current price started, if it changed.
  final DateTime? priceChangedAt;
  final int spreadPercent;
  final bool mandate;
  final bool lapsed;
  final int confidence;
  final int count;

  /// A plan that renews (insights' [isSubscription]); lapsed ones too.
  final bool subscription;

  /// The price went up with the newest payment: [previousMinor] → [currentMinor].
  bool get priceWentUp => priceChanged && _rose;

  /// The price went up ([previousMinor] → [currentMinor]) recently as of
  /// [now]: with the newest payment, or at most [priceRiseShownDays] days
  /// ago ([priceChangedAt]). The Subscriptions screen's "went up" pill.
  bool priceRoseAsOf(DateTime now) =>
      _rose && (priceChanged || (priceChangedAt != null && daysBetween(priceChangedAt!, now) <= priceRiseShownDays));

  bool get _rose => previousMinor != null && currentMinor > previousMinor!;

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
    'lastId': ?lastId,
    'next': nextAt.millisecondsSinceEpoch,
    'changed': priceChanged,
    'changedAt': ?priceChangedAt?.millisecondsSinceEpoch,
    'spread': spreadPercent,
    'mandate': mandate,
    'lapsed': lapsed,
    'conf': confidence,
    'n': count,
    if (subscription) 'sub': true,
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
    final (lastId, changedAt) = (j['lastId'], j['changedAt']);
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
      lastId: lastId is String ? lastId : null,
      nextAt: DateTime.fromMillisecondsSinceEpoch(next),
      priceChanged: j['changed'] == true,
      priceChangedAt: changedAt is int ? DateTime.fromMillisecondsSinceEpoch(changedAt) : null,
      spreadPercent: j['spread'] is int ? j['spread'] as int : 0,
      mandate: j['mandate'] == true,
      lapsed: j['lapsed'] == true,
      confidence: j['conf'] is int ? j['conf'] as int : 0,
      count: j['n'] is int ? j['n'] as int : 0,
      subscription: j['sub'] == true,
    );
  }
}
