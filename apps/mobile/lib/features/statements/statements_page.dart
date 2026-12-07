import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/settings_frame.dart';
import '../../app/statements.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'import_flow.dart';

/// Opens Settings → Statements (F4f) over [context].
Future<void> showStatements(BuildContext context, {required StatementActions actions}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'page'),
        builder: (_) => StatementsPage(actions: actions),
      ),
    );

/// Settings → Statements: import a bank, card or wallet statement, and the
/// imports so far with their progress and results. Progress is the job's
/// saved state, polled while an import runs (ADR-002: the screen starts and
/// stops the job, never does the work).
class StatementsPage extends StatefulWidget {
  const StatementsPage({super.key, required this.actions, this.poll = const Duration(seconds: 2)});
  final StatementActions actions;
  final Duration poll;

  @override
  State<StatementsPage> createState() => _StatementsPageState();
}

class _StatementsPageState extends State<StatementsPage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.actions.addListener(_changed);
    unawaited(widget.actions.refresh());
    _changed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.actions.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final running = widget.actions.imports.any((i) => i.running);
    if (running && _timer == null) {
      _timer = Timer.periodic(widget.poll, (_) => widget.actions.refresh());
    } else if (!running) {
      _timer?.cancel();
      _timer = null;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final imports = widget.actions.imports;
    return SettingsFrame(
      title: 'Statements',
      onRefresh: widget.actions.refresh,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.lg),
          child: Text(
            'Add a bank, card or wallet statement (CSV or Excel). Rows that match a payment you already have '
            'confirm it; the rest fill the gaps. Nothing is counted twice, and the file is not kept.',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
        FilledButton.icon(
          key: const ValueKey('statement-import'),
          onPressed: imports.any((i) => i.running) ? null : () => startStatementImport(context, widget.actions),
          icon: const Icon(Icons.upload_file_outlined),
          label: const Text('Import a statement'),
        ),
        if (imports.any((i) => i.running))
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(
              'An import is running. You can leave this page; it carries on.',
              style: t.bodySmall?.copyWith(color: c.muted),
              textAlign: TextAlign.center,
            ),
          ),
        if (widget.actions.balances case final balances when balances.isNotEmpty) ...[
          const SectionHeading('Balances'),
          GroupedRows(
            children: [
              for (final (n, b) in balances.indexed) StatementBalanceRow(key: ValueKey('statement-balance-$n'), balance: b),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, 0),
            child: Text(
              "As each statement printed it, not today's balance: a payment no message told the app about "
              "isn't in what's recorded since.",
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ),
        ],
        if (imports.isNotEmpty) ...[
          const SectionHeading('Imports'),
          GroupedRows(
            children: [
              for (final i in imports)
                StatementImportTile(key: ValueKey('statement-import-${i.id}'), import: i, actions: widget.actions),
            ],
          ),
        ],
      ],
    );
  }
}

/// "212 rows · 180 matched · 25 new · 7 to review".
String statementCounts(StatementImportView i) => [
  '${i.rows} ${i.rows == 1 ? 'row' : 'rows'}',
  if (i.state == StatementImportState.done) ...[
    '${i.matched} matched',
    '${i.added} new',
    if (i.review > 0) '${i.review} to review',
  ],
].join(' · ');

/// What an import is doing, in words.
String statementStatus(StatementImportView i) => switch (i.state) {
  StatementImportState.staged => 'Waiting to start',
  StatementImportState.deciding => 'Adding · ${_n(i.cursor)} of ${_n(i.rows)}',
  StatementImportState.undoing => 'Undoing · ${_n(i.cursor)} of ${_n(i.rows)}',
  StatementImportState.done => i.checked ? 'Checked' : 'Unchecked',
  StatementImportState.undone => 'Undone',
  StatementImportState.failed => "Couldn't finish",
};

String _n(int n) {
  final s = '$n';
  return s.length <= 3 ? s : '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
}

/// One import in the list: account, period, counts and its state; a tap
/// opens its result.
class StatementImportTile extends StatelessWidget {
  const StatementImportTile({super.key, required this.import, required this.actions});
  final StatementImportView import;
  final StatementActions actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final i = import;
    final failed = i.state == StatementImportState.failed;
    final progress = i.running && i.rows > 0 ? i.cursor / i.rows : null;
    return InkWell(
      onTap: () => showStatementResult(context, actions: actions, importId: i.id),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.md),
          child: Row(
            children: [
              IconDisc(
                failed ? Icons.error_outline : Icons.description_outlined,
                color: failed ? c.negative : (i.state == StatementImportState.undone ? c.faint : c.accent),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.account, style: t.titleSmall),
                    Text(
                      [statementPeriod(i.from, i.to), statementStatus(i)].where((s) => s.isNotEmpty).join(' · '),
                      style: t.bodySmall?.copyWith(color: failed ? c.negative : c.muted),
                    ),
                    Text(statementCounts(i), style: t.bodySmall?.copyWith(color: c.muted)),
                    if (progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.xs),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Radii.bar),
                          child: LinearProgressIndicator(value: progress, minHeight: 4),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.faint),
            ],
          ),
        ),
      ),
    );
  }
}

/// The result of one import (plan §10): its counts, "Count from …" when
/// rows predate Track-from, "Add all as payments" for rows waiting, and
/// Pause or Undo.
Future<void> showStatementResult(BuildContext context, {required StatementActions actions, required int importId}) =>
    showAppSheet<void>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (_) => StatementResultSheet(actions: actions, importId: importId),
    );

class StatementResultSheet extends StatefulWidget {
  const StatementResultSheet({super.key, required this.actions, required this.importId});
  final StatementActions actions;
  final int importId;

  @override
  State<StatementResultSheet> createState() => _StatementResultSheetState();
}

class _StatementResultSheetState extends State<StatementResultSheet> {
  var _busy = false;

  @override
  void initState() {
    super.initState();
    widget.actions.addListener(_changed);
  }

  @override
  void dispose() {
    widget.actions.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on StatementBusy {
      _say('Another import is running. Try again when it finishes.');
    } on Object catch (e) {
      debugPrint('Statement action failed: ${e.runtimeType}');
      _say("Couldn't do that now. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(StatementImportView i) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo this import?'),
        content: Text(
          i.added > 0
              ? '${i.added} ${i.added == 1 ? 'payment' : 'payments'} this statement added will be removed. '
                    'Payments your messages also back stay.'
              : 'Its rows are taken off the payments they matched. Payments your messages back stay.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const ValueKey('statement-undo-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Undo import'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.actions.undo(i.id));
  }

  Future<void> _addAll(StatementImportView i) async {
    final ok = await confirmStatementAddAll(
      context,
      widget.actions,
      i.id,
      checksFailed: i.checksFailed,
      confirmKey: const ValueKey('statement-addall-confirm'),
    );
    if (!ok || !mounted) return;
    await _run(() async {
      final n = await widget.actions.addAll(i.id);
      _say(n == 0 ? 'Nothing left to add.' : 'Added $n ${n == 1 ? 'payment' : 'payments'}.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final i = widget.actions.imports.where((x) => x.id == widget.importId).firstOrNull;
    final track = widget.actions.trackFrom;
    final early = i != null && i.from != null && track != null && i.from!.isBefore(track) && i.state == StatementImportState.done;
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: i == null
            ? const SheetHeader(title: 'Import')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SheetHeader(title: i.account, subtitle: Text(statementPeriod(i.from, i.to))),
                  const SizedBox(height: Space.md),
                  Surface(
                    padding: const EdgeInsets.all(Space.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(statementStatus(i), style: t.titleMedium),
                        const SizedBox(height: Space.sm),
                        if (i.state == StatementImportState.done) ...[
                          _Count(label: 'Rows', value: i.rows),
                          _Count(label: 'Matched a payment you had', value: i.matched),
                          _Count(label: 'New payments', value: i.added),
                          _Count(label: 'Waiting in Review', value: i.review),
                          if (i.coverage case final share?)
                            Padding(
                              padding: const EdgeInsets.only(top: Space.xs),
                              child: Text(
                                'Your messages have ${(share * 100).round()}% of its rows.',
                                key: const ValueKey('statement-coverage'),
                                style: t.bodySmall?.copyWith(color: c.muted),
                              ),
                            ),
                        ] else if (i.running)
                          Padding(
                            padding: const EdgeInsets.only(top: Space.xs),
                            child: LinearProgressIndicator(value: i.rows == 0 ? null : i.cursor / i.rows),
                          )
                        else if (i.state == StatementImportState.failed)
                          Text(
                            "Adding this statement stopped on an error. Undo it, then try the file again.",
                            style: t.bodyMedium?.copyWith(color: c.muted),
                          ),
                        if (!i.checked && i.state == StatementImportState.done)
                          Padding(
                            padding: const EdgeInsets.only(top: Space.sm),
                            child: Text(
                              i.checksFailed
                                  ? "It didn't pass its checks: rows are only matched, and new ones wait in Review."
                                  : "It couldn't be checked: rows are only matched, and new ones wait in Review.",
                              style: t.bodySmall?.copyWith(color: c.muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (i.state == StatementImportState.done && i.notOnStatement.isNotEmpty) ...[
                    const SizedBox(height: Space.md),
                    _NotOnStatement(key: const ValueKey('statement-missing'), missing: i.notOnStatement),
                  ],
                  if (early) ...[
                    const SizedBox(height: Space.md),
                    Surface(
                      padding: const EdgeInsets.all(Space.lg),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rows before ${statementDay(track)} are saved but not counted.',
                            style: t.bodyMedium,
                          ),
                          const SizedBox(height: Space.sm),
                          TonalButton(
                            key: const ValueKey('statement-count-from'),
                            label: 'Count from ${statementDay(i.from!)}',
                            expand: true,
                            onPressed: _busy
                                ? null
                                : () => _run(() async {
                                    final m = await widget.actions.countFrom(i.from!);
                                    if (m != null) _say(m);
                                  }),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.lg),
                  // Only an unchecked import's rows wait as "not on any
                  // message"; a checked one's questions are other kinds,
                  // which Add all never settles (F4f review M5).
                  if (i.state == StatementImportState.done && !i.checked && i.review > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: TonalButton(
                        key: const ValueKey('statement-addall'),
                        label: 'Add all as payments',
                        icon: Icons.playlist_add,
                        expand: true,
                        onPressed: _busy ? null : () => _addAll(i),
                      ),
                    ),
                  if (i.running && i.state != StatementImportState.staged)
                    TonalButton(
                      key: const ValueKey('statement-pause'),
                      label: 'Pause',
                      icon: Icons.pause,
                      expand: true,
                      onPressed: _busy ? null : () => _run(widget.actions.pause),
                    ),
                  if (i.running && i.state != StatementImportState.staged)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Text(
                        'Pausing keeps what is done; it carries on the next time the app opens.',
                        style: t.bodySmall?.copyWith(color: c.muted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  // A paused (or running) import can be dropped too: Undo
                  // takes over its lane (F4f review M7).
                  if (i.state == StatementImportState.done ||
                      i.state == StatementImportState.failed ||
                      i.state == StatementImportState.deciding)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: TonalButton(
                        key: const ValueKey('statement-undo'),
                        label: 'Undo import',
                        icon: Icons.undo,
                        expand: true,
                        onPressed: _busy ? null : () => _undo(i),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Before "Add all" posts an unchecked import's rows: how many go each way
/// ("20 money out, 5 money in"), so a swapped mapping shows before it
/// posts (F4f re-review), with the warning when its checks failed. True to
/// go on.
Future<bool> confirmStatementAddAll(
  BuildContext context,
  StatementActions actions,
  int importId, {
  required bool checksFailed,
  required Key confirmKey,
}) async {
  final ({int moneyOut, int moneyIn}) split;
  try {
    split = await actions.addAllSummary(importId);
  } on Object catch (e) {
    debugPrint('Add all summary not read: ${e.runtimeType}');
    return false;
  }
  final n = split.moneyOut + split.moneyIn;
  if (!context.mounted) return false;
  if (n == 0) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Nothing left to add.')));
    return false;
  }
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(checksFailed ? 'Add them unchecked?' : 'Add $n as payments?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${split.moneyOut} money out, ${split.moneyIn} money in.',
            key: const ValueKey('statement-addall-split'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: Space.sm),
          Text(
            checksFailed
                ? "This statement didn't pass its checks (its balances, or which way the money went), so whether "
                      "each row is money in or out wasn't checked. Add them only if the rows look right."
                : "This statement had no balance to check them against. If that's the wrong way round, undo the "
                      'import and fix its columns.',
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(key: confirmKey, onPressed: () => Navigator.pop(context, true), child: const Text('Add all')),
      ],
    ),
  );
  return ok == true;
}

class _Count extends StatelessWidget {
  const _Count({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.bodyMedium?.copyWith(color: c.muted))),
          Text('$value', style: t.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// An account's balance from its latest statement (F4g): as printed on its
/// day, and what was recorded since. Amounts follow privacy mode.
class StatementBalanceRow extends StatelessWidget {
  const StatementBalanceRow({super.key, required this.balance});
  final StatementBalanceView balance;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final b = balance;
    final muted = t.bodySmall?.copyWith(color: c.muted);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(b.account, style: t.titleSmall)),
                const SizedBox(width: Space.sm),
                Amount(b.balanceMinor, style: t.titleSmall),
              ],
            ),
            const SizedBox(height: Space.xxs),
            Text(
              '${b.owed ? 'Owed on' : 'On'} ${statementDay(b.day)}, from your statement'
              "${b.checked ? '' : " (as printed: its rows weren't checked)"}",
              style: muted,
            ),
            if (b.inSinceMinor > 0 || b.outSinceMinor > 0)
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Recorded since: ', style: muted),
                  Amount(b.inSinceMinor, credit: true, style: muted),
                  Text(' in · ', style: muted),
                  Amount(b.outSinceMinor, style: muted),
                  Text(' out', style: muted),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The payments the messages recorded on a statement's account in its
/// period that the statement does not have (F4g), at most 20 listed.
class _NotOnStatement extends StatelessWidget {
  const _NotOnStatement({super.key, required this.missing});
  final List<StatementMissingView> missing;

  static const _shown = 20;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Not on this statement', style: t.titleSmall),
          const SizedBox(height: Space.xs),
          Text(
            'Recorded in Money on this account in this period, but the statement has no row for them: a '
            "payment that didn't go through, or one recorded twice.",
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.sm),
          for (final m in missing.take(_shown))
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: m.title,
                        children: [TextSpan(text: ' · ${statementDay(m.at)}', style: TextStyle(color: c.muted))],
                      ),
                      style: t.bodyMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  statementAmount(m.amountMinor, out: !m.credit, style: t.bodyMedium),
                ],
              ),
            ),
          if (missing.length > _shown)
            Text('and ${missing.length - _shown} more', style: t.bodySmall?.copyWith(color: c.muted)),
        ],
      ),
    );
  }
}

/// Amounts on the statement screens follow privacy mode ([Amount]).
Widget statementAmount(int minor, {bool out = true, TextStyle? style}) =>
    Amount(minor, credit: !out, signed: true, style: style);

/// Settings → Statements: one row, with the latest import's state.
class StatementsSettingsSection extends StatefulWidget {
  const StatementsSettingsSection({super.key, required this.actions});
  final StatementActions actions;

  @override
  State<StatementsSettingsSection> createState() => _StatementsSettingsSectionState();
}

class _StatementsSettingsSectionState extends State<StatementsSettingsSection> {
  @override
  void initState() {
    super.initState();
    widget.actions.addListener(_changed);
    unawaited(widget.actions.refresh());
  }

  @override
  void dispose() {
    widget.actions.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final latest = widget.actions.imports.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeading('Statements'),
        GroupedRows(
          children: [
            ListRow(
              key: const ValueKey('statements-row'),
              leading: const IconDisc(Icons.description_outlined),
              title: 'Bank and card statements',
              subtitle: latest == null
                  ? 'Import a CSV or Excel statement to fill the gaps'
                  : '${latest.account} · ${statementStatus(latest)}',
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showStatements(context, actions: widget.actions),
            ),
          ],
        ),
      ],
    );
  }
}
