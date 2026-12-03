import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../app/theme.dart';
import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';

enum _Meaning { moneyOut, moneyIn, notTransaction }

/// Correct how a format is read: choose each field from what is actually in
/// the message, see how the rule reads other messages, then save it as a rule
/// (or mark the format as not a transaction).
class FixFormatPage extends StatefulWidget {
  const FixFormatPage({
    super.key,
    required this.api,
    required this.jobs,
    required this.format,
    this.proposal,
  });
  final CaptureApi api;
  final AiJobs jobs;
  final FormatCluster format;
  final FormatProposal? proposal;

  @override
  State<FixFormatPage> createState() => _FixFormatPageState();
}

class _FixFormatPageState extends State<FixFormatPage> {
  late final String body = widget.proposal?.body ?? widget.format.sample.body;
  late final FieldCandidates c = fieldCandidates(body);
  late _Meaning meaning;
  FieldChoice? amount;
  FieldChoice? payee;
  FieldChoice? account;
  FieldChoice? reference;
  bool saving = false;

  late final List<Token> tokens = tokenize(body);

  /// Widens a text selection to whole words, ignoring spaces at either end.
  FieldChoice? _snap(TextSelection sel) {
    final words = tokens.where((t) => t.kind != TokenKind.space && t.end > sel.start && t.start < sel.end);
    if (words.isEmpty) return null;
    final start = words.first.start;
    final end = words.last.end;
    return FieldChoice(FieldSpan(start, end), body.substring(start, end));
  }

  void _assign(Field field, TextSelection sel) {
    var ch = _snap(sel);
    if (ch != null && field == Field.amount) ch = _asAmount(ch);
    final text = body.substring(sel.start, sel.end).trim().replaceAll('\n', ' ');
    final name = _fieldName(field);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            ch == null
                ? '"$text" is not an amount'
                : '${name[0].toUpperCase()}${name.substring(1)}: ${ch.text.replaceAll('\n', ' ')}',
          ),
        ),
      );
    if (ch == null) return;
    setState(
      () => switch (field) {
        Field.amount => amount = ch,
        Field.counterparty => payee = ch,
        Field.account => account = ch,
        Field.reference => reference = ch,
      },
    );
  }

  Widget _menu(BuildContext context, EditableTextState state) {
    final sel = state.textEditingValue.selection;
    void set(Field f) {
      _assign(f, TextSelection(baseOffset: sel.start, extentOffset: sel.end));
      state.hideToolbar();
      state.userUpdateTextEditingValue(
        state.textEditingValue.copyWith(selection: TextSelection.collapsed(offset: sel.end)),
        SelectionChangedCause.toolbar,
      );
    }

    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        if (!sel.isCollapsed && meaning != _Meaning.notTransaction)
          for (final (f, label) in const [
            (Field.amount, 'Amount'),
            (Field.counterparty, 'Payee'),
            (Field.account, 'Account'),
            (Field.reference, 'Reference'),
          ])
            ContextMenuButtonItem(label: label, onPressed: () => set(f)),
        ...state.contextMenuButtonItems.where((i) => i.type == ContextMenuButtonType.copy),
      ],
    );
  }

  /// "Rs.130.00" -> its number part; "130.00" as is; null if not an amount.
  FieldChoice? _asAmount(FieldChoice ch) {
    var start = ch.span.start;
    final m = RegExp('^$amountPrefix\\s*').firstMatch(ch.text);
    if (m != null) start += m.end;
    final text = body.substring(start, ch.span.end);
    if (!RegExp('^$amountNumber\$').hasMatch(text)) return null;
    try {
      if (Money.parse(text, 'INR').minor <= 0) return null;
    } on FormatException {
      return null;
    } on AmountOutOfRange {
      return null;
    }
    return FieldChoice(FieldSpan(start, ch.span.end), text);
  }

  @override
  void initState() {
    super.initState();
    // Start from the AI's reading where it points at real text.
    // Validated spans first; otherwise the AI's raw text (validation may have
    // stopped early, e.g. when it called the message "upcoming").
    final v = widget.proposal?.validated;
    final rawJson = widget.proposal?.stored['raw'];
    final raw = rawJson is String ? FieldProposal.fromJson(parseModelJson(rawJson) ?? const {}) : null;
    String norm(String s) => s.trim().toLowerCase();
    FieldChoice? pick(List<FieldChoice> l, Field f, String? text) {
      final s = v?.spans[f];
      final bySpan = s == null ? null : l.where((x) => x.span == s).firstOrNull;
      if (bySpan != null || text == null) return bySpan;
      return l.where((x) => norm(x.text) == norm(text)).firstOrNull ??
          l.where((x) => norm(text).endsWith(norm(x.text)) || norm(x.text).endsWith(norm(text))).firstOrNull;
    }

    String? rawAmount = raw?.amount?.replaceAll(RegExp(r'^\D+'), '');
    amount = pick(c.amounts, Field.amount, rawAmount) ?? c.amounts.firstOrNull;
    payee = pick(c.payees, Field.counterparty, raw?.counterparty);
    account = pick(c.accounts, Field.account, raw?.account);
    reference = pick(c.references, Field.reference, raw?.reference);
    final dir =
        v?.observation.direction ??
        (creditEvidence.hasMatch(body) && !debitEvidence.hasMatch(body) ? Direction.credit : Direction.debit);
    meaning = hasNoTransactionWording(widget.format)
        ? _Meaning.notTransaction
        : dir == Direction.credit
        ? _Meaning.moneyIn
        : _Meaning.moneyOut;
  }

  (TemplateRule?, String?) _rule() {
    if (meaning == _Meaning.notTransaction) {
      return (TemplateRule.ignore(id: formatId(widget.format.signature), body: body), null);
    }
    final a = amount;
    if (a == null) return (null, 'Choose the amount');
    try {
      return (
        ruleFromChoices(
          format: widget.format,
          body: body,
          direction: meaning == _Meaning.moneyIn ? Direction.credit : Direction.debit,
          amount: a,
          account: account,
          reference: reference,
          payee: payee,
        ),
        null,
      );
    } on RuleCompileError catch (e) {
      return (null, 'These choices cannot form a rule: ${e.message}');
    }
  }

  Future<void> _save(TemplateRule rule) async {
    setState(() => saving = true);
    await saveRule(widget.api, widget.format, rule);
    await widget.jobs.requestApply();
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final (rule, problem) = _rule();
    final n = widget.format.events.length;
    final others = widget.format.events.where((e) => e.body != body).take(4).toList();

    // One visible tint per field, so the user sees which span each came from.
    final colors = AppColors.of(context);
    final highlights = <(FieldChoice, Color)>[
      if (meaning != _Meaning.notTransaction) ...[
        if (amount != null) (amount!, colors.highlight(colors.accent)),
        if (payee != null) (payee!, colors.highlight(CategoryColors.food)),
        if (account != null) (account!, colors.highlight(CategoryColors.transport)),
        if (reference != null) (reference!, colors.highlight(CategoryColors.subscriptions)),
      ],
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Fix reading')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('$n messages in this format. Example:', style: t.labelMedium),
          const SizedBox(height: 6),
          Card.outlined(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText.rich(
                _highlighted(body, highlights, t.bodyLarge!),
                key: const ValueKey('message'),
                contextMenuBuilder: _menu,
              ),
            ),
          ),
          if (meaning != _Meaning.notTransaction)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Something missing below? Long-press the message, drag to select it, then choose what it is.',
                style: t.bodySmall,
              ),
            ),
          const SizedBox(height: 20),
          Text('This message is', style: t.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<_Meaning>(
            segments: const [
              ButtonSegment(value: _Meaning.moneyOut, label: Text('Money out')),
              ButtonSegment(value: _Meaning.moneyIn, label: Text('Money in')),
              ButtonSegment(value: _Meaning.notTransaction, label: Text('Not a payment')),
            ],
            selected: {meaning},
            onSelectionChanged: (s) => setState(() => meaning = s.single),
          ),
          if (meaning == _Meaning.notTransaction)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Offers, reminders and notices. All $n messages of this format will be ignored; '
                'you can undo this under Confirmed formats.',
                style: t.bodySmall,
              ),
            )
          else ...[
            const SizedBox(height: 16),
            _Picker(
              label: 'Amount',
              choices: c.amounts,
              value: amount,
              optional: false,
              onChanged: (v) => setState(() => amount = v),
            ),
            _Picker(
              label: 'Paid to / received from',
              choices: c.payees,
              value: payee,
              onChanged: (v) => setState(() => payee = v),
            ),
            _Picker(
              label: 'Your account or card',
              choices: c.accounts,
              value: account,
              onChanged: (v) => setState(() => account = v),
            ),
            _Picker(
              label: 'Reference number',
              choices: c.references,
              value: reference,
              onChanged: (v) => setState(() => reference = v),
            ),
            const SizedBox(height: 8),
            if (problem != null)
              Text(problem, style: t.bodySmall?.copyWith(color: scheme.error))
            else if (others.isNotEmpty) ...[
              Text('Other messages will read as:', style: t.labelMedium),
              for (final e in others)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _describe(rule!.apply(e.body)),
                    style: t.bodyMedium?.copyWith(fontFeatures: tabularFigures),
                  ),
                ),
            ],
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: rule == null || saving ? null : () => _save(rule),
            child: Text(
              meaning == _Meaning.notTransaction ? 'Ignore $n messages' : 'Save — apply to $n messages',
            ),
          ),
        ],
      ),
    );
  }
}

String _fieldName(Field f) => switch (f) {
  Field.amount => 'amount',
  Field.counterparty => 'payee',
  Field.account => 'account or card',
  Field.reference => 'reference',
};

String _describe(Observation? o) {
  if (o == null) return '— does not match this rule';
  if (o.status == ObservationStatus.ignored) return 'ignored';
  return [
    '${o.direction == Direction.credit ? '+' : '−'}${formatInr(o.amountMinor!)}',
    if (o.counterparty != null) o.counterparty!,
    if (o.accountLast4 != null) '••${o.accountLast4}',
    if (o.reference != null) 'ref ${o.reference}',
  ].join(' · ');
}

TextSpan _highlighted(String body, List<(FieldChoice, Color)> marks, TextStyle base) {
  final sorted = [...marks]..sort((a, b) => a.$1.span.start.compareTo(b.$1.span.start));
  final spans = <InlineSpan>[];
  var at = 0;
  for (final (c, color) in sorted) {
    if (c.span.start < at) continue;
    spans.add(TextSpan(text: body.substring(at, c.span.start)));
    spans.add(
      TextSpan(
        text: body.substring(c.span.start, c.span.end),
        style: TextStyle(backgroundColor: color, fontWeight: FontWeight.w600),
      ),
    );
    at = c.span.end;
  }
  spans.add(TextSpan(text: body.substring(at)));
  return TextSpan(style: base, children: spans);
}

class _Picker extends StatelessWidget {
  const _Picker({
    required this.label,
    required this.choices,
    required this.value,
    required this.onChanged,
    this.optional = true,
  });
  final String label;
  final List<FieldChoice> choices;
  final FieldChoice? value;
  final bool optional;
  final ValueChanged<FieldChoice?> onChanged;

  /// Suggestions plus anything marked by hand, without duplicates.
  List<FieldChoice> get items => [
    for (final (i, c) in choices.indexed)
      if (choices.indexWhere((x) => x.span == c.span) == i) c,
    if (value != null && !choices.any((x) => x.span == value!.span)) value!,
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.labelMedium),
          const SizedBox(height: 4),
          Row(
            key: ValueKey('field-$label'),
            children: [
              Expanded(
                child: DropdownButtonFormField<FieldChoice?>(
                  key: ValueKey('pick-$label-${value?.span.start}-${value?.span.end}'),
                  initialValue: value,
                  isExpanded: true,
                  // A rounded box, not the theme's pill: it holds message text.
                  decoration: InputDecoration(
                    border: _box(colors.border),
                    enabledBorder: _box(colors.border),
                    focusedBorder: _box(colors.accent),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                  hint: Text(items.isEmpty ? 'Nothing found — select it in the message' : 'Choose'),
                  items: [
                    if (optional) const DropdownMenuItem(value: null, child: Text('None')),
                    for (final c in items)
                      DropdownMenuItem(
                        value: c,
                        child: Text(c.text.replaceAll('\n', ' '), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

OutlineInputBorder _box(Color color) =>
    OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.tile - 4), borderSide: BorderSide(color: color));
