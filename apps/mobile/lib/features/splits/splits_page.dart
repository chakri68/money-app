import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/money_view.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../overview/overview_page.dart' show splitsEmptyText;

/// Splits (spec §7): who owes whom. No data source yet (splits come from
/// itemised email receipts, P1), so the phone shows the empty state; the
/// preview shows sample balances.
class SplitsPage extends StatelessWidget {
  const SplitsPage({super.key, this.people = const []});
  final List<PersonBalance> people;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ListView(
      padding: pagePadding(context),
      children: [
        const PageHeader('Splits'),
        const SizedBox(height: Space.md),
        if (people.isEmpty)
          const StateCard(
            icon: Icons.call_split,
            tone: StateTone.muted,
            title: 'No splits yet',
            detail: '$splitsEmptyText Food and ride orders will be split from them.',
          )
        else
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: RowGroup(
              indent: 56,
              children: [
                for (final p in people)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _Initial(p.name, color: p.amountMinor > 0 ? c.accent : c.muted),
                    title: Text(p.name, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                    subtitle: Text(p.amountMinor >= 0 ? 'owes you' : 'you owe'),
                    trailing: Amount(p.amountMinor.abs(), credit: p.amountMinor > 0, style: t.titleMedium),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A person's initial on a round tint.
class _Initial extends StatelessWidget {
  const _Initial(this.name, {required this.color});
  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.of(context).tint(color)),
    child: Text(
      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
      style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color),
    ),
  );
}
