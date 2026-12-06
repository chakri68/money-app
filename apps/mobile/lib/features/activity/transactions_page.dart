import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/entry_actions.dart';
import '../../app/receipts.dart';
import '../../app/payee_memory.dart';
import '../../app/insights.dart' show Period, SpendQuery, evaluate, paymentsOf;
import '../../app/money_view.dart' show PageHeader, StateCard, StateTone;
import '../../app/motion.dart';
import '../../app/review_actions.dart';
import '../../app/route_focus.dart';
import '../../app/routes.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../entry/entry_sheet.dart';
import '../overview/overview_page.dart' show shortDate;
import '../splits/split_editor.dart';
import 'txn_row.dart';
import 'txn_sheet.dart';

/// Activity (spec §7): search, filter chips, transactions grouped by day.
/// A link (`money://activity?day=…`, `from=…&to=…`, `filter=…`, through
/// [focus]) shows one day or week, with a chip that clears it, and picks a
/// filter.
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
    this.receipts,
    this.payees,
    this.payeeMemory,
    this.accounts = const [],
    this.lastEntryAccount,
    this.trackedFrom,
    this.focus,
    this.groups = const [],
  });
  final List<Txn> txns;

  /// Groups (T14), archived ones too: a payment's sheet names its group.
  final List<GroupView> groups;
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

  /// Receipts on a payment's sheet (T19).
  final ReceiptActions? receipts;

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

  /// Links to Activity (the shell's route handler): the page takes each
  /// once and shows its day or week and filter.
  final RouteFocus<ActivityRoute>? focus;

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  /// Null: all.
  ActivityFilter? _filter;
  var _query = '';
  final _search = TextEditingController();
  final _scroll = ScrollController();

  /// The days shown (both included), from a link; null: all.
  (DateTime, DateTime)? _days;

  /// Payment ids on screen at the first build: a payment that arrives later
  /// fades in (keyed rows), the first screenful does not.
  late final Set<String> _seen;

  /// Payments that arrived while the list showed, and when: each fades in
  /// once, when its row is first built within [_fadeWithin] of arriving
  /// (a row built again after scrolling away does not fade again).
  final _toFade = <String, DateTime>{};
  static const _fadeWithin = Duration(seconds: 1);

  bool _fades(String? id) {
    final at = id == null ? null : _toFade.remove(id);
    return at != null && DateTime.now().difference(at) < _fadeWithin;
  }

  /// On screen when last built (`Visibility.of`): payments that came while
  /// the tab was hidden show without fading when it comes back.
  var _visible = false;
  var _cameBack = false;

  /// A link asked for "Split": checked against the payments at the next
  /// build (fresh, even when the link came while the tab was hidden).
  var _checkSplit = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = Visibility.of(context);
    if (visible && !_visible) _cameBack = true;
    _visible = visible;
  }

  @override
  void initState() {
    super.initState();
    _seen = {for (final t in widget.txns) ?t.id};
    widget.focus?.addListener(_linked);
    _apply(widget.focus?.take());
  }

  @override
  void didUpdateWidget(TransactionsPage old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      old.focus?.removeListener(_linked);
      widget.focus?.addListener(_linked);
    }
  }

  @override
  void dispose() {
    widget.focus?.removeListener(_linked);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _linked() {
    final route = widget.focus?.take();
    if (route == null || !mounted) return;
    setState(() => _apply(route));
    // The list starts again at the top: the day or week is all there is.
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// A link sets the view: its days (or all), its filter (or All), no search.
  void _apply(ActivityRoute? route) {
    if (route == null) return;
    _days = switch ((route.from, route.to)) {
      (final from?, final to?) => (from, to),
      _ => null,
    };
    // "Split" shows only when something is split (checked in build).
    _filter = ActivityFilter.values.asNameMap()[route.filter];
    _checkSplit = _filter == ActivityFilter.split;
    _search.clear();
    _query = '';
  }

  /// "Today", "Yesterday", "3 Dec" (as the day headers), "16–22 Nov", or
  /// "30 Nov – 6 Dec".
  String _daysLabel((DateTime, DateTime) days) {
    final (from, to) = days;
    if (from == to) return _dayLabel(from);
    if (from.year == to.year && from.month == to.month) return '${from.day}–${shortDate(to)}';
    return '${shortDate(from)} – ${shortDate(to)}';
  }

  bool _keep(Txn t) {
    final q = _query.trim().toLowerCase();
    // The name shown, its category, and the payee as the message wrote it
    // (a UPI id or bank name) and the suggested name.
    if (q.isNotEmpty && ![t.title, t.category.label, ?t.payee, ?t.merchant].any((s) => s.toLowerCase().contains(q))) {
      return false;
    }
    if (_days case (final from, final to)) {
      final day = DateTime(t.at.year, t.at.month, t.at.day);
      if (day.isBefore(from) || day.isAfter(to)) return false;
    }
    return switch (_filter) {
      null => true,
      // A card bill payment is neither (T11 review M6).
      ActivityFilter.spent => !t.credit && !t.transfer,
      ActivityFilter.received => t.credit && !t.transfer,
      ActivityFilter.split => t.splitWith.isNotEmpty,
      ActivityFilter.ai => t.source == TxnSource.ai,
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

  /// The shown payments by day, newest first, for the inputs they were
  /// grouped for (the payments, search, filter and days): grouped again only
  /// when one changes, not on every build.
  List<(DateTime, List<Txn>)> _byDay = const [];
  Object? _groupedFor;
  var _dayIndex = <DateTime, int>{};
  final _dayTotals = <DateTime, int>{};

  List<(DateTime, List<Txn>)> _grouped() {
    final inputs = (widget.txns, _query, _filter, _days);
    if (_groupedFor == inputs) return _byDay;
    final byDay = <DateTime, List<Txn>>{};
    for (final tx in widget.txns.where(_keep)) {
      byDay.putIfAbsent(DateTime(tx.at.year, tx.at.month, tx.at.day), () => []).add(tx);
    }
    _groupedFor = inputs;
    _byDay = [for (final e in byDay.entries) (e.key, e.value)];
    _dayIndex = {for (final (i, (day, _)) in _byDay.indexed) day: i};
    _dayTotals.clear();
    return _byDay;
  }

  /// What [day] spent among [txns] (insights), once per grouping.
  int _dayTotal(DateTime day, List<Txn> txns) =>
      _dayTotals[day] ??= evaluate(SpendQuery(period: Period.day(day)), paymentsOf(txns)).all.totalMinor;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    if (_checkSplit) {
      _checkSplit = false;
      if (!widget.txns.any((t) => t.splitWith.isNotEmpty)) _filter = null;
    }
    final byDay = _grouped();
    final pad = pagePadding(context);
    // Payments new since the last build fade in once, if the list showed
    // when they came.
    final arrived = {
      for (final tx in widget.txns)
        if (tx.id case final id? when !_seen.contains(id)) id,
    };
    _seen.addAll(arrived);
    final now = DateTime.now();
    _toFade.removeWhere((_, at) => now.difference(at) >= _fadeWithin);
    if (_visible && !_cameBack) {
      for (final id in arrived) {
        _toFade[id] = now;
      }
    }
    _cameBack = false;

    final days = _days;
    return CustomScrollView(
      controller: _scroll,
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
                  // A rounded field on card, no outline (the mockup).
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(Radii.tile),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(Radii.tile),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(Radii.tile),
                    borderSide: BorderSide(color: c.accent, width: 1.5),
                  ),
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
                    if (days != null)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: InputChip(
                          key: const ValueKey('activity-days'),
                          // An inverted pill like a selected chip: it is on.
                          avatar: Icon(Icons.event_outlined, size: 18, color: c.background),
                          deleteIconColor: c.background,
                          label: Text(_daysLabel(days), style: const TextStyle(fontWeight: FontWeight.w600)),
                          selected: true,
                          showCheckmark: false,
                          deleteButtonTooltipMessage: 'Show all days',
                          onDeleted: () => setState(() => _days = null),
                        ),
                      ),
                    for (final (f, label) in [
                      (null, 'All'),
                      (ActivityFilter.spent, 'Spent'),
                      (ActivityFilter.received, 'Received'),
                      // Only when something is split.
                      if (widget.txns.any((t) => t.splitWith.isNotEmpty)) (ActivityFilter.split, 'Split'),
                      (ActivityFilter.ai, 'Read by AI'),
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
        if (byDay.isEmpty)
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
                      days != null && _query.isEmpty && _filter == null
                          ? 'Nothing on ${days.$1 == days.$2 ? shortDate(days.$1) : _daysLabel(days)}.'
                          : 'Nothing matches.',
                      textAlign: TextAlign.center,
                      style: t.bodyMedium?.copyWith(color: c.muted),
                    ),
            ),
          ),
        // One lazy list of day groups (PERF-1): only the days on screen are
        // built (a sliver per day built every row of the whole history).
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, 0),
          sliver: SliverList.builder(
            itemCount: byDay.length,
            findChildIndexCallback: (key) => key is ValueKey<DateTime> ? _dayIndex[key.value] : null,
            itemBuilder: (context, i) {
              final (day, txns) = byDay[i];
              return Padding(
                key: ValueKey<DateTime>(day),
                padding: const EdgeInsets.only(top: Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The day, and what it spent (insights), muted 13 px.
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xxs),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(_dayLabel(day), style: t.bodySmall?.copyWith(color: c.muted)),
                          ),
                          Amount(_dayTotal(day, txns), compact: true, style: t.bodySmall?.copyWith(color: c.muted)),
                        ],
                      ),
                    ),
                    // Rows straight on the page (the mockup): no card per day.
                    for (final tx in txns)
                      _Arriving(
                        key: tx.id == null ? null : ValueKey('txn-${tx.id}'),
                        animate: _fades(tx.id),
                        child: TxnRow(
                          tx,
                          onTap: () => showTxnSheet(
                            context,
                            tx,
                            details: widget.details,
                            decisions: widget.decisions,
                            splits: widget.splits,
                            knownPeople: widget.knownPeople,
                            entries: widget.entries,
                            receipts: widget.receipts,
                            payees: widget.payees,
                            payeeMemory: widget.payeeMemory,
                            accounts: widget.accounts,
                            trackedFrom: widget.trackedFrom,
                            groups: widget.groups,
                          ),
                          onLongPress: widget.splits == null || tx.id == null ? null : () => _split(context, tx),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: pad.bottom)),
      ],
    );
  }
}

/// A row that fades and slides in once when it [animate]s (a payment that
/// arrived while the list was showing); otherwise it is just [child].
class _Arriving extends StatelessWidget {
  const _Arriving({super.key, required this.animate, required this.child});
  final bool animate;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Always the same widget, so a row's state survives; only an arriving
    // row starts at 0.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: animate ? 0 : 1, end: 1),
      duration: Motion.of(context, Motion.fast),
      curve: Motion.enter,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, (1 - v) * Space.sm), child: child),
      ),
      child: child,
    );
  }
}
