/// Nudge actions (F3, decisions.md "Nudge actions"): what happens after a
/// tap on a notification's button ([NudgeAction]). The path, the same for
/// every kind (ask once T7, bill paid T11, auto-settle undo T13):
///
/// 1. Kotlin's `Notifier` gives each button an explicit, immutable
///    `PendingIntent` to the **non-exported** `NudgeActionReceiver` (so only
///    the app's own notifications can act; never a `money://` link);
/// 2. the receiver stores the tap in the shared encrypted store under its
///    own key ([NudgeActionInbox], `nudgeAction:<millis>-<n>`: an append
///    never races another), removes the notification at once, and schedules
///    the `nudgeAction` light job (ADR-002: works with the app closed);
/// 3. the job ([applyNudgeActions]) hands each tap, oldest first, to its
///    kind's [NudgeActionHandler], then cancels the nudge through
///    `NudgeCenter.cancel` (a waiting copy too) and deletes the tap.
///
/// A handler must be idempotent: a job cut after applying and before the
/// delete applies the tap again, and a button tapped twice stores two taps.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../kv.dart';
import 'nudge.dart';
import 'nudge_center.dart';

/// One tap on a notification's button, as the receiver stored it.
@immutable
class TappedAction {
  const TappedAction({
    required this.key,
    required this.kind,
    required this.tag,
    required this.action,
    required this.at,
  });

  /// Its key in the store (deleted once applied).
  final String key;
  final NudgeKind kind;

  /// The nudge's tag ([Nudge.tag]): which nudge it answers.
  final String tag;

  /// The button's [NudgeAction.id].
  final String action;
  final DateTime at;

  @override
  String toString() => 'TappedAction(${kind.name}, $action)';
}

/// The taps waiting to be applied, in the shared store. Each is one entry,
/// `nudgeAction:<13-digit millis>-<n>` = `{"kind","tag","action","at"}`,
/// written by Kotlin (`NudgeActionReceiver`); the key holds no payee.
class NudgeActionInbox {
  const NudgeActionInbox(this._store);
  final KeyValueStore _store;

  static const prefix = 'nudgeAction:';

  /// The taps stored, oldest first; ones this build cannot read are
  /// returned in [unreadable] (to be deleted).
  Future<({List<TappedAction> taps, List<String> unreadable})> pending() async {
    final taps = <TappedAction>[];
    final unreadable = <String>[];
    for (final MapEntry(:key, :value) in (await _store.read(prefix)).entries) {
      final tap = _decode(key, value);
      if (tap == null) {
        unreadable.add(key);
      } else {
        taps.add(tap);
      }
    }
    taps.sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.key.compareTo(b.key));
    return (taps: taps, unreadable: unreadable);
  }

  static TappedAction? _decode(String key, String value) {
    try {
      return switch (jsonDecode(value)) {
        {'kind': final String k, 'tag': final String tag, 'action': final String action, 'at': final int at} =>
          switch (NudgeKind.values.asNameMap()[k]) {
            final kind? => TappedAction(
              key: key,
              kind: kind,
              tag: tag,
              action: action,
              at: DateTime.fromMillisecondsSinceEpoch(at),
            ),
            null => null,
          },
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// Stores a tap as the receiver does (tests, and the preview's sample).
  Future<void> add(NudgeKind kind, String tag, String action, DateTime at, {int n = 0}) => _store.write(
    '$prefix${at.millisecondsSinceEpoch.toString().padLeft(13, '0')}-$n',
    jsonEncode({'kind': kind.name, 'tag': tag, 'action': action, 'at': at.millisecondsSinceEpoch}),
  );

  Future<void> done(String key) => _store.delete(key);

  /// Deletes the taps not yet applied on the nudge of [kind] with [tag]
  /// (the user answered it another way, in the app).
  Future<void> dropFor(NudgeKind kind, String tag) async {
    for (final t in (await pending()).taps) {
      if (t.kind == kind && t.tag == tag) await done(t.key);
    }
  }
}

/// What a kind of nudge does when one of its buttons is tapped (registered
/// with [applyNudgeActions] by the `nudgeAction` job). [apply] must be
/// idempotent and may throw to be tried again at the next run.
abstract interface class NudgeActionHandler {
  Future<void> apply(TappedAction tap);
}

/// A tap still failing this long after it was made is dropped.
const tapGivesUpAfter = Duration(days: 7);

/// Applies the stored taps (the `nudgeAction` job), oldest first, so a later
/// tap wins: each through its kind's handler in [handlers], then its nudge
/// is cancelled ([NudgeCenter.cancel]) and the tap deleted. A tap of a kind
/// with no handler, or one this build cannot read, is deleted unapplied. A
/// handler that throws keeps its tap for the next run (the nudge stays
/// cancelled: the receiver removed it), until [tapGivesUpAfter]. Logs no
/// tag or action (they may name a payee). Returns how many were applied.
Future<int> applyNudgeActions(
  NudgeActionInbox inbox, {
  required NudgeCenter center,
  required Map<NudgeKind, NudgeActionHandler> handlers,
  required DateTime now,
}) async {
  final (:taps, :unreadable) = await inbox.pending();
  for (final key in unreadable) {
    await inbox.done(key);
  }
  var applied = 0;
  for (final tap in taps) {
    final handler = handlers[tap.kind];
    if (handler != null) {
      try {
        await handler.apply(tap);
        applied++;
      } on Object catch (e) {
        debugPrint('Nudge action not applied (${tap.kind.name}): ${e.runtimeType}');
        if (now.difference(tap.at) < tapGivesUpAfter) continue;
      }
    }
    try {
      await center.cancel(tap.kind, tap.tag);
    } on Object catch (e) {
      debugPrint('Nudge not cancelled after its action: ${e.runtimeType}');
    }
    await inbox.done(tap.key);
  }
  return applied;
}
