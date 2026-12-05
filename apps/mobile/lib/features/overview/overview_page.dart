import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/budgets.dart';
import '../../app/card_bills.dart';
import '../../app/insights.dart' show BudgetLine, daysBetween;
import '../../app/entry_actions.dart';
import '../../app/money_view.dart';
import '../../app/payee_memory.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/subscriptions.dart' show relativeDay, upcomingOf;
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../activity/txn_row.dart';
import '../budgets/budget_widgets.dart';
import '../activity/txn_sheet.dart';
import '../entry/entry_sheet.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
String monthName(DateTime d) => _months[d.month - 1];
String _capital(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1].substring(0, 3)}';

/// How to split a payment, when nothing is split yet.
const splitsEmptyText = 'Split a payment from Activity: open it, or press and hold it.';

/// The Settings gear; disabled without [onSettings].
Widget settingsButton(VoidCallback? onSettings) =>
    IconButton(tooltip: 'Settings', icon: const Icon(Icons.settings_outlined), onPressed: onSettings);

/// Overview (spec §7): this month's spend vs last, upcoming charges,
/// coverage, people balances, recent activity.
class OverviewPage extends StatelessWidget {
  const OverviewPage({
    super.key,
    required this.data,
    this.onSeeAll,
    this.onReview,
    this.onSettings,
    this.details,
    this.decisions,
    this.splits,
    this.onSplits,
    this.entries,
    this.payees,
    this.now,
    this.onBudget,
    this.onSubscriptions,
    this.onBill,
    this.onAsk,
  });
  final MoneySnapshot data;
  final VoidCallback? onSeeAll;
  final VoidCallback? onReview;

  /// Opens Settings (the gear). The caller owns the Settings page.
  final VoidCallback? onSettings;

  /// Loads a tapped transaction's linked messages for its detail sheet.
  final TxnDetailSource? details;

  /// Undo for the user's decisions behind a transaction, in its sheet.
  final ReviewActions? decisions;

  /// Splitting a payment from its sheet.
  final SplitActions? splits;

  /// Opens the Splits tab (the Splits card).
  final VoidCallback? onSplits;

  /// Adding a payment by hand ("+"), and editing payments from their sheet.
  final EntryActions? entries;

  /// Changing a payee's category from a payment's sheet (payee memory).
  final PayeeActions? payees;

  /// "Now" for a payment added by hand (the preview's sample date); else
  /// the clock.
  final DateTime? now;

  /// Opens the Budgets page (`money://budget`): "Set a budget" on the spend
  /// card, its budget line, the category budgets. Null: no budget
  /// affordance (the card looks as before budgets).
  final VoidCallback? onBudget;

  /// Opens the Subscriptions page (`money://subscriptions`): Upcoming's
  /// "See all" and its renewals. Null: no link.
  final VoidCallback? onSubscriptions;

  /// Opens a card bill's sheet (`money://bill/...`): its Upcoming tile.
  final void Function(CardBillView bill)? onBill;

  /// Opens Ask (`money://ask`, T18): the Ask card. Null: no card.
  final VoidCallback? onAsk;

  void _add(BuildContext context) => showEntrySheet(
    context,
    actions: entries!,
    accounts: data.accounts,
    trackedFrom: data.trackedFrom,
    payees: data.payees,
    lastAccount: data.lastEntryAccount,
    now: now == null ? null : () => now!,
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final privacy = PrivacyMode.of(context);
    final header = PageHeader(
      monthName(data.month),
      overline: 'Overview',
      actions: [
        if (entries != null) addPaymentButton(() => _add(context)),
        if (privacy != null)
          IconButton(
            tooltip: privacy.value ? 'Show amounts' : 'Hide amounts',
            icon: Icon(privacy.value ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => privacy.value = !privacy.value,
          ),
        settingsButton(onSettings),
      ],
    );
    if (data.isEmpty) {
      final from = data.trackedFrom;
      return ListView(
        padding: pagePadding(context),
        children: [
          header,
          const SizedBox(height: Space.lg),
          StateCard(
            icon: Icons.receipt_long_outlined,
            tone: StateTone.muted,
            title: 'No payments yet',
            detail:
                'Payments ${from == null ? '' : 'since ${shortDate(from)} '}show up here once your bank\'s '
                'messages are read. Import past messages or change the date in Settings.',
            action: Wrap(
              alignment: WrapAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (entries != null)
                  OutlinedButton(onPressed: () => _add(context), child: const Text('Add a payment')),
                if (onSettings != null) OutlinedButton(onPressed: onSettings, child: const Text('Open Settings')),
              ],
            ),
          ),
        ],
      );
    }
    final coverage = data.coverage;
    final c = AppColors.of(context);
    final budgets = budgetLinesOf(data);
    final categoryBudgets = categoryBudgetsOf(budgets);
    // Renewals by their expected date (insights' recurrences, as saved),
    // then the reminders the ledger noticed.
    final upcoming = upcomingOf(data);
    return ListView(
      padding: pagePadding(context),
      children: [
        header,
        const SizedBox(height: Space.md),
        _SpendCard(data: data, budget: totalBudgetOf(budgets), onBudget: onBudget),
        if (categoryBudgets.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: RowGroup(
              indent: 44,
              children: [
                for (final l in categoryBudgets)
                  CategoryBudgetRow(
                    l,
                    key: ValueKey('overview-budget-${l.budget.id}'),
                    badge: CategoryBadge(categoryOfBudget(l.budget)!, size: 32),
                    onTap: onBudget,
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.md),
        Row(children: [
          Expanded(
            child: _StatTile(
              icon: Icons.south_west,
              label: 'Income',
              minor: data.incomeMinor,
              color: c.positive,
              credit: true,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(child: _NetTile(netMinor: data.figures.leftShownMinor)),
        ]),
        if (data.review.where(toCheck).isNotEmpty) ...[
          const SizedBox(height: Space.md),
          _ReviewNudge(count: data.review.where(toCheck).length, onTap: onReview),
        ],
        if (onAsk != null) ...[
          const SizedBox(height: Space.md),
          AskCard(onTap: onAsk!),
        ],
        SectionTitle(
          'Upcoming',
          action: onSubscriptions == null
              ? null
              : TextButton(
                  key: const ValueKey('upcoming-see-all'),
                  onPressed: onSubscriptions,
                  child: const Text('See all'),
                ),
        ),
        if (upcoming.isEmpty)
          Surface(child: Text('Nothing coming up that we know of.', style: t.bodyMedium?.copyWith(color: c.muted)))
        else
          // Sized from the tiles' content (any font scale); tiles in a row
          // share the tallest one's height.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, u) in upcoming.indexed) ...[
                    if (i > 0) const SizedBox(width: Space.md),
                    _UpcomingTile(
                      u,
                      now: data.asOf,
                      onTap: switch (u.bill) {
                        final bill? => onBill == null ? null : () => onBill!(bill),
                        null => u.due == null ? null : onSubscriptions,
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        const SizedBox(height: Space.md),
        // Coverage needs a statement: no card until there is one.
        if (coverage == null)
          _PeopleCard(people: data.people, onTap: onSplits)
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _CoverageCard(coverage: coverage)),
                const SizedBox(width: Space.md),
                Expanded(child: _PeopleCard(people: data.people, onTap: onSplits)),
              ],
            ),
          ),
        SectionTitle(
          'Recent',
          action: TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ),
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
          child: data.txns.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.md),
                  child: Text('No payments yet.', style: t.bodyMedium?.copyWith(color: c.muted)),
                )
              : RowGroup(
                  indent: 52,
                  children: [
                    for (final tx in data.txns.take(5))
                      TxnRow(
                        tx,
                        onTap: () => showTxnSheet(
                          context,
                          tx,
                          details: details,
                          decisions: decisions,
                          splits: splits,
                          knownPeople: data.knownPeople,
                          entries: entries,
                          payees: payees,
                          payeeMemory: data.payees,
                          accounts: data.accounts,
                          trackedFrom: data.trackedFrom,
                          groups: data.groups,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// Overview's way into Ask (T18): a question about the owner's payments.
class AskCard extends StatelessWidget {
  const AskCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      key: const ValueKey('overview-ask'),
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      child: Row(
        children: [
          IconDisc(Icons.manage_search, color: c.accent),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ask about your money', style: t.titleSmall),
                const SizedBox(height: Space.xxs),
                Text(
                  '“Food last month”, “Top payees this year”',
                  style: t.bodySmall?.copyWith(color: c.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: c.muted),
        ],
      ),
    );
  }
}

class _SpendCard extends StatelessWidget {
  const _SpendCard({required this.data, this.budget, this.onBudget});
  final MoneySnapshot data;

  /// The monthly total budget, if set.
  final BudgetLine? budget;
  final VoidCallback? onBudget;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final pct = data.figures.changePercent;
    final byCat = data.spendByCategory;
    final catTotal = data.monthByCategory.all.totalMinor;
    return Surface(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Spent this month', style: labelStyle(context))),
            if (pct != null) _DeltaChip(pct: pct, against: monthName(DateTime(data.month.year, data.month.month - 1))),
          ]),
          const SizedBox(height: Space.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Amount(data.spentMinor, compact: true, style: heroAmountStyle(context)),
          ),
          // Spend counts the full payments; what people owe you back (all
          // open shares, not this month's) is a receivable, shown beside it
          // (decisions.md).
          if (owedToYou(data.people) case final owed when owed > 0) ...[
            const SizedBox(height: Space.xs),
            Row(
              children: [
                Icon(Icons.call_split, size: 14, color: c.positive),
                const SizedBox(width: Space.xs),
                Amount(owed, compact: true, credit: true, style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                Flexible(
                  child: Text(
                    ' owed to you, all time',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
              ],
            ),
          ],
          if (budget case final b?) ...[
            const SizedBox(height: Space.lg),
            InkWell(
              key: const ValueKey('overview-budget'),
              onTap: onBudget,
              borderRadius: BorderRadius.circular(Radii.tile),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BudgetBar(b.state),
                  const SizedBox(height: Space.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(child: BudgetSummary(b.state, style: t.bodyMedium)),
                      const SizedBox(width: Space.sm),
                      Text('of ', style: t.bodySmall?.copyWith(color: c.muted)),
                      Amount(b.budget.limitMinor, compact: true, style: t.bodySmall?.copyWith(color: c.muted)),
                    ],
                  ),
                ],
              ),
            ),
          ] else if (onBudget != null) ...[
            const SizedBox(height: Space.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('overview-set-budget'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.only(right: Space.sm),
                ),
                onPressed: onBudget,
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Set a budget'),
              ),
            ),
          ],
          const SizedBox(height: Space.xl),
          SizedBox(
            height: 56,
            child: CustomPaint(
              size: Size.infinite,
              painter: _DailyBars(
                data.dailySpendMinor,
                days: DateUtils.getDaysInMonth(data.month.year, data.month.month),
                color: c.accent,
                muted: c.chart,
                future: c.faint,
              ),
            ),
          ),
          if (catTotal > 0) ...[
            const SizedBox(height: Space.xl),
            Text('By category', style: labelStyle(context)),
            const SizedBox(height: Space.sm + 2),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: SizedBox(
                height: 8,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, e) in byCat.entries.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(flex: math.max(1, e.value * 1000 ~/ catTotal), child: ColoredBox(color: e.key.colorIn(context))),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.lg,
              runSpacing: Space.sm,
              children: [
                for (final e in byCat.entries.take(4))
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: e.key.colorIn(context), shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(e.key.label, style: t.bodySmall?.copyWith(color: c.muted)),
                    const SizedBox(width: 4),
                    Amount(e.value, compact: true, style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                  ]),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A small stat tile: a round icon, a muted label, the amount.
class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.minor,
    required this.color,
    this.credit = false,
  });
  final IconData icon;
  final String label;
  final int minor;

  /// The icon's colour.
  final Color color;
  final bool credit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Surface(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconDisc(icon, color: color, size: 32),
        const SizedBox(height: Space.md),
        Text(label, style: labelStyle(context)),
        const SizedBox(height: Space.xxs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Amount(
            minor,
            compact: true,
            credit: credit,
            style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ]),
    );
  }
}

/// Income minus spend this month (whole rupees as shown, so it adds up
/// with the figures beside it), signed ("+₹X" in the accent, "−₹X" in
/// the muted red). Named "Net this month" so it never reads like a
/// budget's "left" or "over" (decisions.md, T8).
class _NetTile extends StatelessWidget {
  const _NetTile({required this.netMinor});
  final int netMinor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final up = netMinor >= 0;
    final color = up ? c.muted : c.negative;
    return Surface(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconDisc(up ? Icons.savings_outlined : Icons.trending_down, color: color, size: 32),
        const SizedBox(height: Space.md),
        Text('Net this month', style: labelStyle(context)),
        const SizedBox(height: Space.xxs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Amount(
            netMinor,
            compact: true,
            signed: true,
            credit: up,
            style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: up ? null : c.negative),
          ),
        ),
      ]),
    );
  }
}

class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.pct, required this.against});
  final int pct;
  final String against;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final up = pct > 0;
    final (color, fill) = up ? (c.onNegativeSoft, c.negativeSoft) : (c.onAccentSoft, c.accentSoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(color: fill, shape: const StadiumBorder()),
      child: Text(
        '${up ? '↑' : '↓'} ${pct.abs()}% vs ${against.substring(0, 3)}',
        style: t.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600, fontFeatures: tabularFigures),
      ),
    );
  }
}

/// One rounded bar per day of the month: today in the accent, past days
/// grey; days not yet reached are dots.
class _DailyBars extends CustomPainter {
  _DailyBars(this.values, {required this.days, required this.color, required this.muted, required this.future});
  final List<int> values;
  final int days;
  final Color color;
  final Color muted;
  final Color future;

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.fold<int>(1, math.max);
    final slot = size.width / days;
    final w = math.max(2.0, slot * 0.56);
    for (var d = 0; d < days; d++) {
      final x = d * slot + (slot - w) / 2;
      if (d >= values.length) {
        canvas.drawCircle(Offset(x + w / 2, size.height - 2), 1.5, Paint()..color = future);
        continue;
      }
      final h = math.max(4.0, values[d] / maxV * size.height);
      final today = d == values.length - 1;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), Radius.circular(w / 2)),
        Paint()..color = today ? color : muted,
      );
    }
  }

  @override
  bool shouldRepaint(_DailyBars old) =>
      old.values != values || old.color != color || old.muted != muted || old.future != future;
}

class _ReviewNudge extends StatelessWidget {
  const _ReviewNudge({required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.md, Space.md),
      child: Row(children: [
        IconDisc(Icons.inbox_outlined, color: c.attention, size: 36),
        const SizedBox(width: Space.md),
        Expanded(child: Text('$count things to check', style: t.titleSmall)),
        Text('Review', style: t.labelLarge?.copyWith(color: c.accent)),
        Icon(Icons.chevron_right, color: c.accent),
      ]),
    );
  }
}

class _UpcomingTile extends StatelessWidget {
  const _UpcomingTile(this.c, {required this.now, this.onTap});
  final UpcomingCharge c;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final overdue = c.due != null && daysBetween(now, c.due!) < 0;
    return SizedBox(
      width: 156,
      child: Surface(
        radius: Radii.card - 4,
        padding: const EdgeInsets.all(Space.lg),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              switch (c.due) {
                final due? when overdue => 'Was due ${shortDate(due)}',
                final due? => 'Due ${shortDate(due)}',
                null => 'Seen ${shortDate(c.noticed!)}',
              },
              style: t.labelMedium?.copyWith(color: overdue ? colors.negative : colors.muted, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: Space.md),
            Text(c.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Amount(c.amountMinor, compact: true, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              switch (c.due) {
                final due? => '${_capital(relativeDay(due, now))} · ${c.via}',
                null => c.via,
              },
              style: t.labelSmall?.copyWith(color: colors.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverageCard extends StatelessWidget {
  const _CoverageCard({required this.coverage});
  final double coverage;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    final c = coverage;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Coverage', style: labelStyle(context)),
          const SizedBox(height: Space.md),
          Row(children: [
            SizedBox(
              width: 52,
              height: 52,
              child: CustomPaint(
                painter: _Ring(c, color: colors.accent, track: colors.chart),
                child: Center(
                  child: Text('${(c * 100).round()}%',
                      style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabularFigures)),
                ),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text('of statement rows captured', style: t.bodySmall?.copyWith(color: colors.muted)),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.value, {required this.color, required this.track});
  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(3), 0, math.pi * 2, false, p..color = track);
    canvas.drawArc(rect.deflate(3), -math.pi / 2, math.pi * 2 * value, false, p..color = color);
  }

  @override
  bool shouldRepaint(_Ring old) => old.value != value || old.color != color;
}

class _PeopleCard extends StatelessWidget {
  const _PeopleCard({required this.people, this.onTap});
  final List<PersonBalance> people;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final owed = owedToYou(people);
    final owe = youOwe(people);
    return Surface(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Splits', style: labelStyle(context)),
          const SizedBox(height: Space.sm),
          if (people.isEmpty)
            Text(splitsEmptyText, style: t.bodySmall?.copyWith(color: c.muted))
          else ...[
            Text('Owed to you', style: t.labelSmall?.copyWith(color: c.muted)),
            Amount(owed, compact: true, credit: true, style: t.titleMedium),
            const SizedBox(height: Space.sm),
            Text('You owe', style: t.labelSmall?.copyWith(color: c.muted)),
            Amount(owe, compact: true, style: t.titleMedium),
          ],
        ],
      ),
    );
  }
}
