import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:money_ingestion/money_ingestion.dart'
    show cleanOwnerNote, ownerNoteMaxChars, ownerNotesMax, ownerNotesMaxTotal;

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/model_notes.dart';
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart' show Category;
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// Opens Settings → Reading → Notes for the model (F3) over [context].
/// [editFirst] opens the first note's sheet at once (preview screenshots).
Future<void> showModelNotes(BuildContext context, {required ModelNotes notes, bool editFirst = false}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ModelNotesPage(notes: notes, editFirst: editFirst),
      ),
    );

/// The row in Settings → Reading that opens [ModelNotesPage]: how many
/// notes are saved.
class ModelNotesRow extends StatefulWidget {
  const ModelNotesRow({super.key, required this.notes, required this.onOpen});
  final ModelNotes notes;
  final VoidCallback onOpen;

  @override
  State<ModelNotesRow> createState() => _ModelNotesRowState();
}

class _ModelNotesRowState extends State<ModelNotesRow> {
  int? _count;

  @override
  void initState() {
    super.initState();
    widget.notes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.notes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final n = (await widget.notes.saved()).length;
      if (mounted) setState(() => _count = n);
    } on Object catch (e) {
      debugPrint('Notes unreadable: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _count;
    return ListRow(
      key: const ValueKey('model-notes-row'),
      leading: const IntelligenceMark(),
      title: 'Notes for the model',
      subtitle: switch (n) {
        null || 0 => 'How you like payees named and payments sorted',
        1 => '1 note',
        _ => '$n notes',
      },
      trailing: Icon(Icons.chevron_right, color: AppColors.of(context).muted),
      onTap: widget.onOpen,
    );
  }
}

/// Notes for the model (F3): the owner's short lines on how payees are
/// named and payments categorised, edited as a draft (add, edit, delete in
/// a sheet) and saved for new readings; "Try on recent messages" shows,
/// before saving, what the draft changes on the last payments (names and
/// categories only, never message text); "Re-read the last 30 days" asks
/// the read job to use the saved notes on recent payments too. Starts and
/// stops jobs and shows saved state only (ADR-002).
class ModelNotesPage extends StatefulWidget {
  const ModelNotesPage({super.key, required this.notes, this.editFirst = false});
  final ModelNotes notes;
  final bool editFirst;

  @override
  State<ModelNotesPage> createState() => _ModelNotesPageState();
}

class _ModelNotesPageState extends State<ModelNotesPage> {
  List<String>? _saved;

  /// Notes were saved on this phone before: a re-read without them can
  /// undo what they changed (else it is not offered).
  bool _had = false;
  List<String> _draft = const [];
  NotesTryRun? _run;
  String? _message;
  bool _busy = false;
  Timer? _poll;

  ModelNotes get _notes => widget.notes;
  bool get _dirty => _saved != null && !_same(_saved!, _draft);

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  @override
  void initState() {
    super.initState();
    _notes.addListener(_onChanged);
    _load(first: true);
  }

  @override
  void dispose() {
    _notes.removeListener(_onChanged);
    _poll?.cancel();
    super.dispose();
  }

  void _onChanged() => _load();

  Future<void> _load({bool first = false}) async {
    try {
      final saved = await _notes.saved();
      final run = first ? await _notes.lastTry() : await _notes.tries.current();
      final had = await _notes.hadNotes();
      if (!mounted) return;
      setState(() {
        // The draft follows the saved notes unless the owner is editing.
        if (_saved == null || !_dirty) _draft = saved;
        _saved = saved;
        _had = had;
        _run = run;
      });
      _watch();
      if (first && widget.editFirst && _draft.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _edit(0));
      }
    } on Object catch (e) {
      debugPrint('Notes unreadable: ${e.runtimeType}');
      if (mounted) setState(() => _saved ??= const []);
    }
  }

  /// While a try waits or reads, its saved progress is read every two
  /// seconds (the job saves each payment as it goes).
  void _watch() {
    final active = _run?.status == NotesTryStatus.waiting || _run?.status == NotesTryStatus.running;
    if (!active) {
      _poll?.cancel();
      _poll = null;
    } else {
      _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => _load());
    }
  }

  int get _chars => _draft.fold(0, (n, s) => n + s.length);

  Future<void> _edit(int? index) async {
    final others = [
      for (final (i, n) in _draft.indexed)
        if (i != index) n,
    ];
    final edited = await showModelNoteSheet(context, note: index == null ? null : _draft[index], others: others);
    if (edited == null || !mounted) return;
    final (note,) = edited;
    setState(() {
      _message = null;
      _draft = [
        for (final (i, n) in _draft.indexed)
          if (i != index) n else ?note,
        if (index == null) ?note,
      ];
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final kept = await _notes.save(_draft);
      if (!mounted) return;
      setState(() {
        _saved = kept;
        _draft = kept;
        _message = kept.isEmpty
            ? 'Notes removed. New payments are read without them.'
            : 'Saved. New payments are read with these notes.';
      });
    } on Object catch (e) {
      debugPrint('Notes not saved: ${e.runtimeType}');
      if (mounted) setState(() => _message = "Couldn't save your notes. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _try() async {
    final started = await _notes.tryNotes(_draft);
    if (!mounted) return;
    setState(() {
      _message = switch (started) {
        NotesStart.unavailable => "The model can't run here.",
        _ => null,
      };
    });
    await _load();
  }

  Future<void> _stop() async {
    await _notes.stopTry();
    await _load();
  }

  Future<void> _reread() async {
    setState(() => _busy = true);
    final r = await _notes.rereadRecent();
    if (!mounted) return;
    setState(() {
      _busy = false;
      final how = (_saved ?? const []).isEmpty ? 'without notes' : 'with your notes';
      _message = switch (r) {
        NotesStart.started || NotesStart.busy =>
          'The last $notesRereadDays days are read again $how: a few right away, the rest while your phone '
              'is charging and not in use, so it never slows you down. Settings → AI reading shows how far it got.',
        NotesStart.unavailable => "The model can't run here.",
      };
    });
  }

  Future<bool> _discard() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard your changes?'),
        content: const Text('Your notes stay as they were saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Discard')),
        ],
      ),
    );
    return sure == true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final saved = _saved;
    final muted = t.bodyMedium?.copyWith(color: c.muted);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // Navigator.pop leaves whatever PopScope says.
        if (await _discard() && mounted) Navigator.of(this.context).pop();
      },
      child: SettingsFrame(
        title: 'Notes for the model',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, Space.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IntelligenceMark(),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    'Tell the model how you like payees named and payments sorted. '
                    'It reads your notes with each new payment you make.',
                    style: muted,
                  ),
                ),
              ],
            ),
          ),
          if (saved == null)
            const LinearProgressIndicator()
          else ...[
            SectionHeading('Your notes'),
            if (_draft.isEmpty)
              Surface(
                key: const ValueKey('model-notes-empty'),
                padding: const EdgeInsets.all(Space.xl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No notes yet. For example:', style: t.bodyMedium),
                    const SizedBox(height: Space.sm),
                    for (final e in _examples)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.xs),
                        child: Text('“$e”', style: muted),
                      ),
                  ],
                ),
              )
            else
              GroupedRows(
                key: const ValueKey('model-notes-list'),
                children: [
                  for (final (i, n) in _draft.indexed)
                    ListRow(
                      key: ValueKey('model-note-$i'),
                      title: n,
                      trailing: Icon(Icons.chevron_right, color: c.muted),
                      onTap: () => _edit(i),
                    ),
                ],
              ),
            const SizedBox(height: Space.sm),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xs),
              child: Text(
                '${_draft.length} of $ownerNotesMax notes · ${_grouped(_chars)} of ${_grouped(ownerNotesMaxTotal)} characters',
                key: const ValueKey('model-notes-count'),
                style: t.bodySmall?.copyWith(color: c.muted),
              ),
            ),
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                TonalButton(
                  key: const ValueKey('model-note-add'),
                  onPressed: _draft.length >= ownerNotesMax || _chars >= ownerNotesMaxTotal ? null : () => _edit(null),
                  icon: Icons.add,
                  label: 'Add a note',
                ),
                if (_dirty)
                  FilledButton(
                    key: const ValueKey('model-notes-save'),
                    onPressed: _busy ? null : _save,
                    child: const Text('Save notes'),
                  ),
              ],
            ),
            if (_dirty) ...[
              const SizedBox(height: Space.sm),
              Text(
                'Not saved yet: new payments are read with your saved notes. Try these first if you like.',
                key: const ValueKey('model-notes-unsaved'),
                style: t.bodySmall?.copyWith(color: c.muted),
              ),
            ],
            if (_message case final m?) ...[
              const SizedBox(height: Space.sm),
              Text(m, key: const ValueKey('model-notes-message'), style: t.bodySmall),
            ],
            if (_notes.canRun) ...[
              SectionHeading('Try on recent messages'),
              _TryCard(
                run: _run,
                draft: _draft,
                canTry: _draft.isNotEmpty || saved.isNotEmpty,
                onTry: _try,
                onStop: _stop,
              ),
              if (saved.isNotEmpty || _had) ...[
                SectionHeading('Payments already read'),
                Surface(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        saved.isEmpty
                            ? 'Removed notes stop applying to new payments. To undo what they changed on the last '
                                  '$notesRereadDays days, read those payments again without notes (no model needed).'
                            : 'Saved notes apply to new payments. Payments of the last $notesRereadDays days can be read '
                                  'again with them; names and categories you chose yourself stay.',
                        style: muted,
                      ),
                      const SizedBox(height: Space.md),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TonalButton(
                          key: const ValueKey('model-notes-reread'),
                          onPressed: _busy || _dirty ? null : _reread,
                          icon: Icons.refresh,
                          label: saved.isEmpty
                              ? 'Re-read the last $notesRereadDays days without notes'
                              : 'Re-read the last $notesRereadDays days',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
            SectionHeading('What notes can do'),
            Surface(
              key: const ValueKey('model-notes-rules'),
              padding: const EdgeInsets.all(Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (icon, text) in _rules)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: Space.xxs),
                            child: Icon(icon, size: Sizes.iconSmall, color: c.muted),
                          ),
                          const SizedBox(width: Space.md),
                          Expanded(child: Text(text, style: t.bodyMedium)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _examples = [
    'Payments to Zepto are groceries',
    'ravi@okaxis is my rent',
    'Swiggy Instamart is groceries, not food',
  ];

  static const _rules = [
    (Icons.check, "Notes can choose the name and category of money you spend."),
    (Icons.south_west, 'Money you receive always shows as Income, so notes are not used for it.'),
    (
      Icons.timer_outlined,
      'With notes, Money asks the model one more short question per payment message, so reading takes a '
          'little longer.',
    ),
    (
      Icons.block,
      "They can't change amounts, whether money went out or came in, accounts, or which messages are payments. "
          'The app checks every reading as before.',
    ),
    (
      Icons.person_outline,
      'Your own choices win: a category you set for a payment or a payee, a label or a name you gave stays.',
    ),
    (
      Icons.fact_check_outlined,
      "The model's self-test (Settings → Reading) reads its test messages with your notes too, so you can see "
          'if they upset it.',
    ),
    (Icons.lock_outline, 'Notes stay on this phone, and in your backups, which are encrypted.'),
  ];
}

/// "1,234".
String _grouped(int n) {
  final s = '$n';
  return s.length <= 3 ? s : '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}';
}

String _categoryLabel(String? key) => Category.byName(key)?.label ?? Category.other.label;

/// The try's card: start it, its progress and Stop, and what it found.
class _TryCard extends StatelessWidget {
  const _TryCard({
    required this.run,
    required this.draft,
    required this.canTry,
    required this.onTry,
    required this.onStop,
  });
  final NotesTryRun? run;
  final List<String> draft;
  final bool canTry;
  final VoidCallback onTry;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodyMedium?.copyWith(color: c.muted);
    final r = run;
    final active = r != null && (r.status == NotesTryStatus.waiting || r.status == NotesTryStatus.running);
    final stale = r != null && !r.tried(draft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Surface(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Reads your last $notesTryCount payments again with these notes and shows which names and '
                'categories would change. Message texts are not shown, and nothing changes until you save.',
                style: muted,
              ),
              const SizedBox(height: Space.md),
              if (active) ...[
                Text(
                  r.status == NotesTryStatus.waiting
                      ? 'Waiting for the model to finish what it is reading. The try starts when it is free.'
                      : r.total == 0
                      ? 'Starting…'
                      : 'Read ${r.results.length} of ${r.total} payments…',
                  key: const ValueKey('model-notes-try-progress'),
                  style: t.bodyMedium,
                ),
                const SizedBox(height: Space.sm),
                LinearProgressIndicator(value: r.total == 0 ? null : r.results.length / r.total, color: c.intelligence),
                const SizedBox(height: Space.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TonalButton(key: const ValueKey('model-notes-try-stop'), onPressed: onStop, label: 'Stop'),
                ),
              ] else
                Align(
                  alignment: Alignment.centerLeft,
                  child: TonalButton(
                    key: const ValueKey('model-notes-try'),
                    onPressed: canTry ? onTry : null,
                    icon: Icons.auto_awesome,
                    label: r == null || stale ? 'Try on recent messages' : 'Try again',
                  ),
                ),
            ],
          ),
        ),
        if (r != null && !active) ...[const SizedBox(height: Space.md), _TryResults(run: r, stale: stale)],
      ],
    );
  }
}

class _TryResults extends StatelessWidget {
  const _TryResults({required this.run, required this.stale});
  final NotesTryRun run;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodySmall?.copyWith(color: c.muted);
    final changes = run.changes;
    final head = switch (run.status) {
      NotesTryStatus.failed => switch (run.problem) {
        NotesTryProblem.noModel => 'There is no local model on this phone to try your notes with.',
        _ => 'No payments read by the model yet to try your notes on.',
      },
      NotesTryStatus.stopped when run.results.isEmpty => 'Stopped before it read any payment.',
      NotesTryStatus.stopped => 'Stopped after ${run.results.length} of ${run.total} payments.',
      _ =>
        changes.isEmpty
            ? 'No changes on your last ${run.results.length} payments.'
            : '${changes.length} of your last ${run.results.length} payments would change.',
    };
    return Column(
      key: const ValueKey('model-notes-try-results'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xs),
          child: Text(head, style: t.titleSmall),
        ),
        if (run.unchecked > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.xxs, Space.xs, 0),
            child: Text(
              run.unchecked == 1
                  ? "1 payment couldn't be checked: the model didn't answer."
                  : "${run.unchecked} payments couldn't be checked: the model didn't answer.",
              key: const ValueKey('model-notes-try-unchecked'),
              style: muted,
            ),
          ),
        if (stale)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.xxs, Space.xs, 0),
            child: Text(
              'Tried with an earlier version of your notes.',
              key: const ValueKey('model-notes-try-stale'),
              style: muted,
            ),
          ),
        if (changes.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          GroupedRows(children: [for (final ch in changes) _ChangeRow(change: ch)]),
        ],
      ],
    );
  }
}

/// One payment the draft changes: its payee and amount as the app shows
/// them, then the name and category now and with the draft.
class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.change});
  final NotesTryChange change;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final ch = change;
    final title = ch.nameBefore ?? (ch.credit ? 'Money received' : 'Payment');
    final stacked = largeText(context);
    final amount = Amount(ch.amountMinor, credit: ch.credit, style: t.bodyLarge);
    Widget line(String label, String before, String after) => Padding(
      padding: const EdgeInsets.only(top: Space.xxs),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(color: c.muted),
            ),
            TextSpan(text: before),
            TextSpan(
              text: '  →  ',
              style: TextStyle(color: c.muted),
            ),
            TextSpan(
              text: after,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        style: t.bodyMedium,
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Sizes.target),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stacked) ...[
              Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
              amount,
            ] else
              Row(
                children: [
                  Expanded(
                    child: Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  ),
                  const SizedBox(width: Space.sm),
                  amount,
                ],
              ),
            if (ch.nameChanged) line('Name', ch.nameBefore ?? 'None', ch.nameAfter ?? 'None'),
            if (ch.categoryChanged)
              line('Category', _categoryLabel(ch.categoryBefore), _categoryLabel(ch.categoryAfter)),
          ],
        ),
      ),
    );
  }
}

/// The sheet to add a note or change [note]: the text (at most
/// [ownerNoteMaxChars] characters; with [others], at most
/// [ownerNotesMaxTotal] in all, and not one of them). Completes with the
/// note (cleaned as it will be saved), `null` in a record for "Delete", or
/// null when closed.
/// [prefill] starts a new note with words of the owner's to finish ("Tell
/// the AI" from a payment: "Payments to Zepto are ").
Future<(String?,)?> showModelNoteSheet(
  BuildContext context, {
  String? note,
  List<String> others = const [],
  String? prefill,
}) => showAppSheet<(String?,)>(
  context,
  builder: (_) => ModelNoteSheet(note: note, others: others, prefill: prefill),
);

class ModelNoteSheet extends StatefulWidget {
  const ModelNoteSheet({super.key, this.note, this.others = const [], this.prefill});
  final String? note;
  final List<String> others;

  /// A new note's first words (not an edit: no Delete).
  final String? prefill;

  @override
  State<ModelNoteSheet> createState() => _ModelNoteSheetState();
}

class _ModelNoteSheetState extends State<ModelNoteSheet> {
  late final _text = TextEditingController(text: widget.note ?? widget.prefill ?? '')
    // The cursor after the given words, to finish them.
    ..selection = TextSelection.collapsed(offset: (widget.note ?? widget.prefill ?? '').length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String get _clean => cleanOwnerNote(_text.text);
  int get _othersChars => widget.others.fold(0, (n, s) => n + s.length);

  String? get _problem {
    final n = _clean;
    if (n.isEmpty) return null;
    if (widget.others.any((o) => o.toLowerCase() == n.toLowerCase())) return 'You have this note already.';
    final total = _othersChars + n.length;
    if (total > ownerNotesMaxTotal) {
      return 'All notes together can have ${_grouped(ownerNotesMaxTotal)} characters; this makes ${_grouped(total)}.';
    }
    return null;
  }

  bool get _ready => _clean.isNotEmpty && _problem == null;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final editing = widget.note != null;
    // The actions stay pinned under the text, so Done is always in reach
    // (large text, the keyboard up); the rest scrolls.
    return SheetFrame(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.sm),
              children: [
                SheetHeader(
                  leading: const IntelligenceMark(),
                  title: editing ? 'Edit note' : 'New note',
                  subtitle: const Text('One preference for names or categories.'),
                ),
                TextField(
                  key: const ValueKey('model-note-text'),
                  controller: _text,
                  autofocus: !editing,
                  maxLength: ownerNoteMaxChars,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Note',
                    hintText: 'Payments to Zepto are groceries',
                    errorText: _problem,
                    errorMaxLines: 3,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Name a payee, a UPI ID or a card, and what it is. Only letters, digits and common punctuation '
                  'are kept: line breaks, { } [ ] < >, backticks, backslashes and emoji are left out.',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          Padding(
            key: const ValueKey('model-note-actions'),
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: Row(
              children: [
                if (editing)
                  DestructiveButton(
                    key: const ValueKey('model-note-delete'),
                    onPressed: () => Navigator.of(context).pop((null,)),
                    label: 'Delete',
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('model-note-done'),
                  onPressed: _ready ? () => Navigator.of(context).pop((_clean,)) : null,
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
