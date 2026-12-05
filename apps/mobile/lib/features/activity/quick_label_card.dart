import 'package:material_ui/material_ui.dart';

import '../../app/prefs.dart' show QuickLabel;
import '../../app/quick_labels.dart' show labelNote;
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// A payment's quick labels on its sheet (T20). Not labelled: "What was
/// it?" and a chip per label in [options] (most used first; each with its
/// category's icon); [onPick] labels the payment. Labelled ([label]): what
/// the label means, and Undo ([onUndo]; null: not offered).
class QuickLabelCard extends StatelessWidget {
  const QuickLabelCard({super.key, this.label, this.options = const [], this.busy = false, this.onPick, this.onUndo});
  final TxnLabel? label;
  final List<QuickLabel> options;
  final bool busy;
  final ValueChanged<QuickLabel>? onPick;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final l = label;
    return Surface(
      key: const ValueKey('txn-quick-label'),
      level: SurfaceLevel.raised,
      radius: Radii.tile + 4,
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: Space.xxs),
                child: Icon(l == null ? Icons.sell_outlined : Icons.check_circle_outline, size: 20, color: c.accent),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l == null ? 'What was it?' : 'Labelled ${l.name}', style: t.titleSmall),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l == null ? 'A UPI payment to a person. A label names this payment only.' : labelNote(l),
                      style: t.bodySmall?.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
              if (l != null && onUndo != null) ...[
                const SizedBox(width: Space.sm),
                TextButton(
                  key: const ValueKey('txn-label-undo'),
                  onPressed: busy ? null : onUndo,
                  child: Text(l.remembered ? 'Forget' : 'Undo'),
                ),
              ],
            ],
          ),
          if (l == null && options.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final o in options)
                    ActionChip(
                      key: ValueKey('txn-label-${o.key}'),
                      avatar: Icon(o.category.icon, size: 18, color: o.category.colorIn(context)),
                      label: Text(o.name),
                      onPressed: busy || onPick == null ? null : () => onPick!(o),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
