/// Routes (F4, ADR-005): the only way to open a screen from outside the app
/// (notification, widget, quick-settings tile, launcher shortcut, share). One
/// sealed [AppRoute] with a `money://` link for each; [AppRoute.parse] and
/// [AppRoute.toUri] round-trip. Pure Dart: the shell's one handler
/// (`AppShell`) opens the tab or sheet, so features never parse links.
///
/// Link forms (host = route name):
/// - `money://add?dir=out|in[&cash=1]` (cash: the Cash account picked)
/// - `money://txn/<id>[?section=category]` (section: open that part of its sheet)
/// - `money://review`, `money://review/<id>`
/// - `money://split/<txnId>`
/// - `money://splits`, `money://splits/<personId>`
/// - `money://splits/group/<groupId>` (a group or trip, T14)
/// - `money://spaces`, `money://spaces/<personId>`,
///   `money://spaces/group/<groupId>`: aliases of the `splits` forms (the
///   tab is called Spaces since UI-1); links are still written as `splits`,
///   so older builds and saved notifications keep opening.
/// - `money://budget`, `money://ask`, `money://subscriptions`
/// - `money://bill/<card last 4>?due=YYYY-MM-DD` (a card bill's sheet, T11)
/// - `money://activity?day=YYYY-MM-DD&filter=<filter>`,
///   `money://activity?from=YYYY-MM-DD&to=YYYY-MM-DD&filter=<filter>` (days inclusive)
/// - `money://settings`, `money://settings/<section>`
///
/// Anything else (another scheme, an unknown host, extra path segments, an
/// empty or overlong id, a bad day) parses to null and is ignored. Unknown
/// query parameters are ignored, so older builds open newer links.
library;

const appScheme = 'money';

/// Longest id or name a link may carry.
const _maxId = 128;

/// Which way an added payment goes.
enum AddDirection {
  spent('out'),
  received('in');

  const AddDirection(this.param);
  final String param;
}

sealed class AppRoute {
  const AppRoute();

  /// The route a link names, or null when it names none.
  static AppRoute? parse(Uri uri) {
    try {
      return _parse(uri);
    } on FormatException {
      // Bad percent-encoding in a segment or the query.
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static AppRoute? _parse(Uri uri) {
    if (uri.scheme != appScheme) return null;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    // One two-segment form: a group on the Spaces tab.
    if ((uri.host == 'splits' || uri.host == 'spaces') && segs.length == 2 && segs.first == 'group') {
      return _groupId.hasMatch(segs.last) ? GroupRoute(int.parse(segs.last)) : null;
    }
    if (segs.length > 1) return null;
    final arg = segs.firstOrNull;
    if (arg != null && arg.length > _maxId) return null;
    final q = uri.queryParameters;
    return switch (uri.host) {
      'add' when arg == null => _add(q),
      'txn' when arg != null => _txn(arg, q['section']),
      'review' => ReviewRoute(id: arg),
      'split' when arg != null => SplitRoute(arg),
      'splits' || 'spaces' => SplitsRoute(personId: arg),
      'budget' when arg == null => const BudgetRoute(),
      'ask' when arg == null => const AskRoute(),
      'subscriptions' when arg == null => const SubscriptionsRoute(),
      'bill' when arg != null => _bill(arg, q['due']),
      'activity' when arg == null => _activity(q),
      'settings' => arg == null || _section.hasMatch(arg) ? SettingsRoute(section: arg) : null,
      _ => null,
    };
  }

  /// [parse] of a link's text; null when it is not a link.
  static AppRoute? parseString(String link) {
    if (link.length > 512) return null;
    final uri = Uri.tryParse(link);
    return uri == null ? null : parse(uri);
  }

  static final _section = RegExp(r'^[a-z][a-z0-9-]{0,31}$');
  static final _filter = RegExp(r'^[a-z0-9:_-]{1,64}$');
  static final _day = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  static AppRoute? _add(Map<String, String> q) {
    final d = q['dir'];
    final dir = d == null ? null : AddDirection.values.where((x) => x.param == d).firstOrNull;
    if (d != null && dir == null) return null;
    // `cash=1`, or a bare `cash` (`money://add?dir=out&cash`).
    final cash = switch (q['cash']) {
      null => false,
      '1' || '' => true,
      _ => null,
    };
    if (cash == null) return null;
    return AddRoute(direction: dir, cash: cash);
  }

  static AppRoute? _txn(String id, String? section) {
    if (section == null) return TxnRoute(id);
    final known = TxnSection.values.where((s) => s.name == section).firstOrNull;
    // An unknown section opens the sheet as usual (an older build, a newer link).
    return TxnRoute(id, section: known);
  }

  static AppRoute? _activity(Map<String, String> q) {
    final f = q['filter'];
    if (f != null && !_filter.hasMatch(f)) return null;
    final (d, from, to) = (q['day'], q['from'], q['to']);
    if (d != null) {
      // A day, or a range: not both.
      if (from != null || to != null) return null;
      final day = _dayOf(d);
      return day == null ? null : ActivityRoute(day: day, filter: f);
    }
    if (from == null && to == null) return ActivityRoute(filter: f);
    final (start, end) = (from == null ? null : _dayOf(from), to == null ? null : _dayOf(to));
    if (start == null || end == null || end.isBefore(start)) return null;
    return ActivityRoute.range(start, end, filter: f);
  }

  static AppRoute? _bill(String card, String? due) {
    final day = due == null ? null : _dayOf(due);
    return day == null || !_card.hasMatch(card) ? null : BillRoute(card, day);
  }

  static final _card = RegExp(r'^\d{4}$');
  static final _groupId = RegExp(r'^[1-9]\d{0,11}$');

  /// A `YYYY-MM-DD` that is a real day (2026-02-31 is not), else null.
  static DateTime? _dayOf(String text) {
    final m = _day.firstMatch(text);
    if (m == null) return null;
    final (y, mo, da) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    final day = DateTime(y, mo, da);
    return day.year != y || day.month != mo || day.day != da ? null : day;
  }

  /// This route's link. Debug builds check it reads back as this route: a
  /// route built in code with an id or name a link cannot carry (empty, `.`
  /// or `..`, too long once encoded, a bad section or filter) fails here.
  Uri toUri() {
    final link = _link();
    assert(AppRoute.parseString(link.toString()) == this, 'not a valid link: $runtimeType');
    return link;
  }

  Uri _link();

  static Uri _uri(String host, {String? arg, Map<String, String>? query}) => Uri(
    scheme: appScheme,
    host: host,
    pathSegments: arg == null ? null : [arg],
    queryParameters: query == null || query.isEmpty ? null : query,
  );

  @override
  String toString() => toUri().toString();
}

/// The add-payment sheet, optionally set to money out or in, and with the
/// Cash account picked ([cash]: the widget's and the shortcut's "Cash").
final class AddRoute extends AppRoute {
  const AddRoute({this.direction, this.cash = false});
  final AddDirection? direction;
  final bool cash;

  @override
  Uri _link() => AppRoute._uri('add', query: {'dir': ?direction?.param, if (cash) 'cash': '1'});

  @override
  bool operator ==(Object other) => other is AddRoute && other.direction == direction && other.cash == cash;
  @override
  int get hashCode => Object.hash('add', direction, cash);
}

/// A part of a payment's sheet a link may open at.
enum TxnSection {
  /// Its category picker (a question about the payment's category).
  category,
}

/// One payment's detail sheet (the ledger's transaction id), optionally
/// opened at [section].
final class TxnRoute extends AppRoute {
  const TxnRoute(this.id, {this.section});
  final String id;
  final TxnSection? section;

  @override
  Uri _link() => AppRoute._uri('txn', arg: id, query: {'section': ?section?.name});

  @override
  bool operator ==(Object other) => other is TxnRoute && other.id == id && other.section == section;
  @override
  int get hashCode => Object.hash('txn', id, section);
}

/// The Review tab, optionally at one message (the ledger's message id).
final class ReviewRoute extends AppRoute {
  const ReviewRoute({this.id});
  final String? id;

  @override
  Uri _link() => AppRoute._uri('review', arg: id);

  @override
  bool operator ==(Object other) => other is ReviewRoute && other.id == id;
  @override
  int get hashCode => Object.hash('review', id);
}

/// The split editor on one payment.
final class SplitRoute extends AppRoute {
  const SplitRoute(this.txnId);
  final String txnId;

  @override
  Uri _link() => AppRoute._uri('split', arg: txnId);

  @override
  bool operator ==(Object other) => other is SplitRoute && other.txnId == txnId;
  @override
  int get hashCode => Object.hash('split', txnId);
}

/// A group or trip on the Splits tab (T14): its page (members, balances,
/// settle up).
final class GroupRoute extends AppRoute {
  const GroupRoute(this.groupId);
  final int groupId;

  @override
  Uri _link() => Uri(scheme: appScheme, host: 'splits', pathSegments: ['group', '$groupId']);

  @override
  bool operator ==(Object other) => other is GroupRoute && other.groupId == groupId;
  @override
  int get hashCode => Object.hash('group', groupId);
}

/// The Splits tab, optionally at one person: their sheet (balance, Remind).
final class SplitsRoute extends AppRoute {
  const SplitsRoute({this.personId});

  /// A remembered person's id (F7 `KnownPerson.id`), as text.
  final String? personId;

  @override
  Uri _link() => AppRoute._uri('splits', arg: personId);

  @override
  bool operator ==(Object other) => other is SplitsRoute && other.personId == personId;
  @override
  int get hashCode => Object.hash('splits', personId);
}

/// The Budgets page (T8), over the Overview.
final class BudgetRoute extends AppRoute {
  const BudgetRoute();

  @override
  Uri _link() => AppRoute._uri('budget');

  @override
  bool operator ==(Object other) => other is BudgetRoute;
  @override
  int get hashCode => 'budget'.hashCode;
}

/// The Subscriptions page (T10), over the Overview.
final class SubscriptionsRoute extends AppRoute {
  const SubscriptionsRoute();

  @override
  Uri _link() => AppRoute._uri('subscriptions');

  @override
  bool operator ==(Object other) => other is SubscriptionsRoute;
  @override
  int get hashCode => 'subscriptions'.hashCode;
}

/// A card bill's sheet (T11), over the Overview: the bill of the card
/// ending [card] due on [dueOn] (a reminder's tap).
final class BillRoute extends AppRoute {
  BillRoute(this.card, DateTime dueOn) : dueOn = DateTime(dueOn.year, dueOn.month, dueOn.day);
  final String card;
  final DateTime dueOn;

  @override
  Uri _link() => AppRoute._uri('bill', arg: card, query: {'due': ActivityRoute._text(dueOn)});

  @override
  bool operator ==(Object other) => other is BillRoute && other.card == card && other.dueOn == dueOn;
  @override
  int get hashCode => Object.hash('bill', card, dueOn);
}

/// Ask a question (T18): Ask's sheet over the Overview.
final class AskRoute extends AppRoute {
  const AskRoute();

  @override
  Uri _link() => AppRoute._uri('ask');

  @override
  bool operator ==(Object other) => other is AskRoute;
  @override
  int get hashCode => 'ask'.hashCode;
}

/// Activity's filter chips a link may pick (`filter=`, by name). Links
/// keep any well-formed filter (an older build ignores one it does not
/// know).
enum ActivityFilter { spent, received, split, ai }

/// The Activity tab, optionally at one local [day] or a range of days
/// ([from] to [to], both included), and a [filter] ([ActivityFilter] by
/// name) (T9: the digest opens its day or week). A range of one day is that
/// [day].
final class ActivityRoute extends AppRoute {
  ActivityRoute({DateTime? day, this.filter}) : from = _date(day), to = _date(day);

  /// The days [from] to [to], both included ([to] not before [from]).
  ActivityRoute.range(DateTime from, DateTime to, {this.filter}) : from = _date(from), to = _date(to) {
    if (this.to!.isBefore(this.from!)) throw ArgumentError.value(to, 'to', 'is before from');
  }

  /// The first and last local day shown (midnight), or null for all.
  final DateTime? from;
  final DateTime? to;
  final String? filter;

  /// The one day shown, when [from] is [to].
  DateTime? get day => from != null && from == to ? from : null;

  static DateTime? _date(DateTime? t) => t == null ? null : DateTime(t.year, t.month, t.day);

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _text(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

  @override
  Uri _link() => AppRoute._uri(
    'activity',
    query: {
      if (day case final d?)
        'day': _text(d)
      else if ((from, to) case (final f?, final t?)) ...{'from': _text(f), 'to': _text(t)},
      'filter': ?filter,
    },
  );

  @override
  bool operator ==(Object other) =>
      other is ActivityRoute && other.from == from && other.to == to && other.filter == filter;
  @override
  int get hashCode => Object.hash('activity', from, to, filter);
}

/// Settings, optionally scrolled to one [section] (e.g. `notifications`).
final class SettingsRoute extends AppRoute {
  const SettingsRoute({this.section});
  final String? section;

  static const notifications = 'notifications';
  static const security = 'security';
  static const backup = 'backup';

  @override
  Uri _link() => AppRoute._uri('settings', arg: section);

  @override
  bool operator ==(Object other) => other is SettingsRoute && other.section == section;
  @override
  int get hashCode => Object.hash('settings', section);
}
