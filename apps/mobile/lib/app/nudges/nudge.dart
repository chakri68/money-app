import '../routes.dart';

/// What a notification is about. Each kind is one Android channel (Kotlin
/// `NudgeChannels`, same [name]), one on/off setting (`Prefs.nudgeOn`) and
/// one policy: how long a dedupe key holds, how many may be shown in a
/// window, whether quiet hours apply, and the redacted text the lock screen
/// shows instead of the real one (never an amount or a payee).
enum NudgeKind {
  /// A payment read from a new SMS (the capture notification since Task 2).
  newPayment(
    label: 'New payments',
    detail: 'When a bank message about a payment arrives.',
    lockScreen: 'New transaction recorded',
    dedupeFor: Duration(days: 7),
    rateLimit: 30,
    rateWindow: Duration(hours: 1),
    // A payment happening now is worth knowing at any hour (as before).
    quietHours: false,
    live: true,
  ),

  /// "Swiggy Instamart → Groceries?" (T7).
  askCategory(
    label: 'Questions about payments',
    detail: 'A new payee to sort, once per payee.',
    lockScreen: 'A question about a payment',
    dedupeFor: Duration(days: 90),
    rateLimit: 1,
    rateWindow: Duration(hours: 1),
    staleAfter: Duration(days: 7),
  ),

  /// 80% and 100% of a budget (T8).
  budget(
    label: 'Budget alerts',
    detail: 'When spending nears or passes a budget.',
    lockScreen: 'Budget update',
    dedupeFor: Duration(days: 40),
    rateLimit: 4,
    rateWindow: Duration(days: 1),
  ),

  /// The daily or weekly summary (T9).
  digest(
    label: 'Spending summary',
    detail: 'Daily or weekly, at the time you choose.',
    lockScreen: 'Your spending summary',
    dedupeFor: Duration(hours: 20),
    rateLimit: 1,
    rateWindow: Duration(hours: 20),
    // Tonight's summary is still worth reading in the morning; not later.
    staleAfter: Duration(hours: 12),
  ),

  /// A subscription or mandate due soon (T10).
  renewal(
    label: 'Renewals',
    detail: 'Two days before a subscription renews.',
    lockScreen: 'A renewal is coming up',
    dedupeFor: Duration(days: 20),
    rateLimit: 5,
    rateWindow: Duration(days: 1),
  ),

  /// A card bill due soon (T11).
  billDue(
    label: 'Card bills',
    detail: 'Three days before a card bill is due.',
    lockScreen: 'A card bill is due',
    dedupeFor: Duration(days: 20),
    rateLimit: 5,
    rateWindow: Duration(days: 1),
  ),

  /// A charge unlike your usual ones (T17).
  unusual(
    label: 'Unusual charges',
    detail: 'A new payee over your limit, or far above usual.',
    lockScreen: 'Check a recent charge',
    dedupeFor: Duration(days: 30),
    rateLimit: 10,
    rateWindow: Duration(days: 1),
    // Possible fraud does not wait for the morning.
    quietHours: false,
  ),

  /// A split settled by a matching payment, with Undo (T13).
  settled(
    label: 'Splits settled',
    detail: 'When someone pays you back.',
    lockScreen: 'A split was settled',
    dedupeFor: Duration(days: 30),
    rateLimit: 10,
    rateWindow: Duration(days: 1),
  ),

  /// No backup in 30 days (T16).
  backup(
    label: 'Backup reminders',
    detail: 'When there has been no backup for 30 days.',
    lockScreen: 'Time to back up',
    dedupeFor: Duration(days: 7),
    rateLimit: 1,
    rateWindow: Duration(days: 1),
    staleAfter: Duration(days: 7),
  );

  // Never rename a value: the name is a storage and platform key
  // (`settings:nudge.<name>`, `nudge:<name>`, Kotlin `NudgeChannels`).
  const NudgeKind({
    required this.label,
    required this.detail,
    required this.lockScreen,
    required this.dedupeFor,
    required this.rateLimit,
    required this.rateWindow,
    this.quietHours = true,
    this.live = false,
    this.staleAfter = const Duration(days: 1),
  });

  /// Its name in Settings.
  final String label;

  /// One line under [label] in Settings.
  final String detail;

  /// What the lock screen shows instead (no amounts, no payees).
  final String lockScreen;

  /// A second nudge with the same dedupe key within this is dropped.
  final Duration dedupeFor;

  /// At most [rateLimit] shown per [rateWindow]; more are dropped.
  final int rateLimit;
  final Duration rateWindow;

  /// Quiet hours hold it until they end (low priority: drop it).
  final bool quietHours;

  /// A nudge held for quiet hours longer than this after it was made is
  /// dropped when they end, not shown (a summary two days old is noise).
  final Duration staleAfter;

  /// A feature posts it already (its toggle shows in Settings). Each later
  /// task sets this when its feature lands.
  final bool live;
}

/// How much a nudge matters. [low] is dropped in quiet hours; the rest wait
/// until they end. [high] may pop up on screen (Android priority).
enum NudgePriority { low, normal, high }

/// One notification a feature wants to show. Built by a feature (or a job)
/// and handed to `NudgeCenter.post`, which decides whether and when it shows.
/// [title] and [body] may name amounts and payees: the lock screen shows
/// [NudgeKind.lockScreen] instead unless the user chose otherwise.
class Nudge {
  Nudge({
    required this.kind,
    required String title,
    required String body,
    required this.dedupeKey,
    required this.createdAt,
    this.route,
    this.priority = NudgePriority.normal,
    String? tag,
  }) : title = _cut(title, maxTitle),
       body = _cut(body, maxBody),
       tag = tag ?? dedupeKey;

  /// Longest title and body kept (stored while waiting, shown, and what
  /// Kotlin accepts).
  static const maxTitle = 80;
  static const maxBody = 200;

  static String _cut(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

  final NudgeKind kind;
  final String title;
  final String body;

  /// What a tap opens (null: the app as it was).
  final AppRoute? route;

  /// Same key within [NudgeKind.dedupeFor]: shown once. Include what makes
  /// it new (e.g. `budget:total:2026-12:80`). Stored encrypted.
  final String dedupeKey;

  /// Nudges with the same tag replace each other on screen (e.g. one
  /// "5 new transactions" summary). Defaults to [dedupeKey].
  final String tag;
  final NudgePriority priority;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'title': title,
    'body': body,
    'route': ?route?.toUri().toString(),
    'key': dedupeKey,
    'tag': tag,
    'priority': priority.name,
    'at': createdAt.millisecondsSinceEpoch,
  };

  /// Null when [j] is not a nudge this build knows.
  static Nudge? fromJson(Map<String, Object?> j) {
    final kind = NudgeKind.values.asNameMap()[j['kind']];
    final priority = NudgePriority.values.asNameMap()[j['priority']];
    final (title, body, key, tag, at) = (j['title'], j['body'], j['key'], j['tag'], j['at']);
    if (kind == null || priority == null || title is! String || body is! String || key is! String || at is! int) {
      return null;
    }
    final route = j['route'];
    return Nudge(
      kind: kind,
      title: title,
      body: body,
      dedupeKey: key,
      tag: tag is String ? tag : null,
      priority: priority,
      createdAt: DateTime.fromMillisecondsSinceEpoch(at),
      route: route is String ? AppRoute.parseString(route) : null,
    );
  }
}
