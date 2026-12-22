import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:material_ui/material_ui.dart';

import 'package:money_domain/money_domain.dart' show formatInr;

import '../../app/amount.dart';
import '../../app/budgets.dart';
import '../../app/card_bills.dart';
import '../../app/controls.dart';
import '../../app/insights.dart' show daysBetween;
import '../../app/entry_actions.dart';
import '../../app/receipts.dart';
import '../../app/model_nudge.dart' show ModelNudge;
import '../../app/money_view.dart';
import '../../app/motion.dart';
import '../../app/payee_memory.dart';
import '../../app/review_actions.dart';
import '../../app/reminders.dart' show Reminders;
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
import '../setup/model_nudge_sheet.dart' show ModelNudgeCard;
import '../../app/share.dart' show StudioSiteOpener;
import '../../app/studio.dart';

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
    RoundIconButton(tooltip: 'Settings', icon: Icons.settings_outlined, onPressed: onSettings);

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
    this.receipts,
    this.payees,
    this.now,
    this.onBudget,
    this.onSubscriptions,
    this.onBill,
    this.onAsk,
    this.studio,
    this.reminders,
    this.modelNudge,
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

  /// "Split on WhatsApp" on a payment's sheet (F6); null: not offered.
  final Reminders? reminders;

  /// Opens the Splits tab (the Splits card).
  final VoidCallback? onSplits;

  /// Adding a payment by hand ("+"), and editing payments from their sheet.
  final EntryActions? entries;

  /// Receipts on a payment's sheet (T19).
  final ReceiptActions? receipts;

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

  /// Opens the studio's site from the sign-off at the end; null: the
  /// sign-off is not a link (tests).
  final StudioSiteOpener? studio;

  /// The card offering the local model until one is installed (capture
  /// builds); null: no card.
  final ModelNudge? modelNudge;

  void _add(BuildContext context) => showEntrySheet(
    context,
    actions: entries!,
    accounts: data.accounts,
    trackedFrom: data.trackedFrom,
    payees: data.payees,
    lastAccount: data.lastEntryAccount,
    now: now == null ? null : () => now!,
  );

  Widget _txnRow(BuildContext context, Txn tx) => TxnRow(
    tx,
    onTap: () => showTxnSheet(
      context,
      tx,
      details: details,
      decisions: decisions,
      splits: splits,
      knownPeople: data.knownPeople,
      entries: entries,
      receipts: receipts,
      payees: payees,
      payeeMemory: data.payees,
      accounts: data.accounts,
      trackedFrom: data.trackedFrom,
      groups: data.groups,
      reminders: reminders,
      payments: data.txns,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final privacy = PrivacyMode.of(context);
    // The wordmark and round actions; the month is the period pill below.
    final header = _Header(
      actions: [
        if (entries != null) addPaymentButton(() => _add(context)),
        if (privacy != null)
          RoundIconButton(
            tooltip: privacy.value ? 'Show amounts' : 'Hide amounts',
            icon: privacy.value ? Icons.visibility_off_outlined : Icons.visibility_outlined,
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
          const SizedBox(height: Space.xxl),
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
          if (modelNudge case final nudge?) ModelNudgeCard(nudge: nudge, top: Space.lg),
        ],
      );
    }
    final coverage = data.coverage;
    final c = AppColors.of(context);
    final budgets = budgetLinesOf(data);
    final total = totalBudgetOf(budgets);
    final categoryBudgets = categoryBudgetsOf(budgets);
    final toLookAt = data.review.where(toCheck).length;
    // Renewals by their expected date (insights' recurrences, as saved),
    // then the reminders the ledger noticed.
    final upcoming = upcomingOf(data);
    // Pull on past the sign-off at the end: the studio's finale.
    return StudioFinale(
      child: ListView(
        padding: pagePadding(context),
        children: [
          header,
          const SizedBox(height: Space.xxl),
          _SpendSummary(data: data),
          // The overall budget as the pear card; none set: no card (never a
          // fake one), only the way to set one.
          if (total case final b?) ...[
            const SizedBox(height: Space.xxl),
            BudgetHeroCard(b, onTap: onBudget),
          ] else if (onBudget != null) ...[
            const SizedBox(height: Space.md),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('overview-set-budget'),
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                onPressed: onBudget,
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Set a budget'),
              ),
            ),
          ],
          if (onAsk != null) ...[
            const SizedBox(height: Space.xxl),
            AskCard(onTap: onAsk!),
          ],
          // Nothing to look at: no card ("all caught up" is not news here).
          if (toLookAt > 0) ...[
            SizedBox(height: onAsk != null ? Space.md : Space.xxl),
            _ReviewNudge(count: toLookAt, onTap: onReview),
          ],
          // Until a model is installed, or the card is closed.
          if (modelNudge case final nudge?)
            ModelNudgeCard(nudge: nudge, top: onAsk != null || toLookAt > 0 ? Space.md : Space.xxl),
          SectionHeading(
            'Recent',
            action: TextButton(key: const ValueKey('overview-see-all'), onPressed: onSeeAll, child: const Text('See all')),
          ),
          if (data.txns.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: Space.md),
              child: Text('No payments yet.', style: t.bodyMedium?.copyWith(color: c.muted)),
            )
          else
            for (final tx in data.txns.take(5)) _txnRow(context, tx),
          if (categoryBudgets.isNotEmpty) ...[
            SectionHeading(
              'Budgets',
              action: onBudget == null ? null : TextButton(onPressed: onBudget, child: const Text('Edit')),
            ),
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
          if (data.monthByCategory.all.totalMinor > 0) ...[
            const SectionHeading('By category'),
            _CategoryBreakdown(data: data),
          ],
          const SectionHeading('This month'),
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
          SectionHeading(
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xs),
              child: Text('Nothing coming up that we know of.', style: t.bodyMedium?.copyWith(color: c.muted)),
            )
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
          const SectionHeading('People and coverage'),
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
          StudioSignOff(opener: studio),
        ],
      ),
    );
  }
}

/// Overview's top row: the `money.` wordmark and round actions.
class _Header extends StatelessWidget {
  const _Header({required this.actions});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: Space.xs),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            label: 'money, Overview',
            child: ExcludeSemantics(child: Text('money.', style: wordmarkStyle(context))),
          ),
        ),
        ...actions,
      ],
    ),
  );
}

/// Overview's way into Ask (T18): a pill "Ask your money…" with the
/// model's lavender mark.
class AskCard extends StatelessWidget {
  const AskCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Material(
      key: const ValueKey('overview-ask'),
      color: c.card,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
          child: Row(
            children: [
              const IntelligenceMark(),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  'Ask your money…',
                  style: t.bodyLarge?.copyWith(color: c.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Spent this month" with the period pill, the hero figure, the like-for-
/// like comparison in words, what people owe you, and the daily bars.
class _SpendSummary extends StatelessWidget {
  const _SpendSummary({required this.data});
  final MoneySnapshot data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final pct = data.figures.changePercent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text('Spent this month', style: t.bodyMedium?.copyWith(color: c.muted))),
            // The period as a label: there is no period picker (yet).
            Container(
              key: const ValueKey('overview-period'),
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.tight),
              decoration: ShapeDecoration(color: c.card, shape: const StadiumBorder()),
              child: Text(monthName(data.month), style: t.bodySmall),
            ),
          ]),
          const SizedBox(height: Space.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Amount(data.spentMinor, compact: true, style: heroAmountStyle(context, size: 46)),
          ),
          if (pct != null) ...[
            const SizedBox(height: Space.xxs),
            ComparisonLine(pct: pct, against: monthName(DateTime(data.month.year, data.month.month - 1))),
          ],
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
          const SizedBox(height: Space.xl),
          DailyChart(values: data.dailySpendMinor, month: data.month),
        ],
      ),
    );
  }
}

/// Spend against last month to the same day, in words: "↘ 26% less than
/// this time in October" in `positive`; spending more is not an error, so
/// "↗ 8% more …" stays muted (guide §4).
class ComparisonLine extends StatelessWidget {
  const ComparisonLine({super.key, required this.pct, required this.against});
  final int pct;

  /// Last month's name.
  final String against;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    // Rounded to a whole percent: 0 is "about" the same, not equal.
    final (said, color) = switch (pct) {
      < 0 => ('${-pct}% less than this time in $against', c.positive),
      > 0 => ('$pct% more than this time in $against', c.muted),
      _ => ('About the same as this time in $against', c.muted),
    };
    final arrow = switch (pct) {
      < 0 => '↘ ',
      > 0 => '↗ ',
      _ => '',
    };
    // Read without the arrow ("south east arrow …").
    return Semantics(
      label: said,
      child: ExcludeSemantics(
        child: Text(
          '$arrow$said',
          key: const ValueKey('overview-compare'),
          style: t.bodyMedium?.copyWith(color: color, fontFeatures: tabularFigures),
        ),
      ),
    );
  }
}

/// Where Overview's daily bars sit: [days] slots (the month's days, at least
/// 14) across [width], so bars keep their width and place all month and
/// day 1 is one narrow bar at the left. Slot `d` starts at `d * (bar + gap)`.
({double bar, double gap}) dailyBarLayout(int days, double width) {
  final slots = math.max(days, 14);
  final gap = math.min(Space.tight, width / slots / 4);
  return (bar: (width - gap * (slots - 1)) / slots, gap: gap);
}

/// Each value as a share of the highest (0..1); all zero: zeros.
List<double> _shares(List<int> values) {
  final top = values.fold<int>(0, math.max);
  return [for (final v in values) top <= 0 ? 0.0 : v / top];
}

/// One rounded bar per day so far this month (today's in the accent, the
/// rest quiet) in the month's day slots, with the first day, the middle and
/// today under their bars. Bar heights move to new data over [Motion.data],
/// from wherever they are drawn. Screen readers get the range, the highest
/// day and today (amounts only when privacy mode is off).
class DailyChart extends StatefulWidget {
  const DailyChart({super.key, required this.values, required this.month, this.height = Sizes.chart});
  final List<int> values;
  final DateTime month;
  final double height;

  @override
  State<DailyChart> createState() => _DailyChartState();
}

class _DailyChartState extends State<DailyChart> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, value: 1);
  List<double> _from = const [];
  late List<double> _to = _shares(widget.values);

  /// The heights drawn now (shares of the chart's height).
  List<double> _current() {
    final t = Motion.move.transform(_move.value);
    return [
      for (var d = 0; d < _to.length; d++) lerpDouble(d < _from.length ? _from[d] : 0, _to[d], t)!,
    ];
  }

  @override
  void didUpdateWidget(DailyChart old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.values, widget.values)) {
      // From what is on screen, also mid-animation.
      _from = _current();
      _to = _shares(widget.values);
      _move
        ..duration = Motion.of(context, Motion.data)
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  String _semantics(BuildContext context) {
    final v = widget.values;
    final name = monthName(widget.month);
    final n = v.length;
    if (n == 0) return 'Spend per day: no days yet this month';
    final hidden = PrivacyMode.of(context)?.value ?? false;
    String money(int minor) => formatInr(minor).replaceFirst(RegExp(r'\.\d\d$'), '');
    final range = n == 1 ? '1 $name' : '1 to $n $name';
    final top = v.fold<int>(0, math.max);
    if (top <= 0) return 'Spend per day, $range: nothing spent yet';
    final topDay = v.indexOf(top) + 1;
    return [
      'Spend per day, $range',
      hidden ? 'Highest on $topDay $name' : 'Highest on $topDay $name, ${money(top)}',
      if (!hidden) 'Today ${money(v.last)}',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final n = widget.values.length;
    final label = t.labelSmall!.copyWith(color: c.muted, fontWeight: FontWeight.w400);
    final scaler = MediaQuery.textScalerOf(context);
    final measure = TextPainter(
      text: TextSpan(text: '1', style: label),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final labelHeight = measure.height;
    measure.dispose();
    final short = monthName(widget.month).substring(0, 3);
    return Semantics(
      label: _semantics(context),
      child: ExcludeSemantics(
        child: SizedBox(
          height: widget.height + Space.sm + labelHeight,
          // Its own layer: the bars' animation repaints only the chart.
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _move,
              builder: (context, _) => CustomPaint(
                size: Size.infinite,
                painter: DailyBarsPainter(
                  _current(),
                  days: DateUtils.getDaysInMonth(widget.month.year, widget.month.month),
                  chartHeight: widget.height,
                  color: c.accent,
                  muted: c.chart,
                  labels: [
                    if (n >= 1) (0, '1 $short'),
                    if (n >= 3) ((n - 1) ~/ 2, '${(n + 1) ~/ 2}'),
                    if (n >= 2) (n - 1, '$n'),
                  ],
                  labelStyle: label,
                  scaler: scaler,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The bars ([dailyBarLayout]; rounded, [Radii.bar]), today's (the last) in
/// [color], and each label centred under its bar, kept inside the chart; a
/// label that would touch the one before it is left out.
class DailyBarsPainter extends CustomPainter {
  @visibleForTesting
  DailyBarsPainter(
    this.heights, {
    required this.days,
    required this.chartHeight,
    required this.color,
    required this.muted,
    required this.labels,
    required this.labelStyle,
    required this.scaler,
  });

  /// Shares of [chartHeight], one per day so far.
  final List<double> heights;
  final int days;
  final double chartHeight;
  final Color color;
  final Color muted;
  final List<(int, String)> labels;
  final TextStyle labelStyle;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final n = heights.length;
    if (n == 0) return;
    final (:bar, :gap) = dailyBarLayout(days, size.width);
    final r = Radius.circular(math.min(Radii.bar, bar / 2));
    double centre(int d) => d * (bar + gap) + bar / 2;
    for (var d = 0; d < n; d++) {
      final h = math.max(Space.xs, heights[d] * chartHeight);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(d * (bar + gap), chartHeight - h, bar, h), r),
        Paint()..color = d == n - 1 ? color : muted,
      );
    }
    var right = double.negativeInfinity;
    for (final (d, text) in labels) {
      final p = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      // The first label starts at the left edge, the others centre on their bar.
      final x = (d == 0 ? 0.0 : centre(d) - p.width / 2).clamp(0.0, math.max(0.0, size.width - p.width)).toDouble();
      if (x < right + Space.sm) {
        p.dispose();
        continue;
      }
      p.paint(canvas, Offset(x, chartHeight + Space.sm));
      right = x + p.width;
      p.dispose();
    }
  }

  @override
  bool shouldRepaint(DailyBarsPainter old) =>
      !listEquals(old.heights, heights) ||
      old.days != days ||
      old.color != color ||
      old.muted != muted ||
      old.labelStyle != labelStyle ||
      old.scaler != scaler;
}

/// Where this month's spend went: a stacked bar and the top categories.
class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({required this.data});
  final MoneySnapshot data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final byCat = data.spendByCategory;
    final catTotal = data.monthByCategory.all.totalMinor;
    return Surface(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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

/// "N things to look at" with the lavender Review chip; Overview shows it
/// only when there is something.
class _ReviewNudge extends StatelessWidget {
  const _ReviewNudge({required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Material(
      key: const ValueKey('overview-review'),
      color: c.card,
      borderRadius: BorderRadius.circular(Radii.row),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Row(children: [
            Expanded(child: Text('$count ${count == 1 ? 'thing' : 'things'} to look at', style: t.bodyLarge)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.xs),
              decoration: ShapeDecoration(color: c.intelligence, shape: const StadiumBorder()),
              child: Text('Review', style: t.labelMedium?.copyWith(color: c.onIntelligence, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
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
