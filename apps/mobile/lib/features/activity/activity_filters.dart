import '../../app/routes.dart' show ActivityFilter, ActivityRoute;
import '../../app/snapshot.dart';

/// Activity's filters (F1): what the list keeps besides the search. Pure
/// Dart over the snapshot's payments, no widgets: the page keeps one value,
/// the sheet edits a copy, and the grouping is memoised on it
/// ([ActivityGrouping]).
///
/// Kinds stack with AND; within a multi-select kind (categories, accounts)
/// the choices are ORed. An empty set means "any". Ranges include both
/// ends.

/// Which way the money went. Money moved between the owner's own accounts
/// (a card bill paid, `Txn.transfer`) is neither spent nor received: it
/// shows only under [any] (T11 review M6, as before F1).
enum Direction { any, spent, received }

/// How a date range was picked: its chip reads as the preset, or as its
/// days when [custom] (a link's day or week, or the picker).
enum DatePreset {
  last7('Last 7 days'),
  thisMonth('This month'),
  lastMonth('Last month'),
  custom('Custom');

  const DatePreset(this.label);
  final String label;
}

/// The days shown: a [preset] (Last 7 days, This month, Last month),
/// kept as its kind and resolved against today wherever it is used
/// ([daysOn]), so "Last 7 days" left on across midnight moves with the
/// clock; or local days picked ([DatePreset.custom], a link's day or week,
/// or the picker), both included.
final class DateRangeFilter {
  /// The days [from] to [to] (swapped if the wrong way round).
  DateRangeFilter(DateTime from, DateTime to)
    : preset = DatePreset.custom,
      _from = _day(from.isAfter(to) ? to : from),
      _to = _day(from.isAfter(to) ? from : to);

  /// A preset, resolved when used.
  const DateRangeFilter.preset(this.preset) : _from = null, _to = null, assert(preset != DatePreset.custom);

  final DatePreset preset;
  final DateTime? _from;
  final DateTime? _to;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  /// The first and last day (midnight, both included) on [today].
  (DateTime, DateTime) daysOn(DateTime today) {
    final d = _day(today);
    return switch (preset) {
      DatePreset.last7 => (DateTime(d.year, d.month, d.day - 6), d),
      DatePreset.thisMonth => (DateTime(d.year, d.month), DateTime(d.year, d.month + 1, 0)),
      DatePreset.lastMonth => (DateTime(d.year, d.month - 1), DateTime(d.year, d.month, 0)),
      DatePreset.custom => (_from!, _to!),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is DateRangeFilter && other.preset == preset && other._from == _from && other._to == _to;
  @override
  int get hashCode => Object.hash(preset, _from, _to);
}

/// Amounts from [minMinor] to [maxMinor] paise, both included; null: no
/// bound on that side. Compares the payment's whole amount (not the owner's
/// share of a split).
final class AmountRange {
  /// The bounds in order (typed the wrong way round, they are swapped).
  factory AmountRange({int? minMinor, int? maxMinor}) => minMinor != null && maxMinor != null && minMinor > maxMinor
      ? AmountRange._(maxMinor, minMinor)
      : AmountRange._(minMinor, maxMinor);
  const AmountRange._(this.minMinor, this.maxMinor);

  final int? minMinor;
  final int? maxMinor;

  /// The quick choices: under ₹200, ₹200–1,000, over ₹1,000.
  static const under200 = AmountRange._(null, 19999);
  static const from200to1000 = AmountRange._(20000, 100000);
  static const over1000 = AmountRange._(100001, null);
  static const presets = [under200, from200to1000, over1000];

  /// Which preset this is, if any.
  bool get isPreset => presets.contains(this);

  bool get isEmpty => minMinor == null && maxMinor == null;

  bool contains(int minor) => (minMinor == null || minor >= minMinor!) && (maxMinor == null || minor <= maxMinor!);

  @override
  bool operator ==(Object other) => other is AmountRange && other.minMinor == minMinor && other.maxMinor == maxMinor;
  @override
  int get hashCode => Object.hash(minMinor, maxMinor);
}

/// One immutable set of Activity filters; `==` by value (sets compared as
/// sets), so it can key a memo. Its sets are never changed in place: pass
/// const or fresh sets ([copyWith] makes them unmodifiable).
final class ActivityFilters {
  const ActivityFilters({
    this.direction = Direction.any,
    this.categories = const {},
    this.accounts = const {},
    this.amount,
    this.dates,
    this.split = false,
    this.labelled = false,
    this.hasNote = false,
    this.unusual = false,
    this.unverified = false,
    this.readByAi = false,
  });

  /// What a link (`money://activity?day=…&filter=…`) sets: its days (as a
  /// custom range) and its one filter by name; nothing else. A link sets
  /// the whole view (it replaces any filters picked by hand).
  factory ActivityFilters.fromRoute(ActivityRoute route) {
    final filter = ActivityFilter.values.asNameMap()[route.filter];
    return ActivityFilters(
      direction: switch (filter) {
        ActivityFilter.spent => Direction.spent,
        ActivityFilter.received => Direction.received,
        _ => Direction.any,
      },
      split: filter == ActivityFilter.split,
      readByAi: filter == ActivityFilter.ai,
      dates: switch ((route.from, route.to)) {
        (final from?, final to?) => DateRangeFilter(from, to),
        _ => null,
      },
    );
  }

  static const none = ActivityFilters();

  final Direction direction;

  /// Any of these categories; empty: any.
  final Set<Category> categories;

  /// Any of these accounts, as the app shows them (masked, e.g.
  /// "Card ••2391"); empty: any. A payment that names no account matches
  /// only when this is empty.
  final Set<String> accounts;
  final AmountRange? amount;
  final DateRangeFilter? dates;

  /// Split with people.
  final bool split;

  /// Named with a quick label (T20/T21).
  final bool labelled;

  /// The owner wrote a note on it (F5).
  final bool hasNote;

  /// It looked unusual (T17: an unusual mark the owner has not said is
  /// fine).
  final bool unusual;

  /// "Not verified yet": a bank message backs it, but no confirmed format
  /// or validated model reading does yet ([isUnverified]). Never a payment
  /// entered by hand (no message to verify).
  final bool unverified;

  /// Read by the model (`TxnSource.ai`, as the "AI" marker on its row).
  final bool readByAi;

  bool get isEmpty => this == none;

  /// How many kinds are on (the "Filters" chip's count).
  int get activeCount => [
    direction != Direction.any,
    categories.isNotEmpty,
    accounts.isNotEmpty,
    amount != null && !amount!.isEmpty,
    dates != null,
    split,
    labelled,
    hasNote,
    unusual,
    unverified,
    readByAi,
  ].where((on) => on).length;

  /// Whether [t] is kept on [today] (a date preset's days).
  bool matches(Txn t, DateTime today) => _matches(t, dates?.daysOn(today));

  bool _matches(Txn t, (DateTime, DateTime)? days) {
    switch (direction) {
      case Direction.any:
        break;
      case Direction.spent:
        if (t.credit || t.transfer) return false;
      case Direction.received:
        if (!t.credit || t.transfer) return false;
    }
    if (categories.isNotEmpty && !categories.contains(t.category)) return false;
    if (accounts.isNotEmpty && (t.account == null || !accounts.contains(t.account))) return false;
    if (amount case final a? when !a.contains(t.amountMinor)) return false;
    if (days case (final from, final to)) {
      final day = DateTime(t.at.year, t.at.month, t.at.day);
      if (day.isBefore(from) || day.isAfter(to)) return false;
    }
    if (split && t.splitWith.isEmpty) return false;
    if (labelled && t.label == null) return false;
    if (hasNote && t.note == null) return false;
    if (unusual && t.unusual == null) return false;
    if (unverified && !isUnverified(t)) return false;
    if (readByAi && t.source != TxnSource.ai) return false;
    return true;
  }

  /// A message backs it and nothing has verified its reading yet. A
  /// payment entered by hand is never verified (no message), so it is left
  /// out: there is nothing to check.
  static bool isUnverified(Txn t) => !t.verified && t.source != TxnSource.manual;

  /// The payments [query] (the search) and these filters keep on [today],
  /// in order; one pass.
  List<Txn> apply(Iterable<Txn> txns, {String query = '', required DateTime today}) {
    final q = query.trim().toLowerCase();
    final days = dates?.daysOn(today);
    return [
      for (final t in txns)
        if (searchMatches(t, q) && _matches(t, days)) t,
    ];
  }

  /// How many of [txns] are kept on [today] (the sheet's "Show N
  /// payments"); [query] empty when [txns] are already searched.
  int count(Iterable<Txn> txns, {String query = '', required DateTime today}) {
    final q = query.trim().toLowerCase();
    final days = dates?.daysOn(today);
    var n = 0;
    for (final t in txns) {
      if (searchMatches(t, q) && _matches(t, days)) n++;
    }
    return n;
  }

  /// The search: the name shown, its category, the payee as the message
  /// wrote it (a UPI id or bank name), the suggested name and the owner's
  /// note (F5). [q] is trimmed and lower case; empty matches everything.
  static bool searchMatches(Txn t, String q) =>
      q.isEmpty ||
      [t.title, t.category.label, ?t.payee, ?t.merchant, ?t.note].any((s) => s.toLowerCase().contains(q));

  ActivityFilters copyWith({
    Direction? direction,
    Set<Category>? categories,
    Set<String>? accounts,
    AmountRange? Function()? amount,
    DateRangeFilter? Function()? dates,
    bool? split,
    bool? labelled,
    bool? hasNote,
    bool? unusual,
    bool? unverified,
    bool? readByAi,
  }) => ActivityFilters(
    direction: direction ?? this.direction,
    categories: categories == null ? this.categories : Set.unmodifiable(categories),
    accounts: accounts == null ? this.accounts : Set.unmodifiable(accounts),
    amount: amount == null ? this.amount : amount(),
    dates: dates == null ? this.dates : dates(),
    split: split ?? this.split,
    labelled: labelled ?? this.labelled,
    hasNote: hasNote ?? this.hasNote,
    unusual: unusual ?? this.unusual,
    unverified: unverified ?? this.unverified,
    readByAi: readByAi ?? this.readByAi,
  );

  static bool _sameSet<T>(Set<T> a, Set<T> b) => a.length == b.length && a.containsAll(b);

  @override
  bool operator ==(Object other) =>
      other is ActivityFilters &&
      other.direction == direction &&
      _sameSet(other.categories, categories) &&
      _sameSet(other.accounts, accounts) &&
      other.amount == amount &&
      other.dates == dates &&
      other.split == split &&
      other.labelled == labelled &&
      other.hasNote == hasNote &&
      other.unusual == unusual &&
      other.unverified == unverified &&
      other.readByAi == readByAi;

  @override
  int get hashCode => Object.hash(
    direction,
    Object.hashAllUnordered(categories),
    Object.hashAllUnordered(accounts),
    amount,
    dates,
    split,
    labelled,
    hasNote,
    unusual,
    unverified,
    readByAi,
  );
}

/// Activity's payments by day, newest first, memoised on its inputs (the
/// payments list by identity, the search, the filters by value, and the
/// days a date preset covers today): grouped again only when one changes
/// (PERF-1), in one O(n) pass; a preset moves once when the day changes.
class ActivityGrouping {
  /// Groupings computed, all instances (tests: one per change).
  static int debugComputed = 0;

  Object? _for;
  List<(DateTime, List<Txn>)> _byDay = const [];
  var _dayIndex = <DateTime, int>{};

  /// Whether the last [of] grouped afresh.
  var fresh = false;

  /// Every payment in the last grouping is money received (not a
  /// transfer): the day headers then total what came in.
  var allReceived = false;

  /// The groups for these inputs on [today].
  List<(DateTime, List<Txn>)> of(List<Txn> txns, String query, ActivityFilters filters, DateTime today) {
    final key = (_Same(txns), query, filters, filters.dates?.daysOn(today));
    if (_for == key) {
      fresh = false;
      return _byDay;
    }
    debugComputed++;
    final byDay = <DateTime, List<Txn>>{};
    var received = true;
    for (final tx in filters.apply(txns, query: query, today: today)) {
      byDay.putIfAbsent(DateTime(tx.at.year, tx.at.month, tx.at.day), () => []).add(tx);
      if (!tx.credit || tx.transfer) received = false;
    }
    allReceived = received && byDay.isNotEmpty;
    _for = key;
    _byDay = [for (final e in byDay.entries) (e.key, e.value)];
    _dayIndex = {for (final (i, (day, _)) in _byDay.indexed) day: i};
    fresh = true;
    return _byDay;
  }

  /// The index of [day]'s group in the last grouping.
  int? indexOf(DateTime day) => _dayIndex[day];
}

/// A list compared by identity (a new snapshot is a new list).
final class _Same {
  const _Same(this.list);
  final List<Txn> list;
  @override
  bool operator ==(Object other) => other is _Same && identical(other.list, list);
  @override
  int get hashCode => identityHashCode(list);
}
