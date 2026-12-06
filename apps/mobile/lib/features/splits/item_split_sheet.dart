import 'dart:async';

import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';

import '../../app/amount.dart';
import '../../app/amount_input.dart';
import '../../app/controls.dart';
import '../../app/groups.dart' show GroupProblem;
import '../../app/item_split.dart';
import '../../app/motion.dart';
import '../../app/people.dart' show KnownPerson;
import '../../app/person_chooser.dart';
import '../../app/person_sheet.dart' show PersonChange;
import '../../app/receipts.dart';
import '../../app/shell.dart' show keepOnLink;
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'split_editor.dart' show SplitEdit;

/// Opens "Split by items" (F2) for [txn] over its [receipts] (photos and
/// PDFs on this phone). Completes with [SplitEdit.saved] after a save, or
/// null when closed without one.
Future<SplitEdit?> showItemSplit(
  BuildContext context,
  Txn txn, {
  required List<ReceiptRef> receipts,
  required ItemSplits items,
  required SplitActions splits,
  List<String> knownPeople = const [],
}) => showAppSheet<SplitEdit>(
  context,
  // A link does not throw away what was assigned.
  routeSettings: keepOnLink,
  builder: (_) => ItemSplitSheet(txn: txn, receipts: receipts, items: items, splits: splits, knownPeople: knownPeople),
);

/// What the sheet shows.
enum ItemSplitPhase {
  /// Waiting for the saved state.
  loading,

  /// The job reads the receipt.
  reading,

  /// Not read (failed, stopped, no job here): try again or type the items.
  notRead,

  /// The items: checked, assigned, summed.
  items,
}

/// Split a payment by its receipt's items: the receipt is read in the
/// background (the model lane's job; the sheet only shows its saved
/// state), the reading is checked against the payment ([checkReceipt]),
/// the owner fixes any line that does not add up and gives each item to
/// one or more people, and the parts (items, then tax, service, tip and
/// discount in proportion) are saved as a plain split. Nothing is saved
/// until the receipt balances.
class ItemSplitSheet extends StatefulWidget {
  const ItemSplitSheet({
    super.key,
    required this.txn,
    required this.receipts,
    required this.items,
    required this.splits,
    this.knownPeople = const [],
  });
  final Txn txn;
  final List<ReceiptRef> receipts;
  final ItemSplits items;
  final SplitActions splits;
  final List<String> knownPeople;

  @override
  State<ItemSplitSheet> createState() => ItemSplitSheetState();
}

@visibleForTesting
class ItemSplitSheetState extends State<ItemSplitSheet> {
  var phase = ItemSplitPhase.loading;
  late ReceiptRef _receipt = widget.receipts.first;
  ReceiptRead? _read;
  ReadStart? _start;

  /// The working reading (as read, then as the owner edited it).
  ReceiptReading? reading;
  ReceiptReadVia? _via;
  final _people = <ItemPerson>[];
  var _assigned = <Set<String>>[];
  var _busy = false;
  String? _error;
  Timer? _poll;

  /// The split on the payment differs from the one saved by these items.
  var changedByHand = false;

  int get _payment => widget.txn.amountMinor;
  ItemSplits get _items => widget.items;

  @override
  void initState() {
    super.initState();
    _items.addListener(_changed);
    // People already in a split of this payment come along.
    for (final s in widget.txn.split?.shares ?? const <SplitShare>[]) {
      _people.add(ItemPerson(s.name, personId: s.personId));
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _items.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (phase == ItemSplitPhase.reading) unawaited(_refresh());
  }

  Future<void> _load() async {
    final id = widget.txn.id;
    if (id == null) return;
    try {
      // A split by items saved before, for this receipt and amount: as it was.
      final saved = await _items.assignment(id);
      if (saved != null &&
          saved.paymentMinor == _payment &&
          widget.receipts.any((r) => r.hash == saved.receiptHash) &&
          mounted) {
        setState(() {
          _receipt = widget.receipts.firstWhere((r) => r.hash == saved.receiptHash);
          reading = saved.reading;
          _people
            ..clear()
            ..addAll(saved.people);
          _assigned = [for (final a in saved.assigned) {...a}];
          // The payment's split is not the one these items saved: changed
          // (or deleted) by hand since. Saving here replaces it.
          changedByHand = saved.split != splitFingerprint(widget.txn.split);
          phase = ItemSplitPhase.items;
        });
        final r = await _items.reading(_receipt.hash);
        if (mounted) setState(() => _via = r?.via);
        return;
      }
      await _readReceipt();
    } on Object catch (e) {
      debugPrint('Item split not loaded: ${e.runtimeType}');
      if (mounted) setState(() => phase = ItemSplitPhase.notRead);
    }
  }

  /// The receipt's reading: the saved one, else asks the job for one.
  Future<void> _readReceipt({bool again = false}) async {
    final id = widget.txn.id!;
    var r = await _items.reading(_receipt.hash);
    ReadStart? start;
    if (again || r == null) {
      start = await _items.read(id, _receipt, again: again);
      r = await _items.reading(_receipt.hash);
    } else if (r.status == ReceiptReadStatus.waiting) {
      start = await _items.resume();
    }
    if (!mounted) return;
    setState(() => _start = start);
    _show(r);
  }

  Future<void> _refresh() async {
    final r = await _items.reading(_receipt.hash);
    if (mounted) _show(r);
  }

  void _show(ReceiptRead? r) {
    _read = r;
    _poll?.cancel();
    setState(() {
      switch (r?.status) {
        case ReceiptReadStatus.done:
          reading = r!.reading;
          _via = r.via;
          _assigned = [for (final _ in reading!.items) <String>{}];
          phase = ItemSplitPhase.items;
        case ReceiptReadStatus.waiting when _start != ReadStart.unavailable && _items.job != null:
          phase = ItemSplitPhase.reading;
          // The job's saved state, looked at while it reads (the job's end
          // also notifies).
          _poll = Timer.periodic(Motion.poll, (_) => unawaited(_refresh()));
        default:
          phase = ItemSplitPhase.notRead;
      }
    });
  }

  Future<void> _stop() async {
    await _items.stop(_receipt.hash);
    await _refresh();
  }

  /// From the items: the receipt read again (the job), or an empty list.
  Future<void> _readAgain() async {
    setState(() => phase = ItemSplitPhase.loading);
    await _readReceipt(again: true);
  }

  void _startOver() => setState(() {
    reading = const ReceiptReading();
    _assigned = [];
    // Nothing on the list was read by anyone now.
    _via = null;
  });

  void _byHand() => setState(() {
    _poll?.cancel();
    if (_read?.status == ReceiptReadStatus.waiting) unawaited(_items.stop(_receipt.hash));
    reading = const ReceiptReading();
    _via = null;
    _assigned = [];
    phase = ItemSplitPhase.items;
  });

  Future<void> _pickReceipt(ReceiptRef r) async {
    if (r == _receipt) return;
    setState(() {
      _receipt = r;
      phase = ItemSplitPhase.loading;
    });
    await _readReceipt();
  }

  // --- People and items --------------------------------------------------

  List<ItemPerson> get _everyone => [ItemPerson.you, ..._people];

  void _addPerson(String name, KnownPerson? person) => setState(() {
    final p = ItemPerson(name, personId: person?.id);
    if (_people.any((o) => o.key == p.key || o.name.toLowerCase() == name.toLowerCase())) return;
    _people.add(p);
  });

  void _personChanged(PersonChange c) => setState(() {
    for (final (i, p) in _people.indexed) {
      if (p.personId == c.id || (p.personId == null && p.name.toLowerCase() == c.name.toLowerCase())) {
        final now = ItemPerson(c.now.name, personId: c.now.id);
        for (final a in _assigned) {
          if (a.remove(p.key)) a.add(now.key);
        }
        _people[i] = now;
      }
    }
  });

  void _removePerson(ItemPerson p) => setState(() {
    _people.remove(p);
    for (final a in _assigned) {
      a.remove(p.key);
    }
  });

  void _toggle(int item, ItemPerson p) => setState(() {
    final a = _assigned[item];
    if (!a.remove(p.key)) a.add(p.key);
  });

  void _everyoneOn(int item) => setState(() => _assigned[item] = {for (final p in _everyone) p.key});

  void _setReading(ReceiptReading r) => setState(() => reading = r);

  Future<void> _editItem(int? index) async {
    final r = reading!;
    final old = index == null ? null : r.items[index];
    final edit = await showAppSheet<_LineEdit>(
      context,
      builder: (_) => _LineSheet(title: old == null ? 'Add an item' : 'Edit item', name: old?.name, amountMinor: old?.amountMinor),
    );
    if (edit == null || !mounted) return;
    final items = [...r.items];
    if (edit.delete) {
      items.removeAt(index!);
      _assigned.removeAt(index);
    } else if (old == null) {
      items.add(ReceiptItem(name: edit.name, amountMinor: edit.amountMinor!));
      _assigned.add({});
    } else {
      // A flagged line the owner looked at and kept: the amount stands.
      final flagged = checkReceipt(r, _payment).about(index!).isNotEmpty;
      items[index] = old.edited(name: edit.name, amountMinor: edit.amountMinor, confirmed: flagged);
    }
    _setReading(r.copyWith(items: items));
  }

  Future<void> _editExtra(int? index) async {
    final r = reading!;
    final old = index == null ? null : r.extras[index];
    final edit = await showAppSheet<_LineEdit>(
      context,
      builder: (_) => _LineSheet(
        title: old == null ? 'Add a charge or discount' : 'Edit ${old.label.toLowerCase()}',
        name: old?.name,
        amountMinor: old?.amountMinor.abs(),
        kind: old?.kind ?? ReceiptExtraKind.tax,
        takesOff: old != null && old.amountMinor < 0,
      ),
    );
    if (edit == null || !mounted) return;
    final extras = [...r.extras];
    if (edit.delete) {
      extras.removeAt(index!);
    } else {
      final kind = edit.kind!;
      // A discount always takes off; another line keeps the sign it has
      // (a round-off of −₹0.40 renamed stays −₹0.40).
      final off = kind == ReceiptExtraKind.discount || edit.takesOff;
      final x = ReceiptExtra(kind: kind, name: edit.name, amountMinor: off ? -edit.amountMinor! : edit.amountMinor!);
      if (index == null) {
        extras.add(x);
      } else {
        extras[index] = x;
      }
    }
    _setReading(r.copyWith(extras: extras));
  }

  Future<void> _editPrinted({required bool total}) async {
    final r = reading!;
    final old = total ? r.totalMinor : r.subtotalMinor;
    final edit = await showAppSheet<_LineEdit>(
      context,
      builder: (_) => _LineSheet(
        title: total ? 'Total on the receipt' : 'Subtotal on the receipt',
        amountMinor: old,
        printed: true,
      ),
    );
    if (edit == null || !mounted) return;
    final v = edit.delete ? null : edit.amountMinor;
    _setReading(total ? r.copyWith(totalMinor: () => v) : r.copyWith(subtotalMinor: () => v));
  }

  // --- Saving ------------------------------------------------------------

  /// The parts as assigned, or why they cannot be saved yet.
  ({ItemShares? shares, String? why}) shares(ReceiptCheck check) {
    final r = reading;
    if (r == null) return (shares: null, why: null);
    if (!check.balanced) return (shares: null, why: 'Fix the lines above so the receipt adds up to the payment.');
    if (_people.isEmpty) return (shares: null, why: 'Add the people who shared it.');
    final left = _assigned.where((a) => a.isEmpty).length;
    if (left > 0) return (shares: null, why: left == 1 ? '1 item has nobody yet.' : '$left items have nobody yet.');
    try {
      final s = splitByItems(r, _payment, participants: [for (final p in _everyone) p.key], assigned: _assigned);
      if (!_people.any((p) => (s.byPerson[p.key] ?? 0) > 0)) {
        return (shares: null, why: 'Give at least one item to someone else.');
      }
      return (shares: s, why: null);
    } on ItemSplitRefused {
      return (shares: null, why: "These items can't be split that way.");
    }
  }

  Future<void> _save(ItemShares s) async {
    final id = widget.txn.id;
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final others = [
      for (final p in _people)
        if ((s.byPerson[p.key] ?? 0) > 0) p,
    ];
    // The same records as a split typed by hand: amounts, yours the rest.
    final split = TxnSplit(
      totalMinor: _payment,
      method: SplitMethod.amounts,
      yourMinor: s.byPerson['you']!,
      shares: [for (final p in others) SplitShare(p.name, s.byPerson[p.key]!, personId: p.personId)],
      groupId: widget.txn.split?.groupId,
    );
    try {
      await widget.splits.saveSplit(id, split);
      try {
        await _items.keep(
          id,
          ItemSplitRecord(
            receiptHash: _receipt.hash,
            paymentMinor: _payment,
            reading: reading!,
            people: _people,
            assigned: _assigned,
            at: DateTime.now(),
            split: splitFingerprint(split),
          ),
        );
      } on Object catch (e) {
        // The split is saved; only reopening it by items is lost.
        debugPrint('Item split assignment not kept: ${e.runtimeType}');
      }
      if (mounted) Navigator.of(context).pop(SplitEdit.saved);
    } on Object catch (e) {
      debugPrint('Item split save failed: ${e.runtimeType}');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is GroupProblem ? e.message : "Couldn't save the split. Try again.";
        });
      }
    }
  }

  // --- UI ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final txn = widget.txn;
    final r = reading;
    final check = r == null ? null : checkReceipt(r, _payment);
    final result = check == null ? null : shares(check);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scroll) => SheetFrame(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                key: const ValueKey('itemsplit-list'),
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
                children: [
                  SheetHeader(
                    title: 'Split by items',
                    subtitle: Row(
                      children: [
                        Flexible(child: Text('${txn.title} · ', maxLines: 1, overflow: TextOverflow.ellipsis)),
                        Amount(_payment, style: t.bodyMedium?.copyWith(color: c.muted)),
                      ],
                    ),
                  ),
                  if (widget.receipts.length > 1 && phase != ItemSplitPhase.items) ...[
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        for (final (i, rr) in widget.receipts.indexed)
                          ChoiceChip(
                            key: ValueKey('itemsplit-receipt-$i'),
                            label: Text(rr.isPdf ? 'PDF ${i + 1}' : 'Photo ${i + 1}'),
                            selected: rr == _receipt,
                            onSelected: (_) => unawaited(_pickReceipt(rr)),
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.md),
                  ],
                  AnimatedSwitcher(
                    duration: Motion.of(context, Motion.standard),
                    child: switch (phase) {
                      ItemSplitPhase.loading => const SizedBox(key: ValueKey('itemsplit-loading'), height: Sizes.target * 2),
                      ItemSplitPhase.reading => _ReadingCard(
                        key: const ValueKey('itemsplit-reading'),
                        busy: _start == ReadStart.busy,
                        onStop: _stop,
                        onByHand: _byHand,
                      ),
                      ItemSplitPhase.notRead => _NotReadCard(
                        key: const ValueKey('itemsplit-notread'),
                        read: _read,
                        unavailable: _start == ReadStart.unavailable || _items.job == null,
                        onAgain: () => unawaited(_readReceipt(again: true)),
                        onByHand: _byHand,
                      ),
                      ItemSplitPhase.items => _CheckCard(
                        key: const ValueKey('itemsplit-check'),
                        reading: r!,
                        check: check!,
                        via: _via,
                        changedByHand: changedByHand,
                        onReadAgain: _items.job == null ? null : () => unawaited(_readAgain()),
                        onStartOver: _startOver,
                        onRupees: () => _setReading(r.copyWith(currency: () => 'INR')),
                      ),
                    },
                  ),
                  if (phase == ItemSplitPhase.items && r != null && check != null) ...[
                    const SectionTitle('With'),
                    PersonChooser(
                      known: widget.knownPeople,
                      chosen: [for (final p in _people) p.name],
                      people: widget.splits.people,
                      onChosen: _addPerson,
                      onChanged: _personChanged,
                    ),
                    if (_people.isNotEmpty) ...[
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        runSpacing: Space.sm,
                        children: [
                          for (final p in _people)
                            InputChip(
                              key: ValueKey('itemsplit-person-${p.key}'),
                              avatar: PersonAvatar(p.name, size: Sizes.avatarTiny),
                              label: Text(p.name),
                              onDeleted: () => _removePerson(p),
                              deleteButtonTooltipMessage: 'Remove ${p.name}',
                            ),
                        ],
                      ),
                    ],
                    SectionTitle(
                      'Items',
                      action: TextButton.icon(
                        key: const ValueKey('itemsplit-add-item'),
                        onPressed: () => _editItem(null),
                        icon: const Icon(Icons.add, size: Sizes.iconSmall),
                        label: const Text('Add'),
                      ),
                    ),
                    if (r.items.isEmpty)
                      Text('No items yet. Add them as the receipt lists them.', style: t.bodyMedium?.copyWith(color: c.muted))
                    else
                      for (final (i, item) in r.items.indexed) ...[
                        if (i > 0) const SizedBox(height: Space.sm),
                        _ItemCard(
                          key: ValueKey('itemsplit-item-$i'),
                          index: i,
                          item: item,
                          issues: check.about(i).toList(),
                          people: _everyone,
                          assigned: _assigned[i],
                          onEdit: () => _editItem(i),
                          onToggle: (p) => _toggle(i, p),
                          onEveryone: () => _everyoneOn(i),
                        ),
                      ],
                    SectionTitle(
                      'Taxes and charges',
                      action: TextButton.icon(
                        key: const ValueKey('itemsplit-add-extra'),
                        onPressed: () => _editExtra(null),
                        icon: const Icon(Icons.add, size: Sizes.iconSmall),
                        label: const Text('Add'),
                      ),
                    ),
                    GroupedRows(
                      children: [
                        for (final (i, x) in r.extras.indexed)
                          _AmountRow(
                            key: ValueKey('itemsplit-extra-$i'),
                            title: x.label,
                            subtitle: x.name.trim().isEmpty ? null : x.kind.label,
                            minor: x.amountMinor,
                            onTap: () => _editExtra(i),
                          ),
                        _AmountRow(
                          key: const ValueKey('itemsplit-subtotal'),
                          title: 'Subtotal on the receipt',
                          minor: r.subtotalMinor,
                          flagged: check.has(ReceiptIssueKind.subtotal),
                          onTap: () => _editPrinted(total: false),
                        ),
                        _AmountRow(
                          key: const ValueKey('itemsplit-total'),
                          title: 'Total on the receipt',
                          minor: r.totalMinor,
                          flagged: check.has(ReceiptIssueKind.total) || check.has(ReceiptIssueKind.payment),
                          onTap: () => _editPrinted(total: true),
                        ),
                      ],
                    ),
                    if (result?.shares case final s?) ...[
                      const SectionTitle('Who pays what'),
                      _Summary(people: _everyone, shares: s, credit: txn.credit),
                    ],
                  ],
                ],
              ),
            ),
            if (phase == ItemSplitPhase.items)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if ((_error ?? result?.why) case final why?) ...[
                      Text(
                        why,
                        key: const ValueKey('itemsplit-why'),
                        style: t.bodySmall?.copyWith(color: _error != null ? c.negative : c.muted),
                      ),
                      const SizedBox(height: Space.sm),
                    ],
                    FilledButton(
                      key: const ValueKey('itemsplit-save'),
                      onPressed: _busy || result?.shares == null ? null : () => _save(result!.shares!),
                      child: Text(changedByHand ? 'Replace split' : 'Save split'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The plain sentence for an issue ("Items add up to ₹1,180 but the
/// payment was ₹1,240."), amounts masked in privacy mode.
String receiptIssueText(BuildContext context, ReceiptIssue issue, ReceiptReading reading) {
  String a(int? minor) => inlineAmount(context, minor ?? 0);
  final lines = reading.extras.isEmpty ? 'Items add up to' : 'Items and charges add up to';
  return switch (issue.kind) {
    ReceiptIssueKind.noItems => 'No items yet. Add them as the receipt lists them.',
    ReceiptIssueKind.currency => "This receipt isn't in rupees, so it can't be split against the payment.",
    ReceiptIssueKind.badItem => 'An item below zero. Make it a discount instead.',
    ReceiptIssueKind.itemMath => () {
      final item = reading.items[issue.item!];
      final qty = _qty(item.qtyMilli!);
      return '$qty × ${a(item.unitMinor)} is ${a(issue.expectedMinor)}, not ${a(issue.foundMinor)}.';
    }(),
    ReceiptIssueKind.subtotal =>
      "Items add up to ${a(issue.foundMinor)} but the receipt's subtotal is ${a(issue.expectedMinor)}.",
    ReceiptIssueKind.total => "$lines ${a(issue.foundMinor)} but the receipt's total is ${a(issue.expectedMinor)}.",
    ReceiptIssueKind.payment when reading.totalMinor == issue.foundMinor && reading.totalMinor != reading.linesMinor =>
      "The receipt's total is ${a(issue.foundMinor)} but the payment was ${a(issue.expectedMinor)}.",
    ReceiptIssueKind.payment => '$lines ${a(issue.foundMinor)} but the payment was ${a(issue.expectedMinor)}.',
  };
}

String _qty(int milli) {
  final whole = milli ~/ 1000;
  final frac = milli % 1000;
  return frac == 0 ? '$whole' : '$whole.${frac.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
}

/// The receipt being read: the model's mark, a quiet progress line, Stop
/// and "Enter items yourself".
class _ReadingCard extends StatelessWidget {
  const _ReadingCard({super.key, required this.busy, required this.onStop, required this.onByHand});
  final bool busy;
  final VoidCallback onStop;
  final VoidCallback onByHand;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      radius: Radii.card,
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IntelligenceMark(),
              const SizedBox(width: Space.md),
              Expanded(
                child: Text(
                  busy ? 'Waiting to read the receipt' : 'Reading the receipt…',
                  style: t.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.bar),
            child: LinearProgressIndicator(color: c.intelligence, backgroundColor: fillOn(context)),
          ),
          const SizedBox(height: Space.md),
          Text(
            busy
                ? 'The model is reading your messages. While Money is open, the receipt is read when the model is free; '
                      'otherwise the next time you open this.'
                : 'On your phone, by the model. It can take a minute; you can close this and come back.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              TonalButton(key: const ValueKey('itemsplit-stop'), onPressed: onStop, label: 'Stop'),
              TextButton(key: const ValueKey('itemsplit-byhand'), onPressed: onByHand, child: const Text('Enter items yourself')),
            ],
          ),
        ],
      ),
    );
  }
}

class _NotReadCard extends StatelessWidget {
  const _NotReadCard({super.key, required this.read, required this.unavailable, required this.onAgain, required this.onByHand});
  final ReceiptRead? read;
  final bool unavailable;
  final VoidCallback onAgain;
  final VoidCallback onByHand;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final message = unavailable
        ? "Receipts can't be read on this device. Enter the items yourself."
        : read?.status == ReceiptReadStatus.stopped
        ? 'Reading stopped.'
        : read?.problem?.message ?? ReceiptReadProblem.failed.message;
    return Surface(
      radius: Radii.card,
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, key: const ValueKey('itemsplit-notread-text'), style: t.bodyMedium),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (!unavailable)
                TonalButton(key: const ValueKey('itemsplit-again'), onPressed: onAgain, icon: Icons.refresh, label: 'Read again'),
              TextButton(
                key: const ValueKey('itemsplit-byhand'),
                onPressed: onByHand,
                style: TextButton.styleFrom(foregroundColor: c.accent),
                child: const Text('Enter items yourself'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Whether the reading adds up: the issues in plain words, or "Adds up to
/// the payment" (with any rounding), and how it was read.
class _CheckCard extends StatelessWidget {
  const _CheckCard({
    super.key,
    required this.reading,
    required this.check,
    this.via,
    this.changedByHand = false,
    this.onReadAgain,
    required this.onStartOver,
    required this.onRupees,
  });
  final ReceiptReading reading;
  final ReceiptCheck check;
  final ReceiptReadVia? via;
  final bool changedByHand;
  final VoidCallback? onReadAgain;
  final VoidCallback onStartOver;
  final VoidCallback onRupees;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    // Item lines are flagged on their own cards; the rest here.
    final general = [
      for (final i in check.issues)
        if (i.item == null) receiptIssueText(context, i, reading),
    ];
    final itemIssues = check.issues.where((i) => i.item != null).length;
    if (itemIssues > 0) general.add(itemIssues == 1 ? '1 item below does not add up.' : '$itemIssues items below do not add up.');
    final ok = check.balanced;
    final rounding = check.roundingMinor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (via != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Row(
              children: [
                // The model's mark only on what the model read.
                if (via == ReceiptReadVia.textLines)
                  Icon(Icons.notes, key: const ValueKey('itemsplit-via-lines'), size: Sizes.icon, color: c.muted)
                else
                  const IntelligenceMark(key: ValueKey('itemsplit-via-model')),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Text(
                    '${via!.label}. Check the lines against the receipt.',
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
              ],
            ),
          ),
        _Tinted(
          key: ValueKey(ok ? 'itemsplit-balanced' : 'itemsplit-mismatch'),
          radius: Radii.card,
          tint: ok ? null : c.tint(c.attention),
          padding: const EdgeInsets.all(Space.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                ok ? Icons.check_circle_outline : Icons.error_outline,
                size: Sizes.icon,
                color: ok ? c.positive : c.attention,
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ok) ...[
                      Text('Adds up to the payment', style: t.titleSmall),
                      if (rounding != 0)
                        Text(
                          '${inlineAmount(context, rounding)} ${rounding > 0 ? 'more' : 'less'} than the receipt (rounding), shared in proportion.',
                          style: t.bodySmall?.copyWith(color: c.muted),
                        ),
                    ] else ...[
                      Text("Doesn't add up yet", style: t.titleSmall),
                      for (final g in general)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Text(g, style: t.bodyMedium),
                        ),
                      // An unknown currency the owner knows is rupees.
                      if (check.has(ReceiptIssueKind.currency))
                        Padding(
                          padding: const EdgeInsets.only(top: Space.sm),
                          child: TonalButton(
                            key: const ValueKey('itemsplit-rupees'),
                            onPressed: onRupees,
                            label: "It's in rupees",
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (changedByHand)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: _Tinted(
              key: const ValueKey('itemsplit-changed'),
              radius: Radii.card,
              tint: c.tint(c.attention),
              padding: const EdgeInsets.all(Space.lg),
              child: Text(
                'You changed this split by hand after splitting it by items. Saving here replaces that split.',
                style: t.bodyMedium,
              ),
            ),
          ),
        Wrap(
          spacing: Space.sm,
          children: [
            if (onReadAgain != null)
              TextButton.icon(
                key: const ValueKey('itemsplit-read-again'),
                onPressed: onReadAgain,
                icon: const Icon(Icons.refresh, size: Sizes.iconSmall),
                label: const Text('Read again'),
              ),
            TextButton.icon(
              key: const ValueKey('itemsplit-start-over'),
              onPressed: onStartOver,
              icon: const Icon(Icons.restart_alt, size: Sizes.iconSmall),
              label: const Text('Start over'),
            ),
          ],
        ),
      ],
    );
  }
}

/// One item: name, printed quantity and price, its amount (tap to edit),
/// any issue with it, and who had it (chips; "Everyone").
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.index,
    required this.item,
    required this.issues,
    required this.people,
    required this.assigned,
    required this.onEdit,
    required this.onToggle,
    required this.onEveryone,
  });
  final int index;
  final ReceiptItem item;
  final List<ReceiptIssue> issues;
  final List<ItemPerson> people;
  final Set<String> assigned;
  final VoidCallback onEdit;
  final ValueChanged<ItemPerson> onToggle;
  final VoidCallback onEveryone;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final flagged = issues.isNotEmpty;
    final reading = ReceiptReading(items: [item]);
    final n = assigned.length;
    final each = n > 1 ? itemParts(item.amountMinor, n).last : null;
    return _Tinted(
      radius: Radii.row,
      tint: flagged ? c.tint(c.attention) : null,
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.xs, Space.sm, Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onEdit,
            borderRadius: BorderRadius.circular(Radii.tile),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.target),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.name.trim().isEmpty ? 'Unnamed item' : item.name,
                          style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        if ((item.qtyMilli, item.unitMinor) case (final q?, final u?))
                          Text('${_qty(q)} × ${inlineAmount(context, u)}', style: t.bodySmall?.copyWith(color: c.muted)),
                      ],
                    ),
                  ),
                  Amount(item.amountMinor, style: t.bodyLarge?.copyWith(color: flagged ? c.attention : null)),
                  Padding(
                    padding: const EdgeInsets.only(left: Space.xs),
                    child: Icon(Icons.edit_outlined, size: Sizes.iconSmall, color: c.muted, semanticLabel: 'Edit'),
                  ),
                ],
              ),
            ),
          ),
          for (final i in issues)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Text(
                receiptIssueText(context, i.item == null ? i : ReceiptIssue(i.kind, item: 0, expectedMinor: i.expectedMinor, foundMinor: i.foundMinor), reading),
                style: t.bodySmall?.copyWith(color: c.attention),
              ),
            ),
          const SizedBox(height: Space.xs),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              for (final p in people)
                FilterChip(
                  key: ValueKey('itemsplit-$index-${p.key}'),
                  label: Text(p.name),
                  selected: assigned.contains(p.key),
                  onSelected: (_) => onToggle(p),
                ),
              if (people.length > 1)
                ActionChip(
                  key: ValueKey('itemsplit-$index-everyone'),
                  avatar: const Icon(Icons.groups_2_outlined, size: Sizes.iconSmall),
                  label: const Text('Everyone'),
                  onPressed: onEveryone,
                ),
            ],
          ),
          if (each != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text('Shared by $n: about ${inlineAmount(context, each)} each', style: t.bodySmall?.copyWith(color: c.muted)),
            ),
        ],
      ),
    );
  }
}

/// A card ([Surface]) washed with [tint] when a line needs a look.
class _Tinted extends StatelessWidget {
  const _Tinted({super.key, required this.child, required this.radius, required this.padding, this.tint});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Surface(
    radius: radius,
    padding: EdgeInsets.zero,
    child: DecoratedBox(
      decoration: BoxDecoration(color: tint),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({super.key, required this.title, this.subtitle, required this.minor, this.flagged = false, this.onTap});
  final String title;
  final String? subtitle;
  final int? minor;
  final bool flagged;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final m = minor;
    final value = m == null
        ? Text('Not printed', style: t.bodyMedium?.copyWith(color: c.muted))
        : Amount(m.abs(), signed: m < 0, style: t.bodyLarge?.copyWith(color: flagged ? c.attention : null));
    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
        if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: c.muted)),
      ],
    );
    // At large text the value goes under the name instead of beside it.
    final stacked = largeText(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Sizes.target + Space.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          child: stacked
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, value])
              : Row(
                  children: [
                    Expanded(child: name),
                    const SizedBox(width: Space.sm),
                    value,
                  ],
                ),
        ),
      ),
    );
  }
}

/// Each person's part: their items, then their share of the rest.
class _Summary extends StatelessWidget {
  const _Summary({required this.people, required this.shares, required this.credit});
  final List<ItemPerson> people;
  final ItemShares shares;
  final bool credit;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return GroupedRows(
      children: [
        for (final p in people)
          if ((shares.byPerson[p.key] ?? 0) > 0 || p.isYou)
            ListRow(
              key: ValueKey('itemsplit-summary-${p.key}'),
              leading: PersonAvatar(p.name, size: Sizes.avatarMedium, color: p.isYou ? c.accent : null),
              title: p.isYou ? 'You' : p.name,
              subtitle: () {
                final items = shares.itemsByPerson[p.key] ?? 0;
                final rest = shares.byPerson[p.key]! - items;
                final itemsText = 'Items ${inlineAmount(context, items)}';
                if (rest == 0) return itemsText;
                return '$itemsText ${rest > 0 ? '+' : '−'} ${inlineAmount(context, rest)} tax and charges';
              }(),
              trailing: Amount(shares.byPerson[p.key]!, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
      ],
    );
  }
}

/// What a line sheet gave back.
class _LineEdit {
  const _LineEdit({this.name = '', this.amountMinor, this.kind, this.delete = false, this.takesOff = false});
  final String name;
  final int? amountMinor;
  final ReceiptExtraKind? kind;
  final bool delete;

  /// A charge line that takes money off (a negative round-off).
  final bool takesOff;
}

/// Editing one line: an item (name, amount), a charge or discount (kind,
/// name, amount) or a printed subtotal or total (amount, or not printed).
class _LineSheet extends StatefulWidget {
  const _LineSheet({required this.title, this.name, this.amountMinor, this.kind, this.printed = false, this.takesOff = false});
  final bool takesOff;
  final String title;
  final String? name;
  final int? amountMinor;
  final ReceiptExtraKind? kind;
  final bool printed;

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final _name = TextEditingController(text: widget.name ?? '');
  late final _amount = TextEditingController(text: rupeesText(widget.amountMinor));
  late ReceiptExtraKind? _kind = widget.kind;
  late var _off = widget.takesOff;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = PrivacyMode.of(context)?.value ?? false;
    final amount = paiseOf(_amount.text);
    final existing = widget.amountMinor != null || widget.name != null;
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SheetHeader(title: widget.title),
            if (widget.kind != null) ...[
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final k in ReceiptExtraKind.values)
                    ChoiceChip(
                      key: ValueKey('line-kind-${k.name}'),
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                ],
              ),
              const SizedBox(height: Space.md),
            ],
            if (!widget.printed) ...[
              TextField(
                key: const ValueKey('line-name'),
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(receiptMaxName)],
                decoration: InputDecoration(labelText: widget.kind == null ? 'Item' : 'Name (optional)'),
              ),
              const SizedBox(height: Space.md),
            ],
            TextField(
              key: const ValueKey('line-amount'),
              controller: _amount,
              obscureText: hidden,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [const RupeesInputFormatter(), LengthLimitingTextInputFormatter(13)],
              decoration: InputDecoration(
                labelText: _kind == ReceiptExtraKind.discount || _off ? 'Amount taken off' : 'Amount',
                prefixText: '₹ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (widget.kind != null && _kind != ReceiptExtraKind.discount)
              ListRow(
                title: 'Takes money off',
                subtitle: 'A round-off or credit printed with a minus',
                onTap: () => setState(() => _off = !_off),
                trailing: Switch(
                  key: const ValueKey('line-takes-off'),
                  value: _off,
                  onChanged: (v) => setState(() => _off = v),
                ),
              ),
            const SizedBox(height: Space.lg),
            Row(
              children: [
                if (existing) ...[
                  TextButton(
                    key: const ValueKey('line-delete'),
                    onPressed: () => Navigator.of(context).pop(const _LineEdit(delete: true)),
                    child: Text(widget.printed ? 'Not printed' : 'Remove'),
                  ),
                  const SizedBox(width: Space.sm),
                ],
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('line-done'),
                    onPressed: amount == null
                        ? null
                        : () => Navigator.of(context).pop(
                            _LineEdit(name: _name.text.trim(), amountMinor: amount, kind: _kind, takesOff: _off),
                          ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
