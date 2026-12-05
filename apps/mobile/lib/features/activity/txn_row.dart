import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/snapshot.dart';
import '../../app/theme.dart';

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Category badge: the category icon on a rounded square tinted with its
/// colour (radius [Radii.avatar] at 44 px, scaled with [size]).
class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = 44});
  final Category category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = category.colorIn(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.tint(color),
        borderRadius: BorderRadius.circular(Radii.avatar * size / 44),
      ),
      child: Icon(category.icon, size: size * 0.48, color: color),
    );
  }
}

/// One transaction in a list (Activity, Overview's Recent, Ask), straight on
/// the page: the category badge, the payee, "category · time · account"
/// with its markers (split count, how it was read), and the amount. Credits
/// are `positive` with "+"; a card bill payment is neither spend nor income:
/// muted, with "⇄".
class TxnRow extends StatelessWidget {
  const TxnRow(this.txn, {super.key, this.onTap, this.onLongPress});
  final Txn txn;
  final VoidCallback? onTap;

  /// E.g. split the payment (Activity).
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final meta = [
      if (txn.transfer) 'Card bill' else txn.category.label,
      hhmm(txn.at),
      // A friend's payment that settled their split (T13): still income.
      if (txn.payback case final p?) 'Paid back · ${p.about}',
      ?txn.account,
    ].join(' · ');
    final secondary = t.bodySmall?.copyWith(color: c.muted);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            CategoryBadge(txn.category),
            const SizedBox(width: Space.md + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txn.title,
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: Space.xxs),
                  Row(children: [
                    Flexible(child: Text(meta, style: secondary, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    if (txn.splitWith.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Semantics(
                        label: 'Split with ${txn.splitWith.length} people',
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.call_split, size: 14, color: c.muted),
                              Text(' ${txn.splitWith.length + 1}', style: t.labelSmall?.copyWith(color: c.muted)),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (txn.source != TxnSource.rule) ...[
                      const SizedBox(width: 6),
                      _SourceTag(txn.source),
                    ],
                  ]),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            if (txn.transfer)
              // Neither spend nor income: muted, "⇄" (T11 review M6).
              Semantics(
                label: 'Card bill payment, not counted as spend',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('⇄ ', style: rowAmountStyle(context).copyWith(color: c.muted)),
                    Amount(txn.amountMinor, style: rowAmountStyle(context).copyWith(color: c.muted)),
                  ],
                ),
              )
            else
              Amount(txn.amountMinor, credit: txn.credit, signed: txn.credit, style: rowAmountStyle(context)),
          ],
        ),
      ),
    );
  }
}

/// How a payment was read, quietly at the end of its row's second line.
class _SourceTag extends StatelessWidget {
  const _SourceTag(this.source);
  final TxnSource source;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    final (icon, label) = switch (source) {
      TxnSource.ai => (Icons.auto_awesome, 'AI'),
      TxnSource.manual => (Icons.edit, 'Manual'),
      TxnSource.statement => (Icons.description_outlined, 'Statement'),
      TxnSource.rule => (Icons.check, 'Format'),
      TxnSource.parser => (Icons.text_snippet_outlined, 'Parser'),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 11, color: muted),
      const SizedBox(width: 2),
      Text(label, style: t.labelSmall?.copyWith(color: muted)),
    ]);
  }
}
