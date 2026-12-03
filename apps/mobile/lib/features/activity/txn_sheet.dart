import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/txn_detail.dart';
import 'txn_row.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Thu, 3 Dec 2026 · 19:42".
String fullDateTime(DateTime d) => '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year} · ${hhmm(d)}';

/// "3 Dec 19:42".
String shortDateTime(DateTime d) => '${d.day} ${_months[d.month - 1]} ${hhmm(d)}';

/// Builds the actions at the foot of a transaction's sheet from its loaded
/// detail (e.g. undoing a decision).
typedef TxnActionsBuilder = List<Widget> Function(BuildContext context, TxnDetail detail);

/// Opens the detail sheet of [txn]. Its linked messages are loaded from
/// [details] when the sheet opens (saved state only); without [details] or a
/// `Txn.id` there are none to show. [actions] builds what goes at the foot of
/// the sheet once the detail is loaded. With [decisions], the user's
/// decisions behind the transaction show with Undo ([undoDecisions]).
Future<void> showTxnSheet(
  BuildContext context,
  Txn txn, {
  TxnDetailSource? details,
  ReviewActions? decisions,
  TxnActionsBuilder? actions,
}) {
  // The sheet's route sits above the shell's PrivacyMode: carry it over so
  // amounts (and message text) stay blurred.
  final privacy = PrivacyMode.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) {
      final sheet = TxnSheet(
        txn: txn,
        details: details,
        actions: actions ?? (decisions == null ? null : undoDecisions(decisions)),
      );
      return privacy == null ? sheet : PrivacyMode(notifier: privacy, child: sheet);
    },
  );
}

/// A transaction's detail: amount, payee, time, account, category, who read
/// it, whether it is verified, and the messages linked to it.
class TxnSheet extends StatefulWidget {
  const TxnSheet({super.key, required this.txn, this.details, this.actions});
  final Txn txn;
  final TxnDetailSource? details;
  final TxnActionsBuilder? actions;

  @override
  State<TxnSheet> createState() => _TxnSheetState();
}

class _TxnSheetState extends State<TxnSheet> {
  late Future<TxnDetail> _detail = _load();

  Future<TxnDetail> _load() async {
    final id = widget.txn.id;
    final source = widget.details;
    if (id == null || source == null) return const TxnDetail();
    try {
      return await source.detail(id);
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Txn detail failed: ${e.runtimeType}');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final txn = widget.txn;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        // A tinted underlay keeps the text readable over a busy page.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface.withValues(alpha: dark ? 0.72 : 0.55),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Glass(
            radius: 28,
            padding: EdgeInsets.zero,
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    CategoryBadge(txn.category, size: 48),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(txn.title, style: t.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                          // As the message wrote it, when the name shown differs.
                          if (txn.payee case final raw? when raw.trim().isNotEmpty && raw != txn.title)
                            Text(
                              raw,
                              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          const SizedBox(height: 2),
                          Text(
                            txn.credit ? 'Received' : 'Paid',
                            style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Amount(
                  txn.amountMinor,
                  credit: txn.credit,
                  // As in the list: credits get "+", debits no sign.
                  signed: txn.credit,
                  style: t.displaySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 16),
                _Field(Icons.schedule, 'When', fullDateTime(txn.at)),
                _Field(Icons.account_balance_outlined, 'Account', txn.account ?? 'Not named'),
                _Field(txn.category.icon, 'Category', txn.category.label),
                _Field(Icons.auto_awesome_outlined, 'Read by', readerLabel(txn.source)),
                _Field(
                  txn.verified ? Icons.verified_outlined : Icons.hourglass_empty,
                  'Verified',
                  txn.verified ? 'Verified' : 'Not yet',
                  detail: txn.verified
                      ? 'A confirmed format or a checked AI reading backs it.'
                      : 'Only a provisional reading backs it so far.',
                ),
                if (txn.splitWith.isNotEmpty) _Field(Icons.call_split, 'Split with', txn.splitWith.join(', ')),
                const SectionTitle('Messages'),
                FutureBuilder<TxnDetail>(
                  future: _detail,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Row(
                        children: [
                          Expanded(child: Text("Couldn't load the messages.", style: t.bodyMedium)),
                          TextButton(
                            onPressed: () => setState(() {
                              _detail = _load();
                            }),
                            child: const Text('Retry'),
                          ),
                        ],
                      );
                    }
                    final detail = snap.data;
                    if (detail == null) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final actions = widget.actions?.call(context, detail) ?? const <Widget>[];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (detail.messages.isEmpty) Text('No messages linked to this payment.', style: t.bodyMedium),
                        for (final m in detail.messages)
                          Padding(padding: const EdgeInsets.only(bottom: 10), child: MessageTile(m)),
                        // Actions on this transaction (e.g. undo a decision).
                        if (actions.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Wrap(spacing: 8, runSpacing: 8, children: actions),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens a sheet with one stored message ([message] is its on-demand read,
/// saved state only). Amounts and text blur in privacy mode, as in the
/// transaction sheet. Errors are logged by type only.
Future<void> showMessageSheet(BuildContext context, Future<LinkedMessage?> Function() message) {
  final privacy = PrivacyMode.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) {
      final sheet = _MessageSheet(message);
      return privacy == null ? sheet : PrivacyMode(notifier: privacy, child: sheet);
    },
  );
}

class _MessageSheet extends StatefulWidget {
  const _MessageSheet(this.read);
  final Future<LinkedMessage?> Function() read;

  @override
  State<_MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<_MessageSheet> {
  late Future<LinkedMessage?> _message = _load();

  Future<LinkedMessage?> _load() async {
    try {
      return await widget.read();
    } on Object catch (e) {
      debugPrint('Message read failed: ${e.runtimeType}');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: dark ? 0.72 : 0.55),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Glass(
          radius: 28,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: FutureBuilder<LinkedMessage?>(
            future: _message,
            builder: (context, snap) {
              final Widget body;
              if (snap.hasError) {
                body = Row(
                  children: [
                    Expanded(child: Text("Couldn't load the message.", style: t.bodyMedium)),
                    TextButton(
                      onPressed: () => setState(() {
                        _message = _load();
                      }),
                      child: const Text('Retry'),
                    ),
                  ],
                );
              } else if (snap.connectionState != ConnectionState.done) {
                body = const Center(child: CircularProgressIndicator());
              } else if (snap.data == null) {
                body = Text('This message is no longer stored.', style: t.bodyMedium);
              } else {
                body = MessageTile(snap.data!);
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [const SectionTitle('Message'), body],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// "Decided by you · Undo" for each user decision behind the transaction.
/// Undo removes the decision ([ReviewActions.undo], which re-decides the
/// message and reloads the screens) and closes the sheet: the transaction
/// may be voided or merged.
TxnActionsBuilder undoDecisions(ReviewActions actions) =>
    (context, detail) => [for (final d in detail.decisions) _DecisionRow(d, actions)];

class _DecisionRow extends StatefulWidget {
  const _DecisionRow(this.decision, this.actions);
  final TxnDecision decision;
  final ReviewActions actions;

  @override
  State<_DecisionRow> createState() => _DecisionRowState();
}

class _DecisionRowState extends State<_DecisionRow> {
  var _busy = false;

  Future<void> _undo() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.actions.undo(widget.decision.messageId);
      if (navigator.mounted) navigator.pop();
      messenger?.showSnackBar(const SnackBar(content: Text('Undone. The message is checked again.')));
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Undo failed: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't undo. Try again.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      blur: false,
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.person_outline, size: 20, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Decided by you', style: t.titleSmall),
                Text(widget.decision.label, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
          TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo')),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.icon, this.label, this.value, {this.detail});
  final IconData icon;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: 12),
          SizedBox(
            width: 84,
            child: Text(label, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: t.bodyMedium),
                if (detail != null) Text(detail!, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One linked message. Plain (no blur): it sits inside the sheet's glass.
class MessageTile extends StatelessWidget {
  const MessageTile(this.message, {super.key});
  final LinkedMessage message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final m = message;
    final at = m.at;
    // The institution heads the tile; the sender's code goes in the meta line.
    final heading = m.institution ?? m.sender;
    final meta = [
      m.kind.label,
      if (m.institution != null && m.sender != m.institution) m.sender,
      if (at != null) shortDateTime(at),
      readerLabel(m.reader),
    ].join(' · ');
    final body = m.body;
    // The text names the amount: blurred like every Amount in privacy mode.
    final hidden = PrivacyMode.of(context)?.value ?? false;
    Widget text = body == null
        ? Text(
            'The message text is no longer stored.',
            style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant, fontStyle: FontStyle.italic),
          )
        : SelectableText(body, style: t.bodyMedium);
    if (body != null && hidden) {
      text = Semantics(
        label: 'Message hidden',
        child: ExcludeSemantics(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Text(body, style: t.bodyMedium),
          ),
        ),
      );
    }
    return Glass(
      blur: false,
      radius: 18,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(m.kind.icon, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(heading, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(meta, style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          text,
        ],
      ),
    );
  }
}
