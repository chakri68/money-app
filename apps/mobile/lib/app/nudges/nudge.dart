import 'package:flutter/foundation.dart' show immutable;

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

  /// "Swiggy Instamart → Groceries?" (T7, `ask_once.dart`): at most one an
  /// hour, once per payee ever (payee memory's `askedCategoryAt`).
  askCategory(
    label: 'Questions about payments',
    detail: 'A new shop in Other: pick its category from the notification.',
    lockScreen: 'A question about a payment',
    dedupeFor: Duration(days: 90),
    rateLimit: 1,
    rateWindow: Duration(hours: 1),
    staleAfter: Duration(days: 7),
    live: true,
  ),

  /// "₹120 to Ramesh K: what was it?" with the two most used quick labels
  /// and "Other…" (T20, T21, `quick_labels.dart`): a live UPI payment to a
  /// person, or any live spend left as Other, once its reading settled.
  /// Takes the place of that payment's new-payment notification (one per
  /// payment); its channel is quiet (no second sound) and, as new payments,
  /// it shows in quiet hours.
  quickLabel(
    label: 'Quick labels',
    detail: 'A payment left as Other or to a person: say what it was in one tap.',
    lockScreen: 'A payment to label',
    dedupeFor: Duration(days: 3),
    rateLimit: 10,
    rateWindow: Duration(hours: 1),
    quietHours: false,
    live: true,
  ),

  /// 80% and 100% of a budget (T8, `budgets.dart`): once a month per
  /// budget and threshold; held in quiet hours.
  budget(
    label: 'Budget alerts',
    detail: 'When spending nears or passes a budget.',
    lockScreen: 'Budget update',
    dedupeFor: Duration(days: 40),
    rateLimit: 4,
    rateWindow: Duration(days: 1),
    live: true,
  ),

  /// The daily or weekly summary (T9, `digest.dart`): once a day or week,
  /// quiet when nothing happened.
  digest(
    label: 'Spending summary',
    detail: 'Daily or weekly, at the time you choose.',
    lockScreen: 'Your spending summary',
    dedupeFor: Duration(hours: 20),
    // One at a time, but a summary held overnight (shown at 08:00) must not
    // block that evening's: the window is shorter than that gap. Once per
    // occurrence comes from its dedupe key and JobRunner (T9 review I1).
    rateLimit: 1,
    rateWindow: Duration(hours: 6),
    // Tonight's summary is still worth reading in the morning; not later.
    staleAfter: Duration(hours: 12),
    live: true,
  ),

  /// A subscription due in two days, or one whose price went up (T10,
  /// `subscriptions.dart`): from the reminders job each morning; renewals
  /// due the same day come as one.
  renewal(
    label: 'Renewals',
    detail: 'Two days before a subscription renews, and when a price goes up.',
    lockScreen: 'A subscription update',
    dedupeFor: Duration(days: 20),
    rateLimit: 5,
    rateWindow: Duration(days: 1),
    live: true,
  ),

  /// A card bill due soon (T11, `card_bills.dart`): from the reminders job,
  /// three days before and on the day if still unpaid, with a "Paid"
  /// button; taken back when its payment posts.
  billDue(
    label: 'Card bills',
    detail: 'Three days before a card bill is due, and on the day if unpaid.',
    lockScreen: 'Card bill due',
    dedupeFor: Duration(days: 20),
    rateLimit: 5,
    rateWindow: Duration(days: 1),
    live: true,
  ),

  /// A charge unlike your usual ones (T17, `unusual_charges.dart`): once
  /// per payment, with "This is fine" and "Open". Shows at once, also in
  /// quiet hours (the owner's decision, 2026-12-04: possible fraud does not
  /// wait for the morning).
  unusual(
    label: 'Unusual charges',
    detail: 'A new payee over a limit, far above usual, a possible duplicate or an odd hour.',
    lockScreen: 'Check a recent charge',
    dedupeFor: Duration(days: 30),
    rateLimit: 10,
    rateWindow: Duration(days: 1),
    quietHours: false,
    live: true,
  ),

  /// A split settled by a friend's matching payment, with Undo (T13,
  /// `paybacks.dart`): once per payment.
  settled(
    label: 'Splits settled',
    detail: "When a friend's payment settles their split, with Undo.",
    lockScreen: 'A split was settled',
    dedupeFor: Duration(days: 30),
    rateLimit: 10,
    rateWindow: Duration(days: 1),
    live: true,
  ),

  /// No backup in 30 days (T16, `backup_state.dart`): from the reminders
  /// job, at most once a week.
  backup(
    label: 'Backup reminders',
    detail: 'When there has been no backup for 30 days.',
    lockScreen: 'Time to back up',
    dedupeFor: Duration(days: 7),
    rateLimit: 1,
    rateWindow: Duration(days: 1),
    staleAfter: Duration(days: 7),
    live: true,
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

/// A button on a notification (decisions.md "Nudge actions"). A tap never
/// travels as a `money://` link: Kotlin's non-exported `NudgeActionReceiver`
/// stores `{kind, tag, action}` (`NudgeActionInbox`) and starts the
/// `nudgeAction` job, which hands it to the kind's `NudgeActionHandler` and
/// cancels the nudge. [id] says what to do (`cat:food`, later `paid`,
/// `undo`): letters, digits and `:._-`, at most [maxId]; the handler reads
/// it with the nudge's tag. [label] is the button's text. A button with a
/// [route] opens that screen instead (Kotlin gives it its own link intent,
/// like the nudge's tap: no action is stored, no handler runs).
@immutable
class NudgeAction {
  NudgeAction(this.id, String label, {this.route}) : label = Nudge._cut(label, maxLabel) {
    if (!_id.hasMatch(id)) throw ArgumentError.value(id, 'id');
  }

  /// A button that opens the nudge's own route, as a tap on it does
  /// (Kotlin gives it the notification's tap intent: a screen opens, no
  /// action is stored). [openId] is reserved for it.
  NudgeAction.open(String label) : this(openId, label);

  static const openId = 'open';

  /// Opens the nudge's route instead of reaching a handler.
  bool get opens => id == openId;

  /// Android shows at most three buttons.
  static const maxActions = 3;
  static const maxId = 40;
  static const maxLabel = 24;
  static final _id = RegExp(r'^[a-z0-9:._-]{1,40}$');

  final String id;
  final String label;

  /// The screen this button opens (T21: a quick label's "Other…" opens the
  /// payment's category picker); null: it reaches the kind's handler, or
  /// ([opens]) the nudge's own route.
  final AppRoute? route;

  Map<String, Object?> toJson() => {'id': id, 'label': label, 'route': ?route?.toUri().toString()};

  /// Null when [j] is not an action this build reads (a route it cannot
  /// read drops the button: it would reach no handler).
  static NudgeAction? fromJson(Object? j) => switch (j) {
    {'id': final String id, 'label': final String label} when _id.hasMatch(id) => switch ((j as Map)['route']) {
      null => NudgeAction(id, label),
      final String link => switch (AppRoute.parseString(link)) {
        final route? => NudgeAction(id, label, route: route),
        null => null,
      },
      _ => null,
    },
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is NudgeAction && other.id == id && other.label == label && other.route == route;
  @override
  int get hashCode => Object.hash(id, label, route);
}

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
    List<NudgeAction> actions = const [],
    List<String> coveredBy = const [],
  }) : coveredBy = List.unmodifiable(coveredBy),
       title = _cut(title, maxTitle),
       body = _cut(body, maxBody),
       tag = _cut(tag ?? dedupeKey, maxTag),
       actions = List.unmodifiable(actions.take(NudgeAction.maxActions));

  /// Longest title and body kept (stored while waiting, shown, and what
  /// Kotlin accepts).
  static const maxTitle = 80;
  static const maxBody = 200;

  /// Longest tag kept (it rides in an action's intent).
  static const maxTag = 200;

  static String _cut(String s, int max) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

  final NudgeKind kind;
  final String title;
  final String body;

  /// What a tap opens (null: the app as it was).
  final AppRoute? route;

  /// Same key within [NudgeKind.dedupeFor]: shown once. Include what makes
  /// it new (e.g. `budget:total:2026-12:80`). Stored encrypted.
  final String dedupeKey;

  /// Dedupe keys of nudges that make this one moot: if any of them was
  /// shown within [NudgeKind.dedupeFor] or is waiting for quiet hours to
  /// end, this one is a duplicate (a budget's 80% after its 100%).
  final List<String> coveredBy;

  /// Nudges with the same tag replace each other on screen (e.g. one
  /// "5 new transactions" summary). Defaults to [dedupeKey].
  final String tag;
  final NudgePriority priority;
  final DateTime createdAt;

  /// Buttons on the notification (at most [NudgeAction.maxActions]); a tap
  /// reaches the kind's `NudgeActionHandler` with [tag], never a screen.
  final List<NudgeAction> actions;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'title': title,
    'body': body,
    'route': ?route?.toUri().toString(),
    'key': dedupeKey,
    'tag': tag,
    'priority': priority.name,
    'at': createdAt.millisecondsSinceEpoch,
    if (actions.isNotEmpty) 'actions': [for (final a in actions) a.toJson()],
    if (coveredBy.isNotEmpty) 'coveredBy': coveredBy,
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
      actions: [
        if (j['actions'] case final List list)
          for (final a in list) ?NudgeAction.fromJson(a),
      ],
      coveredBy: [
        if (j['coveredBy'] case final List list)
          for (final k in list)
            if (k is String) k,
      ],
    );
  }
}
