import 'dart:convert';

import '../backup/backup_state.dart' show backupNudge;
import '../budgets.dart';
import '../card_bills.dart' as card_bills show billNudges;
import '../digest.dart';
import '../insights.dart';
import '../nudges/nudge.dart';
import '../prefs.dart';
import '../snapshot.dart' show Category;
import '../subscriptions.dart' as subscriptions show renewalNudges;
import 'job_kind.dart';
import 'job_plan.dart';
import 'job_runner.dart';
import 'saved_insights.dart';

/// The light jobs' entries (F6): one small typed function per kind, from
/// saved state to saved state and nudges. The plumbing (when they run,
/// saving, resuming, posting once) is `JobRunner`'s and the job system's;
/// features fill in the hooks marked with their task.

// --- insights ---------------------------------------------------------------

/// Recomputes today's spend and recurrences (and, from T8, budget state)
/// from the ledger's payments. Its period is the saved shape's version, the
/// day and a fingerprint of what it reads (payments and the settings it
/// uses), so it reruns exactly when the ledger changed, a day passed
/// ("lapsed" and "next" move) or a new build saves another shape, and is a
/// no-op otherwise.
///
/// Its hooks are stateless: they derive nudges from the state just computed
/// (never by comparing with the state saved before, which a resumed run has
/// already overwritten), with dedupe keys for the real-world period
/// (`budget:2026-12:80`) so `NudgeCenter` shows each once (`JobRunner`).
final class InsightsEntry extends JobEntry<SavedInsights> {
  const InsightsEntry();

  @override
  JobKind get kind => JobKind.insights;

  @override
  String periodOf(JobContext c) => 'v${SavedInsights.version}:${dayKey(c.now)}:${fingerprint(c)}';

  @override
  JobStep<SavedInsights> run(JobContext c, SavedInsights? saved) {
    final recurrences = [
      for (final r in findRecurrences(c.payments, now: c.now))
        (r, isSubscription(r, excludeCategories: notSubscriptionCategories)),
    ];
    // Live subscriptions, other live series, lapsed subscriptions, other
    // lapsed series (each soonest first, as insights lists them), so
    // neither weekly habits nor years of ended series crowd a subscription
    // out under the cap.
    final kept = [
      for (final lapsed in [false, true])
        for (final sub in [true, false])
          for (final x in recurrences)
            if (x.$1.lapsed == lapsed && x.$2 == sub) x,
    ];
    final next = SavedInsights(
      computedAt: c.now,
      // The day's spend as Activity totals it (the home-screen widget).
      todaySpentMinor: evaluate(SpendQuery(period: Period.day(c.now)), c.payments).all.totalMinor,
      recurrences: [
        for (final (r, sub) in kept.take(SavedInsights.maxRecurrences)) SavedRecurrence.of(r, subscription: sub),
      ],
    );
    // Unusual charges (T17) are scored after this run, once per payment, by
    // `UnusualAlerts` (`unusual_charges.dart`): their records must outlive a
    // period and travel with a backup, which a stateless hook cannot do.
    return JobStep(next, nudges: budgetNudges(c, next));
  }

  /// Budget alerts (T8): each budget in `Prefs.budgets` against this
  /// month's spend (insights' `monthToDate` over the same payments the
  /// Overview totals, then `monthlyBudgets`), one nudge for the highest
  /// threshold of `Prefs.alertThresholds` reached ([budgetNudge], keyed
  /// `budget:<yyyy-mm>:<budget id>:<limit>:<threshold>`, covered by the
  /// higher thresholds' keys so it never goes backwards). Stateless: from the
  /// absolute state only, so a run cut before posting posts it when it
  /// resumes, a new month starts again from nothing, and NudgeCenter's
  /// dedupe (40 days) makes each one once a month.
  List<Nudge> budgetNudges(JobContext c, SavedInsights now) {
    final budgets = c.prefs.get(Prefs.budgets);
    if (budgets.isEmpty) return const [];
    final thresholds = c.prefs.get(Prefs.alertThresholds);
    final lines = monthlyBudgets(monthToDate(c.payments, now: c.now), budgets, now: c.now, thresholds: thresholds);
    // A threshold crossed only by statement-only payments is not told
    // (they appear quietly, F4f review M6).
    final quiet = c.quietPaymentIds;
    final loud = quiet.isEmpty
        ? const <String, BudgetLine>{}
        : {
            for (final l in monthlyBudgets(
              monthToDate([for (final p in c.payments) if (!quiet.contains(p.id)) p], now: c.now),
              budgets,
              now: c.now,
              thresholds: thresholds,
            ))
              l.budget.id: l,
          };
    return [
      for (final l in lines)
        ?budgetNudge(l, now: c.now, thresholds: thresholds, loud: quiet.isEmpty ? null : loud[l.budget.id]),
    ];
  }

  /// Categories whose recurrences are never subscriptions: a SIP, money
  /// between your accounts, income, loan EMIs and insurance premiums, cash
  /// withdrawals (owner 2026-12-07), gifts.
  static final notSubscriptionCategories = {
    for (final c in [Category.investments, Category.transfers, Category.income, Category.loans, Category.cash, Category.gifts]) c.name,
  };

  @override
  Object? encode(SavedInsights state) => state.toJson();

  @override
  SavedInsights? decode(Object? json) => SavedInsights.fromJson(json);

  /// FNV-1a (32 bits) over the payments in id order and the settings the
  /// job reads: equal inputs, equal period.
  static String fingerprint(JobContext c) {
    final ps = [...c.payments]..sort((a, b) => a.id.compareTo(b.id));
    final text = StringBuffer()
      ..write([for (final b in c.prefs.get(Prefs.budgets)) '${b.category}=${b.limitMinor}'])
      ..write(c.prefs.get(Prefs.alertThresholds));
    for (final p in ps) {
      text.write(
        '|${p.id},${p.at.millisecondsSinceEpoch},${p.amountMinor},${p.flow.name},${p.category},'
        '${p.payeeKey},${p.payee},${p.mandate}',
      );
    }
    var h = 0x811c9dc5;
    for (final b in utf8.encode(text.toString())) {
      h = ((h ^ b) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }
}

// --- digest -----------------------------------------------------------------

/// What the digest saved for one period: the dedupe key of the summary it
/// posted, or null when it was quiet (nothing spent, nothing to review).
final class DigestState {
  const DigestState({this.posted});
  final String? posted;
}

/// The spending summary at the time in `Prefs.digest` (T9, `digest.dart`).
/// Its period is that time's date (`2026-12-03`); a run more than
/// [digestLateBy] after it does nothing, so a phone that was off posts at
/// most the latest summary, never a backlog. Quiet hours hold it (the
/// kind's policy) and a summary held past the kind's `staleAfter` (12 h:
/// the next morning) is dropped by the flush.
final class DigestEntry extends JobEntry<DigestState> {
  const DigestEntry();

  @override
  JobKind get kind => JobKind.digest;

  @override
  String? periodOf(JobContext c) => switch (dueDigestAt(c.prefs.get(Prefs.digest), c.now)) {
    final at? => dayKey(at),
    null => null,
  };

  @override
  JobStep<DigestState> run(JobContext c, DigestState? saved) {
    final nudges = digestNudges(c);
    return JobStep(DigestState(posted: nudges.firstOrNull?.dedupeKey), nudges: nudges);
  }

  /// The day's (or week's) summary from insights ([digestNudge]); none when
  /// nothing was spent and nothing waits in Review, or no time is due.
  List<Nudge> digestNudges(JobContext c) {
    final schedule = c.prefs.get(Prefs.digest);
    final at = dueDigestAt(schedule, c.now);
    if (at == null) return const [];
    final n = digestNudge(
      schedule: schedule,
      at: at,
      now: c.now,
      payments: c.payments,
      trackedFrom: c.trackedFrom,
      budgets: c.prefs.get(Prefs.budgets),
      toReview: c.toReview,
      quiet: c.prefs.get(Prefs.quietHours),
    );
    return [?n];
  }

  @override
  Object? encode(DigestState state) => {'posted': state.posted};

  @override
  DigestState? decode(Object? json) => switch (json) {
    {'posted': final String? posted} => DigestState(posted: posted),
    // Saved by the build before T9 (an empty map): nothing posted.
    Map() => const DigestState(),
    _ => null,
  };
}

// --- reminders --------------------------------------------------------------

/// What the reminders saved for one morning (T10–T12 add theirs).
final class RemindersState {
  const RemindersState();
}

/// Each morning at [remindersMinute]: renewals due (T10, from the saved
/// recurrences), card bills due (T11) and split reminders (T12). Its period
/// is the morning's date.
final class RemindersEntry extends JobEntry<RemindersState> {
  const RemindersEntry();

  @override
  JobKind get kind => JobKind.reminders;

  @override
  String? periodOf(JobContext c) => switch (dueRemindersAt(c.now)) {
    final at? => dayKey(at),
    null => null,
  };

  @override
  JobStep<RemindersState> run(JobContext c, RemindersState? saved) =>
      JobStep(
        const RemindersState(),
        nudges: [...renewalNudges(c), ...billNudges(c), ...splitNudges(c), ...backupNudges(c)],
      );

  /// T10: a heads-up two days before a subscription renews, several due the
  /// same day as one, and a price that went up (`subscriptions.dart`), from
  /// the recurrences computed for this run (`c.insights`) without the payees
  /// the user said are not a subscription. Stateless: keyed by payee and
  /// date (or new price), so NudgeCenter shows each once.
  List<Nudge> renewalNudges(JobContext c) {
    final morning = dueRemindersAt(c.now);
    final recurrences = c.insights?.recurrences;
    if (morning == null || recurrences == null) return const [];
    // A price rise told only when its payment is not statement-only (F4f
    // review M6): the newest payment of the payee.
    final newest = <String, Payment>{};
    for (final p in c.payments) {
      final k = p.payeeKey;
      if (k != null && (newest[k] == null || p.at.isAfter(newest[k]!.at))) newest[k] = p;
    }
    return subscriptions.renewalNudges(
      recurrences,
      c.payeeChoices,
      morning: morning,
      now: c.now,
      quietPrice: (s) => c.quietPaymentIds.contains(newest[s.recurrence.payeeKey]?.id),
    );
  }

  /// T11: three days before a card bill is due, and on the day if it is
  /// still unpaid (`card_bills.dart`), from the bills in the snapshot this
  /// run loaded (what was paid, the user's "Paid"). Stateless: keyed by card
  /// and due date, so NudgeCenter shows each once.
  List<Nudge> billNudges(JobContext c) {
    final morning = dueRemindersAt(c.now);
    if (morning == null) return const [];
    return card_bills.billNudges(c.cardBills, morning: morning, now: c.now);
  }

  /// T16: a reminder to back up when the ledger has payments and there was
  /// no backup for 30 days (`backup_state.dart`). Stateless: keyed by week.
  List<Nudge> backupNudges(JobContext c) {
    if (dueRemindersAt(c.now) == null) return const [];
    final first = c.payments.isEmpty ? null : c.payments.map((p) => p.at).reduce((a, b) => a.isBefore(b) ? a : b);
    return [?backupNudge(lastBackupAt: c.lastBackupAt, firstPaymentAt: first, now: c.now)];
  }

  /// Splits to remind (auto-settle, T13, runs in the insights job instead:
  /// `paybacks.dart`).
  List<Nudge> splitNudges(JobContext c) => const [];

  @override
  Object? encode(RemindersState state) => const <String, Object?>{};

  @override
  RemindersState decode(Object? json) => const RemindersState();
}
