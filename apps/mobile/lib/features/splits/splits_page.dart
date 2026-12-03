import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/money_view.dart';
import '../../app/snapshot.dart';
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        const PageHeader('Splits'),
        const SizedBox(height: 12),
        if (people.isEmpty)
          const StateCard(
            icon: Icons.call_split,
            title: 'No splits yet',
            detail: '$splitsEmptyText Food and ride orders will be split from them.',
          )
        else
          Glass(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(
              children: [
                for (final p in people)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.name),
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
