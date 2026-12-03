import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/money_view.dart';
import '../../app/snapshot.dart';

/// Review (spec §7): things that need a person, designed to be cleared in
/// one sitting. Held-back items are shown apart: nothing to do there.
/// Read-only without [onCheck] (settling items comes later).
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.items, this.onCheck});
  final List<ReviewItem> items;
  final ValueChanged<ReviewItem>? onCheck;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final todo = items.where((i) => i.kind != ReviewKind.held).toList();
    final held = items.where((i) => i.kind == ReviewKind.held).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Text(
          'Review',
          style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          todo.isEmpty
              ? 'All clear.'
              : '${todo.length} to check · about ${todo.length * 10} s in all',
          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const StateCard(
            icon: Icons.inbox_outlined,
            title: 'Nothing to check',
            detail: 'Payments the app is unsure about wait here for you.',
          ),
        for (final i in todo) ...[
          _ReviewCard(i, onCheck: onCheck == null ? null : () => onCheck!(i)),
          const SizedBox(height: 10),
        ],
        if (held.isNotEmpty) ...[
          const SectionTitle('Held back, no action needed'),
          for (final i in held) ...[_ReviewCard(i), const SizedBox(height: 10)],
        ],
      ],
    );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.item, {this.onCheck});
  final ReviewItem item;
  final VoidCallback? onCheck;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (item.kind) {
      ReviewKind.check => (Icons.help_outline, scheme.tertiary),
      ReviewKind.format => (Icons.auto_awesome, scheme.primary),
      ReviewKind.held => (Icons.schedule, scheme.onSurfaceVariant),
    };
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(item.title, style: t.titleSmall)),
              if (item.amountMinor != null)
                Amount(item.amountMinor!, style: t.titleSmall),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            item.detail,
            style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (item.kind != ReviewKind.held && onCheck != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FilledButton.tonal(
                  onPressed: onCheck,
                  child: const Text('Check'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
