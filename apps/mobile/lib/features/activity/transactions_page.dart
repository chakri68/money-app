import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/entry_actions.dart';
import '../../app/payee_memory.dart';
import '../../app/insights.dart' show Period, SpendQuery, evaluate, paymentsOf;
import '../../app/money_view.dart' show PageHeader, StateCard, StateTone;
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../entry/entry_sheet.dart';
import '../overview/overview_page.dart' show shortDate;
import '../splits/split_editor.dart';
import 'txn_row.dart';
import 'txn_sheet.dart';

/// Activity (spec §7): search, filter chips, transactions grouped by day.
class TransactionsPage extends StatefulWidget {
  const TransactionsPage({
    super.key,
    required this.txns,
    this.now,
    this.details,
    this.decisions,
    this.splits,
    this.knownPeople = const [],
    this.entries,
    this.payees,
    this.payeeMemory,
    this.accounts = const [],
    this.lastEntryAccount,
    this.trackedFrom,
  });
  final List<Txn> txns;
  final DateTime? now;

  /// Loads a tapped transaction's linked messages for its detail sheet.
  final TxnDetailSource? details;

  /// Undo for the user's decisions behind a transaction, in its sheet.
  final ReviewActions? decisions;

  /// Splitting a payment: from its sheet, or a long press on its row.
  final SplitActions? splits;

  /// People split with before (the split editor's suggestions).
  final List<String> knownPeople;

  /// Adding payments by hand ("+"), editing or deleting them, and changing
  /// a category from a payment's sheet. Without it there is no "+".
  final EntryActions? entries;

  /// Changing a payee's category from a payment's sheet, and what the user
  /// chose per payee (the add sheet's category).
  final PayeeActions? payees;
  final PayeeMemory? payeeMemory;

  /// What a payment entered by hand can name (cash first).
  final List<AccountChoice> accounts;

  /// The account the last payment entered by hand named (the add sheet's
  /// default when the payee gives none).
  final String? lastEntryAccount;

  /// The first day counted: payments entered by hand start there.
  final DateTime? trackedFrom;

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

enum _Filter { all, spent, received, split, ai }

class _TransactionsPageState extends State<TransactionsPage> {
  var _filter = _Filter.all;
  var _query = '';
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _keep(Txn t) {
    final q = _query.trim().toLowerCase();
    // The name shown, its category, and the payee as the message wrote it
    // (a UPI id or bank name) and the suggested name.
    if (q.isNotEmpty && ![t.title, t.category.label, ?t.payee, ?t.merchant].any((s) => s.toLowerCase().contains(q))) {
      return false;
    }
    return switch (_filter) {
      _Filter.all => true,
      _Filter.spent => !t.credit,
      _Filter.received => t.credit,
      _Filter.split => t.splitWith.isNotEmpty,
      _Filter.ai => t.source == TxnSource.ai,
    };
  }

  void _add(BuildContext context) => showEntrySheet(
    context,
    actions: widget.entries!,
    accounts: widget.accounts,
    trackedFrom: widget.trackedFrom,
    payees: widget.payeeMemory,
    lastAccount: widget.lastEntryAccount,
    now: widget.now == null ? null : () => widget.now!,
  );

  /// Long press: the split editor straight away.
  Future<void> _split(BuildContext context, Txn tx) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final done = await showSplitEditor(context, tx, actions: widget.splits!, knownPeople: widget.knownPeople);
    if (done == null) return;
    messenger?.showSnackBar(SnackBar(content: Text(done == SplitEdit.saved ? 'Split saved.' : 'Split deleted.')));
  }

  String _dayLabel(DateTime d) {
    final now = widget.now ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    return switch (diff) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => shortDate(d),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final days = <DateTime, List<Txn>>{};
    for (final tx in widget.txns.where(_keep)) {
      days.putIfAbsent(DateTime(tx.at.year, tx.at.month, tx.at.day), () => []).add(tx);
    }
    final pad = pagePadding(context);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
          sliver: SliverList.list(
            children: [
              PageHeader('Activity', actions: [if (widget.entries != null) addPaymentButton(() => _add(context))]),
              const SizedBox(height: Space.md),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search, color: c.muted),
                  hintText: 'Search payees, categories',
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() {
                            _search.clear();
                            _query = '';
                          }),
                        ),
                ),
              ),
              const SizedBox(height: Space.md),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  children: [
                    for (final (f, label) in [
                      (_Filter.all, 'All'),
                      (_Filter.spent, 'Spent'),
                      (_Filter.received, 'Received'),
                      // Only when something is split.
                      if (widget.txns.any((t) => t.splitWith.isNotEmpty)) (_Filter.split, 'Split'),
                      (_Filter.ai, 'Read by AI'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: ChoiceChip(
                          // Colour comes from the chip theme (by state); weight here.
                          label: Text(
                            label,
                            style: TextStyle(fontWeight: _filter == f ? FontWeight.w600 : FontWeight.w500),
                          ),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (days.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad.left, Space.xxl, pad.right, 0),
            sliver: SliverToBoxAdapter(
              child: widget.txns.isEmpty
                  ? StateCard(
                      icon: Icons.receipt_long_outlined,
                      tone: StateTone.muted,
                      title: 'No payments yet',
                      detail: "Payments appear here once your bank's messages are read, or when you add one.",
                      action: widget.entries == null
                          ? null
                          : OutlinedButton(onPressed: () => _add(context), child: const Text('Add a payment')),
                    )
                  : Text(
                      'Nothing matches.',
                      textAlign: TextAlign.center,
                      style: t.bodyMedium?.copyWith(color: c.muted),
                    ),
            ),
          ),
        for (final MapEntry(key: day, value: txns) in days.entries)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad.left, Space.xxl, pad.right, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(_dayLabel(day), style: t.titleSmall?.copyWith(color: c.muted)),
                        ),
                        Amount(
                          evaluate(SpendQuery(period: Period.day(day)), paymentsOf(txns)).all.totalMinor,
                          compact: true,
                          style: t.labelMedium?.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  Surface(
                    padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
                    child: RowGroup(
                      indent: 52,
                      children: [
                        for (final tx in txns)
                          TxnRow(
                            tx,
                            onTap: () => showTxnSheet(
                              context,
                              tx,
                              details: widget.details,
                              decisions: widget.decisions,
                              splits: widget.splits,
                              knownPeople: widget.knownPeople,
                              entries: widget.entries,
                              payees: widget.payees,
                              payeeMemory: widget.payeeMemory,
                              accounts: widget.accounts,
                              trackedFrom: widget.trackedFrom,
                            ),
                            onLongPress: widget.splits == null || tx.id == null ? null : () => _split(context, tx),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: pad.bottom)),
      ],
    );
  }
}
