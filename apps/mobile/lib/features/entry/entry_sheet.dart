import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show formatInr;

import '../../app/amount.dart';
import '../../app/entry_actions.dart';
import '../../app/payee_memory.dart';
import '../../app/snapshot.dart';
import '../../app/shell.dart' show keepOnLink;
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge, hhmm;
import '../overview/overview_page.dart' show shortDate;

/// The "+" that opens [showEntrySheet] (Activity and Overview headers).
Widget addPaymentButton(VoidCallback onPressed) => IconButton.filledTonal(
  key: const ValueKey('add-payment'),
  tooltip: 'Add a payment',
  icon: const Icon(Icons.add),
  onPressed: onPressed,
);

/// What the entry sheet did.
enum EntryEdit { added, inReview, saved, savedLooksRecorded }

/// Opens the sheet to enter a payment by hand (spec §3, manual quick entry):
/// the amount on a keypad first, then optionally spent or received, payee,
/// category, when, account and a note. A quick cash expense is the amount
/// and Save. With [editing] (a `Txn.byHand` payment) the sheet changes it.
/// [accounts] are offered (cash first; [account] picked when it is one of
/// them, e.g. Cash from the widget). Smart defaults (T6) come from [payees]
/// (payee memory over the snapshot), the sheet only shows them: payee chips
/// (`PayeeMemory.suggestions`, filtered as the user types), the payee's
/// category (`entryCategory`), their usual amount as a hint the user taps
/// (never filled in by itself), and the account (`entryAccount`: the payee's
/// last, else [lastAccount], the last entry's, else cash; [account] wins).
/// [payee] starts a new payment with that payee. The date is between
/// [trackedFrom] (a payment before it would never be counted or shown) and
/// now. Shows a snackbar for the outcome
/// (Undo deletes a payment just added). It opens on the amount: the keypad
/// is up and no text field has focus (the quick-add surfaces rely on it).
Future<EntryEdit?> showEntrySheet(
  BuildContext context, {
  required EntryActions actions,
  List<AccountChoice> accounts = const [],
  DateTime? trackedFrom,
  PayeeMemory? payees,
  String? lastAccount,
  Txn? editing,
  bool credit = false,
  String? account,
  String? payee,
  DateTime Function()? now,
}) async {
  final privacy = PrivacyMode.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = await showModalBottomSheet<(EntryEdit, String?)>(
    context: context,
    // A link (notification tap) does not throw away what is typed.
    routeSettings: keepOnLink,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    builder: (_) {
      final sheet = EntrySheet(
        actions: actions,
        accounts: accounts,
        trackedFrom: trackedFrom,
        payees: payees,
        lastAccount: lastAccount,
        editing: editing,
        credit: credit,
        account: account,
        payee: payee,
        now: now,
      );
      return privacy == null ? sheet : PrivacyMode(notifier: privacy, child: sheet);
    },
  );
  if (done == null) return null;
  final (what, entryId) = done;
  messenger?.showSnackBar(switch (what) {
    EntryEdit.added => SnackBar(
      content: const Text('Payment added.'),
      // Goes after a while like any snackbar (one with an action stays by default).
      persist: false,
      duration: const Duration(seconds: 6),
      action: entryId == null
          ? null
          : SnackBarAction(label: 'Undo', onPressed: () => _quietly(() => actions.deleteEntry(entryId), 'Undo add')),
    ),
    EntryEdit.inReview => const SnackBar(
      content: Text('Saved. A payment like it is already recorded: settle it on Review.'),
    ),
    EntryEdit.saved => const SnackBar(content: Text('Payment updated.')),
    EntryEdit.savedLooksRecorded => const SnackBar(
      content: Text('Payment updated. A payment like it is already recorded: it may be counted twice.'),
    ),
  });
  return what;
}

/// Runs a write from a snackbar action; logs the error type only.
Future<void> _quietly(Future<void> Function() write, String what) async {
  try {
    await write();
  } on Object catch (e) {
    debugPrint('$what failed: ${e.runtimeType}');
  }
}

/// [at], or [now] when [at] is later (a payment cannot be in the future).
DateTime clampEntryTime(DateTime at, {required DateTime now}) => at.isAfter(now) ? now : at;

/// The most digits before the decimal point (₹99,99,99,999).
const _maxRupeeDigits = 9;

/// Entering (or editing) a payment by hand.
class EntrySheet extends StatefulWidget {
  const EntrySheet({
    super.key,
    required this.actions,
    this.accounts = const [],
    this.trackedFrom,
    this.payees,
    this.lastAccount,
    this.editing,
    this.credit = false,
    this.account,
    this.payee,
    this.now,
  });
  final EntryActions actions;
  final List<AccountChoice> accounts;
  final DateTime? trackedFrom;

  /// Payee memory (null: no suggestions, nothing chosen).
  final PayeeMemory? payees;

  /// The account the last payment entered by hand named
  /// (`MoneySnapshot.lastEntryAccount`).
  final String? lastAccount;
  final Txn? editing;

  /// A new payment starts as money received (ignored when [editing]).
  final bool credit;

  /// The account a new payment starts on, when it is one of [accounts]
  /// (ignored when [editing]); else the default (`entryAccount`).
  final String? account;

  /// The payee a new payment starts with (ignored when [editing]).
  final String? payee;
  final DateTime Function()? now;

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late final Txn? _old = widget.editing;

  /// The amount as typed on the keypad ("1250", "12.5").
  late String _typed = _old == null ? '' : _digitsOf(_old.amountMinor);
  late bool _credit = _old?.credit ?? widget.credit;
  late final _payee = TextEditingController(text: _old != null ? (_old.entry?.payee ?? '') : (widget.payee ?? ''));
  late final _note = TextEditingController(text: _old?.entry?.note ?? '');
  final _payeeFocus = FocusNode();
  final _noteFocus = FocusNode();
  late DateTime _at = _old?.at ?? (widget.now ?? DateTime.now)();

  /// The account chosen: by the user, by the route that opened the sheet
  /// (Cash from the widget), or the edited entry's (in a record, as null is
  /// "Other account"); null: none, the default follows the payee.
  late (String?,)? _accountChosen = _old != null
      ? (_old.entry?.accountId,)
      : (widget.accounts.any((a) => a.id == widget.account) ? (widget.account,) : null);

  String? get _account => switch (_accountChosen) {
    (final id,) => id,
    null => entryAccount(widget.accounts, payee: _profile, lastUsed: widget.lastAccount),
  };

  /// What payee memory knows of the payee as typed (keyed as the entry will
  /// be saved, `PayeeRef.entered`); null without a payee or memory.
  PayeeProfile? get _profile => switch (PayeeRef.entered(_payee.text, credit: _credit)) {
    final payee? => widget.payees?.of(payee),
    null => null,
  };

  /// The category the user picked (null: the one the app would pick).
  late Category? _picked = _old?.category;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _payeeFocus.addListener(_refresh);
    _noteFocus.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _payee.dispose();
    _note.dispose();
    _payeeFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  static String _digitsOf(int minor) {
    final rupees = '${minor ~/ 100}';
    final paise = minor % 100;
    if (paise == 0) return rupees;
    final p = paise.toString().padLeft(2, '0');
    return '$rupees.${p.endsWith('0') ? p[0] : p}';
  }

  /// The typed amount in paise (0 when nothing is typed).
  int get _minor {
    if (_typed.isEmpty) return 0;
    final [whole, ...rest] = _typed.split('.');
    final frac = rest.isEmpty ? '' : rest.single;
    return (int.tryParse(whole.isEmpty ? '0' : whole) ?? 0) * 100 + int.parse(frac.padRight(2, '0'));
  }

  void _key(String k) => setState(() {
    _error = null;
    final dot = _typed.indexOf('.');
    switch (k) {
      case 'back':
        if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
      case '.':
        if (dot < 0) _typed = _typed.isEmpty ? '0.' : '$_typed.';
      default:
        if (dot >= 0 && _typed.length - dot > 2) return;
        if (dot < 0 && _typed.length >= _maxRupeeDigits) return;
        _typed = _typed == '0' ? k : '$_typed$k';
    }
  });

  /// "₹1,250", "₹12.5" as typed.
  String get _shown {
    final dot = _typed.indexOf('.');
    final whole = dot < 0 ? _typed : _typed.substring(0, dot);
    final grouped = formatInr((int.tryParse(whole.isEmpty ? '0' : whole) ?? 0) * 100)
        .replaceFirst(RegExp(r'\.00$'), '');
    return dot < 0 ? grouped : '$grouped${_typed.substring(dot)}';
  }

  /// The category the app picks (`entryCategory`).
  Category get _auto => entryCategory(widget.payees, _payee.text, credit: _credit);

  Category get _category => _picked ?? _auto;

  /// What a payment with no payee gets first (Income, Other), then the rest.
  List<Category> get _chipOrder => [
    Category.income,
    Category.other,
    for (final k in Category.values)
      if (k != Category.income && k != Category.other) k,
  ];

  /// The first day a payment can be on: Track-from (the app counts and
  /// shows nothing before it), else five years back.
  DateTime get _firstDay {
    final now = (widget.now ?? DateTime.now)();
    final from = widget.trackedFrom;
    final first = from == null ? DateTime(now.year - 5) : DateTime(from.year, from.month, from.day);
    return first.isAfter(now) ? DateTime(now.year, now.month, now.day) : first;
  }

  Future<void> _pickWhen() async {
    final now = (widget.now ?? DateTime.now)();
    final first = _firstDay;
    final day = await showDatePicker(
      context: context,
      initialDate: _at.isBefore(first) ? first : (_at.isAfter(now) ? now : _at),
      firstDate: first,
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (!mounted) return;
    final t = time ?? TimeOfDay.fromDateTime(_at);
    setState(() => _at = clampEntryTime(DateTime(day.year, day.month, day.day, t.hour, t.minute), now: now));
  }

  Future<void> _save() async {
    final minor = _minor;
    if (minor <= 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final old = _old;
    // A category is remembered only when the user changed it from the one
    // shown first.
    final first = old == null ? _auto : old.category;
    final input = EntryInput(
      amountMinor: minor,
      credit: _credit,
      at: _at,
      payee: _payee.text.trim().isEmpty ? null : _payee.text.trim(),
      accountId: _account,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      category: _picked != null && _picked != first ? _picked : null,
    );
    try {
      if (old?.entry case final entry?) {
        final saved = await widget.actions.editEntry(entry.id, input);
        if (mounted) {
          Navigator.of(context).pop((saved.looksRecorded ? EntryEdit.savedLooksRecorded : EntryEdit.saved, entry.id));
        }
      } else {
        final saved = await widget.actions.addEntry(input);
        if (mounted) {
          Navigator.of(context).pop((saved.inReview ? EntryEdit.inReview : EntryEdit.added, saved.entryId));
        }
      }
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Entry save failed: ${e.runtimeType}');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't save the payment. Try again.";
        });
      }
    }
  }

  /// Payee chips: payee memory's ranked payees in this direction, filtered
  /// by what is typed (a short list; computed once per snapshot).
  List<PayeeSuggestion> get _suggestions => switch (widget.payees) {
    final payees? => matchingPayees(
      payees.suggestions(credit: _credit, now: (widget.now ?? DateTime.now)()),
      _payee.text,
    ),
    null => const [],
  };

  void _pickPayee(PayeeSuggestion s) => setState(() {
    _payee.text = s.name;
    _payeeFocus.unfocus();
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final typing = _payeeFocus.hasFocus || _noteFocus.hasFocus;
    // Chips while the payee is being typed, or before one is.
    final suggestions = _payeeFocus.hasFocus || _payee.text.trim().isEmpty ? _suggestions : const <PayeeSuggestion>[];
    // Worked out once per build (not per chip).
    final usual = _profile?.suggestedMinor;
    final account = _account;
    final category = _category;
    final now = (widget.now ?? DateTime.now)();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(_at.year, _at.month, _at.day);
    final dayLabel = day == today
        ? 'Today'
        : day == today.subtract(const Duration(days: 1))
        ? 'Yesterday'
        : shortDate(_at);
    final accounts = [
      ...widget.accounts,
      // An edited entry may name an account no longer known.
      if (account != null && !widget.accounts.any((a) => a.id == account)) AccountChoice(account, 'Account'),
    ];

    // As tall as its content (the keypad sits right under the fields).
    return SheetFrame(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.sm),
                children: [
                  const SheetHandle(),
                  Row(
                    children: [
                      Expanded(child: Text(_old == null ? 'Add payment' : 'Edit payment', style: t.titleLarge)),
                      SegmentedButton<bool>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(visualDensity: VisualDensity.compact),
                        segments: const [
                          ButtonSegment(value: false, label: Text('Spent')),
                          ButtonSegment(value: true, label: Text('Received')),
                        ],
                        selected: {_credit},
                        onSelectionChanged: (s) => setState(() {
                          _credit = s.single;
                          // A picked spend category does not carry over to money received.
                          if (_picked != null && (_picked == Category.income) != _credit) _picked = null;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        key: const ValueKey('entry-amount'),
                        '${_credit ? '+' : ''}$_shown',
                        style: heroAmountStyle(
                          context,
                          size: 44,
                        ).copyWith(color: _typed.isEmpty ? c.faint : (_credit ? c.accent : null)),
                      ),
                    ),
                  ),
                  if (usual != null && usual != _minor)
                    Center(
                      child: ActionChip(
                        key: const ValueKey('entry-usual'),
                        tooltip: 'Use the usual amount',
                        avatar: Icon(Icons.history, size: 16, color: c.muted),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Amount(usual, compact: usual % 100 == 0),
                            const Text(' usual'),
                          ],
                        ),
                        onPressed: () => setState(() {
                          _error = null;
                          _typed = _digitsOf(usual);
                        }),
                      ),
                    ),
                  const SizedBox(height: Space.lg),
                  TextField(
                    key: const ValueKey('entry-payee'),
                    controller: _payee,
                    focusNode: _payeeFocus,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _payeeFocus.unfocus(),
                    decoration: InputDecoration(
                      hintText: _credit ? 'From (optional)' : 'Paid to (optional)',
                      prefixIcon: Icon(Icons.storefront_outlined, color: c.muted),
                      isDense: true,
                    ),
                  ),
                  if (suggestions.isNotEmpty) ...[
                    const SizedBox(height: Space.sm),
                    Wrap(
                      spacing: Space.sm,
                      runSpacing: Space.sm,
                      children: [
                        for (final s in suggestions)
                          ActionChip(
                            key: ValueKey('entry-payee-${s.payee.key}'),
                            label: Text(s.name),
                            onPressed: () => _pickPayee(s),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: Space.md),
                  _ChipRow(
                    children: [
                      for (final k in _chipOrder)
                        if ((k == Category.income) == _credit || k == Category.other || k == Category.transfers)
                          ChoiceChip(
                            key: ValueKey('entry-category-${k.name}'),
                            avatar: Icon(k.icon, size: 16, color: k.colorIn(context)),
                            label: Text(k.label),
                            selected: category == k,
                            onSelected: (_) => setState(() => _picked = k),
                          ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  _ChipRow(
                    children: [
                      ActionChip(
                        key: const ValueKey('entry-when'),
                        avatar: Icon(Icons.schedule, size: 16, color: c.muted),
                        label: Text('$dayLabel, ${hhmm(_at)}'),
                        onPressed: _pickWhen,
                      ),
                      for (final a in accounts)
                        ChoiceChip(
                          key: ValueKey('entry-account-${a.id}'),
                          label: Text(a.label),
                          selected: account == a.id,
                          onSelected: (_) => setState(() => _accountChosen = (a.id,)),
                        ),
                      ChoiceChip(
                        key: const ValueKey('entry-account-none'),
                        label: const Text('Other account'),
                        selected: account == null,
                        onSelected: (_) => setState(() => _accountChosen = (null,)),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  TextField(
                    key: const ValueKey('entry-note'),
                    controller: _note,
                    focusNode: _noteFocus,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _noteFocus.unfocus(),
                    decoration: InputDecoration(
                      hintText: 'Note (optional)',
                      prefixIcon: Icon(Icons.notes, color: c.muted),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xs, Space.xl, Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The system keyboard is up while a text field has focus.
                  if (!typing) _Keypad(onKey: _key),
                  if (_error case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: Space.sm),
                      child: Text(message, style: t.bodySmall?.copyWith(color: c.negative)),
                    ),
                  const SizedBox(height: Space.sm),
                  FilledButton(
                    key: const ValueKey('entry-save'),
                    onPressed: _busy || _minor <= 0 ? null : _save,
                    child: Text(_old == null ? 'Save' : 'Save changes'),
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

/// One horizontal, scrolling row of chips (all built: a dozen at most).
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    child: Row(
      children: [
        for (final w in children)
          Padding(
            padding: const EdgeInsets.only(right: Space.sm),
            child: w,
          ),
      ],
    ),
  );
}

/// Digits, a decimal point and backspace.
class _Keypad extends StatelessWidget {
  const _Keypad({required this.onKey});
  final ValueChanged<String> onKey;

  static const _keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'back'];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 2.4,
      mainAxisSpacing: Space.xs,
      crossAxisSpacing: Space.xs,
      children: [
        for (final k in _keys)
          Material(
            color: c.raised,
            borderRadius: BorderRadius.circular(Radii.tile),
            child: InkWell(
              key: ValueKey('key-$k'),
              borderRadius: BorderRadius.circular(Radii.tile),
              onTap: () => onKey(k),
              child: Center(
                child: k == 'back'
                    ? Icon(Icons.backspace_outlined, color: c.muted, semanticLabel: 'Delete digit')
                    : Text(k, style: t.headlineSmall?.copyWith(fontFeatures: tabularFigures)),
              ),
            ),
          ),
      ],
    );
  }
}

/// Opens a list of categories to pick one for [txn]. Completes with the
/// category picked, `null` inside a record for "the app's pick" (forget the
/// user's choice), or null when closed.
Future<(Category?,)?> showCategoryPicker(BuildContext context, Txn txn) => showModalBottomSheet<(Category?,)>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  elevation: 0,
  builder: (context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final everyPayment = txn.payeeRef != null;
    return SheetFrame(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
        children: [
          const SheetHandle(),
          Text('Category', style: t.titleLarge),
          const SizedBox(height: Space.xs),
          Text(
            everyPayment ? 'For every payment ${txn.credit ? 'from' : 'to'} ${txn.title}.' : 'For this payment.',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.md),
          Surface(
            level: SurfaceLevel.raised,
            radius: Radii.tile + 4,
            padding: const EdgeInsets.symmetric(horizontal: Space.sm, vertical: Space.xs),
            child: RowGroup(
              indent: 56,
              children: [
                for (final k in Category.values)
                  ListTile(
                    key: ValueKey('pick-${k.name}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: Space.sm),
                    leading: CategoryBadge(k, size: 36),
                    title: Text(k.label),
                    trailing: k == txn.category ? Icon(Icons.check, color: c.accent) : null,
                    onTap: () => Navigator.of(context).pop((k,)),
                  ),
              ],
            ),
          ),
          if (txn.categoryChosen) ...[
            const SizedBox(height: Space.md),
            TextButton(
              key: const ValueKey('pick-auto'),
              onPressed: () => Navigator.of(context).pop((null,)),
              child: const Text("Use the app's pick"),
            ),
          ],
        ],
      ),
    );
  },
);
