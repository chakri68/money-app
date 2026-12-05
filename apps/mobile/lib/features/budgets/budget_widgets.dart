import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/budgets.dart';
import '../../app/insights.dart';
import '../../app/theme.dart';

/// A budget's colour, a status (guide §4): `positive` on track, amber when
/// near, the muted red when over (UI-2: on track was the accent).
Color budgetColor(BuildContext context, BudgetState s) {
  final c = AppColors.of(context);
  return switch (toneOf(s)) {
    BudgetTone.onTrack => c.positive,
    BudgetTone.near => c.attention,
    BudgetTone.over => c.negative,
  };
}

/// A thin progress bar of spend against the limit, with a tick where an
/// even pace would be by the end of today.
class BudgetBar extends StatelessWidget {
  const BudgetBar(
    this.state, {
    super.key,
    this.height = 6,
    this.marker = true,
    this.fill,
    this.track,
    this.markerColor,
  });
  final BudgetState state;
  final double height;

  /// Colours on a coloured card (the pear budget card); default: the
  /// budget's status colour on [AppColors.chart], a text-colour tick.
  final Color? fill;
  final Color? track;
  final Color? markerColor;

  /// Show the "where today should be" tick.
  final bool marker;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = state;
    final used = (s.spentMinor / s.limitMinor).clamp(0.0, 1.0);
    final pace = (s.onPaceMinor / s.limitMinor).clamp(0.0, 1.0);
    return Semantics(
      // The percent of the figures on screen (insights, as the cards say it).
      label: '${s.shown.usedPercent}% of the budget used',
      child: SizedBox(
        height: height + (marker ? Space.xs * 2 : 0),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            return Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: height,
                  decoration: BoxDecoration(color: track ?? c.chart, borderRadius: BorderRadius.circular(Radii.pill)),
                ),
                Container(
                  width: w * used,
                  height: height,
                  decoration: BoxDecoration(
                    color: fill ?? budgetColor(context, s),
                    borderRadius: BorderRadius.circular(Radii.pill),
                  ),
                ),
                if (marker && pace > 0 && pace < 1)
                  Positioned(
                    left: (w * pace - 1).clamp(0.0, w - 2),
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        color: markerColor ?? c.text,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "₹X left · ₹Y/day for N days", or "₹Z over" in the muted red (insights'
/// whole-rupee figures, [BudgetState.shown]; amounts blur in privacy mode).
class BudgetSummary extends StatelessWidget {
  const BudgetSummary(this.state, {super.key, this.style});
  final BudgetState state;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final base = style ?? Theme.of(context).textTheme.bodyMedium!;
    // Whole-rupee figures that add up with the spend shown above (insights).
    final s = state.shown;
    // The paragraph scales a WidgetSpan with the text size, so the amount
    // inside is not scaled again (it would be twice the size at large text).
    InlineSpan amount(int minor, {Color? color}) => WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: MediaQuery.withNoTextScaling(
        child: Amount(
          minor,
          compact: true,
          style: base.copyWith(fontWeight: FontWeight.w600, color: color),
        ),
      ),
    );
    final muted = base.copyWith(color: c.muted);
    final List<InlineSpan> spans;
    if (s.over) {
      spans = [
        amount(-s.leftMinor, color: c.negative),
        TextSpan(
          text: ' over',
          style: base.copyWith(color: c.negative),
        ),
      ];
    } else if (s.daysLeft <= 0) {
      spans = [amount(s.leftMinor), TextSpan(text: ' left', style: muted)];
    } else {
      spans = [
        amount(s.leftMinor),
        TextSpan(text: ' left · ', style: muted),
        amount(s.perDayMinor),
        TextSpan(text: s.daysLeft == 1 ? ' today' : '/day for ${s.daysLeft} days', style: muted),
      ];
    }
    return Text.rich(TextSpan(children: spans), maxLines: 2);
  }
}

/// "₹A of ₹B": spent of the limit.
class SpentOfLimit extends StatelessWidget {
  const SpentOfLimit(this.state, {super.key, this.style});
  final BudgetState state;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodySmall!;
    final muted = base.copyWith(color: AppColors.of(context).muted);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Amount(state.shown.spentMinor, compact: true, style: base.copyWith(fontWeight: FontWeight.w600)),
        Text(' of ', style: muted),
        Amount(state.shown.limitMinor, compact: true, style: muted),
      ],
    );
  }
}

/// A category budget as a row: its badge, name, "₹A of ₹B" and a bar.
class CategoryBudgetRow extends StatelessWidget {
  const CategoryBudgetRow(this.line, {super.key, this.onTap, this.badge});
  final BudgetLine line;
  final VoidCallback? onTap;

  /// The category's badge (from the screens' shared row widgets).
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cat = categoryOfBudget(line.budget);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            ?badge,
            if (badge != null) const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(cat?.label ?? 'All spending', style: t.titleSmall)),
                      SpentOfLimit(line.state),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  BudgetBar(line.state, height: 4),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The overall monthly budget on Overview: a pear card ([AppColors.brand])
/// with "Left to spend" and the limit, what is left large, an ink bar and
/// one line "₹A spent · N% used · ₹P/day for D days". Over the limit it
/// says so: "Over budget", "₹Z over", the bar full (insights' whole-rupee
/// figures, [BudgetState.shown]).
class BudgetHeroCard extends StatelessWidget {
  const BudgetHeroCard(this.line, {super.key, this.onTap});
  final BudgetLine line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final exact = line.state;
    final s = exact.shown;
    final ink = c.onBrand;
    final soft = t.bodyMedium?.copyWith(color: c.onBrandMuted);
    final small = t.bodySmall?.copyWith(color: ink);
    final big = t.headlineMedium?.copyWith(fontSize: 30, color: ink, letterSpacing: -0.8, fontFeatures: tabularFigures);
    final used = s.usedPercent;
    InlineSpan amount(int minor) => WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: MediaQuery.withNoTextScaling(
        child: Amount(minor, compact: true, style: small?.copyWith(fontWeight: FontWeight.w600)),
      ),
    );
    return Material(
      key: const ValueKey('overview-budget'),
      color: c.brand,
      borderRadius: BorderRadius.circular(Radii.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Wraps at large text rather than clipping.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: Space.xs,
                children: [
                  if (s.over)
                    // A status in colour as well as words (guide §4): a solid
                    // alert chip on the pear.
                    Container(
                      key: const ValueKey('overview-budget-over'),
                      padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xxs),
                      decoration: ShapeDecoration(color: c.brandAlert, shape: const StadiumBorder()),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning_amber_rounded, size: Sizes.markIcon, color: c.onBrandAlert),
                          const SizedBox(width: Space.xs),
                          Flexible(
                            child: Text(
                              'Over budget',
                              style: soft?.copyWith(color: c.onBrandAlert, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Text('Left to spend', style: soft),
                  Text.rich(
                    TextSpan(
                      style: soft,
                      children: [
                        const TextSpan(text: 'of '),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: MediaQuery.withNoTextScaling(child: Amount(s.limitMinor, compact: true, style: soft)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              if (s.over)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Amount(-s.leftMinor, compact: true, style: big),
                    Text(' over', style: big?.copyWith(fontSize: 20, letterSpacing: 0)),
                  ],
                )
              else
                Amount(s.leftMinor, compact: true, style: big),
              const SizedBox(height: Space.md),
              BudgetBar(
                exact,
                height: 8,
                fill: ink,
                track: ink.withValues(alpha: 0.15),
                // The tick shows on the ink fill (ahead of pace) or the track.
                markerColor: exact.aheadOfPace ? c.brand : ink,
              ),
              const SizedBox(height: Space.xs),
              Text.rich(
                TextSpan(
                  style: small,
                  children: [
                    amount(s.spentMinor),
                    TextSpan(text: ' spent · $used% used'),
                    if (!s.over && s.daysLeft > 1) ...[
                      const TextSpan(text: ' · '),
                      amount(s.perDayMinor),
                      TextSpan(text: '/day for ${s.daysLeft} days'),
                    ] else if (!s.over && s.daysLeft == 1)
                      const TextSpan(text: ' · last day')
                    else if (s.daysLeft > 0)
                      TextSpan(text: ' · ${s.daysLeft} ${s.daysLeft == 1 ? 'day' : 'days'} left'),
                  ],
                ),
                // Wraps at any text size: the per-day figure is never cut.
              ),
            ],
          ),
        ),
      ),
    );
  }
}
