import 'package:material_ui/material_ui.dart';

import '../../app/controls.dart';
import '../../app/money_source.dart';
import '../../app/payee_memory.dart';
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// Settings' Hidden payees (tester feedback wave 2): payees whose payments
/// "Not a payment" hides, all or from a day on. Shown only when there are
/// some; opens [HiddenPayeesPage], where each can be shown again.
class HiddenPayeesSettingsSection extends StatelessWidget {
  const HiddenPayeesSettingsSection({super.key, required this.source, required this.payees});
  final MoneySource source;
  final PayeeActions payees;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: source,
    builder: (context, _) => FutureBuilder<MoneySnapshot>(
      future: source.load(),
      builder: (context, snap) {
        final hidden = snap.data?.hiddenPayees ?? const <HiddenPayee>[];
        if (hidden.isEmpty) return const SizedBox.shrink();
        final t = Theme.of(context).textTheme;
        final c = AppColors.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeading('Hidden payees'),
            Surface(
              key: const ValueKey('settings-hidden-payees'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => HiddenPayeesPage(source: source, payees: payees)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Marked not a payment', style: t.titleSmall),
                        const SizedBox(height: Space.xxs),
                        Text(
                          hidden.length == 1 ? '1 payee' : '${hidden.length} payees',
                          style: t.bodySmall?.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: c.muted),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// The hidden payees, each with what is hidden and "Show again".
class HiddenPayeesPage extends StatelessWidget {
  const HiddenPayeesPage({super.key, required this.source, required this.payees});
  final MoneySource source;
  final PayeeActions payees;

  static String _detail(HiddenPayee h) {
    final n = h.count == 1 ? '1 payment hidden' : '${h.count} payments hidden';
    if (h.all) return 'Every payment · $n';
    final f = h.from;
    return f == null ? n : 'From ${f.day}/${f.month}/${f.year} · $n';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return SettingsFrame(
      title: 'Hidden payees',
      children: [
        ListenableBuilder(
        listenable: source,
        builder: (context, _) => FutureBuilder<MoneySnapshot>(
          future: source.load(),
          builder: (context, snap) {
            final hidden = snap.data?.hiddenPayees ?? const <HiddenPayee>[];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                  child: Text(
                    "Payments to these payees don't show anywhere or count in your totals. "
                    'Show them again to bring their payments back.',
                    style: t.bodyMedium?.copyWith(color: c.muted),
                  ),
                ),
                const SizedBox(height: Space.lg),
                if (hidden.isEmpty && snap.hasData)
                  Text('Nothing hidden.', style: t.bodyMedium)
                else
                  GroupedRows(
                    children: [
                      for (final h in hidden)
                        ListRow(
                          key: ValueKey('hidden-${h.payee.key}'),
                          title: h.name,
                          subtitle: _detail(h),
                          trailing: TextButton(
                            key: ValueKey('hidden-show-${h.payee.key}'),
                            onPressed: () async {
                              try {
                                await payees.hidePayee(h.payee, hide: false);
                              } on Object catch (e) {
                                debugPrint('Payee not shown again: ${e.runtimeType}');
                              }
                            },
                            child: const Text('Show again'),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
        ),
      ],
    );
  }
}
