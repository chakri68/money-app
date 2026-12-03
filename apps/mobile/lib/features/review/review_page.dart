import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/money_view.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../activity/txn_sheet.dart' show shortDateTime, showMessageSheet;

/// Review (spec §7): things that need a person, designed to be cleared in
/// one sitting. Held-back items are shown apart: nothing to do there.
///
/// With [actions], each item to check can be settled: **It's a payment**
/// (only when the message has an amount), **Same as** one of its candidate
/// payments, or **Not a payment**. Messages settled as not a payment are
/// listed under [settled] with Undo. Without [actions] the page is
/// read-only. [onCheck] opens an item elsewhere (e.g. a format to confirm).
/// With [messages], an item with an id has "Show message". Parser holds the
/// model has not read yet are listed apart ("Waiting for the model") and not
/// counted; they can be settled all the same.
class ReviewPage extends StatelessWidget {
  const ReviewPage({
    super.key,
    required this.items,
    this.settled = const [],
    this.actions,
    this.messages,
    this.onCheck,
  });
  final List<ReviewItem> items;
  final List<SettledItem> settled;
  final ReviewActions? actions;
  final MessageReader? messages;
  final ValueChanged<ReviewItem>? onCheck;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final count = items.where(toCheck).length;
    // Format items are listed with them but not counted (see toCheck).
    final todo = items.where((i) => toCheck(i) || i.kind == ReviewKind.format).toList();
    final waiting = items.where((i) => i.kind == ReviewKind.waiting).toList();
    final held = items.where((i) => i.kind == ReviewKind.held).toList();
    Widget card(ReviewItem i) => _ReviewCard(
      i,
      key: ValueKey('review-${i.id ?? i.title}'),
      actions: i.id != null && i.kind != ReviewKind.format ? actions : null,
      // A payment entered by hand has no message to show.
      messages: i.id == null || i.byHand ? null : messages,
      onCheck: onCheck == null ? null : () => onCheck!(i),
    );
    return ListView(
      padding: pagePadding(context),
      children: [
        const PageHeader('Review'),
        Padding(
          padding: const EdgeInsets.only(left: Space.xs),
          child: Text(
            count == 0 ? 'All clear.' : '$count to check · about ${count * 10} s in all',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
        const SizedBox(height: Space.lg),
        if (items.isEmpty)
          const StateCard(
            icon: Icons.inbox_outlined,
            title: 'Nothing to check',
            detail: 'Payments the app is unsure about wait here for you.',
          ),
        for (final i in todo) ...[card(i), const SizedBox(height: Space.md)],
        if (waiting.isNotEmpty) ...[
          const SectionTitle('Waiting for the model'),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.md),
            child: Text(
              'The basic parser could not read these. The model reads them on the charger and may settle '
              'them; you can settle them now.',
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ),
          for (final i in waiting) ...[card(i), const SizedBox(height: Space.md)],
        ],
        if (held.isNotEmpty) ...[
          const SectionTitle('Held back, no action needed'),
          // Show message and Not a payment only (no checked amount: nothing to post or match).
          for (final i in held) ...[card(i), const SizedBox(height: Space.md)],
        ],
        if (settled.isNotEmpty) ...[
          const SectionTitle('Not payments (settled by you)'),
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
            child: RowGroup(
              children: [for (final s in settled) _SettledRow(s, key: ValueKey('settled-${s.id}'), actions: actions)],
            ),
          ),
        ],
      ],
    );
  }
}

/// Runs [write] (a settle or undo) and tells the user how it went. No
/// content in logs: the error's type only.
Future<bool> _save(
  BuildContext context,
  Future<void> Function() write, {
  required String done,
  VoidCallback? undo,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await write();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(done),
        action: undo == null ? null : SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
    return true;
  } on Object catch (e) {
    debugPrint('Review write failed: ${e.runtimeType}');
    messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save. Try again.")));
    return false;
  }
}

class _ReviewCard extends StatefulWidget {
  const _ReviewCard(this.item, {super.key, this.actions, this.messages, this.onCheck});
  final ReviewItem item;
  final ReviewActions? actions;
  final MessageReader? messages;
  final VoidCallback? onCheck;

  @override
  State<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends State<_ReviewCard> {
  var _busy = false;

  Future<void> _settle(Settlement s, String done) async {
    final actions = widget.actions!;
    final id = widget.item.id!;
    setState(() => _busy = true);
    await _save(
      context,
      () => actions.settle(id, s),
      done: done,
      undo: () => actions.undo(id).catchError((Object e) => debugPrint('Undo failed: ${e.runtimeType}')),
    );
    // On success the item leaves the list when the screens reload.
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _undo() async {
    final actions = widget.actions!;
    final id = widget.item.id!;
    setState(() => _busy = true);
    await _save(context, () => actions.undo(id), done: 'Undone. The message is checked again.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final actions = widget.actions;
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final (icon, color) = switch (item.kind) {
      ReviewKind.check => (Icons.help_outline, c.attention),
      ReviewKind.format => (Icons.auto_awesome, c.accent),
      ReviewKind.held => (Icons.schedule, c.muted),
      ReviewKind.waiting => (Icons.hourglass_empty, c.muted),
    };
    final messages = widget.messages;
    return Surface(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconDisc(icon, color: color, size: 36),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(item.title, style: t.titleSmall),
                    const SizedBox(height: 2),
                    Text(item.detail, style: t.bodySmall?.copyWith(color: c.muted, height: 1.35)),
                  ],
                ),
              ),
              if (item.amountMinor != null) ...[
                const SizedBox(width: Space.sm),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Amount(item.amountMinor!, style: rowAmountStyle(context)),
                ),
              ],
            ],
          ),
          if (messages != null)
            Padding(
              padding: const EdgeInsets.only(left: _indent),
              // Neutral: emerald is for the primary action.
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  foregroundColor: c.muted,
                ),
                onPressed: () => showMessageSheet(context, () => messages.message(item.id!)),
                icon: const Icon(Icons.sms_outlined, size: 18),
                label: const Text('Show message'),
              ),
            ),
          if (actions != null) ...[
            if (item.candidates.isNotEmpty)
              // Under the title, like the detail and "Show message".
              Padding(
                padding: const EdgeInsets.only(left: _indent, top: Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      item.maybeByHand ? 'The payment you added:' : 'Same as one of these?',
                      style: labelStyle(context),
                    ),
                    const SizedBox(height: Space.sm),
                    for (final c in item.candidates)
                      _CandidateRow(
                        c,
                        onSame: _busy
                            ? null
                            : () => _settle(Settlement.sameAs(c.txnId), 'Matched to ${c.title}. Counted once.'),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: Space.md),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                runSpacing: 4,
                children: [
                  if (item.decided)
                    TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo your decision')),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _settle(const Settlement.notPayment(), 'Marked as not a payment.'),
                    child: const Text('Not a payment'),
                  ),
                  // Offered only when it can post: a checked amount and a
                  // direction. The app does not post what it did not read.
                  if (item.canPost)
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _settle(
                              const Settlement.payment(),
                              item.maybeByHand ? 'Kept as two payments.' : 'Recorded as a payment.',
                            ),
                      child: Text(item.maybeByHand ? 'Not the same' : "It's a payment"),
                    ),
                ],
              ),
            ),
          ] else if (item.kind != ReviewKind.held && widget.onCheck != null) ...[
            const SizedBox(height: Space.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [FilledButton(onPressed: widget.onCheck, child: const Text('Check'))],
            ),
          ],
        ],
      ),
    );
  }
}

/// Where a review card's text starts: past its icon disc (36) and the gap.
const _indent = 36 + Space.md;

/// A candidate payment: payee, time and account, amount, and "Same".
class _CandidateRow extends StatelessWidget {
  const _CandidateRow(this.candidate, {this.onSame});
  final ReviewCandidate candidate;
  final VoidCallback? onSame;

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    final meta = [shortDateTime(c.at), ?c.account].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Surface(
        level: SurfaceLevel.raised,
        radius: Radii.tile,
        padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.xs, Space.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(meta, style: t.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
            Amount(c.amountMinor, credit: c.credit, style: t.bodyMedium),
            const SizedBox(width: 4),
            TextButton(onPressed: onSame, child: const Text('Same')),
          ],
        ),
      ),
    );
  }
}

class _SettledRow extends StatefulWidget {
  const _SettledRow(this.item, {super.key, this.actions});
  final SettledItem item;
  final ReviewActions? actions;

  @override
  State<_SettledRow> createState() => _SettledRowState();
}

class _SettledRowState extends State<_SettledRow> {
  var _busy = false;

  Future<void> _undo() async {
    setState(() => _busy = true);
    await _save(context, () => widget.actions!.undo(widget.item.id), done: 'Undone. The message is checked again.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.item;
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.block, color: muted),
      title: Text(s.title, style: t.bodyMedium),
      subtitle: Text(s.detail, style: t.bodySmall?.copyWith(color: muted)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.amountMinor != null) Amount(s.amountMinor!, style: t.bodyMedium),
          if (widget.actions != null) TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo')),
        ],
      ),
    );
  }
}
