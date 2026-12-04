/// Why a payment may be unusual (T17): reasons with their evidence, never a
/// decision. Whether to tell the user is the caller's call.
library;

import 'payment.dart';
import 'stats.dart';

/// A reason a payment is unusual. Never rename a value: the name is stored
/// (payee memory's "this is fine" flags, the app's alert records).
enum AnomalyReason {
  /// No earlier payment to this payee (and the caller knows no profile of
  /// them), at or above [UnusualRules.newPayeeMinMinor].
  newPayee,

  /// At least [UnusualRules.multiple] times this payee's usual (the median
  /// of their earlier payments) and at least [UnusualRules.aboveByMinor]
  /// over it, with [UnusualRules.minHistory] earlier payments.
  farAboveUsual,

  /// Between [UnusualRules.oddFromMinute] and [UnusualRules.oddToMinute]
  /// local time, at or above [UnusualRules.oddHourMinMinor], to a payee not
  /// usually paid then (only when [Payment.timeKnown]).
  oddHour,

  /// The same payee and amount (at least [UnusualRules.duplicateMinMinor])
  /// as an earlier payment within [UnusualRules.duplicateWindow], both with
  /// a real time of day, and no refund of that amount from them between.
  duplicate,

  /// A subscription's renewal at a higher price than before (reported
  /// instead of [farAboveUsual]).
  priceChange;

  /// Strongest first: the order a payment's reasons are listed in, and
  /// [UnusualCharge.strongest] is the first.
  static const byStrength = [newPayee, farAboveUsual, priceChange, duplicate, oddHour];

  /// Reasons whose "this is fine" covers an amount (only a larger one is
  /// unusual again): a double charge of ₹299 accepted never hides one of
  /// ₹25,000.
  bool get coversAmount => this == farAboveUsual || this == priceChange || this == duplicate;
}

/// The thresholds (the app's settings, with these defaults).
final class UnusualRules {
  const UnusualRules({
    this.newPayeeMinMinor = 200000,
    this.multiple = 3,
    this.aboveByMinor = 100000,
    this.minHistory = 3,
    this.oddHour = true,
    this.oddFromMinute = 30,
    this.oddToMinute = 5 * 60,
    this.oddHourMinMinor = 50000,
    this.nightRegularCount = 2,
    this.duplicateWindow = const Duration(minutes: 10),
    this.duplicateMinMinor = 50000,
  }) : assert(multiple >= 1),
       assert(oddFromMinute < oddToMinute);

  /// A new payee is unusual from this amount (₹2,000).
  final int newPayeeMinMinor;

  /// "Far above usual" is at least this many times the usual ...
  final int multiple;

  /// ... and at least this much over it (₹1,000), so a ₹40 coffee at ₹150
  /// is not far above.
  final int aboveByMinor;

  /// Earlier payments a payee needs before "far above usual" is judged.
  final int minHistory;

  /// Whether [AnomalyReason.oddHour] is judged at all.
  final bool oddHour;

  /// The odd hours, `[from, to)` in minutes after local midnight
  /// (00:30–05:00).
  final int oddFromMinute;
  final int oddToMinute;

  /// An odd-hour payment is unusual from this amount (₹500).
  final int oddHourMinMinor;

  /// A payee with this many earlier payments in the odd hours is usually
  /// paid at night: not unusual then.
  final int nightRegularCount;

  /// Two payments to one payee of one amount this close are a duplicate ...
  final Duration duplicateWindow;

  /// ... from this amount (₹500): two teas or two auto rides are not.
  final int duplicateMinMinor;

  bool _odd(Payment p) {
    if (!p.timeKnown) return false;
    final m = p.at.hour * 60 + p.at.minute;
    return m >= oddFromMinute && m < oddToMinute;
  }
}

/// What the user said is fine for one payee ("This is fine"): the
/// [reasons], and for [AnomalyReason.coversAmount] reasons the amount they
/// accepted ([acceptedMinor]; only a larger one is unusual again; none
/// stored: the reason still holds).
final class FineReasons {
  const FineReasons({this.reasons = const {}, this.acceptedMinor = const {}});
  static const none = FineReasons();
  final Set<AnomalyReason> reasons;
  final Map<AnomalyReason, int> acceptedMinor;

  bool covers(AnomalyReason reason, int amountMinor) {
    if (!reasons.contains(reason)) return false;
    if (!reason.coversAmount) return true;
    final accepted = acceptedMinor[reason];
    return accepted != null && amountMinor <= accepted;
  }
}

/// A payment's unusual reasons, with the evidence the words need.
final class UnusualCharge {
  const UnusualCharge({
    required this.payment,
    required this.reasons,
    this.history = 0,
    this.usualMinor,
    this.previousMinor,
    this.duplicateOf,
  });

  final Payment payment;

  /// Strongest first ([AnomalyReason.byStrength]); empty: nothing unusual.
  final List<AnomalyReason> reasons;

  /// How many earlier payments to the payee (same flow) there were.
  final int history;

  /// The median of those payments, when there are any.
  final int? usualMinor;

  /// The subscription's price before ([AnomalyReason.priceChange]).
  final int? previousMinor;

  /// The earlier payment this one repeats ([AnomalyReason.duplicate]).
  final String? duplicateOf;

  /// Any reason holds: worth telling.
  bool get high => reasons.isNotEmpty;

  /// The strongest reason (the score), if any.
  AnomalyReason? get strongest => reasons.firstOrNull;

  /// The amount in percent of [usualMinor], floored (300 = three times);
  /// null without one.
  int? get percentOfUsual => usualMinor == null || usualMinor == 0 ? null : payment.amountMinor * 100 ~/ usualMinor!;
}

/// Scores [payment] against [history] (any payments: only earlier ones, by
/// [byTime], of the same flow are used; the payment itself is skipped).
/// Only money paid out is scored ([MoneyFlow.spend], not paid by someone
/// else): a transfer (a card bill), income or a refund never is.
///
/// [knownPayee]: the caller has a stored profile of the payee (a renamed
/// payee has no history under its new key but is not new). [fine]: what the
/// user accepted for the payee. [priceBeforeMinor]: the payment is a
/// subscription's newest at a new price (`Recurrence.priceChanged`), and
/// this was the price before: a rise is [AnomalyReason.priceChange], never
/// [AnomalyReason.farAboveUsual].
///
/// Deterministic and independent of [history]'s order. Older history only
/// ever takes [AnomalyReason.newPayee] and [AnomalyReason.oddHour] away.
UnusualCharge scoreUnusual(
  Payment payment,
  Iterable<Payment> history, {
  UnusualRules rules = const UnusualRules(),
  bool knownPayee = false,
  FineReasons fine = FineReasons.none,
  int? priceBeforeMinor,
}) {
  if (payment.flow != MoneyFlow.spend || payment.paidBy != null) {
    return UnusualCharge(payment: payment, reasons: const []);
  }
  final key = payment.payeeKey;
  final earlier = key == null
      ? const <Payment>[]
      : ([
          for (final p in history)
            if (p.payeeKey == key && p.flow == payment.flow && p.id != payment.id && byTime(p, payment) < 0) p,
        ]..sort(byTime));
  // Refunds of the amount from them after [first] and before this one: each
  // takes back one earlier equal charge (a charge, its refund, a retry).
  int refundsSince(Payment first) => key == null
      ? 0
      : history
            .where(
              (p) =>
                  p.payeeKey == key &&
                  p.flow == MoneyFlow.income &&
                  p.amountMinor == payment.amountMinor &&
                  byTime(first, p) < 0 &&
                  byTime(p, payment) < 0,
            )
            .length;
  final amount = payment.amountMinor;
  final usual = earlier.isEmpty ? null : medianOf(earlier.map((p) => p.amountMinor));
  final found = <AnomalyReason>{};

  if (key != null && earlier.isEmpty && !knownPayee && amount >= rules.newPayeeMinMinor) {
    found.add(AnomalyReason.newPayee);
  }
  final rise = priceBeforeMinor != null && amount > priceBeforeMinor;
  if (rise) {
    found.add(AnomalyReason.priceChange);
  } else if (priceBeforeMinor == null && usual != null && earlier.length >= rules.minHistory) {
    final threshold = _max(usual * rules.multiple, usual + rules.aboveByMinor);
    if (amount >= threshold) found.add(AnomalyReason.farAboveUsual);
  }
  String? duplicateOf;
  if (payment.timeKnown && amount >= rules.duplicateMinMinor) {
    // Equal charges within the window, newest first; more of them than
    // refunds since the oldest: this one is a repeat of the newest.
    final same = [
      for (final p in earlier.reversed.takeWhile((p) => payment.at.difference(p.at) <= rules.duplicateWindow))
        if (p.amountMinor == amount && p.timeKnown) p,
    ];
    if (same.isNotEmpty && same.length > refundsSince(same.last)) {
      duplicateOf = same.first.id;
      found.add(AnomalyReason.duplicate);
    }
  }
  if (rules.oddHour && amount >= rules.oddHourMinMinor && rules._odd(payment)) {
    final atNight = earlier.where(rules._odd).length;
    if (atNight < rules.nightRegularCount) found.add(AnomalyReason.oddHour);
  }

  return UnusualCharge(
    payment: payment,
    reasons: List.unmodifiable([
      for (final r in AnomalyReason.byStrength)
        if (found.contains(r) && !fine.covers(r, amount)) r,
    ]),
    history: earlier.length,
    usualMinor: usual,
    previousMinor: rise ? priceBeforeMinor : null,
    duplicateOf: duplicateOf,
  );
}

int _max(int a, int b) => a > b ? a : b;
