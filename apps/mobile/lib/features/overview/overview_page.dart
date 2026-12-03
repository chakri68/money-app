import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/money_view.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/txn_detail.dart';
import '../activity/txn_row.dart';
import '../activity/txn_sheet.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
String monthName(DateTime d) => _months[d.month - 1];
String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1].substring(0, 3)}';

/// Splits have no data source until email receipts are read.
const splitsEmptyText = 'Splits come with email receipts.';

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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final privacy = PrivacyMode.of(context);
    final header = PageHeader(
      monthName(data.month),
      overline: 'Overview',
      actions: [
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          header,
          const SizedBox(height: 16),
          StateCard(
            icon: Icons.receipt_long_outlined,
            title: 'No payments yet',
            detail:
                'Payments ${from == null ? '' : 'since ${shortDate(from)} '}show up here once your bank\'s '
                'messages are read. Import past messages or change the date in Settings.',
            action: onSettings == null
                ? null
                : OutlinedButton(onPressed: onSettings, child: const Text('Open Settings')),
          ),
        ],
      );
    }
    final coverage = data.coverage;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        header,
        const SizedBox(height: 12),
        _SpendCard(data: data),
        if (data.review.where((r) => r.kind != ReviewKind.held).isNotEmpty) ...[
          const SizedBox(height: 12),
          _ReviewNudge(count: data.review.where((r) => r.kind != ReviewKind.held).length, onTap: onReview),
        ],
        SectionTitle('Upcoming'),
        if (data.upcoming.isEmpty)
          Glass(child: Text('Nothing coming up that we know of.', style: t.bodyMedium))
        else
          SizedBox(
            height: 128,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: data.upcoming.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, i) => _UpcomingTile(data.upcoming[i]),
            ),
          ),
        const SizedBox(height: 12),
        // Coverage needs a statement: no card until there is one.
        if (coverage == null)
          _PeopleCard(people: data.people)
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _CoverageCard(coverage: coverage)),
                const SizedBox(width: 12),
                Expanded(child: _PeopleCard(people: data.people)),
              ],
            ),
          ),
        SectionTitle(
          'Recent',
          action: TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ),
        Glass(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: data.txns.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text('No payments yet.', style: t.bodyMedium),
                )
              : Column(
                  children: [
                    for (final tx in data.txns.take(5))
                      TxnRow(tx, onTap: () => showTxnSheet(context, tx, details: details, decisions: decisions)),
                  ],
                ),
        ),
      ],
    );
  }
}

class _SpendCard extends StatelessWidget {
  const _SpendCard({required this.data});
  final MoneySnapshot data;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final last = data.spentLastMonthMinor;
    final pct = last == null || last == 0 ? null : ((data.spentMinor - last) * 100 / last).round();
    final byCat = data.spendByCategory;
    final catTotal = byCat.values.fold(0, (a, b) => a + b);
    return Glass(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Spent this month', style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Amount(data.spentMinor,
                      compact: true, style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600, height: 1.1)),
                ),
              ),
              const SizedBox(width: 8),
              if (pct != null) _DeltaChip(pct: pct, against: monthName(DateTime(data.month.year, data.month.month - 1))),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 64,
            child: CustomPaint(
              size: Size.infinite,
              painter: _DailyBars(
                data.dailySpendMinor,
                days: DateUtils.getDaysInMonth(data.month.year, data.month.month),
                color: scheme.primary,
                muted: scheme.onSurface.withValues(alpha: 0.16),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (catTotal > 0) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final e in byCat.entries)
                    Expanded(flex: math.max(1, e.value * 1000 ~/ catTotal), child: ColoredBox(color: e.key.color)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final e in byCat.entries.take(4))
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: e.key.color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(e.key.label, style: t.bodySmall),
                    const SizedBox(width: 4),
                    Amount(e.value, compact: true, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ]),
              ],
            ),
          ],
          const Divider(height: 28),
          Row(children: [
            Expanded(child: _Figure(label: 'Income', minor: data.incomeMinor, credit: true)),
            Expanded(child: _LeftFigure(leftMinor: data.incomeMinor - data.spentMinor)),
          ]),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.minor, this.credit = false});
  final String label;
  final int minor;
  final bool credit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: t.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      Amount(minor, compact: true, credit: credit, style: t.titleMedium),
    ]);
  }
}

/// What is left of this month's income; when spending is past it, "Over by"
/// in the error colour (an [Amount] shows magnitudes only).
class _LeftFigure extends StatelessWidget {
  const _LeftFigure({required this.leftMinor});
  final int leftMinor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final over = leftMinor < 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        over ? 'Over by' : 'Left this month',
        style: t.labelMedium?.copyWith(color: over ? scheme.error : scheme.onSurfaceVariant),
      ),
      Amount(leftMinor.abs(), compact: true, style: t.titleMedium?.copyWith(color: over ? scheme.error : null)),
    ]);
  }
}

class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.pct, required this.against});
  final int pct;
  final String against;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final up = pct > 0;
    final color = up ? scheme.error : creditColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Text(
        '${up ? '↑' : '↓'} ${pct.abs()}% vs ${against.substring(0, 3)}',
        style: t.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// One rounded bar per day of the month; days not yet reached are dots.
class _DailyBars extends CustomPainter {
  _DailyBars(this.values, {required this.days, required this.color, required this.muted});
  final List<int> values;
  final int days;
  final Color color;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.fold<int>(1, math.max);
    final slot = size.width / days;
    final w = math.max(2.0, slot * 0.56);
    for (var d = 0; d < days; d++) {
      final x = d * slot + (slot - w) / 2;
      if (d >= values.length) {
        canvas.drawCircle(Offset(x + w / 2, size.height - 2), 1.5, Paint()..color = muted);
        continue;
      }
      final h = math.max(3.0, values[d] / maxV * size.height);
      final today = d == values.length - 1;
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: today ? [color, color] : [color.withValues(alpha: 0.75), color.withValues(alpha: 0.3)],
        ).createShader(Rect.fromLTWH(x, size.height - h, w, h));
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), Radius.circular(w / 2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DailyBars old) => old.values != values || old.color != color;
}

class _ReviewNudge extends StatelessWidget {
  const _ReviewNudge({required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        Icon(Icons.inbox_outlined, color: scheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text('$count things to check', style: t.bodyMedium)),
        Text('Review', style: t.labelLarge?.copyWith(color: scheme.primary)),
        Icon(Icons.chevron_right, color: scheme.primary),
      ]),
    );
  }
}

class _UpcomingTile extends StatelessWidget {
  const _UpcomingTile(this.c);
  final UpcomingCharge c;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 150,
      child: Glass(
        radius: 20,
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.due != null ? shortDate(c.due!) : 'Seen ${shortDate(c.noticed!)}', style: t.labelMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text(c.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            Amount(c.amountMinor, compact: true, style: t.titleMedium),
            Text(c.via, style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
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
    final scheme = Theme.of(context).colorScheme;
    final c = coverage;
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Coverage', style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 10),
          Row(children: [
            SizedBox(
              width: 52,
              height: 52,
              child: CustomPaint(
                painter: _Ring(c, color: scheme.primary, track: scheme.onSurface.withValues(alpha: 0.1)),
                child: Center(
                  child: Text('${(c * 100).round()}%',
                      style: t.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text('of statement rows captured', style: t.bodySmall),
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
  const _PeopleCard({required this.people});
  final List<PersonBalance> people;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final owed = people.where((p) => p.amountMinor > 0).fold(0, (a, p) => a + p.amountMinor);
    final owe = people.where((p) => p.amountMinor < 0).fold(0, (a, p) => a - p.amountMinor);
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Splits', style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          if (people.isEmpty)
            Text(splitsEmptyText, style: t.bodySmall)
          else ...[
            Text('Owed to you', style: t.labelSmall),
            Amount(owed, compact: true, credit: true, style: t.titleMedium),
            const SizedBox(height: 4),
            Text('You owe', style: t.labelSmall),
            Amount(owe, compact: true, style: t.titleMedium),
          ],
        ],
      ),
    );
  }
}
