import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/budgets.dart';
import '../../app/insights.dart';
import '../../app/theme.dart';

/// A budget's colour: the accent on track, amber when near, the muted red
/// when over.
Color budgetColor(BuildContext context, BudgetState s) {
  final c = AppColors.of(context);
  return switch (toneOf(s)) {
    BudgetTone.onTrack => c.accent,
    BudgetTone.near => c.attention,
    BudgetTone.over => c.negative,
  };
}

/// A thin progress bar of spend against the limit, with a tick where an
/// even pace would be by the end of today.
class BudgetBar extends StatelessWidget {
  const BudgetBar(this.state, {super.key, this.height = 6, this.marker = true});
  final BudgetState state;
  final double height;

  /// Show the "where today should be" tick.
  final bool marker;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = state;
    final fill = (s.spentMinor / s.limitMinor).clamp(0.0, 1.0);
    final pace = (s.onPaceMinor / s.limitMinor).clamp(0.0, 1.0);
    return Semantics(
      label: '${(s.spentMinor * 100 ~/ s.limitMinor)}% of the budget used',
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
                  decoration: BoxDecoration(color: c.chart, borderRadius: BorderRadius.circular(Radii.pill)),
                ),
                Container(
                  width: w * fill,
                  height: height,
                  decoration: BoxDecoration(
                    color: budgetColor(context, s),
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
                      decoration: BoxDecoration(color: c.text, borderRadius: BorderRadius.circular(Radii.pill)),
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
    InlineSpan amount(int minor, {Color? color}) => WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Amount(minor, compact: true, style: base.copyWith(fontWeight: FontWeight.w600, color: color)),
    );
    final muted = base.copyWith(color: c.muted);
    final List<InlineSpan> spans;
    if (s.over) {
      spans = [amount(-s.leftMinor, color: c.negative), TextSpan(text: ' over', style: base.copyWith(color: c.negative))];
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
