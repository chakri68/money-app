import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/glass.dart';
import '../../app/money_view.dart' show StateCard;
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/txn_detail.dart';
import '../overview/overview_page.dart' show shortDate;
import 'txn_row.dart';
import 'txn_sheet.dart';

/// Activity (spec §7): search, filter chips, transactions grouped by day.
class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key, required this.txns, this.now, this.details, this.decisions});
  final List<Txn> txns;
  final DateTime? now;

  /// Loads a tapped transaction's linked messages for its detail sheet.
  final TxnDetailSource? details;

  /// Undo for the user's decisions behind a transaction, in its sheet.
  final ReviewActions? decisions;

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
    if (q.isNotEmpty &&
        !t.title.toLowerCase().contains(q) &&
        !t.category.label.toLowerCase().contains(q)) {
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
    final scheme = Theme.of(context).colorScheme;
    final days = <DateTime, List<Txn>>{};
    for (final tx in widget.txns.where(_keep)) {
      days
          .putIfAbsent(DateTime(tx.at.year, tx.at.month, tx.at.day), () => [])
          .add(tx);
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(
            children: [
              Text(
                'Activity',
                style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              Glass(
                radius: 28,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    icon: const Icon(Icons.search),
                    hintText: 'Search payees, categories',
                    border: InputBorder.none,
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
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (f, label) in [
                      (_Filter.all, 'All'),
                      (_Filter.spent, 'Spent'),
                      (_Filter.received, 'Received'),
                      // Only when something is split (no source yet on the phone).
                      if (widget.txns.any((t) => t.splitWith.isNotEmpty)) (_Filter.split, 'Split'),
                      (_Filter.ai, 'Read by AI'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                          showCheckmark: false,
                          shape: const StadiumBorder(),
                          side: BorderSide(
                            color: _filter == f
                                ? scheme.primary
                                : Colors.white.withValues(alpha: 0.25),
                          ),
                          labelStyle: TextStyle(
                            color: _filter == f
                                ? scheme.onPrimary
                                : scheme.onSurface,
                            fontWeight: _filter == f ? FontWeight.w600 : null,
                          ),
                          backgroundColor: scheme.surface.withValues(
                            alpha: 0.35,
                          ),
                          selectedColor: scheme.primary,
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
            padding: const EdgeInsets.all(32),
            sliver: SliverToBoxAdapter(
              child: widget.txns.isEmpty
                  ? const StateCard(
                      icon: Icons.receipt_long_outlined,
                      title: 'No payments yet',
                      detail: "Payments appear here once your bank's messages are read.",
                    )
                  : Text(
                      'Nothing matches.',
                      textAlign: TextAlign.center,
                      style: t.bodyMedium,
                    ),
            ),
          ),
        for (final MapEntry(key: day, value: txns) in days.entries)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(_dayLabel(day), style: t.titleSmall),
                        ),
                        Amount(
                          txns
                              .where((x) => !x.credit)
                              .fold(0, (a, x) => a + x.amountMinor),
                          compact: true,
                          style: t.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // One blurred card per day keeps blur cost bounded.
                  Glass(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    child: Column(
                      children: [
                        for (final tx in txns)
                          TxnRow(tx, onTap: () => showTxnSheet(context, tx, details: widget.details, decisions: widget.decisions)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }
}
