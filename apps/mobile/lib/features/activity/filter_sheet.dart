import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../overview/overview_page.dart' show shortDate;
import 'activity_filters.dart';
import 'txn_row.dart' show CategoryBadge;

/// Activity's filter sheet (F1): direction, dates, amount, categories,
/// accounts and the "show only" toggles, edited as a draft; "Show N
/// payments" (a live count with the search) applies it, "Clear all" empties
/// the draft. Resolves to the filters to apply, or null when closed without.
Future<ActivityFilters?> showActivityFilters(
  BuildContext context, {
  required ActivityFilters current,
  required List<Txn> txns,
  String query = '',
  required DateTime today,
}) => showAppSheet<ActivityFilters>(
  context,
  builder: (_) => FilterSheet(current: current, txns: txns, query: query, today: today),
);

/// The quick amounts' labels (generic, so shown in privacy mode too).
String amountPresetLabel(AmountRange a) => switch (a) {
  AmountRange.under200 => 'Under ₹200',
  AmountRange.from200to1000 => '₹200–1,000',
  AmountRange.over1000 => 'Over ₹1,000',
  _ => 'Custom',
};

/// A range's label: a preset's name, or what the owner typed (masked in
/// privacy mode, `inlineAmount`).
String amountLabel(BuildContext context, AmountRange a) {
  if (a.isPreset) return amountPresetLabel(a);
  return switch ((a.minMinor, a.maxMinor)) {
    (final lo?, final hi?) => '${inlineAmount(context, lo)}–${inlineAmount(context, hi)}',
    (final lo?, null) => '${inlineAmount(context, lo)} or more',
    (null, final hi?) => 'Up to ${inlineAmount(context, hi)}',
    _ => 'Any amount',
  };
}

/// "3 Dec", "16–22 Nov", "30 Nov – 6 Dec".
String rangeLabel(DateTime from, DateTime to) {
  if (from == to) return shortDate(from);
  if (from.year == to.year && from.month == to.month) return '${from.day}–${shortDate(to)}';
  return '${shortDate(from)} – ${shortDate(to)}';
}

/// [minor] paise as typed rupees: "200", or "199.99" when there are paise;
/// empty for null.
String rupeesText(int? minor) {
  if (minor == null) return '';
  final paise = minor % 100;
  return paise == 0 ? '${minor ~/ 100}' : '${minor ~/ 100}.${paise.toString().padLeft(2, '0')}';
}

/// Typed rupees ("199", "199.5", "199.99") in paise; null when empty.
int? paiseOf(String text) {
  final m = RegExp(r'^(\d+)?(?:\.(\d{0,2}))?$').firstMatch(text.trim());
  if (m == null || (m.group(1) == null && (m.group(2) ?? '').isEmpty)) return null;
  final rupees = int.parse(m.group(1) ?? '0');
  final paise = int.parse((m.group(2) ?? '').padRight(2, '0'));
  return rupees * 100 + paise;
}

class FilterSheet extends StatefulWidget {
  const FilterSheet({super.key, required this.current, required this.txns, this.query = '', required this.today});
  final ActivityFilters current;
  final List<Txn> txns;
  final String query;
  final DateTime today;

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late var _draft = widget.current;

  /// The custom amount fields are showing (a range that is not a preset).
  late var _customAmount = widget.current.amount != null && !widget.current.amount!.isPreset;

  /// The custom bounds in rupees, paise when there are any ("199.99"): a
  /// preset taken over by "Custom" keeps its exact bounds.
  late final _min = TextEditingController(text: rupeesText(widget.current.amount?.minMinor));
  late final _max = TextEditingController(text: rupeesText(widget.current.amount?.maxMinor));

  /// The payments the search keeps (fixed while the sheet is open): the
  /// live count runs only the filters over them.
  late final List<Txn> _searched;

  /// What the payments offer (once, when the sheet opens): their
  /// categories in the app's order, their accounts by how often they are
  /// used; a chosen one stays even when no payment has it now.
  late final List<Category> _categories;
  late final List<String> _accounts;
  late final bool _anySplit;
  late final DateTime _earliest;

  late int _count;

  @override
  void initState() {
    super.initState();
    final cats = <Category>{...widget.current.categories};
    final uses = <String, int>{for (final a in widget.current.accounts) a: 0};
    var anySplit = false;
    var earliest = widget.today;
    for (final t in widget.txns) {
      cats.add(t.category);
      if (t.account case final a?) uses[a] = (uses[a] ?? 0) + 1;
      if (t.splitWith.isNotEmpty) anySplit = true;
      if (t.at.isBefore(earliest)) earliest = t.at;
    }
    _categories = [
      for (final c in Category.values)
        if (cats.contains(c)) c,
    ];
    // Most used first, then by name (the same order every time).
    _accounts = uses.keys.toList()
      ..sort((a, b) {
        final byUse = uses[b]!.compareTo(uses[a]!);
        return byUse != 0 ? byUse : a.compareTo(b);
      });
    _anySplit = anySplit || widget.current.split;
    _earliest = DateTime(earliest.year, earliest.month, earliest.day);
    final q = widget.query.trim().toLowerCase();
    _searched = [
      for (final t in widget.txns)
        if (ActivityFilters.searchMatches(t, q)) t,
    ];
    _count = _draft.count(_searched, today: widget.today);
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _set(ActivityFilters next) => setState(() {
    _draft = next;
    _count = _draft.count(_searched, today: widget.today);
  });

  /// "Custom": the fields start from the range chosen now (exact paise).
  void _custom() {
    _customAmount = true;
    _min.text = rupeesText(_draft.amount?.minMinor);
    _max.text = rupeesText(_draft.amount?.maxMinor);
    _typed();
  }

  void _typed() {
    final range = AmountRange(minMinor: paiseOf(_min.text), maxMinor: paiseOf(_max.text));
    _set(_draft.copyWith(amount: () => range.isEmpty ? null : range));
  }

  void _clearAll() {
    _min.clear();
    _max.clear();
    _customAmount = false;
    _set(ActivityFilters.none);
  }

  DateTime get _today => DateTime(widget.today.year, widget.today.month, widget.today.day);

  Future<void> _pickDates() async {
    final now = _today;
    final current = _draft.dates?.daysOn(now);
    final last = current != null && current.$2.isAfter(now) ? current.$2 : now;
    final first = current != null && current.$1.isBefore(_earliest) ? current.$1 : _earliest;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: first.isAfter(last) ? last : first,
      lastDate: last,
      currentDate: now,
      initialDateRange: current == null ? null : DateTimeRange(start: current.$1, end: current.$2),
      helpText: 'Show payments from',
    );
    if (picked == null || !mounted) return;
    _set(_draft.copyWith(dates: () => DateRangeFilter(picked.start, picked.end)));
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: Space.xl, bottom: Space.sm),
    child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
  );

  Widget _chips(List<Widget> chips) => Wrap(spacing: Space.sm, runSpacing: Space.sm, children: chips);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final d = _draft;
    final hidden = PrivacyMode.of(context)?.value ?? false;
    final dates = d.dates;
    final amount = d.amount;

    final body = <Widget>[
      _label('Direction'),
      // At large text the three words would break inside a segment: chips
      // that wrap instead.
      if (largeText(context))
        _chips([
          for (final (v, label) in _directions)
            ChoiceChip(
              key: ValueKey('segment-$v'),
              label: Text(label),
              selected: d.direction == v,
              onSelected: (_) => _set(d.copyWith(direction: v)),
            ),
        ])
      else
        SegmentedControl<Direction>(
          key: const ValueKey('filter-direction'),
          expand: true,
          segments: _directions,
          selected: d.direction,
          onChanged: (v) => _set(d.copyWith(direction: v)),
        ),
      Padding(
        padding: const EdgeInsets.only(top: Space.sm, left: Space.xs),
        child: Text('Card bill payments show only under All.', style: t.bodySmall?.copyWith(color: c.muted)),
      ),
      _label('When'),
      _chips([
        ChoiceChip(
          key: const ValueKey('filter-date-any'),
          label: const Text('Any time'),
          selected: dates == null,
          onSelected: (_) => _set(d.copyWith(dates: () => null)),
        ),
        for (final p in [DatePreset.last7, DatePreset.thisMonth, DatePreset.lastMonth])
          ChoiceChip(
            key: ValueKey('filter-date-${p.name}'),
            label: Text(p.label),
            selected: dates?.preset == p,
            onSelected: (_) => _set(d.copyWith(dates: () => DateRangeFilter.preset(p))),
          ),
        ChoiceChip(
          key: const ValueKey('filter-date-custom'),
          avatar: Icon(
            Icons.event_outlined,
            size: Sizes.iconSmall,
            color: dates?.preset == DatePreset.custom ? c.onAccent : c.muted,
          ),
          label: Text(switch (dates) {
            final d? when d.preset == DatePreset.custom => rangeLabel(d.daysOn(_today).$1, d.daysOn(_today).$2),
            _ => 'Pick dates…',
          }),
          selected: dates?.preset == DatePreset.custom,
          onSelected: (_) => _pickDates(),
        ),
      ]),
      _label('Amount'),
      _chips([
        ChoiceChip(
          key: const ValueKey('filter-amount-any'),
          label: const Text('Any amount'),
          selected: amount == null && !_customAmount,
          onSelected: (_) {
            _customAmount = false;
            _set(d.copyWith(amount: () => null));
          },
        ),
        for (final (i, p) in AmountRange.presets.indexed)
          ChoiceChip(
            key: ValueKey('filter-amount-$i'),
            label: Text(amountPresetLabel(p)),
            selected: !_customAmount && amount == p,
            onSelected: (_) {
              _customAmount = false;
              _set(d.copyWith(amount: () => p));
            },
          ),
        ChoiceChip(
          key: const ValueKey('filter-amount-custom'),
          label: const Text('Custom'),
          selected: _customAmount,
          onSelected: (_) => _custom(),
        ),
      ]),
      if (_customAmount)
        Padding(
          padding: const EdgeInsets.only(top: Space.md),
          child: Row(
            children: [
              Expanded(child: _rupeesField(const ValueKey('filter-amount-min'), _min, 'Min', hidden)),
              const SizedBox(width: Space.md),
              Expanded(child: _rupeesField(const ValueKey('filter-amount-max'), _max, 'Max', hidden)),
            ],
          ),
        ),
      if (_categories.isNotEmpty) ...[
        _label('Categories'),
        _chips([
          for (final cat in _categories)
            FilterChip(
              key: ValueKey('filter-category-${cat.name}'),
              // Selected: the icon in onAccent on the accent fill (a tinted
              // badge all but vanished on pear in dark).
              avatar: d.categories.contains(cat)
                  ? Icon(cat.icon, size: Sizes.iconSmall, color: c.onAccent)
                  : CategoryBadge(cat, size: Sizes.avatarTiny),
              label: Text(cat.label),
              selected: d.categories.contains(cat),
              onSelected: (on) => _set(d.copyWith(categories: _toggled(d.categories, cat, on))),
            ),
        ]),
      ],
      if (_accounts.isNotEmpty) ...[
        _label('Accounts and cards'),
        _chips([
          for (final a in _accounts)
            FilterChip(
              key: ValueKey('filter-account-$a'),
              label: Text(a),
              selected: d.accounts.contains(a),
              onSelected: (on) => _set(d.copyWith(accounts: _toggled(d.accounts, a, on))),
            ),
        ]),
      ],
      _label('Show only'),
      GroupedRows(
        children: [
          if (_anySplit) _toggle('split', 'Split', 'Shared with people', d.split, (v) => _set(d.copyWith(split: v))),
          _toggle('labelled', 'Labelled', 'Named with a quick label', d.labelled, (v) => _set(d.copyWith(labelled: v))),
          _toggle('unusual', 'Unusual', 'Flagged when it came in', d.unusual, (v) => _set(d.copyWith(unusual: v))),
          _toggle(
            'unverified',
            'Not verified yet',
            "Read from a message, not checked yet. Payments you added aren't included.",
            d.unverified,
            (v) => _set(d.copyWith(unverified: v)),
          ),
          _toggle('ai', 'Read by AI', 'The on-device model read it', d.readByAi, (v) => _set(d.copyWith(readByAi: v))),
        ],
      ),
      const SizedBox(height: Space.lg),
    ];

    final show = FilledButton(
      key: const ValueKey('filter-apply'),
      onPressed: () => Navigator.of(context).pop(_draft),
      child: Text(_count == 1 ? 'Show 1 payment' : 'Show $_count payments', textAlign: TextAlign.center),
    );
    final clear = TextButton(
      key: const ValueKey('filter-clear-all'),
      onPressed: d.isEmpty && !_customAmount ? null : _clearAll,
      child: const Text('Clear all'),
    );
    return SheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The header stays while the choices scroll.
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, 0),
            child: SheetHeader(title: 'Filters', subtitle: Text(d.isEmpty ? 'Showing every payment.' : _summary(d))),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, 0, Space.xl, 0),
              children: body,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: largeText(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      show,
                      const SizedBox(height: Space.xs),
                      clear,
                    ],
                  )
                : Row(
                    children: [
                      clear,
                      const SizedBox(width: Space.md),
                      Expanded(child: show),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// "2 filters on.", for the header.
  String _summary(ActivityFilters d) {
    final n = d.activeCount;
    return n == 1 ? '1 filter on.' : '$n filters on.';
  }

  static const _directions = [(Direction.any, 'All'), (Direction.spent, 'Spent'), (Direction.received, 'Received')];

  static Set<T> _toggled<T>(Set<T> set, T value, bool on) =>
      Set.unmodifiable(on ? {...set, value} : ({...set}..remove(value)));

  Widget _toggle(String key, String title, String subtitle, bool value, ValueChanged<bool> onChanged) => MergeSemantics(
    child: ListRow(
      key: ValueKey('filter-toggle-$key'),
      title: title,
      subtitle: subtitle,
      onTap: () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    ),
  );

  Widget _rupeesField(Key key, TextEditingController controller, String label, bool hidden) => TextField(
    key: key,
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    obscureText: hidden,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'^\d{0,9}(\.\d{0,2})?')),
      LengthLimitingTextInputFormatter(12),
    ],
    decoration: InputDecoration(labelText: label, prefixText: '₹ '),
    onChanged: (_) => _typed(),
  );
}
