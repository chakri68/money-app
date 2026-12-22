import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/message_fixes.dart';
import '../../app/money_view.dart';
import '../../app/own_moves.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/statements.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../activity/txn_sheet.dart' show shortDateTime, showMessageSheet;
import '../activity/whats_off_sheet.dart';
import '../statements/statements_page.dart' show confirmStatementAddAll;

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
class ReviewPage extends StatefulWidget {
  const ReviewPage({
    super.key,
    required this.items,
    this.settled = const [],
    this.actions,
    this.messages,
    this.onCheck,
    this.statements,
    this.moves,
  });
  final List<ReviewItem> items;

  /// Moves between the owner's accounts (F4h): "Moved between your
  /// accounts?" is answered with these.
  final MoveActions? moves;

  /// Statement import (F4f): rows of a statement are grouped by import
  /// with "Add all as payments"; "Same as" on another account's payment
  /// can remember the two accounts as one.
  final StatementActions? statements;
  final List<SettledItem> settled;
  final ReviewActions? actions;
  final MessageReader? messages;
  final ValueChanged<ReviewItem>? onCheck;

  /// How many of an import's rows show before "Show more" (a statement can
  /// put hundreds in Review: F4f review I3).
  static const statementRowsShown = 3;

  /// How many more each "Show more" adds.
  static const statementRowsPage = 50;

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  /// Rows shown per statement import (more after "Show more").
  final _shown = <int, int>{};

  @override
  Widget build(BuildContext context) {
    final ReviewPage(:items, :settled, :actions, :messages, :onCheck, :statements, :moves) = widget;
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final count = items.where(toCheck).length;
    // Format items are listed with them but not counted (see toCheck).
    final todo = items
        .where((i) => (toCheck(i) || i.kind == ReviewKind.format) && i.statementImportId == null)
        .toList();
    // Statement rows, by import, newest import first (F4f).
    final byImport = <int, List<ReviewItem>>{};
    for (final i in items) {
      final id = i.statementImportId;
      if (toCheck(i) && id != null) (byImport[id] ??= []).add(i);
    }
    final importIds = byImport.keys.toList()..sort((a, b) => b.compareTo(a));
    final waiting = items.where((i) => i.kind == ReviewKind.waiting).toList();
    final held = items.where((i) => i.kind == ReviewKind.held).toList();
    Widget card(ReviewItem i) => i.moveDebitId != null
        ? MoveQuestionCard(i, key: ValueKey('review-${i.id}'), moves: moves)
        : _ReviewCard(
      i,
      key: ValueKey('review-${i.id ?? i.title}'),
      actions: i.id != null && i.kind != ReviewKind.format ? actions : null,
      // A payment entered by hand has no message to show.
      messages: i.id == null || i.byHand ? null : messages,
      onCheck: onCheck == null ? null : () => onCheck(i),
      statements: statements,
    );
    WidgetBuilder spaced(ReviewItem i) =>
        (_) => Padding(
          padding: const EdgeInsets.only(bottom: Space.md),
          child: card(i),
        );
    // Built lazily (ListView.builder): only the cards on screen are built.
    final entries = <WidgetBuilder>[
      (_) => const PageHeader('Review'),
      // What is waiting, in a line; nothing when the queue is empty (the
      // card below says so).
      if (items.isNotEmpty)
        (_) => Padding(
          padding: const EdgeInsets.only(left: Space.xs),
          child: Text(
            reviewSummary(
              count,
              formats: items.where((i) => i.kind == ReviewKind.format).length,
              waiting: waiting.length,
            ),
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
      (_) => const SizedBox(height: Space.lg),
      // "All caught up" only when nothing at all waits (guide §9).
      if (items.isEmpty)
        (_) => const StateCard(
          key: ValueKey('review-empty'),
          icon: Icons.check,
          title: "You're all caught up.",
          detail: 'Payments the app is unsure about wait here for you.',
        ),
      for (final i in todo) spaced(i),
      for (final id in importIds) ...[
        (_) => StatementReviewHeader(
          key: ValueKey('review-statement-$id'),
          importId: id,
          rows: byImport[id]!,
          statements: statements,
        ),
        for (final i in byImport[id]!.take(_shown[id] ?? ReviewPage.statementRowsShown)) spaced(i),
        if (byImport[id]!.length > (_shown[id] ?? ReviewPage.statementRowsShown))
          (_) => _ShowMore(
            key: ValueKey('review-more-$id'),
            hidden: byImport[id]!.length - (_shown[id] ?? ReviewPage.statementRowsShown),
            onTap: () => setState(
              () => _shown[id] = (_shown[id] ?? ReviewPage.statementRowsShown) + ReviewPage.statementRowsPage,
            ),
          ),
      ],
      if (waiting.isNotEmpty) ...[
        (_) => const SectionHeading('Waiting for the model'),
        (_) => Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.md),
          child: Text(
            'The basic reader could not read these. The model reads them on the charger and may settle '
            'them; you can settle them now.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
        ),
        for (final i in waiting) spaced(i),
      ],
      if (held.isNotEmpty) ...[
        (_) => const SectionHeading('Held back, no action needed'),
        // Show message and Not a payment only (no checked amount: nothing to post or match).
        for (final i in held) spaced(i),
      ],
      if (settled.isNotEmpty) ...[
        (_) => const SectionHeading('Not payments (settled by you)'),
        (_) => GroupedRows(
          indent: Sizes.icon + Space.md,
          children: [for (final s in settled) _SettledRow(s, key: ValueKey('settled-${s.id}'), actions: actions)],
        ),
      ],
    ];
    return ListView.builder(
      padding: pagePadding(context),
      itemCount: entries.length,
      itemBuilder: (context, i) => entries[i](context),
    );
  }
}

/// "Show more" under a statement import's first rows on Review: [hidden]
/// rows are not built until asked for.
class _ShowMore extends StatelessWidget {
  const _ShowMore({super.key, required this.hidden, required this.onTap});
  final int hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.md),
    child: TonalButton(
      label: hidden <= ReviewPage.statementRowsPage
          ? 'Show $hidden more'
          : 'Show ${ReviewPage.statementRowsPage} more of $hidden',
      icon: Icons.expand_more,
      expand: true,
      onPressed: onTap,
    ),
  );
}

/// Review's line under its title: how many to check and how long that takes;
/// with none to check, the formats to confirm (each has a Check button);
/// else that nothing needs the user now (parser holds waiting for the model
/// are not counted).
String reviewSummary(int count, {int formats = 0, int waiting = 0}) {
  if (count > 0) return '$count to check · about ${count * 10} s in all';
  if (formats > 0) return formats == 1 ? '1 format to confirm' : '$formats formats to confirm';
  if (waiting > 0) return 'Nothing needs you now. $waiting waiting for the model.';
  return 'Nothing needs you now.';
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
  } on StatementAlreadyRecorded {
    messenger?.showSnackBar(
      const SnackBar(content: Text('Already recorded: this row joined a payment since. Nothing to add.')),
    );
    return false;
  } on Object catch (e) {
    debugPrint('Review write failed: ${e.runtimeType}');
    messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save. Try again.")));
    return false;
  }
}

class _ReviewCard extends StatefulWidget {
  const _ReviewCard(this.item, {super.key, this.actions, this.messages, this.onCheck, this.statements});
  final ReviewItem item;
  final StatementActions? statements;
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
    final statements = widget.statements;
    // "Recorded on another account?" (D6e): Same as can remember the two
    // accounts as one, so later rows of them match without asking.
    if (s.kind == SettleKind.sameAs && widget.item.otherAccount && statements != null) {
      final label = await statements.rememberLabel(id, s.txnId!);
      if (!mounted) return;
      final remember = label == null ? false : await _askRemember(label);
      if (remember == null || !mounted) return;
      setState(() => _busy = true);
      await _save(context, () => statements.sameAs(id, s.txnId!, remember: remember), done: done);
      if (mounted) setState(() => _busy = false);
      return;
    }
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

  /// "Remember that ••1111 is on account ••2222?": true to remember, false
  /// for this payment only, null to cancel.
  Future<bool?> _askRemember(String label) => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('The same payment'),
      content: Text('$label? Its later rows then match without asking.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Just this one')),
        TextButton(
          key: const ValueKey('review-remember'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Remember'),
        ),
      ],
    ),
  );

  Future<void> _undo() async {
    final actions = widget.actions!;
    final id = widget.item.id!;
    setState(() => _busy = true);
    await _save(context, () => actions.undo(id), done: 'Undone. The message is checked again.');
    if (mounted) setState(() => _busy = false);
  }

  /// What "What's off?" offers for this message: the payment sheet's
  /// words (one vocabulary), for a message not yet a payment.
  List<OffChoice> get _choices {
    final fixes = activeFixes;
    final id = widget.item.id;
    // Not a payment alone is the card's own button already.
    if (id == null || widget.messages == null || fixes == null) return const [];
    return [
      if (fixes.canFix(id)) OffChoice.wrongDetails,
      if (widget.actions != null) OffChoice.notPayment,
      if (fixes.notes != null) OffChoice.tellAi,
    ];
  }

  /// "Something wrong?": the same sheet as on a payment.
  Future<void> _whatsOff() async {
    final id = widget.item.id!;
    final fixes = activeFixes;
    final choice = await showWhatsOffSheet(context, choices: _choices);
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    String? said;
    switch (choice) {
      case OffChoice.notPayment:
        await _settle(const Settlement.notPayment(), 'Marked as not a payment.');
        return;
      case OffChoice.wrongDetails when fixes != null:
        said = await fixTheFormat(context, fixes, id);
      case OffChoice.tellAi when fixes?.notes != null:
        LinkedMessage? m;
        try {
          m = await widget.messages?.message(id);
        } on Object catch (e) {
          debugPrint('Message read failed: ${e.runtimeType}');
        }
        if (!mounted) return;
        said = await tellTheAi(
          context,
          fixes!.notes!,
          prefill: notePrefill(sender: m?.institution ?? m?.sender),
          // Only this message's payee's messages are read again.
          about: [widget.item.title],
          aboutName: widget.item.title,
        );
      default:
        return;
    }
    if (said != null) messenger?.showSnackBar(SnackBar(content: Text(said)));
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
    final large = largeText(context);
    // The model's guess is never a fact: "It's a payment" is offered only
    // when it can post (a checked amount and a direction).
    final notPayment = TonalButton(
      label: 'Not a payment',
      expand: true,
      onPressed: _busy ? null : () => _settle(const Settlement.notPayment(), 'Marked as not a payment.'),
    );
    final payment = item.canPost
        ? FilledButton(
            onPressed: _busy
                ? null
                : () => _settle(
                    const Settlement.payment(),
                    item.maybeByHand ? 'Kept as two payments.' : 'Recorded as a payment.',
                  ),
            child: Text(item.maybeByHand ? 'Not the same' : "It's a payment", textAlign: TextAlign.center),
          )
        : null;
    return Surface(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconDisc(icon, color: color, size: Sizes.disc),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: t.titleSmall),
                    // At large text the amount goes under the title, so the
                    // words keep the card's width.
                    if (large && item.amountMinor != null) Amount(item.amountMinor!, style: rowAmountStyle(context)),
                    const SizedBox(height: Space.xxs),
                    // Why it is here: the evidence, in words.
                    Text(item.detail, style: t.bodySmall?.copyWith(color: c.muted, height: 1.35)),
                  ],
                ),
              ),
              if (!large && item.amountMinor != null) ...[
                const SizedBox(width: Space.sm),
                Amount(item.amountMinor!, style: rowAmountStyle(context)),
              ],
            ],
          ),
          if (messages != null)
            Padding(
              padding: const EdgeInsets.only(left: _indent - Space.sm),
              // Quiet: the message shows only when asked for; "Something
              // wrong?" opens the payment sheet's fixes.
              child: Wrap(
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: c.muted, minimumSize: const Size(0, Sizes.target)),
                    onPressed: () => showMessageSheet(context, () => messages.message(item.id!)),
                    icon: const Icon(Icons.sms_outlined, size: 18),
                    label: const Text('Show message'),
                  ),
                  if (_choices.isNotEmpty)
                    TextButton.icon(
                      key: ValueKey('review-whats-off-${item.id}'),
                      style: TextButton.styleFrom(foregroundColor: c.muted, minimumSize: const Size(0, Sizes.target)),
                      onPressed: _busy ? null : _whatsOff,
                      icon: const Icon(Icons.flag_outlined, size: 18),
                      label: const Text('Something wrong?'),
                    ),
                ],
              ),
            ),
          if (actions != null) ...[
            if (item.candidates.isNotEmpty)
              // Under the title, like the detail and "Show message".
              Padding(
                padding: EdgeInsets.only(left: _indent, top: messages == null ? Space.md : Space.xs),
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
            if (item.decided)
              Padding(
                padding: const EdgeInsets.only(left: _indent - Space.sm),
                child: TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo your decision')),
              ),
            const SizedBox(height: Space.md),
            // Side by side at equal heights; at large text one over the
            // other, the primary first, so no label breaks inside a word.
            if (large)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (payment != null) ...[payment, const SizedBox(height: Space.sm)],
                  notPayment,
                ],
              )
            else
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: notPayment),
                    if (payment != null) ...[const SizedBox(width: Space.sm), Expanded(child: payment)],
                  ],
                ),
              ),
          ] else if (item.kind != ReviewKind.held && widget.onCheck != null) ...[
            const SizedBox(height: Space.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: widget.onCheck, child: const Text('Check')),
            ),
          ],
        ],
      ),
    );
  }
}

/// "Moved between your accounts?" (F4h): a debit and the credits of the
/// same amount on the owner's other accounts. "Yes" (one credit) or "This
/// one" pairs them, as a transfer; "No" keeps them apart and never asks
/// about them together again. Both with Undo.
class MoveQuestionCard extends StatefulWidget {
  const MoveQuestionCard(this.item, {super.key, this.moves});
  final ReviewItem item;
  final MoveActions? moves;

  @override
  State<MoveQuestionCard> createState() => _MoveQuestionCardState();
}

class _MoveQuestionCardState extends State<MoveQuestionCard> {
  var _busy = false;

  Future<void> _run(Future<void> Function() write, String done, Future<void> Function() undo) async {
    setState(() => _busy = true);
    await _save(
      context,
      write,
      done: done,
      undo: () => undo().catchError((Object e) => debugPrint('Undo failed: ${e.runtimeType}')),
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final moves = widget.moves;
    final debit = item.moveDebitId!;
    final credits = [for (final c in item.candidates) c.txnId];
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final large = largeText(context);
    void pair(String credit) => _run(
      () => moves!.pairMove(debit, credit),
      'Counted as a move between your accounts.',
      () => moves!.forgetMove(debit, credit),
    );
    final no = TonalButton(
      key: ValueKey('move-no-$debit'),
      label: credits.length == 1 ? 'No' : 'None of these',
      expand: true,
      onPressed: _busy || moves == null
          ? null
          : () => _run(() => moves.notMove(debit, credits), 'Kept as spend and income.', () async {
              for (final x in credits) {
                await moves.forgetMove(debit, x);
              }
            }),
    );
    final yes = credits.length == 1
        ? FilledButton(
            key: ValueKey('move-yes-$debit'),
            onPressed: _busy || moves == null ? null : () => pair(credits.single),
            child: const Text('Yes, my accounts', textAlign: TextAlign.center),
          )
        : null;
    return Surface(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconDisc(Icons.swap_horiz, color: c.attention, size: Sizes.disc),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: t.titleSmall),
                    if (large && item.amountMinor != null) Amount(item.amountMinor!, style: rowAmountStyle(context)),
                    const SizedBox(height: Space.xxs),
                    Text(item.detail, style: t.bodySmall?.copyWith(color: c.muted, height: 1.35)),
                  ],
                ),
              ),
              if (!large && item.amountMinor != null) ...[
                const SizedBox(width: Space.sm),
                Amount(item.amountMinor!, style: rowAmountStyle(context)),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: _indent, top: Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(credits.length == 1 ? 'Into:' : 'Into one of these?', style: labelStyle(context)),
                const SizedBox(height: Space.sm),
                for (final x in item.candidates)
                  _CandidateRow(
                    x,
                    sameLabel: credits.length == 1 ? null : 'Yes',
                    key: ValueKey('move-candidate-${x.txnId}'),
                    onSame: credits.length == 1 || _busy || moves == null ? null : () => pair(x.txnId),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          if (large || yes == null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (yes != null) ...[yes, const SizedBox(height: Space.sm)],
                no,
              ],
            )
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: no),
                  const SizedBox(width: Space.sm),
                  Expanded(child: yes),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Where a review card's text starts: past its icon disc and the gap.
const _indent = Sizes.disc + Space.md;

/// A candidate payment: payee, time and account, amount, and "Same".
class _CandidateRow extends StatelessWidget {
  const _CandidateRow(this.candidate, {super.key, this.onSame, this.sameLabel = 'Same'});
  final ReviewCandidate candidate;
  final VoidCallback? onSame;

  /// The button's label; null: no button (the card's own buttons answer).
  final String? sameLabel;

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
            if (sameLabel case final label?) ...[
              const SizedBox(width: 4),
              TextButton(onPressed: onSame, child: Text(label)),
            ] else
              const SizedBox(width: Space.sm),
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
    return ListRow(
      leading: Icon(Icons.block, size: Sizes.icon, color: muted),
      title: s.title,
      subtitle: s.detail,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.amountMinor != null) Amount(s.amountMinor!, style: t.bodyMedium?.copyWith(color: muted)),
          if (widget.actions != null) TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo')),
        ],
      ),
    );
  }
}

/// The heading of one statement import's rows on Review (F4f): its account
/// and period, and "Add all as payments" for its rows no message has. When
/// its checks failed, adding them says the directions are unchecked first.
class StatementReviewHeader extends StatefulWidget {
  const StatementReviewHeader({super.key, required this.importId, required this.rows, this.statements});
  final int importId;
  final List<ReviewItem> rows;
  final StatementActions? statements;

  @override
  State<StatementReviewHeader> createState() => _StatementReviewHeaderState();
}

class _StatementReviewHeaderState extends State<StatementReviewHeader> {
  var _busy = false;

  @override
  void initState() {
    super.initState();
    widget.statements?.addListener(_changed);
    // The imports are read when the Statements page opens: read them for
    // the account and period here too.
    final s = widget.statements;
    if (s != null && !s.imports.any((i) => i.id == widget.importId)) Future.microtask(s.refresh);
  }

  @override
  void dispose() {
    widget.statements?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _addAll(StatementImportView? view) async {
    final statements = widget.statements!;
    final unchecked = view?.checksFailed ?? widget.rows.any((r) => r.statementUnchecked);
    final ok = await confirmStatementAddAll(
      context,
      statements,
      widget.importId,
      checksFailed: unchecked,
      confirmKey: const ValueKey('review-addall-confirm'),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final n = await statements.addAll(widget.importId);
      messenger?.showSnackBar(
        SnackBar(content: Text(n == 0 ? 'Nothing left to add.' : 'Added $n ${n == 1 ? 'payment' : 'payments'}.')),
      );
    } on Object catch (e) {
      debugPrint('Add all failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't add them. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final view = widget.statements?.imports.where((i) => i.id == widget.importId).firstOrNull;
    final adding = widget.rows.where((r) => r.canPost && r.candidates.isEmpty && !r.otherAccount).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'From your statement',
          action: widget.statements == null || adding < 2
              ? null
              : TextButton(
                  key: ValueKey('review-addall-${widget.importId}'),
                  onPressed: _busy ? null : () => _addAll(view),
                  child: const Text('Add all'),
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.md),
          child: Text(
            [
              ?view?.account,
              if (view != null) statementPeriod(view.from, view.to),
              '${widget.rows.length} to check',
              if (view?.checksFailed ?? false) "checks didn't pass",
            ].where((s) => s.isNotEmpty).join(' · '),
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
        ),
      ],
    );
  }
}
