import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/money_view.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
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
    final scheme = Theme.of(context).colorScheme;
    final count = items.where(toCheck).length;
    // Format items are listed with them but not counted (see toCheck).
    final todo = items.where((i) => toCheck(i) || i.kind == ReviewKind.format).toList();
    final waiting = items.where((i) => i.kind == ReviewKind.waiting).toList();
    final held = items.where((i) => i.kind == ReviewKind.held).toList();
    Widget card(ReviewItem i) => _ReviewCard(
      i,
      key: ValueKey('review-${i.id ?? i.title}'),
      actions: i.id != null && i.kind != ReviewKind.format ? actions : null,
      messages: i.id == null ? null : messages,
      onCheck: onCheck == null ? null : () => onCheck!(i),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        Text('Review', style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          count == 0 ? 'All clear.' : '$count to check · about ${count * 10} s in all',
          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty)
          const StateCard(
            icon: Icons.inbox_outlined,
            title: 'Nothing to check',
            detail: 'Payments the app is unsure about wait here for you.',
          ),
        for (final i in todo) ...[card(i), const SizedBox(height: 10)],
        if (waiting.isNotEmpty) ...[
          const SectionTitle('Waiting for the model'),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'The basic parser could not read these. The model reads them on the charger and may settle '
              'them; you can settle them now.',
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          for (final i in waiting) ...[card(i), const SizedBox(height: 10)],
        ],
        if (held.isNotEmpty) ...[
          const SectionTitle('Held back, no action needed'),
          // Show message and Not a payment only (no checked amount: nothing to post or match).
          for (final i in held) ...[card(i), const SizedBox(height: 10)],
        ],
        if (settled.isNotEmpty) ...[
          const SectionTitle('Not payments (settled by you)'),
          Glass(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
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
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (item.kind) {
      ReviewKind.check => (Icons.help_outline, scheme.tertiary),
      ReviewKind.format => (Icons.auto_awesome, scheme.primary),
      ReviewKind.held => (Icons.schedule, scheme.onSurfaceVariant),
      ReviewKind.waiting => (Icons.hourglass_empty, scheme.onSurfaceVariant),
    };
    final messages = widget.messages;
    return Glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(item.title, style: t.titleSmall)),
              if (item.amountMinor != null) Amount(item.amountMinor!, style: t.titleSmall),
            ],
          ),
          const SizedBox(height: 6),
          Text(item.detail, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          if (messages != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => showMessageSheet(context, () => messages.message(item.id!)),
                icon: const Icon(Icons.sms_outlined, size: 18),
                label: const Text('Show message'),
              ),
            ),
          if (actions != null) ...[
            if (item.candidates.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Same as one of these?', style: t.labelMedium?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              for (final c in item.candidates)
                _CandidateRow(
                  c,
                  onSame: _busy
                      ? null
                      : () => _settle(Settlement.sameAs(c.txnId), 'Matched to ${c.title}. Counted once.'),
                ),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                children: [
                  if (item.decided)
                    TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo your decision')),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _settle(const Settlement.notPayment(), 'Marked as not a payment.'),
                    child: const Text('Not a payment'),
                  ),
                  // Never offered without an amount: the app does not post an
                  // amount it did not read.
                  if (item.amountMinor != null)
                    FilledButton.tonal(
                      onPressed: _busy ? null : () => _settle(const Settlement.payment(), 'Recorded as a payment.'),
                      child: const Text("It's a payment"),
                    ),
                ],
              ),
            ),
          ] else if (item.kind != ReviewKind.held && widget.onCheck != null) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [FilledButton.tonal(onPressed: widget.onCheck, child: const Text('Check'))],
            ),
          ],
        ],
      ),
    );
  }
}

/// A candidate payment: payee, time and account, amount, and "Same".
class _CandidateRow extends StatelessWidget {
  const _CandidateRow(this.candidate, {this.onSame});
  final ReviewCandidate candidate;
  final VoidCallback? onSame;

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final meta = [shortDateTime(c.at), ?c.account].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Glass(
        blur: false,
        radius: 16,
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.title, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(meta, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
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
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(Icons.block, color: scheme.onSurfaceVariant),
      title: Text(s.title, style: t.bodyMedium),
      subtitle: Text(s.detail, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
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
