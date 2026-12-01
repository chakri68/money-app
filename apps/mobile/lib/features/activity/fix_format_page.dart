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
  const FixFormatPage({super.key, required this.api, required this.jobs, required this.format, this.proposal});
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

  /// Field being marked by tapping words in the message, and the first word tapped.
  SmsField? selecting;
  Token? anchor;
  late final List<Token> tokens = tokenize(body);

  void _tapToken(Token t) {
    final field = selecting;
    if (field == null) return;
    final FieldChoice ch;
    final a = anchor;
    if (a == null) {
      ch = FieldChoice(FieldSpan(t.start, t.end), t.text);
      anchor = t;
    } else {
      final start = a.start < t.start ? a.start : t.start;
      final end = a.end > t.end ? a.end : t.end;
      ch = FieldChoice(FieldSpan(start, end), body.substring(start, end));
      anchor = null;
    }
    setState(() {
      if (field == SmsField.counterparty) payee = ch;
      if (field == SmsField.account) account = ch;
    });
  }

  void _select(SmsField? f) => setState(() {
        selecting = f;
        anchor = null;
      });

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
    FieldChoice? pick(List<FieldChoice> l, SmsField f, String? text) {
      final s = v?.spans[f];
      final bySpan = s == null ? null : l.where((x) => x.span == s).firstOrNull;
      if (bySpan != null || text == null) return bySpan;
      return l.where((x) => norm(x.text) == norm(text)).firstOrNull ??
          l.where((x) => norm(text).endsWith(norm(x.text)) || norm(x.text).endsWith(norm(text))).firstOrNull;
    }

    String? rawAmount = raw?.amount?.replaceAll(RegExp(r'^\D+'), '');
    amount = pick(c.amounts, SmsField.amount, rawAmount) ?? c.amounts.firstOrNull;
    payee = pick(c.payees, SmsField.counterparty, raw?.counterparty);
    account = pick(c.accounts, SmsField.account, raw?.account);
    reference = pick(c.references, SmsField.reference, raw?.reference);
    final dir = v?.observation.direction ??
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
        null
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

    final highlights = <(FieldChoice, Color)>[
      if (meaning != _Meaning.notTransaction) ...[
        if (amount != null) (amount!, scheme.primaryContainer),
        if (payee != null) (payee!, scheme.tertiaryContainer),
        if (account != null) (account!, scheme.secondaryContainer),
        if (reference != null) (reference!, scheme.surfaceContainerHighest),
      ],
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Fix reading')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('$n messages in this format. Example:', style: t.labelMedium),
          const SizedBox(height: 6),
          if (selecting != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                  color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Expanded(
                  child: Text(
                    anchor == null
                        ? 'Tap the first word of the ${selecting == SmsField.account ? 'account or card' : 'payee'}'
                        : 'Now tap the last word (or the same word again)',
                    style: t.bodyMedium?.copyWith(color: scheme.onSecondaryContainer),
                  ),
                ),
                TextButton(onPressed: () => _select(null), child: const Text('Done')),
              ]),
            ),
          Card.outlined(
            margin: EdgeInsets.zero,
            shape: selecting == null
                ? null
                : RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: scheme.primary, width: 2)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: selecting == null
                  ? Text.rich(_highlighted(body, highlights, t.bodyMedium!))
                  : _TappableMessage(
                      tokens: tokens,
                      highlights: highlights,
                      anchor: anchor,
                      style: t.bodyLarge!,
                      onTap: _tapToken,
                    ),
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
            _Picker(label: 'Amount', choices: c.amounts, value: amount, optional: false,
                onChanged: (v) => setState(() => amount = v)),
            _Picker(label: 'Paid to / received from', choices: c.payees, value: payee,
                selecting: selecting == SmsField.counterparty,
                onSelectInMessage: () => _select(selecting == SmsField.counterparty ? null : SmsField.counterparty),
                onChanged: (v) => setState(() => payee = v)),
            _Picker(label: 'Your account or card', choices: c.accounts, value: account,
                selecting: selecting == SmsField.account,
                onSelectInMessage: () => _select(selecting == SmsField.account ? null : SmsField.account),
                onChanged: (v) => setState(() => account = v)),
            _Picker(label: 'Reference number', choices: c.references, value: reference,
                onChanged: (v) => setState(() => reference = v)),
            const SizedBox(height: 8),
            if (problem != null)
              Text(problem, style: t.bodySmall?.copyWith(color: scheme.error))
            else if (others.isNotEmpty) ...[
              Text('Other messages will read as:', style: t.labelMedium),
              for (final e in others)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(_describe(rule!.apply(e.body)),
                      style: t.bodyMedium?.copyWith(fontFeatures: tabularFigures)),
                ),
            ],
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: rule == null || saving ? null : () => _save(rule),
            child: Text(meaning == _Meaning.notTransaction
                ? 'Ignore $n messages'
                : 'Save — apply to $n messages'),
          ),
        ],
      ),
    );
  }
}

String _describe(SmsObservation? o) {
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
    spans.add(TextSpan(
        text: body.substring(c.span.start, c.span.end),
        style: TextStyle(backgroundColor: color, fontWeight: FontWeight.w600)));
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
    this.onSelectInMessage,
    this.selecting = false,
  });
  final String label;
  final List<FieldChoice> choices;
  final FieldChoice? value;
  final bool optional;
  final ValueChanged<FieldChoice?> onChanged;

  /// Offers "Select in message": mark the field by tapping words.
  final VoidCallback? onSelectInMessage;
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.labelMedium),
          const SizedBox(height: 4),
          if (choices.isEmpty && onSelectInMessage == null)
            Text('Nothing in this message looks like one', style: t.bodySmall)
          else
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (optional)
                ChoiceChip(
                  label: const Text('None'),
                  selected: value == null,
                  onSelected: (_) => onChanged(null),
                ),
              for (final c in [
                ...choices,
                if (value != null && !choices.contains(value)) value!,
              ])
                ChoiceChip(
                  label: Text(c.text.replaceAll('\n', ' '), overflow: TextOverflow.ellipsis),
                  selected: value == c,
                  onSelected: (_) => onChanged(c),
                ),
              if (onSelectInMessage != null)
                FilterChip(
                  avatar: const Icon(Icons.touch_app_outlined, size: 18),
                  label: Text(selecting ? 'Selecting…' : 'Select in message'),
                  selected: selecting,
                  onSelected: (_) => onSelectInMessage!(),
                ),
            ]),
        ],
      ),
    );
  }
}

/// The message as tappable words, line by line, for marking a field.
class _TappableMessage extends StatelessWidget {
  const _TappableMessage({
    required this.tokens,
    required this.highlights,
    required this.anchor,
    required this.style,
    required this.onTap,
  });
  final List<Token> tokens;
  final List<(FieldChoice, Color)> highlights;
  final Token? anchor;
  final TextStyle style;
  final void Function(Token) onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = <List<Token>>[[]];
    for (final t in tokens) {
      if (t.kind == TokenKind.space) {
        if (t.text.contains('\n')) lines.add([]);
        continue;
      }
      lines.last.add(t);
    }
    Color? colorOf(Token t) {
      for (final (c, color) in highlights) {
        if (t.start < c.span.end && t.end > c.span.start) return color;
      }
      return null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines.where((l) => l.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in line)
                InkWell(
                  key: ValueKey('word-${t.start}'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => onTap(t),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorOf(t),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: identical(t, anchor) ? scheme.primary : scheme.outlineVariant,
                        width: identical(t, anchor) ? 2 : 1,
                      ),
                    ),
                    child: Text(t.text, style: style),
                  ),
                ),
            ]),
          ),
      ],
    );
  }
}
