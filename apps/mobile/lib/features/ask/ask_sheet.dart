import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/ask.dart';
import '../../app/insights.dart';
import '../../app/money_source.dart';
import '../../app/motion.dart';
import '../../app/snapshot.dart';
import '../../app/subscriptions.dart' show dayMonth;
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart';
import '../subscriptions/subscriptions_page.dart' show OpenPayment;
import '../../app/studio.dart';

/// The most payments an answer lists (the rest are counted).
const askPaymentsShown = 30;

/// A recent question's row: its icon and the gap after it.
const _recentIndent = 18.0 + Space.md;

/// A category row's icon disc and the gap after it.
const _categoryIndent = 32.0 + Space.md;

/// A payment row's (`TxnRow`) icon and the gap after it.
const _paymentIndent = 52.0;

/// Opens Ask over [context] (Overview's Ask card, `money://ask`): a question
/// field, suggestions from the owner's payments, and the last answer.
Future<void> showAsk(
  BuildContext context, {
  required MoneyModel money,
  required AskService ask,
  required OpenPayment openPayment,
}) {
  return showAppSheet<void>(
    context,
    builder: (_) => AskSheet(money: money, ask: ask, openPayment: openPayment),
  );
}

/// Ask's sheet: saves questions through [ask] (which starts the model's job)
/// and shows the saved run over [money]'s payments.
class AskSheet extends StatefulWidget {
  const AskSheet({super.key, required this.money, required this.ask, required this.openPayment});
  final MoneyModel money;
  final AskService ask;
  final OpenPayment openPayment;

  @override
  State<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<AskSheet> {
  AskRun? _run;
  var _recent = const <String>[];
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.ask.addListener(_reload);
    _start();
  }

  @override
  void dispose() {
    widget.ask.removeListener(_reload);
    super.dispose();
  }

  Future<void> _start() async {
    final data = widget.money.snapshot;
    // A question whose job was cut: its job starts again.
    if (data != null) await widget.ask.resume(askVocabularyOf(data));
    await _reload();
  }

  Future<void> _reload() async {
    final run = await widget.ask.last();
    final recent = await widget.ask.recent();
    if (!mounted) return;
    setState(() {
      _run = run;
      _recent = recent;
      _loaded = true;
    });
  }

  Future<void> _ask(MoneySnapshot data, String question) async {
    if (question.trim().isEmpty) return;
    final run = await widget.ask.ask(question, askVocabularyOf(data));
    if (mounted) setState(() => _run = run);
    await _reload();
  }

  Future<void> _suggested(AskSuggestion s) async {
    final run = await widget.ask.askSuggested(s);
    if (mounted) setState(() => _run = run);
    await _reload();
  }

  Future<void> _useRules(MoneySnapshot data) async {
    final run = _run;
    if (run == null) return;
    final next = await widget.ask.useRules(run, askVocabularyOf(data));
    if (mounted) setState(() => _run = next);
  }

  Future<void> _edit(QuerySpec spec) async {
    final run = _run;
    if (run == null) return;
    final next = await widget.ask.edit(run, spec);
    if (mounted) setState(() => _run = next);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.money,
    builder: (context, _) => switch (widget.money.snapshot) {
      final data? => AskView(
        data: data,
        run: _run,
        recent: _recent,
        loaded: _loaded,
        onAsk: (q) => _ask(data, q),
        onSuggest: _suggested,
        onUseRules: () => _useRules(data),
        onEdit: _edit,
        onOpen: (txn) => widget.openPayment(context, txn),
      ),
      null => SheetFrame(
        child: Padding(
          padding: const EdgeInsets.all(Space.xxl),
          child: Center(child: StudioLoader(surface: AppColors.of(context).sheet)),
        ),
      ),
    },
  );
}

/// Ask over one snapshot: the field, then the [run]'s answer (or the
/// suggestions when there is none). Everything shown is computed here by
/// insights from [data]: the run holds only the query.
class AskView extends StatefulWidget {
  const AskView({
    super.key,
    required this.data,
    required this.run,
    required this.onAsk,
    required this.onEdit,
    required this.onOpen,
    required this.onSuggest,
    required this.onUseRules,
    this.recent = const [],
    this.loaded = true,
  });
  final MoneySnapshot data;
  final AskRun? run;
  final List<String> recent;
  final bool loaded;
  final ValueChanged<String> onAsk;

  /// A suggestion the app wrote: answered from its query, no model.
  final ValueChanged<AskSuggestion> onSuggest;

  /// "Use simple rules" while the model reads (or after it stopped).
  final VoidCallback onUseRules;
  final ValueChanged<QuerySpec> onEdit;
  final ValueChanged<Txn> onOpen;

  @override
  State<AskView> createState() => _AskViewState();
}

class _AskViewState extends State<AskView> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _suggest(AskSuggestion s) {
    _field.text = s.question;
    FocusScope.of(context).unfocus();
    widget.onSuggest(s);
  }

  void _submit([String? text]) {
    final q = (text ?? _field.text).trim();
    if (q.isEmpty) return;
    _field.text = q;
    FocusScope.of(context).unfocus();
    widget.onAsk(q);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final run = widget.run;
    final waiting = run?.status == AskStatus.waiting;
    return SheetFrame(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
        children: [
          const SheetHeader(
            leading: IntelligenceMark(size: Sizes.control),
            title: 'Ask',
            subtitle: Text('Answers come from your payments'),
          ),
          // The same pill as Overview's "Ask your money…", with the lavender mark.
          TextField(
            key: const ValueKey('ask-field'),
            controller: _field,
            enabled: !waiting,
            // The model reads this much of a question: nothing after it is lost.
            maxLength: askFieldMaxChars,
            // The count only near the end.
            buildCounter: (_, {required currentLength, required isFocused, required maxLength}) =>
                currentLength < askFieldMaxChars - 20 ? null : Text('$currentLength/$maxLength'),
            textInputAction: TextInputAction.search,
            onSubmitted: _submit,
            style: t.bodyLarge,
            decoration: InputDecoration(
              hintText: 'Ask your money…',
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: Space.md, right: Space.sm),
                child: IntelligenceMark(),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: Sizes.target, minHeight: Sizes.target),
              suffixIcon: Padding(
                padding: const EdgeInsets.only(right: Space.xs),
                child: IconButton(
                  key: const ValueKey('ask-send'),
                  tooltip: 'Ask',
                  icon: const Icon(Icons.arrow_upward, size: 20),
                  onPressed: waiting ? null : _submit,
                  style: IconButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: c.onAccent,
                    disabledBackgroundColor: c.border,
                    fixedSize: const Size.square(Sizes.control - Space.sm),
                    minimumSize: const Size.square(Sizes.control - Space.sm),
                    shape: const CircleBorder(),
                  ),
                ),
              ),
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
                borderSide: BorderSide.none,
              ),
              enabledBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
                borderSide: BorderSide.none,
              ),
              disabledBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: const BorderRadius.all(Radius.circular(Radii.pill)),
                borderSide: BorderSide(color: c.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: Space.lg),
          if (!widget.loaded)
            const SizedBox.shrink()
          else if (run == null)
            _Suggestions(
              suggestions: askSuggestions(widget.data),
              recent: widget.recent,
              onSuggest: _suggest,
              onPick: _submit,
            )
          else
            _RunView(
              data: widget.data,
              run: run,
              onEdit: widget.onEdit,
              onOpen: widget.onOpen,
              onUseRules: widget.onUseRules,
            ),
        ],
      ),
    );
  }
}

/// Questions to start from: the owner's own, then recent ones.
class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.suggestions, required this.recent, required this.onSuggest, required this.onPick});
  final List<AskSuggestion> suggestions;
  final List<String> recent;
  final ValueChanged<AskSuggestion> onSuggest;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Try', style: labelStyle(context)),
        const SizedBox(height: Space.sm),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            for (final s in suggestions)
              ActionChip(
                key: ValueKey('ask-suggestion-${s.question}'),
                avatar: const IntelligenceMark(size: 18),
                label: Text(s.question),
                onPressed: () => onSuggest(s),
              ),
          ],
        ),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          Text('Recent', style: labelStyle(context)),
          const SizedBox(height: Space.sm),
          GroupedRows(
            indent: _recentIndent,
            children: [
              for (final q in recent.take(5))
                InkWell(
                  onTap: () => onPick(q),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: Sizes.target),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.md),
                      child: Row(
                        children: [
                          Icon(Icons.history, size: 18, color: c.muted),
                          const SizedBox(width: Space.md),
                          Expanded(
                            child: Text(q, style: t.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

final _vocabularies = Expando<AskVocabulary>('askVocabulary');
final _payments = Expando<List<Payment>>('askPayments');

class _RunView extends StatelessWidget {
  const _RunView({
    required this.data,
    required this.run,
    required this.onEdit,
    required this.onOpen,
    required this.onUseRules,
  });
  final MoneySnapshot data;
  final AskRun run;
  final ValueChanged<QuerySpec> onEdit;
  final ValueChanged<Txn> onOpen;
  final VoidCallback onUseRules;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final useRules = TextButton(
      key: const ValueKey('ask-use-rules'),
      onPressed: onUseRules,
      child: const Text('Use simple rules'),
    );
    switch (run.status) {
      case AskStatus.waiting:
        return _Note(
          key: const ValueKey('ask-waiting'),
          question: run.question,
          leading: const _Reading(),
          title: 'Reading your question…',
          detail: 'The local model picks the query; the figures come from your payments.',
          action: useRules,
        );
      case AskStatus.stopped:
        return _Note(
          key: const ValueKey('ask-stopped'),
          question: run.question,
          leading: Icon(Icons.stop_circle_outlined, color: c.muted),
          title: 'The model stopped before reading it',
          detail: 'Ask again, or read it with simple rules.',
          action: useRules,
        );
      case AskStatus.busy:
        return _Note(
          key: const ValueKey('ask-busy'),
          question: run.question,
          leading: Icon(Icons.hourglass_empty, color: c.muted),
          title: 'The model is busy reading messages',
          detail: 'Ask again in a moment.',
        );
      case AskStatus.unreadable:
        return _Note(
          key: const ValueKey('ask-unreadable'),
          question: run.question,
          leading: Icon(Icons.help_outline, color: c.muted),
          title: "I couldn't read that question",
          detail: 'Try a payee, a category or a time: “Food last month”, “Uber this week”.',
        );
      case AskStatus.answered:
        break;
    }
    final vocab = _vocabularies[data] ??= askVocabularyOf(data);
    switch (resolveAsk(run.spec!, vocab, now: data.asOf)) {
      case AskUnresolved(:final spec, :final unknowns):
        final unknown = _Unknowns(run: run, spec: spec, unknowns: unknowns, onEdit: onEdit);
        if (!asksAboutTransfers(run.question) || spec.flow == AskDirection.transfer) return unknown;
        // "card bill": not a payee; transfers are their own view.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            unknown,
            const SizedBox(height: Space.md),
            _TransfersNote(onShow: () => onEdit(transfersSpec(spec.period))),
          ],
        );
      case final AskQuery q:
        final answer = answerAsk(q, _payments[data] ??= paymentsOf(data.txns));
        return _Answer(data: data, run: run, answer: answer, vocab: vocab, onEdit: onEdit, onOpen: onOpen);
    }
  }
}

/// The question as asked, small, above what was made of it.
class _Question extends StatelessWidget {
  const _Question(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    '“$text”',
    key: const ValueKey('ask-question'),
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.of(context).muted),
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  );
}

/// A state for a run without an answer.
class _Note extends StatelessWidget {
  const _Note({
    super.key,
    required this.question,
    required this.leading,
    required this.title,
    required this.detail,
    this.action,
  });
  final String question;
  final Widget leading;
  final String title;
  final String detail;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      radius: Radii.card,
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Question(question),
          const SizedBox(height: Space.md),
          Row(
            children: [
              leading,
              const SizedBox(width: Space.md),
              Expanded(child: Text(title, style: t.titleMedium)),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(detail, style: t.bodyMedium?.copyWith(color: c.muted, height: 1.4)),
          if (action case final a?) Align(alignment: Alignment.centerLeft, child: a),
        ],
      ),
    );
  }
}

/// Card bill payments are transfers: never spent or received (moves
/// between own accounts will be too, once the ledger tells them). Said when a question asks about
/// them, or when its filters match some ([onShow]: the transfers view).
class _TransfersNote extends StatelessWidget {
  const _TransfersNote({this.onShow, this.matched});
  final VoidCallback? onShow;

  /// The transfers the same filters match, left out of the answer.
  final Aggregate? matched;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodySmall?.copyWith(color: c.muted);
    final m = matched;
    return Row(
      key: const ValueKey('ask-transfers-note'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.swap_horiz, size: 16, color: c.muted),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Card bill payments and moves between your own accounts count as transfers, '
                'never as spent or received. '
                'Transfers lists them with the Transfers category.',
                style: muted,
              ),
              if (m != null && m.count > 0)
                Wrap(
                  children: [
                    Text(m.count == 1 ? '1 transfer matches: ' : '${m.count} transfers match: ', style: muted),
                    Amount(m.totalMinor, paiseIfAny: true, style: muted),
                  ],
                ),
              if (onShow case final show?)
                TextButton(key: const ValueKey('ask-transfers'), onPressed: show, child: const Text('Show transfers')),
            ],
          ),
        ),
      ],
    );
  }
}

/// Names the ledger does not clearly know, asked back: the names it might
/// mean as chips, or leave the name out.
class _Unknowns extends StatelessWidget {
  const _Unknowns({required this.run, required this.spec, required this.unknowns, required this.onEdit});
  final AskRun run;
  final QuerySpec spec;
  final List<AskUnknown> unknowns;
  final ValueChanged<QuerySpec> onEdit;

  QuerySpec _replace(AskUnknown u, String? name) {
    List<String> swap(List<String> names) => [
      for (final n in names)
        if (n != u.text) n else ?name,
    ];
    return switch (u.term) {
      AskTerm.payee => spec.copyWith(payees: swap(spec.payees)),
      AskTerm.category => spec.copyWith(categories: swap(spec.categories)),
      AskTerm.person => spec.copyWith(person: () => name),
      AskTerm.account => spec.copyWith(account: () => name),
      AskTerm.group => spec.copyWith(group: () => name),
      AskTerm.note => spec.copyWith(note: () => name),
    };
  }

  static String _kind(AskTerm t) => switch (t) {
    AskTerm.payee => 'payee',
    AskTerm.category => 'category',
    AskTerm.person => 'person',
    AskTerm.account => 'account or card',
    AskTerm.group => 'group',
    AskTerm.note => 'note',
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      key: const ValueKey('ask-unknown'),
      radius: Radii.card,
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Question(run.question),
          for (final u in unknowns) ...[
            const SizedBox(height: Space.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconDisc(Icons.help_outline, color: c.attention, size: 32),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.ambiguous
                            ? '“${u.text}” could be more than one ${_kind(u.term)}'
                            : u.term == AskTerm.note
                            ? 'No note says “${u.text}”'
                            : "I don't know the ${_kind(u.term)} “${u.text}”",
                        style: t.titleMedium,
                      ),
                      const SizedBox(height: Space.xxs),
                      Text(
                        u.ambiguous
                            ? 'Which one did you mean?'
                            : u.suggestions.isEmpty && u.term == AskTerm.note
                            ? 'None of your notes on payments have those words. Check the spelling, or leave it out.'
                            : u.suggestions.isEmpty
                            ? 'It isn\'t in your payments. Check the spelling, or leave it out.'
                            : 'Did you mean:',
                        style: t.bodyMedium?.copyWith(color: c.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                for (final s in u.suggestions)
                  ActionChip(key: ValueKey('ask-mean-$s'), label: Text(s), onPressed: () => onEdit(_replace(u, s))),
                ActionChip(
                  key: ValueKey('ask-drop-${u.text}'),
                  avatar: Icon(Icons.close, size: 16, color: c.muted),
                  label: const Text('Leave it out'),
                  onPressed: () => onEdit(_replace(u, null)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The answer: the figure, the query as chips the owner can change, the
/// breakdown and the matching payments.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.data,
    required this.run,
    required this.answer,
    required this.vocab,
    required this.onEdit,
    required this.onOpen,
  });
  final MoneySnapshot data;
  final AskRun run;
  final AskAnswer answer;
  final AskVocabulary vocab;
  final ValueChanged<QuerySpec> onEdit;
  final ValueChanged<Txn> onOpen;

  QuerySpec get spec => answer.query.spec;

  /// The line under the figure; a count's total is an [Amount], so privacy
  /// mode hides it.
  Widget _countLine(TextStyle? style) {
    final n = answer.count;
    final noun = n == 1 ? 'payment' : 'payments';
    final text = switch (spec.measure) {
      AskMeasure.count when n > 0 => null,
      AskMeasure.count => 'Nothing in this period',
      AskMeasure.average => n == 0 ? 'No payments in this period' : 'Over $n $noun',
      _ => n == 0 ? 'No payments in this period' : '$n $noun',
    };
    if (text != null) return Text(text, key: const ValueKey('ask-count-line'), style: style);
    return Wrap(
      key: const ValueKey('ask-count-line'),
      children: [
        Amount(answer.result.all.totalMinor, paiseIfAny: true, style: style),
        Text(' in all', style: style),
      ],
    );
  }

  /// Transfers are explained when the question is about them, when it
  /// asks for them, or when a narrowed question (a payee, category or
  /// account) left some out.
  Widget? _transfers() {
    if (spec.flow == AskDirection.transfer) return const _TransfersNote();
    final narrowed = spec.payees.isNotEmpty || spec.categories.isNotEmpty || spec.account != null;
    if (!asksAboutTransfers(run.question) && !(narrowed && answer.transfers.count > 0)) return null;
    return _TransfersNote(
      matched: answer.transfers,
      onShow: () => onEdit(spec.copyWith(measure: AskMeasure.list, direction: () => AskDirection.transfer)),
    );
  }

  String? get _readBy => switch ((run.reader, run.note)) {
    (AskReader.rules, AskNote.noModel) => 'Read with simple rules: no local model here.',
    (AskReader.rules, AskNote.modelBusy) => 'Read with simple rules: the model is busy reading messages.',
    (AskReader.rules, AskNote.modelUnusable) => "Read with simple rules: the model's reading wasn't usable.",
    (AskReader.rules, AskNote.modelStopped) => "Read with simple rules: the model didn't read it.",
    (AskReader.rules, _) => 'Read with simple rules.',
    (AskReader.model, _) => 'The local model picked the query; the figures come from your payments.',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final value = answer.value;
    final txns = {for (final (i, x) in data.txns.indexed) x.id ?? 'sample:$i': x};
    final shown = [for (final p in answer.payments.take(askPaymentsShown)) ?txns[p.id]];
    final groups = [
      for (final g in answer.groups)
        if (spec.groupBy != AskGroupBy.day || g.count > 0) g,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Surface(
          key: const ValueKey('ask-answer'),
          radius: Radii.card,
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Question(run.question),
              const SizedBox(height: Space.md),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: switch ((answer.isMoney, value)) {
                  (true, final v?) => Amount(
                    v,
                    key: const ValueKey('ask-figure'),
                    paiseIfAny: true,
                    credit: spec.flow == AskDirection.received && v > 0,
                    style: heroAmountStyle(context, size: 44),
                  ),
                  (_, final v) => Text(
                    v == null ? '—' : '$v',
                    key: const ValueKey('ask-figure'),
                    style: heroAmountStyle(context, size: 44),
                  ),
                },
              ),
              const SizedBox(height: Space.xs),
              // What it covered: the dates and the records counted.
              Text(
                askRangeLabel(answer.query.period, asOf: data.asOf),
                key: const ValueKey('ask-range'),
                style: t.bodyMedium?.copyWith(color: c.text, fontWeight: FontWeight.w500),
              ),
              _countLine(t.bodyMedium?.copyWith(color: c.muted)),
              if (askTrackingNote(answer.query.period, data.trackedFrom) case final note?) ...[
                const SizedBox(height: Space.sm),
                Row(
                  key: const ValueKey('ask-incomplete'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 16, color: c.attention),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(note, style: t.bodySmall?.copyWith(color: c.muted)),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: Space.lg),
              _Chips(spec: spec, query: answer.query, vocab: vocab, now: data.asOf, onEdit: onEdit),
              if (_readBy case final note?) ...[
                const SizedBox(height: Space.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      run.reader == AskReader.model ? Icons.auto_awesome_outlined : Icons.rule,
                      size: 16,
                      color: c.muted,
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        note,
                        key: const ValueKey('ask-read-by'),
                        style: t.bodySmall?.copyWith(color: c.muted),
                      ),
                    ),
                  ],
                ),
              ],
              if (_transfers() case final note?) ...[const SizedBox(height: Space.md), note],
            ],
          ),
        ),
        if (groups.isNotEmpty) ...[
          SectionTitle(groupByLabel(spec.groupBy, spec.limit)),
          GroupedRows(
            indent: spec.groupBy == AskGroupBy.category ? _categoryIndent : 0,
            children: [
              for (final g in groups)
                _GroupRow(group: g, spec: spec, vocab: vocab, measure: answer.query.query.measure),
            ],
          ),
        ],
        if (shown.isNotEmpty) ...[
          SectionTitle(answer.count == 1 ? '1 payment' : '${answer.count} payments'),
          GroupedRows(
            indent: _paymentIndent,
            horizontalPadding: Space.md,
            children: [for (final x in shown) TxnRow(x, onTap: () => onOpen(x))],
          ),
          if (answer.count > shown.length) ...[
            const SizedBox(height: Space.sm),
            Text(
              'The newest $askPaymentsShown are shown.',
              style: t.bodySmall?.copyWith(color: c.muted),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ],
    );
  }
}

class _GroupRow extends StatelessWidget {
  const _GroupRow({required this.group, required this.spec, required this.vocab, required this.measure});
  final Group group;
  final QuerySpec spec;
  final AskVocabulary vocab;
  final Measure measure;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final category = spec.groupBy == AskGroupBy.category ? categoryOfKey(group.key) : null;
    final label = switch (spec.groupBy) {
      AskGroupBy.payee => group.name ?? vocab.payees.where((p) => p.key == group.key).firstOrNull?.name ?? group.key,
      AskGroupBy.category => category!.label,
      AskGroupBy.month => MonthSpec(
        group.period!.start.month,
        year: group.period!.start.year,
      ).label(group.period!.start),
      AskGroupBy.day => '${dayMonth(group.period!.start)} ${group.period!.start.year}',
      AskGroupBy.none => group.key,
    };
    final v = group.figures.valueOf(measure);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Row(
        children: [
          if (category != null) ...[CategoryBadge(category, size: 32), const SizedBox(width: Space.md)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: t.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  group.count == 1 ? '1 payment' : '${group.count} payments',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          if (measure == Measure.count)
            Text('${v ?? 0}', style: rowAmountStyle(context))
          else
            Amount(v ?? 0, paiseIfAny: true, style: rowAmountStyle(context)),
        ],
      ),
    );
  }
}

/// The query as chips: what, when, which payee and category (or any), and
/// the rest when set. Tapping one changes it: insights answers again, the
/// model is not asked.
class _Chips extends StatelessWidget {
  const _Chips({required this.spec, required this.query, required this.vocab, required this.now, required this.onEdit});
  final QuerySpec spec;
  final AskQuery query;
  final AskVocabulary vocab;
  final DateTime now;
  final ValueChanged<QuerySpec> onEdit;

  Future<void> _pick<T>(BuildContext context, String title, List<(String, T)> options, void Function(T) apply) async {
    final i = await showAppSheet<int>(
      context,
      builder: (context) => _Picker(title: title, labels: [for (final (l, _) in options) l]),
    );
    if (i != null) apply(options[i].$2);
  }

  List<PeriodSpec> get _periods {
    final months = [for (var back = 2; back <= 6; back++) DateTime(now.year, now.month - back)];
    return [
      const NamedSpec(NamedPeriod.today),
      const NamedSpec(NamedPeriod.yesterday),
      const NamedSpec(NamedPeriod.thisWeek),
      const NamedSpec(NamedPeriod.lastWeek),
      const NamedSpec(NamedPeriod.thisMonth),
      const NamedSpec(NamedPeriod.lastMonth),
      for (final m in months) MonthSpec(m.month, year: m.year),
      const LastDaysSpec(30),
      const LastDaysSpec(90),
      const NamedSpec(NamedPeriod.thisYear),
      const NamedSpec(NamedPeriod.lastYear),
    ];
  }

  @override
  Widget build(BuildContext context) {
    String chip(AskPart p) => query.chips.where((c) => c.part == p).map((c) => c.label).join(', ');
    Widget edit(String key, String label, VoidCallback onTap, {bool set = true, IconData? icon}) => ActionChip(
      key: ValueKey('ask-chip-$key'),
      avatar: icon == null ? null : Icon(icon, size: 16, color: AppColors.of(context).muted),
      label: Text(label, style: set ? null : TextStyle(color: AppColors.of(context).muted)),
      onPressed: onTap,
    );
    final payees = vocab.payees.take(40).toList();
    return Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        edit('measure', chip(AskPart.measure), () {
          _pick(context, 'Show', [
            for (final m in AskMeasure.values) (measureLabel(m, spec.direction ?? AskDirection.paid), m),
          ], (m) => onEdit(spec.copyWith(measure: m)));
        }, icon: Icons.functions),
        edit('period', chip(AskPart.period), () {
          _pick(context, 'When', [
            for (final p in _periods) (p.label(now), p),
          ], (p) => onEdit(spec.copyWith(period: p)));
        }, icon: Icons.event_outlined),
        edit(
          'payee',
          spec.payees.isEmpty ? 'Any payee' : chip(AskPart.payee),
          () {
            _pick<String?>(context, 'Payee', [
              ('Any payee', null),
              for (final p in payees) (p.name, p.name),
            ], (p) => onEdit(spec.copyWith(payees: [?p])));
          },
          set: spec.payees.isNotEmpty,
          icon: Icons.storefront_outlined,
        ),
        edit(
          'category',
          spec.categories.isEmpty ? 'Any category' : chip(AskPart.category),
          () {
            _pick<String?>(context, 'Category', [
              ('Any category', null),
              for (final c in vocab.categories) (c.name, c.key),
            ], (c) => onEdit(spec.copyWith(categories: [?c])));
          },
          set: spec.categories.isNotEmpty,
          icon: Icons.category_outlined,
        ),
        for (final (part, clear) in <(AskPart, QuerySpec Function())>[
          (AskPart.person, () => spec.copyWith(person: () => null)),
          (AskPart.account, () => spec.copyWith(account: () => null)),
          (AskPart.group, () => spec.copyWith(group: () => null)),
          (AskPart.note, () => spec.copyWith(note: () => null)),
          (AskPart.amount, () => spec.copyWith(minMinor: () => null, maxMinor: () => null)),
        ])
          if (chip(part).isNotEmpty)
            edit(part.name, chip(part), () {
              _pick(context, chip(part), [('Leave it out', true)], (_) => onEdit(clear()));
            }),
        edit(
          'groupBy',
          spec.groupBy == AskGroupBy.none ? 'Total' : chip(AskPart.groupBy),
          () {
            _pick(context, 'Break down', [
              for (final g in AskGroupBy.values) (groupByLabel(g, null), g),
            ], (g) => onEdit(spec.copyWith(groupBy: g, limit: () => null)));
          },
          set: spec.groupBy != AskGroupBy.none,
          icon: Icons.bar_chart,
        ),
      ],
    );
  }
}

/// A short list to pick one of, in a sheet; pops with the index.
class _Picker extends StatelessWidget {
  const _Picker({required this.title, required this.labels});
  final String title;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      // The rows' ink paints on this, above the frame's fill.
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
          children: [
            SheetHeader(title: title),
            GroupedRows(
              children: [
                for (final (i, l) in labels.indexed)
                  ListRow(key: ValueKey('ask-pick-$l'), title: l, onTap: () => Navigator.of(context).pop(i)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The model at work on a question: a slim lavender ring round the mark;
/// with reduced motion the mark alone, still.
class _Reading extends StatelessWidget {
  const _Reading();

  @override
  Widget build(BuildContext context) {
    final still = Motion.of(context, Motion.standard) == Motion.instant;
    return SizedBox.square(
      dimension: Sizes.mark + Space.sm,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!still)
            SizedBox.expand(
              // Lavender in dark; in light the accent (lavender on raised
              // would be under 3:1).
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: switch (AppColors.of(context)) {
                  final c when c.brightness == Brightness.dark => c.intelligence,
                  final c => c.accent,
                },
              ),
            ),
          const IntelligenceMark(),
        ],
      ),
    );
  }
}

/// The dates an answer covered: its period, cut at [asOf] (nothing later is
/// recorded yet): "1–24 Nov 2026", "24 Nov 2026", "29 Dec 2025 – 4 Jan 2026".
String askRangeLabel(Period period, {required DateTime asOf}) {
  final start = period.start;
  // The day before the end, by calendar date (not 24 hours: clock changes).
  var last = DateTime(period.end.year, period.end.month, period.end.day - 1);
  final today = DateTime(asOf.year, asOf.month, asOf.day);
  if (last.isAfter(today) && !today.isBefore(start)) last = today;
  final a = DateTime(start.year, start.month, start.day);
  final b = DateTime(last.year, last.month, last.day);
  if (a == b) return '${dayMonth(a)} ${a.year}';
  if (a.year != b.year) return '${dayMonth(a)} ${a.year} – ${dayMonth(b)} ${b.year}';
  if (a.month == b.month) return '${a.day}–${dayMonth(b)} ${b.year}';
  return '${dayMonth(a)} – ${dayMonth(b)} ${b.year}';
}

/// What an answer over [period] misses when tracking starts at
/// [trackedFrom] (nothing before it is read or counted): null when the
/// period starts on or after it; "nothing in this period is counted" when
/// the whole period is before it; else "may be incomplete".
String? askTrackingNote(Period period, DateTime? trackedFrom) {
  if (trackedFrom == null) return null;
  final from = DateTime(trackedFrom.year, trackedFrom.month, trackedFrom.day);
  if (!period.start.isBefore(from)) return null;
  final day = '${dayMonth(from)} ${from.year}';
  return period.end.isAfter(from)
      ? "Payments before $day aren't tracked, so this may be incomplete."
      : "Payments before $day aren't tracked, so nothing in this period is counted.";
}
