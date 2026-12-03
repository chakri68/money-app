import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Category badge: the category icon on a round soft tint of its colour.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = 40});
  final Category category;
  final double size;

  @override
  Widget build(BuildContext context) => IconDisc(category.icon, color: category.colorIn(context), size: size);
}

/// One transaction in a list. Plain: it sits on a [Surface]. A split one
/// shows the split chip (how many people share it, you included).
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
      hhmm(txn.at),
      // A friend's payment that settled their split (T13): still income.
      if (txn.payback case final p?) 'Paid back · ${p.about}',
      ?txn.account,
      if (txn.transfer) 'Card bill',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            CategoryBadge(txn.category),
            const SizedBox(width: Space.md),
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
                  const SizedBox(height: 2),
                  Row(children: [
                    Flexible(
                      child: Text(meta,
                          style: t.bodySmall?.copyWith(color: c.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (txn.splitWith.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Semantics(
                        label: 'Split with ${txn.splitWith.length} people',
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.call_split, size: 14, color: c.accent),
                              Text(' ${txn.splitWith.length + 1}', style: t.labelSmall?.copyWith(color: c.accent)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (txn.transfer)
                  // Neither spend nor income: neutral, "⇄" (T11 review M6).
                  Semantics(
                    label: 'Card bill payment, not counted as spend',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('⇄ ', style: rowAmountStyle(context).copyWith(color: c.muted)),
                        Amount(txn.amountMinor, style: rowAmountStyle(context)),
                      ],
                    ),
                  )
                else
                  Amount(
                    txn.amountMinor,
                    credit: txn.credit,
                    signed: txn.credit,
                    style: rowAmountStyle(context),
                  ),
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
      const SizedBox(width: 3),
      Text(label, style: t.labelSmall?.copyWith(color: muted)),
    ]);
  }
}
