import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/snapshot.dart';
import '../../app/theme.dart';

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Category badge: the category icon on a rounded square tinted with its
/// colour (radius [Radii.avatar] at [Sizes.avatar], scaled with [size]).
/// "Other" has no telling icon: with [initial] (a payee's first letter) it
/// shows that instead.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = Sizes.avatar, this.initial});
  final Category category;
  final double size;

  /// Shown for [Category.other] instead of its "…" icon.
  final String? initial;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = category.colorIn(context);
    final letter = category == Category.other ? initial : null;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.tint(color),
        borderRadius: BorderRadius.circular(Radii.avatar * size / Sizes.avatar),
      ),
      child: letter == null
          ? Icon(category.icon, size: size * 0.48, color: color)
          : ExcludeSemantics(
              child: Text(
                letter,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: size * 0.4,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
    );
  }
}

/// The first letter of [name], upper case, for a badge (empty: null).
String? initialOf(String name) {
  final t = name.trim();
  return t.isEmpty ? null : t.characters.first.toUpperCase();
}

/// One transaction in a list (Activity, Overview's Recent, Ask), straight on
/// the page: the category badge, the payee, "category · time · account"
/// with its markers (split count, a note, how it was read), and the amount. Credits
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
    // What it is and when first, then the markers (split, how it was read),
    // then the details a long line may cut: a payback's note, the account.
    final lead = '${txn.transfer ? txn.transferKind : txn.category.label} · ${hhmm(txn.at)}';
    final tail = [
      // A friend's payment that settled their split (T13): still income.
      if (txn.payback case final p?) 'Paid back · ${p.about}',
      ?txn.account,
    ].join(' · ');
    // At large text the line may wrap so the markers are never cut.
    final lines = MediaQuery.textScalerOf(context).scale(1) >= 1.3 ? 3 : 1;
    final secondary = t.bodySmall?.copyWith(color: c.muted);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            CategoryBadge(txn.category, initial: initialOf(txn.title)),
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
                  const SizedBox(height: Space.xxs),
                  // The lead and markers first, so an ellipsis cuts the
                  // account, never the split count or "AI".
                  Text.rich(
                    TextSpan(
                      style: secondary,
                      children: [
                        TextSpan(text: lead),
                        if (txn.splitWith.isNotEmpty) ...[
                          const TextSpan(text: '  '),
                          _icon(Icons.call_split, c.muted),
                          TextSpan(
                            text: ' ${txn.splitWith.length + 1}',
                            semanticsLabel: ', split with ${txn.splitWith.length} people',
                          ),
                        ],
                        // The owner wrote a note (F5): a mark only, never its text.
                        if (txn.note != null) ...[
                          const TextSpan(text: '  '),
                          _icon(Icons.notes, c.muted),
                          const TextSpan(text: '\u200b', semanticsLabel: ', has a note'),
                        ],
                        if (txn.source != TxnSource.rule) ...[
                          const TextSpan(text: '  '),
                          _icon(_sourceOf(txn.source).$1, c.muted),
                          TextSpan(text: ' ${_sourceOf(txn.source).$2}'),
                        ],
                        if (tail.isNotEmpty) TextSpan(text: ' · $tail'),
                      ],
                    ),
                    maxLines: lines,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            if (txn.transfer)
              // Neither spend nor income: muted, "⇄" (T11 review M6).
              Semantics(
                label: '${txn.transferKind}, not counted as spend or income',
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

/// A small icon inline in a row's second line.
InlineSpan _icon(IconData icon, Color color) => WidgetSpan(
  alignment: PlaceholderAlignment.middle,
  child: ExcludeSemantics(child: Icon(icon, size: Sizes.markIcon - 2, color: color)),
);

/// How a payment was read, quietly at the end of its row's second line.
(IconData, String) _sourceOf(TxnSource source) => switch (source) {
  TxnSource.ai => (Icons.auto_awesome, 'AI'),
  TxnSource.manual => (Icons.edit, 'Manual'),
  TxnSource.statement => (Icons.description_outlined, 'Statement'),
  TxnSource.rule => (Icons.check, 'Format'),
  TxnSource.parser => (Icons.text_snippet_outlined, 'Parser'),
};
