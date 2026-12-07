import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/settings_frame.dart';
import '../../app/statements.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// Import a statement (plan §10): the document picker, the password sheet
/// for a protected workbook, the sheet picker for a workbook with several,
/// then the mapping page. Never shows the file's name.
Future<void> startStatementImport(BuildContext context, StatementActions actions) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?.showSnackBar(SnackBar(content: Text(text)));
  try {
    if (!await actions.pick()) return;
  } on Object catch (e) {
    debugPrint('Statement pick failed: ${e.runtimeType}');
    say("Couldn't open the file picker.");
    return;
  }
  // The file stays in memory for this flow only: dropped when the owner
  // leaves it (a cancelled password or sheet, the mapping page closed),
  // staged or not (F4f review M4).
  try {
    if (!context.mounted) return;
    final draft = await openStatement(context, actions);
    if (draft == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'page'),
        builder: (_) => StatementMappingPage(actions: actions, draft: draft),
      ),
    );
  } finally {
    actions.discard();
  }
}

/// Opens the picked file: asks for a password while one is needed, and for
/// the sheet when the workbook has several. Null when the owner gave up or
/// the file cannot be read (said in a snack bar).
Future<StatementDraft?> openStatement(BuildContext context, StatementActions actions) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  String? password;
  var wrong = false;
  while (true) {
    final StatementOpenResult r;
    try {
      r = await actions.open(password: password);
    } on Object catch (e) {
      debugPrint('Statement open failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't read the file.")));
      return null;
    }
    if (!context.mounted) return null;
    switch (r) {
      case StatementNeedsPassword(wrong: final w):
        wrong = w || password != null;
        password = await showStatementPasswordSheet(context, wrong: wrong && password != null);
        if (password == null) return null;
      case StatementUnreadable(:final message):
        messenger?.showSnackBar(SnackBar(content: Text(message)));
        return null;
      case StatementOpened(:final draft):
        if (!draft.multiSheet) return draft;
        final sheet = await showStatementSheetPicker(context, draft);
        if (sheet == null || !context.mounted) return null;
        if (sheet == draft.sheet) return draft;
        try {
          final again = await actions.open(password: password, sheet: sheet);
          return again is StatementOpened ? again.draft : null;
        } on Object catch (e) {
          debugPrint('Statement sheet open failed: ${e.runtimeType}');
          return null;
        }
    }
  }
}

/// The password sheet for a protected workbook: obscured, no suggestions,
/// no autocorrect, "Not saved anywhere". The text lives in this sheet's
/// field only and is cleared when it closes.
Future<String?> showStatementPasswordSheet(BuildContext context, {bool wrong = false}) => showAppSheet<String>(
  context,
  routeSettings: const RouteSettings(name: 'sheet'),
  builder: (_) => StatementPasswordSheet(wrong: wrong),
);

class StatementPasswordSheet extends StatefulWidget {
  const StatementPasswordSheet({super.key, this.wrong = false});
  final bool wrong;

  @override
  State<StatementPasswordSheet> createState() => _StatementPasswordSheetState();
}

class _StatementPasswordSheetState extends State<StatementPasswordSheet> {
  final _text = TextEditingController();
  var _show = false;

  @override
  void dispose() {
    _text.clear();
    _text.dispose();
    super.dispose();
  }

  void _done() {
    if (_text.text.isEmpty) return;
    Navigator.pop(context, _text.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return SheetFrame(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Password', subtitle: Text('This statement is protected')),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('statement-password'),
              controller: _text,
              autofocus: true,
              obscureText: !_show,
              enableSuggestions: false,
              autocorrect: false,
              enableIMEPersonalizedLearning: false,
              keyboardType: TextInputType.visiblePassword,
              autofillHints: const <String>[],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _done(),
              decoration: InputDecoration(
                hintText: 'The statement\'s password',
                errorText: widget.wrong ? "That password didn't open it." : null,
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide' : 'Show',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            const SizedBox(height: Space.sm),
            Row(
              children: [
                Icon(Icons.lock_outline, size: Sizes.iconSmall, color: c.muted),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    'Used to open this file only. Not saved anywhere.',
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.lg),
            FilledButton(key: const ValueKey('statement-password-open'), onPressed: _done, child: const Text('Open')),
          ],
        ),
      ),
    );
  }
}

/// Which sheet of a workbook holds the statement (the one that reads the
/// most rows is chosen first).
Future<int?> showStatementSheetPicker(BuildContext context, StatementDraft draft) => showAppSheet<int>(
  context,
  routeSettings: const RouteSettings(name: 'sheet'),
  builder: (context) => SheetFrame(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHeader(title: 'Which sheet?', subtitle: Text('This workbook has more than one')),
          const SizedBox(height: Space.md),
          GroupedRows(
            children: [
              for (final (i, name) in draft.sheetNames.indexed)
                ListRow(
                  key: ValueKey('statement-sheet-$i'),
                  title: name.trim().isEmpty ? 'Sheet ${i + 1}' : name,
                  subtitle: i == draft.sheet ? 'Looks like the statement' : null,
                  selected: i == draft.sheet,
                  trailing: i == draft.sheet ? Icon(Icons.check, color: AppColors.of(context).accent) : null,
                  onTap: () => Navigator.pop(context, i),
                ),
            ],
          ),
        ],
      ),
    ),
  ),
);

/// The mapping page (plan §10): the account (institution and last 4 fixed
/// per format, its kind setting the balance convention), the header line,
/// a role per column over the file's first lines, the date order with
/// month names, the date column when there are two, the sign of a signed
/// amount, printed totals without a balance column, the first rows read
/// this way, and one row's direction to confirm when it rests on the
/// convention. Then the checks, before anything is staged.
class StatementMappingPage extends StatefulWidget {
  const StatementMappingPage({super.key, required this.actions, required this.draft, this.account});
  final StatementActions actions;
  final StatementDraft draft;

  /// Prefilled (the preview's screenshots); else a recent account or none.
  final StatementAccount? account;

  @override
  State<StatementMappingPage> createState() => _StatementMappingPageState();
}

class _StatementMappingPageState extends State<StatementMappingPage> {
  late StatementDraft _draft = widget.draft;
  StatementInstitution? _institution;
  late final _last4 = TextEditingController();
  /// Bank, card or wallet: it sets the balance convention, so it is never
  /// defaulted for an account not seen before (F4f review I1).
  StatementAccountKind? _kind;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    final a = widget.account ?? widget.actions.recentAccounts.firstOrNull;
    final hint = _draft.suggestedLast4;
    if (a != null && (hint == null || hint == a.last4)) {
      _institution = a.institution;
      _last4.text = a.last4;
      _kind = a.kind;
      // The known account's convention, read again with it.
      if (a.kind.owed != _draft.owed) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _apply(() => widget.actions.update(_draft, owed: a.kind.owed));
        });
      }
    } else if (hint != null) {
      _last4.text = hint;
    }
    _last4.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _last4.dispose();
    super.dispose();
  }

  StatementAccount? get _account {
    final i = _institution;
    final kind = _kind;
    if (i == null || kind == null || !StatementAccount.validLast4(_last4.text)) return null;
    return StatementAccount(institution: i, last4: _last4.text.trim(), kind: kind);
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _apply(Future<StatementDraft> Function() change) async {
    setState(() => _busy = true);
    try {
      final next = await change();
      if (mounted) setState(() => _draft = next);
    } on Object catch (e) {
      debugPrint('Statement mapping failed: ${e.runtimeType}');
      _say("Couldn't read the file that way.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickInstitution() async {
    final picked = await showAppSheet<StatementInstitution>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader(title: 'Bank or card issuer'),
              const SizedBox(height: Space.md),
              GroupedRows(
                children: [
                  for (final i in widget.actions.institutions)
                    ListRow(
                      key: ValueKey('statement-institution-${i.id}'),
                      title: i.name,
                      selected: i == _institution,
                      onTap: () => Navigator.pop(context, i),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) setState(() => _institution = picked);
  }

  Future<void> _pickRole(int column) async {
    final current = column < _draft.roles.length ? _draft.roles[column] : StatementRole.ignore;
    final role = await showAppSheet<StatementRole>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(title: 'Column ${column + 1}', subtitle: const Text('What does it hold?')),
              const SizedBox(height: Space.md),
              GroupedRows(
                children: [
                  for (final r in StatementRole.values)
                    ListRow(
                      key: ValueKey('statement-role-${r.name}'),
                      title: r.label,
                      selected: r == current,
                      trailing: r == current ? Icon(Icons.check, color: AppColors.of(context).accent) : null,
                      onTap: () => Navigator.pop(context, r),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (role != null && role != current) await _apply(() => widget.actions.update(_draft, column: column, role: role));
  }

  Future<void> _pickHeader() async {
    final hidden = PrivacyMode.of(context)?.value ?? false;
    final row = await showAppSheet<int>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeader(title: 'Header line', subtitle: Text('The line that names the columns')),
              const SizedBox(height: Space.md),
              GroupedRows(
                children: [
                  for (final (i, line) in _draft.lines.indexed)
                    if (line.any((c) => c.trim().isNotEmpty))
                      ListRow(
                        key: ValueKey('statement-header-$i'),
                        title: _line(line.where((c) => c.trim().isNotEmpty).join(' · '), hidden),
                        subtitle: 'Line ${i + 1}',
                        selected: i == _draft.headerRow,
                        onTap: () => Navigator.pop(context, i),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (row != null && row != _draft.headerRow) await _apply(() => widget.actions.update(_draft, headerRow: row));
  }

  Future<void> _pickTotal(String which) async {
    final header = _draft.headerRow ?? -1;
    final cells = <String>{
      for (final (i, line) in _draft.lines.indexed)
        if (i != header)
          for (final c in line)
            if (c.trim().length > 2 && RegExp('[A-Za-z]').hasMatch(c) && !RegExp(r'\d{3}').hasMatch(c)) c.trim(),
    }.toList();
    final picked = await showAppSheet<String>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (context) => SheetFrame(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: which == 'opening' ? 'Opening balance' : 'Closing balance',
                subtitle: const Text('Pick the label printed beside it'),
              ),
              const SizedBox(height: Space.md),
              GroupedRows(
                children: [for (final c in cells) ListRow(title: c, onTap: () => Navigator.pop(context, c))],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      await _apply(() => widget.actions.update(_draft, totalsLabels: {..._draft.totalsLabels, which: picked}));
    }
  }

  /// Payments dated by the value date ([valueDate]) or the transaction
  /// date: the two date columns' roles swap, only when that changes which
  /// is used (F4f review M2).
  Future<void> _swapDates(bool valueDate) async {
    final dateCol = _draft.roles.indexOf(StatementRole.date);
    final valueCol = _draft.roles.indexOf(StatementRole.valueDate);
    if (dateCol < 0 || valueCol < 0 || valueDate == _draft.datedByValue) return;
    await _apply(() async {
      final d1 = await widget.actions.update(_draft, column: dateCol, role: StatementRole.valueDate);
      return widget.actions.update(d1, column: valueCol, role: StatementRole.date);
    });
  }

  Future<void> _kindChanged(StatementAccountKind? kind) async {
    if (kind == null) return;
    setState(() => _kind = kind);
    if (kind.owed != _draft.owed) await _apply(() => widget.actions.update(_draft, owed: kind.owed));
  }

  /// "It's the other way": a signed column's sign flips; else the balance
  /// convention flips, and the kind follows it so the two never disagree
  /// (owed is a card; held is a bank or a wallet: F4f re-review).
  Future<void> _otherWay(StatementDraft d) async {
    if (d.signed) {
      await _apply(() => widget.actions.update(d, negativeIsOut: !d.negativeIsOut));
      return;
    }
    final owed = !d.owed;
    final kind = owed
        ? StatementAccountKind.card
        : (_kind == StatementAccountKind.card ? StatementAccountKind.bank : _kind);
    if (kind != _kind) {
      setState(() => _kind = kind);
      _say(
        owed
            ? 'Read as a card: its balance is what you owe.'
            : 'Read as a bank account: its balance is what you have. Change it above if it is a wallet.',
      );
    }
    await _apply(() => widget.actions.update(d, owed: owed));
  }

  Future<void> _continue() async {
    final account = _account;
    if (account == null) return;
    setState(() => _busy = true);
    try {
      final checks = await widget.actions.check(_draft, account);
      if (!mounted) return;
      final choice = await showStatementChecks(context, checks: checks, period: _period);
      if (choice == null || choice == StatementChecksChoice.fix || !mounted) return;
      await _stage(account, unchecked: choice == StatementChecksChoice.unchecked);
    } on Object catch (e) {
      debugPrint('Statement check failed: ${e.runtimeType}');
      _say("Couldn't check the file.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stage(StatementAccount account, {required bool unchecked, bool anyway = false}) async {
    final r = await widget.actions.stage(_draft, account, unchecked: unchecked, anyway: anyway);
    if (!mounted) return;
    switch (r) {
      case StatementStaged():
        Navigator.of(context).pop();
        _say('Adding the statement. You can leave; it carries on.');
      case StatementOverlaps(:final overlap):
        if (await showStatementOverlap(context, overlap: overlap) == true && mounted) {
          await _stage(account, unchecked: unchecked, anyway: true);
        }
      case StatementChecksFailedResult(:final checks):
        final choice = await showStatementChecks(context, checks: checks, period: _period);
        if (choice == StatementChecksChoice.unchecked && mounted) await _stage(account, unchecked: true, anyway: anyway);
    }
  }

  /// What "Check and import" waits for, in a line (null: nothing).
  String? _waitingFor(StatementDraft d) {
    if (_kind == null) return 'Choose bank, card or wallet to go on.';
    if (_account == null) return 'Choose the bank and enter the last 4 digits to go on.';
    if (!d.dateOrderSettled) return 'Choose which way the dates are written to go on.';
    if (!d.directionSettled) return 'Check one row above to go on.';
    return null;
  }

  String get _period {
    final s = _draft.samples;
    if (s.isEmpty) return '';
    final days = [for (final x in s) x.day]..sort();
    return statementPeriod(days.first, days.last);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final d = _draft;
    final account = _account;
    final confirmRow = d.directionNeedsConfirm && !d.directionConfirmed ? d.samples.firstOrNull : null;
    final firstDay = d.samples.firstOrNull?.day;
    return SettingsFrame(
      title: 'Map the columns',
      children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
        // --- The account -------------------------------------------------
        const SectionHeading('Account'),
        // Full width (outside the card's padding) so its labels fit at
        // large text.
        SegmentedControl<StatementAccountKind?>(
          key: const ValueKey('statement-kind'),
          segments: const [
            (StatementAccountKind.bank, 'Bank'),
            (StatementAccountKind.card, 'Card'),
            (StatementAccountKind.wallet, 'Wallet'),
          ],
          selected: _kind,
          onChanged: _busy ? null : _kindChanged,
          expand: true,
        ),
        const SizedBox(height: Space.sm),
        Surface(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DetailRow(
                key: const ValueKey('statement-institution'),
                icon: Icons.account_balance_outlined,
                label: 'Issued by',
                value: _institution?.name ?? 'Choose',
                onTap: _pickInstitution,
              ),
              const SizedBox(height: Space.sm),
              TextField(
                key: const ValueKey('statement-last4'),
                controller: _last4,
                keyboardType: TextInputType.number,
                maxLength: 4,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Last 4 digits', counterText: ''),
              ),
              if (d.suggestedLast4 != null && d.suggestedLast4 != _last4.text)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => _last4.text = d.suggestedLast4!,
                    child: Text('Use ••${d.suggestedLast4} from the file'),
                  ),
                ),
            ],
          ),
        ),
        // --- The columns -------------------------------------------------
        SectionHeading(
          'Columns',
          action: TextButton(onPressed: _busy ? null : _pickHeader, child: const Text('Header line')),
        ),
        _ColumnsTable(draft: d, onRole: _busy ? null : _pickRole),
        if (d.problem != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, 0),
            child: Text(d.problem!, style: t.bodyMedium?.copyWith(color: c.negative)),
          ),
        // --- How it reads ------------------------------------------------
        if (d.dateOrderAmbiguous && firstDay != null) ...[
          const SectionHeading('Dates'),
          Surface(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Which way are the dates written?', style: t.bodyMedium),
                const SizedBox(height: Space.sm),
                SegmentedControl<bool?>(
                  key: const ValueKey('statement-date-order'),
                  segments: const [(true, 'Day first'), (false, 'Month first')],
                  // Asked, never preselected (F4f review M1).
                  selected: d.dateOrderChosen ? d.dayFirst : null,
                  onChanged: _busy
                      ? null
                      : (v) => v == null ? null : _apply(() => widget.actions.update(d, dayFirst: v)),
                  expand: true,
                ),
                const SizedBox(height: Space.sm),
                Text(
                  d.dateOrderChosen
                      ? 'The first row reads as ${statementDay(firstDay)}.'
                      : 'Day first, the first row is ${statementDay(_readAs(firstDay, d.dayFirst, true))}; '
                            'month first, ${statementDay(_readAs(firstDay, d.dayFirst, false))}.',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
        ],
        if (d.hasTwoDates) ...[
          const SectionHeading('Which date'),
          Surface(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('The file has two dates. Payments are dated by:', style: t.bodyMedium),
                const SizedBox(height: Space.sm),
                SegmentedControl<bool>(
                  key: const ValueKey('statement-date-column'),
                  segments: const [(false, 'Transaction date'), (true, 'Value date')],
                  selected: d.datedByValue,
                  onChanged: _busy ? null : _swapDates,
                  expand: true,
                ),
              ],
            ),
          ),
        ],
        if (d.signed) ...[
          const SectionHeading('Signs'),
          Surface(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('A minus in the amount means:', style: t.bodyMedium),
                const SizedBox(height: Space.sm),
                SegmentedControl<bool>(
                  key: const ValueKey('statement-sign'),
                  segments: const [(true, 'Money out'), (false, 'Money in')],
                  selected: d.negativeIsOut,
                  onChanged: _busy ? null : (v) => _apply(() => widget.actions.update(d, negativeIsOut: v)),
                  expand: true,
                ),
              ],
            ),
          ),
        ],
        if (!d.hasBalance && d.headerRow != null) ...[
          const SectionHeading('Printed totals'),
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    'No balance column: pick the opening and closing balances the statement prints, '
                    'so its rows can be checked.',
                    style: t.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
                DetailRow(
                  key: const ValueKey('statement-total-opening'),
                  icon: Icons.first_page,
                  label: 'Opening balance',
                  value: d.totalsLabels['opening'] ?? 'Pick',
                  onTap: _busy ? null : () => _pickTotal('opening'),
                ),
                DetailRow(
                  key: const ValueKey('statement-total-closing'),
                  icon: Icons.last_page,
                  label: 'Closing balance',
                  value: d.totalsLabels['closing'] ?? 'Pick',
                  onTap: _busy ? null : () => _pickTotal('closing'),
                ),
              ],
            ),
          ),
        ],
        // --- The first rows ----------------------------------------------
        if (confirmRow != null) ...[
          const SizedBox(height: Space.lg),
          Surface(
            key: const ValueKey('statement-direction-confirm'),
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Check one row', style: t.titleSmall),
                const SizedBox(height: Space.xs),
                Text(
                  'On ${statementDay(confirmRow.day)}, "${confirmRow.details}" reads as money '
                  '${confirmRow.out ? 'out' : 'in'}. Is that right?',
                  style: t.bodyMedium,
                ),
                const SizedBox(height: Space.md),
                Row(
                  children: [
                    Expanded(
                      child: TonalButton(
                        key: const ValueKey('statement-direction-other'),
                        label: "It's the other way",
                        onPressed: _busy ? null : () => _otherWay(d),
                      ),
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('statement-direction-right'),
                        onPressed: _busy ? null : () => _apply(() => widget.actions.confirmDirection(d, confirmRow)),
                        child: const Text("That's right"),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (d.samples.isNotEmpty) ...[
          const SectionHeading('First rows'),
          GroupedRows(
            children: [for (final s in d.samples.take(5)) _SampleRow(sample: s)],
          ),
        ],
        const SizedBox(height: Space.xl),
        FilledButton(
          key: const ValueKey('statement-continue'),
          onPressed: _busy || !d.canImport || account == null ? null : _continue,
          child: const Text('Check and import'),
        ),
        if (_waitingFor(d) case final why?)
          Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(why, style: t.bodySmall?.copyWith(color: c.muted), textAlign: TextAlign.center),
          ),
      ],
    );
  }
}

/// The header line's cells, each with its role chip, over the first lines
/// under it; scrolls sideways.
class _ColumnsTable extends StatelessWidget {
  const _ColumnsTable({required this.draft, required this.onRole});
  final StatementDraft draft;
  final void Function(int column)? onRole;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final header = draft.headerRow;
    if (header == null || header >= draft.lines.length) {
      return Surface(
        padding: const EdgeInsets.all(Space.lg),
        child: Text('Pick the header line: the one that names the columns.', style: t.bodyMedium),
      );
    }
    final names = draft.lines[header];
    final hidden = PrivacyMode.of(context)?.value ?? false;
    bool money(int col) => col < draft.roles.length && _moneyRoles.contains(draft.roles[col]);
    final below = [for (var i = header + 1; i < draft.lines.length && i <= header + 4; i++) draft.lines[i]];
    final width = MediaQuery.textScalerOf(context).scale(132);
    return Surface(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var col = 0; col < names.length; col++)
              SizedBox(
                width: width,
                child: Padding(
                  padding: const EdgeInsets.only(right: Space.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(names[col], style: t.labelLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: Space.xs),
                      ActionChip(
                        key: ValueKey('statement-column-$col'),
                        label: Text(
                          (col < draft.roles.length ? draft.roles[col] : StatementRole.ignore).label,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: onRole == null ? null : () => onRole!(col),
                      ),
                      const SizedBox(height: Space.xs),
                      for (final line in below)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Text(
                            _cell(col < line.length ? line[col] : '', hidden, money: money(col)),
                            style: t.bodySmall?.copyWith(color: c.muted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _moneyRoles = {StatementRole.moneyOut, StatementRole.moneyIn, StatementRole.amount, StatementRole.balance};

/// A cell of the file as shown: in privacy mode a cell of a [money] column
/// with a digit, and any amount-like cell ("1,240.50", "1,500", "1500"),
/// is covered, as amounts are everywhere else (F4f review M3).
String _cell(String text, bool hidden, {bool money = false}) {
  if (!hidden) return text;
  if (money && RegExp(r'\d').hasMatch(text)) return '••••';
  return RegExp(r'^\s*[-+(]?\s*(₹|Rs\.?|INR)?\s*\d[\d,]*(\.\d+)?\s*\)?\s*(Cr|Dr|CR|DR)?\s*$').hasMatch(text) ||
          RegExp(r'\d[\d,]*\.\d\d').hasMatch(text)
      ? '••••'
      : text;
}

/// A whole line as the header picker lists it: in privacy mode runs of 3
/// digits or more (amounts, balances, references) are covered.
String _line(String text, bool hidden) => hidden ? text.replaceAll(RegExp(r'\d[\d,.]*\d[\d,.]*\d'), '••••') : text;

/// [day], read with day first ([asRead]), as it reads with [dayFirst]
/// (the day and month swapped when they differ and both can be a month).
DateTime _readAs(DateTime day, bool asRead, bool dayFirst) =>
    asRead == dayFirst || day.day > 12 ? day : DateTime(day.year, day.day, day.month);

class _SampleRow extends StatelessWidget {
  const _SampleRow({required this.sample});
  final StatementSampleRow sample;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.sm),
        child: Row(
          children: [
            Icon(
              sample.out ? Icons.north_east : Icons.south_west,
              size: Sizes.iconSmall,
              color: sample.out ? c.muted : c.positive,
              semanticLabel: sample.out ? 'Money out' : 'Money in',
            ),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(statementDay(sample.day), style: t.bodyMedium),
                  if (sample.details.isNotEmpty)
                    Text(
                      sample.details,
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            Amount(sample.amountMinor, credit: !sample.out, signed: true, style: t.titleSmall),
          ],
        ),
      ),
    );
  }
}

/// The owner's answer to the checks.
enum StatementChecksChoice { import, unchecked, fix }

/// The checks before staging (I1): balances follow or not, what could not
/// be read, an unconfirmed direction. A failed check offers "Fix the
/// mapping" or "Import as unchecked"; otherwise "Import".
Future<StatementChecksChoice?> showStatementChecks(
  BuildContext context, {
  required StatementChecksView checks,
  String period = '',
}) => showAppSheet<StatementChecksChoice>(
  context,
  routeSettings: const RouteSettings(name: 'sheet'),
  builder: (context) => StatementChecksSheet(checks: checks, period: period),
);

class StatementChecksSheet extends StatelessWidget {
  const StatementChecksSheet({super.key, required this.checks, this.period = ''});
  final StatementChecksView checks;
  final String period;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final k = checks;
    final lines = <(IconData, Color, String)>[
      if (k.continuity > 0) (Icons.check_circle_outline, c.positive, 'Balances add up for all ${k.rows} rows'),
      if (k.continuity < 0)
        (
          Icons.error_outline,
          c.negative,
          k.firstBadRow == null
              ? "The balance doesn't follow: check money in and out"
              : "Row ${k.firstBadRow}: the balance doesn't follow. Check money in and out.",
        ),
      if (k.totals > 0) (Icons.check_circle_outline, c.positive, 'The printed totals agree'),
      if (k.totals < 0) (Icons.error_outline, c.negative, "The printed totals don't agree with the rows"),
      if (k.continuity == 0 && k.totals == 0)
        (Icons.info_outline, c.muted, "Nothing to check the amounts against: rows will only be matched"),
      if (k.issues > 0)
        (Icons.error_outline, c.negative, '${k.issues} ${k.issues == 1 ? 'line' : 'lines'} could not be read'),
      if (k.directionUnconfirmed)
        (Icons.help_outline, c.attention, 'Money in and out are not confirmed: check one row on the mapping page'),
    ];
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
              title: '${k.rows} ${k.rows == 1 ? 'row' : 'rows'}',
              subtitle: period.isEmpty ? null : Text(period),
            ),
            const SizedBox(height: Space.md),
            Surface(
              padding: const EdgeInsets.all(Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (icon, color, text) in lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, size: Sizes.icon, color: color),
                          const SizedBox(width: Space.sm),
                          Expanded(child: Text(text, style: t.bodyMedium)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(
              k.checked
                  ? 'Checked rows confirm the payments they match, and add the ones missing.'
                  : 'Unchecked rows only confirm payments you have; new ones wait in Review.',
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
            const SizedBox(height: Space.lg),
            if (k.failed) ...[
              FilledButton(
                key: const ValueKey('statement-fix'),
                onPressed: () => Navigator.pop(context, StatementChecksChoice.fix),
                child: const Text('Fix the mapping'),
              ),
              const SizedBox(height: Space.sm),
              TonalButton(
                key: const ValueKey('statement-unchecked'),
                label: 'Import as unchecked',
                expand: true,
                onPressed: () => Navigator.pop(context, StatementChecksChoice.unchecked),
              ),
            ] else
              FilledButton(
                key: const ValueKey('statement-import-confirm'),
                onPressed: () => Navigator.pop(context, StatementChecksChoice.import),
                child: const Text('Import'),
              ),
          ],
        ),
      ),
    );
  }
}

/// The overlap with an earlier import (plan §3.6.4): "Import anyway" or
/// "Cancel". True to import.
Future<bool?> showStatementOverlap(BuildContext context, {required StatementOverlapView overlap}) =>
    showAppSheet<bool>(
      context,
      routeSettings: const RouteSettings(name: 'sheet'),
      builder: (context) => StatementOverlapSheet(overlap: overlap),
    );

class StatementOverlapSheet extends StatelessWidget {
  const StatementOverlapSheet({super.key, required this.overlap});
  final StatementOverlapView overlap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final o = overlap;
    final parts = [
      if (o.added > 0) '${o.added} new',
      if (o.missing > 0) '${o.missing} missing',
      if (o.changed > 0) '${o.changed} with other details',
    ];
    return SheetFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeader(title: 'Already imported in part'),
            const SizedBox(height: Space.md),
            Surface(
              padding: const EdgeInsets.all(Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'For ${statementPeriod(o.from, o.to)}, this file differs from the statement you imported before'
                    '${parts.isEmpty ? '.' : ': ${parts.join(', ')}.'}',
                    style: t.bodyMedium,
                  ),
                  if (o.otherKeys > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(
                        '${o.otherKeys} of them look like the same payments written another way. They are counted once.',
                        style: t.bodySmall?.copyWith(color: c.muted),
                      ),
                    ),
                  if (o.dateColumnsDiffer)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(
                        'The earlier one was dated by another date column (transaction or value date), '
                        'so some days may not line up.',
                        style: t.bodySmall?.copyWith(color: c.muted),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: Space.lg),
            FilledButton(
              key: const ValueKey('statement-overlap-anyway'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Import anyway'),
            ),
            const SizedBox(height: Space.sm),
            TonalButton(label: 'Cancel', expand: true, onPressed: () => Navigator.pop(context, false)),
          ],
        ),
      ),
    );
  }
}
