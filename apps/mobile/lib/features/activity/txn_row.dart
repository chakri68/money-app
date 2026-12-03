import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/snapshot.dart';

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Category badge: a soft tinted circle with the category icon.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = 40});
  final Category category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            category.color.withValues(alpha: dark ? 0.45 : 0.75),
            category.color.withValues(alpha: dark ? 0.18 : 0.35),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: dark ? 0.12 : 0.6)),
      ),
      child: Icon(category.icon, size: size * 0.48, color: dark ? Colors.white : const Color(0xFF1E231F)),
    );
  }
}

/// One transaction in a list. Plain (no blur): it sits inside a [Glass].
class TxnRow extends StatelessWidget {
  const TxnRow(this.txn, {super.key, this.onTap});
  final Txn txn;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final meta = [hhmm(txn.at), ?txn.account].join(' · ');
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            CategoryBadge(txn.category),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(txn.title, style: t.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Row(children: [
                    Flexible(
                      child: Text(meta,
                          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (txn.splitWith.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.call_split, size: 14, color: scheme.primary),
                      Text(' ${txn.splitWith.length + 1}', style: t.labelSmall?.copyWith(color: scheme.primary)),
                    ],
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Amount(txn.amountMinor, credit: txn.credit, signed: txn.credit, style: t.titleSmall),
                if (txn.source != TxnSource.rule) ...[
                  const SizedBox(height: 2),
                  _SourceTag(txn.source),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceTag extends StatelessWidget {
  const _SourceTag(this.source);
  final TxnSource source;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (icon, label) = switch (source) {
      TxnSource.ai => (Icons.auto_awesome, 'AI'),
      TxnSource.manual => (Icons.edit, 'Manual'),
      TxnSource.statement => (Icons.description_outlined, 'Statement'),
      TxnSource.rule => (Icons.check, 'Format'),
      TxnSource.parser => (Icons.text_snippet_outlined, 'Parser'),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 11, color: scheme.onSurfaceVariant),
      const SizedBox(width: 3),
      Text(label, style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
    ]);
  }
}
