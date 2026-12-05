import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/card_bills.dart';
import '../../app/controls.dart';
import '../../app/insights.dart' show BillState, daysBetween;
import '../../app/subscriptions.dart' show dayMonth, relativeDay;
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// A card bill's sheet (T11, `money://bill/<card>?due=`): what is due and
/// by when, what the payments paid, and "Mark as paid" (with Undo) when the
/// payment is not in the messages.
Future<void> showBillSheet(BuildContext context, CardBillView bill, {CardBillActions? actions, required DateTime now}) {
  return showAppSheet<void>(
    context,
    builder: (_) => BillSheet(bill: bill, actions: actions, now: now),
  );
}

class BillSheet extends StatefulWidget {
  const BillSheet({super.key, required this.bill, this.actions, required this.now});
  final CardBillView bill;

  /// Marking it paid by hand; null: no button (read only).
  final CardBillActions? actions;
  final DateTime now;

  @override
  State<BillSheet> createState() => _BillSheetState();
}

class _BillSheetState extends State<BillSheet> {
  late bool _marked = widget.bill.markedPaid;
  var _busy = false;

  Future<void> _mark(bool paid) async {
    final actions = widget.actions;
    if (actions == null) return;
    setState(() => _busy = true);
    try {
      await actions.setBillPaid(widget.bill.card, widget.bill.dueOn, paid: paid);
      if (mounted) setState(() => _marked = paid);
    } on Object catch (e) {
      debugPrint('Bill mark not saved: ${e.runtimeType}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final b = widget.bill;
    final days = daysBetween(widget.now, b.dueOn);
    final byPayments = b.status.state;
    final paidInFull = byPayments == BillState.paid;
    final settled = _marked || b.status.settled;
    final (status, tone) = switch ((paidInFull, byPayments, _marked)) {
      (true, _, _) => ('Paid', c.positive),
      (_, BillState.partlyPaid, _) => ('Minimum paid', c.positive),
      (_, _, true) => ('You marked it paid', c.positive),
      _ when days < 0 => ('Was due ${dayMonth(b.dueOn)} · ${relativeDay(b.dueOn, widget.now)}', c.negative),
      _ => ('Due ${dayMonth(b.dueOn)} · ${relativeDay(b.dueOn, widget.now)}', c.muted),
    };
    return SheetFrame(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
        children: [
          SheetHeader(
            leading: IconDisc(Icons.credit_card, color: c.accent, size: Sizes.sheetBadge),
            title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(b.checked ? 'Card bill' : 'Card bill · not checked by the model yet'),
          ),
          Amount(
            key: const ValueKey('bill-amount'),
            settled || b.leftMinor == 0 ? b.totalMinor : b.leftMinor,
            paiseIfAny: true,
            style: heroAmountStyle(context, size: 44),
          ),
          const SizedBox(height: Space.xs),
          Text(
            key: const ValueKey('bill-status'),
            status,
            style: t.bodyMedium?.copyWith(color: tone, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Space.xl),
          GroupedRows(
            children: [
              _Line(Icons.receipt_long_outlined, 'Total due', Amount(b.totalMinor, paiseIfAny: true)),
              if (b.minimumMinor case final min?) _Line(Icons.low_priority, 'Minimum', Amount(min, paiseIfAny: true)),
              _Line(Icons.event_outlined, 'Due', Text('${dayMonth(b.dueOn)} ${b.dueOn.year}')),
              if (b.status.paidMinor > 0)
                _Line(Icons.check_circle_outline, 'Paid', Amount(b.status.paidMinor, paiseIfAny: true)),
            ],
          ),
          const SizedBox(height: Space.md),
          Text(
            'Paying the bill is not spend: the card\'s purchases were already counted. A payment from your bank '
            'that names this card marks it paid.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          if (widget.actions != null && !b.status.settled) ...[
            const SizedBox(height: Space.lg),
            if (_marked)
              TonalButton(
                key: const ValueKey('bill-unmark'),
                expand: true,
                onPressed: _busy ? null : () => _mark(false),
                label: 'Not paid yet',
              )
            else
              FilledButton(
                key: const ValueKey('bill-mark'),
                onPressed: _busy ? null : () => _mark(true),
                child: const Text('Mark as paid'),
              ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            Icon(icon, size: 18, color: muted),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(label, style: t.bodyMedium?.copyWith(color: muted)),
            ),
            DefaultTextStyle.merge(
              style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
              child: value,
            ),
          ],
        ),
      ),
    );
  }
}
