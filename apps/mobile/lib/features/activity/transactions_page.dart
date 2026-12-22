import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart' show TonalButton;
import '../../app/entry_actions.dart';
import '../../app/receipts.dart';
import '../../app/payee_memory.dart';
import '../../app/insights.dart' show MoneyFlow, Period, SpendQuery, evaluate, paymentsOf;
import '../../app/money_view.dart' show PageHeader, StateCard, StateTone;
import '../../app/motion.dart';
import '../../app/review_actions.dart';
import '../../app/route_focus.dart';
import '../../app/routes.dart';
import '../../app/reminders.dart' show Reminders;
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/theme.dart';
import '../../app/prefs.dart';
import '../../app/txn_detail.dart';
import '../entry/entry_sheet.dart';
import '../overview/overview_page.dart' show shortDate;
import '../splits/split_editor.dart';
import 'activity_filters.dart';
import 'activity_tip.dart';
import 'filter_sheet.dart';
import 'txn_row.dart';
import 'txn_sheet.dart';

/// Activity (spec §7): search, filters that stack (F1, [ActivityFilters]:
/// a sheet, active ones as removable chips), transactions grouped by day.
/// A link (`money://activity?day=…`, `from=…&to=…`, `filter=…`, through
/// [focus]) sets the view: its days become the date filter (one source of
/// truth, its chip clears it) and its filter the only one on.
class TransactionsPage extends StatefulWidget {
  const TransactionsPage({
    super.key,
    required this.txns,
    this.now,
    this.clock,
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
    this.reminders,
    this.initialFilters = ActivityFilters.none,
    this.openFilters = false,
    this.prefs,
  });
  final List<Txn> txns;

  /// Settings (F5): the one-time tip remembers it was dismissed; null: no
  /// tip.
  final Prefs? prefs;

  /// The filters at the start (the preview's screenshots; a link still
  /// replaces them).
  final ActivityFilters initialFilters;

  /// Open the filter sheet after the first frame (the preview's
  /// `?open=filters`).
  final bool openFilters;

  /// Groups (T14), archived ones too: a payment's sheet names its group.
  final List<GroupView> groups;

  /// "Split on WhatsApp" on a payment's sheet (F6); null: not offered.
  final Reminders? reminders;
  final DateTime? now;

  /// The time now when [now] is not given (tests that cross midnight);
  /// else the wall clock.
  final DateTime Function()? clock;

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

class _TransactionsPageState extends State<TransactionsPage> with WidgetsBindingObserver {
  /// What the list keeps besides the search: in this page's state only (a
  /// restart shows everything; a link sets them).
  late ActivityFilters _filters = widget.initialFilters;
  var _query = '';
  final _search = TextEditingController();
  final _scroll = ScrollController();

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
    WidgetsBinding.instance.addObserver(this);
    _seen = {for (final t in widget.txns) ?t.id};
    widget.focus?.addListener(_linked);
    _apply(widget.focus?.take());
    if (widget.openFilters) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openFilters(context);
      });
    }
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
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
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

  /// A link sets the view: its days (or all) and its filter (or none), no
  /// search; filters picked by hand go.
  void _apply(ActivityRoute? route) {
    if (route == null) return;
    _linkCount++;
    _filters = ActivityFilters.fromRoute(route);
    // "Split" shows only when something is split (checked in build).
    _checkSplit = _filters.split;
    _search.clear();
    _query = '';
  }

  /// Links applied so far: a filter sheet opened before the latest link
  /// does not overwrite the view that link set.
  var _linkCount = 0;

  DateTime get _now => widget.now ?? (widget.clock ?? DateTime.now)();

  /// Rebuilds the page at the next local midnight, so a date preset ("Last
  /// 7 days") and the "Today"/"Yesterday" headers move on a screen left
  /// open with nothing else happening. One-shot, set again by that build;
  /// cancelled on dispose.
  Timer? _midnight;

  /// Back from the background: a sleeping phone holds Dart's timer (it
  /// counts awake time), so the day is looked at again now and the timer
  /// set afresh by the build.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    _midnight?.cancel();
    _midnight = null;
    setState(() {});
  }

  void _wakeAtMidnight() {
    if (_midnight != null) return;
    final now = _now;
    final next = DateTime(now.year, now.month, now.day + 1);
    // A second past midnight, so the build sees the new day.
    _midnight = Timer(next.difference(now) + const Duration(seconds: 1), () {
      _midnight = null;
      if (mounted) setState(() {});
    });
  }

  /// The date filter's chip: a preset's name, else "Today", "Yesterday",
  /// "3 Dec" (as the day headers), "16–22 Nov", or "30 Nov – 6 Dec".
  String _datesLabel(DateRangeFilter d) {
    final (from, to) = d.daysOn(_now);
    return switch (d.preset) {
      DatePreset.custom when from == to => _dayLabel(from),
      DatePreset.custom => rangeLabel(from, to),
      final p => p.label,
    };
  }

  /// "Nothing today.", "Nothing on 3 Dec.", "Nothing in the last 7 days."
  String _nothingIn(DateRangeFilter d) {
    final (from, to) = d.daysOn(_now);
    return switch (d.preset) {
      DatePreset.last7 => 'Nothing in the last 7 days.',
      DatePreset.thisMonth => 'Nothing this month.',
      DatePreset.lastMonth => 'Nothing last month.',
      DatePreset.custom when from == to => switch (_dayLabel(from)) {
        'Today' => 'Nothing today.',
        'Yesterday' => 'Nothing yesterday.',
        final day => 'Nothing on $day.',
      },
      DatePreset.custom => 'Nothing on ${rangeLabel(from, to)}.',
    };
  }

  void _setFilters(ActivityFilters next) {
    if (next == _filters) return;
    setState(() => _filters = next);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _openFilters(BuildContext context) async {
    final links = _linkCount;
    final picked = await showActivityFilters(context, current: _filters, txns: widget.txns, query: _query, today: _now);
    // A link that came while the sheet was open set the view: it wins.
    if (picked != null && mounted && links == _linkCount) _setFilters(picked);
  }

  /// The chips for the filters that are on, each with its own ×.
  List<Widget> _activeChips(BuildContext context) {
    final f = _filters;
    Widget chip(String key, String label, ActivityFilters without, {IconData? icon, String? tooltip}) => Padding(
      padding: const EdgeInsets.only(right: Space.xs),
      child: ActiveFilterChip(
        key: ValueKey(key),
        label: label,
        icon: icon,
        onPressed: () => _openFilters(context),
        removeTooltip: tooltip ?? 'Remove $label',
        onRemove: () => _setFilters(without),
      ),
    );
    // "Food +1" on the chip, "Remove Food and 1 more" on its ×.
    List<String> sorted<T>(Set<T> set, String Function(T) name) => [for (final x in set) name(x)]..sort();
    String some(List<String> names) => names.length == 1 ? names.first : '${names.first} +${names.length - 1}';
    String removeSome(List<String> names) =>
        names.length == 1 ? 'Remove ${names.first}' : 'Remove ${names.first} and ${names.length - 1} more';
    final cats = sorted(f.categories, (x) => x.label);
    final accts = sorted(f.accounts, (x) => x);

    return [
      if (f.dates case final d?)
        chip(
          'activity-days',
          _datesLabel(d),
          f.copyWith(dates: () => null),
          icon: Icons.event_outlined,
          tooltip: 'Show all days',
        ),
      if (f.direction != Direction.any)
        chip(
          'activity-direction',
          f.direction == Direction.spent ? 'Spent' : 'Received',
          f.copyWith(direction: Direction.any),
        ),
      if (cats.isNotEmpty)
        chip('activity-categories', some(cats), f.copyWith(categories: const {}), tooltip: removeSome(cats)),
      if (accts.isNotEmpty)
        chip('activity-accounts', some(accts), f.copyWith(accounts: const {}), tooltip: removeSome(accts)),
      if (f.amount case final a?)
        chip(
          'activity-amount',
          amountLabel(context, a),
          f.copyWith(amount: () => null),
          tooltip: 'Remove the amount filter',
        ),
      if (f.split) chip('activity-split', 'Split', f.copyWith(split: false)),
      if (f.labelled) chip('activity-labelled', 'Labelled', f.copyWith(labelled: false)),
      if (f.hasNote) chip('activity-note', 'Has note', f.copyWith(hasNote: false)),
      if (f.unusual) chip('activity-unusual', 'Unusual', f.copyWith(unusual: false)),
      if (f.unverified) chip('activity-unverified', 'Not verified yet', f.copyWith(unverified: false)),
      if (f.readByAi) chip('activity-ai', 'Read by AI', f.copyWith(readByAi: false)),
    ];
  }

  /// Quick filters not on yet: a tap turns one on (it joins the others).
  List<Widget> _suggestions(bool anySplit) {
    final f = _filters;
    Widget chip(String label, ActivityFilters next) => Padding(
      padding: const EdgeInsets.only(right: Space.sm),
      child: ActionChip(key: ValueKey('activity-add-$label'), label: Text(label), onPressed: () => _setFilters(next)),
    );
    return [
      if (f.direction != Direction.spent) chip('Spent', f.copyWith(direction: Direction.spent)),
      if (f.direction != Direction.received) chip('Received', f.copyWith(direction: Direction.received)),
      if (anySplit && !f.split) chip('Split', f.copyWith(split: true)),
      if (!f.readByAi) chip('Read by AI', f.copyWith(readByAi: true)),
    ];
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

  /// The shown payments by day, newest first, grouped again only when the
  /// payments, the search or the filters change, not on every build.
  final _grouping = ActivityGrouping();
  final _dayTotals = <DateTime, int>{};

  /// The total each day header shows, among the rows shown that day
  /// (insights): what came in when every row shown is money received
  /// (Received on, or a search or category that finds only income), else
  /// what was spent. Once per grouping.
  int _dayTotal(DateTime day, List<Txn> txns) => _dayTotals[day] ??= evaluate(
    SpendQuery(period: Period.day(day), flow: _received ? MoneyFlow.income : MoneyFlow.spend),
    paymentsOf(txns),
  ).all.totalMinor;

  bool get _received => _grouping.allReceived;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final anySplit = widget.txns.any((t) => t.splitWith.isNotEmpty);
    if (_checkSplit) {
      _checkSplit = false;
      if (!anySplit) _filters = _filters.copyWith(split: false);
    }
    // A date preset ("Last 7 days") is resolved against today here, so a
    // filter left on across midnight moves with the clock (one regroup).
    final byDay = _grouping.of(widget.txns, _query, _filters, _now);
    _wakeAtMidnight();
    if (_grouping.fresh) _dayTotals.clear();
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

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
          sliver: SliverList.list(
            children: [
              PageHeader('Activity', actions: [if (widget.entries != null) addPaymentButton(() => _add(context))]),
              if (widget.prefs case final prefs?) ActivityTip(prefs: prefs),
              const SizedBox(height: Space.md),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search, color: c.muted),
                  hintText: 'Search payees, categories, notes',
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
              // One row of chips: Filters, the filters that are on (each
              // with its ×), Clear, then quick ones to add. It grows with
              // large text.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: Space.sm),
                      child: ActionChip(
                        key: const ValueKey('activity-filters'),
                        avatar: Icon(Icons.tune, size: Sizes.iconSmall, color: c.text),
                        label: Text(
                          _filters.isEmpty ? 'Filters' : 'Filters · ${_filters.activeCount}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        onPressed: () => _openFilters(context),
                      ),
                    ),
                    ..._activeChips(context),
                    if (!_filters.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: Space.sm),
                        child: ActionChip(
                          key: const ValueKey('activity-clear'),
                          avatar: Icon(Icons.close, size: Sizes.iconSmall, color: c.text),
                          label: const Text('Clear'),
                          tooltip: 'Clear all filters',
                          onPressed: () => _setFilters(ActivityFilters.none),
                        ),
                      ),
                    ..._suggestions(anySplit),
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
                  : Column(
                      key: const ValueKey('activity-none'),
                      children: [
                        Text(
                          switch (_filters.dates) {
                            final d? when _query.isEmpty && _filters == ActivityFilters(dates: d) => _nothingIn(d),
                            _ when _filters.isEmpty => 'Nothing matches.',
                            _ when _query.trim().isNotEmpty => 'No payments match this search and these filters.',
                            _ => 'No payments match these filters.',
                          },
                          textAlign: TextAlign.center,
                          style: t.bodyMedium?.copyWith(color: c.muted),
                        ),
                        if (!_filters.isEmpty) ...[
                          const SizedBox(height: Space.md),
                          TonalButton(
                            key: const ValueKey('activity-none-clear'),
                            label: 'Clear filters',
                            onPressed: () => _setFilters(ActivityFilters.none),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        // One lazy list of day groups (PERF-1): only the days on screen are
        // built (a sliver per day built every row of the whole history).
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, 0),
          sliver: SliverList.builder(
            itemCount: byDay.length,
            findChildIndexCallback: (key) => key is ValueKey<DateTime> ? _grouping.indexOf(key.value) : null,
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
                          Amount(
                            _dayTotal(day, txns),
                            compact: true,
                            // Received money reads as it does on its rows.
                            credit: _received,
                            signed: _received,
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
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
                            reminders: widget.reminders,
                            payments: widget.txns,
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

/// A filter that is on, in Activity's chip row: an accent pill (like a
/// selected chip) with its label (a tap opens the filters) and a × that
/// takes it off. Both parts are at least [Sizes.target] square to the
/// touch; the pill is drawn inset inside them, so it looks like the chips
/// beside it (a chip's own delete area is only about 33 px wide).
class ActiveFilterChip extends StatelessWidget {
  const ActiveFilterChip({
    super.key,
    required this.label,
    required this.removeTooltip,
    required this.onRemove,
    this.onPressed,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final String removeTooltip;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(color: c.onAccent, fontWeight: FontWeight.w600);
    return Stack(
      alignment: AlignmentDirectional.centerStart,
      children: [
        // The pill, inset in the 48 px band; it ends under the ×.
        PositionedDirectional(
          start: 0,
          end: Space.sm,
          top: Space.sm,
          bottom: Space.sm,
          child: Material(color: c.accent, shape: const StadiumBorder()),
        ),
        Material(
          type: MaterialType.transparency,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                button: onPressed != null,
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: onPressed,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: Sizes.target),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(Space.md, Space.md, Space.xxs, Space.md),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (icon != null) ...[
                            Icon(icon, size: Sizes.iconSmall, color: c.onAccent),
                            const SizedBox(width: Space.xs),
                          ],
                          Text(label, style: style),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                child: Tooltip(
                  message: removeTooltip,
                  child: InkResponse(
                    key: const ValueKey('remove'),
                    onTap: onRemove,
                    radius: Sizes.target / 2,
                    child: SizedBox.square(
                      dimension: Sizes.target,
                      child: Icon(Icons.close, size: Sizes.iconSmall, color: c.onAccent),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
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
