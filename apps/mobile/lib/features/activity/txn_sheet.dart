import '../../app/statements.dart' show activeStatements;
import '../statements/txn_statement_actions.dart';
import '../../app/own_moves.dart' show activeMoves;
import 'move_actions.dart';
import 'note_sheet.dart';
import 'rename_sheet.dart';
import 'whats_off_sheet.dart';

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/controls.dart';
import '../../app/entry_actions.dart';
import '../../app/message_fixes.dart';
import '../../app/payee.dart' show displayPayee;
import '../../app/payee_memory.dart';
import '../../app/prefs.dart' show QuickLabel;
import '../../app/quick_labels.dart' show upiPayeeOf;
import '../../app/receipts.dart';
import '../../app/reminders.dart' show Reminders, SplitReminder, offersWhatsAppSplit;
import '../../app/share.dart' show SharedVia;
import '../../app/split_card.dart';
import '../../app/review_actions.dart';
import '../../app/snapshot.dart';
import '../../app/split_actions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../app/txn_detail.dart';
import '../../app/unusual_charges.dart';
import '../entry/entry_sheet.dart';
import '../splits/item_split_sheet.dart';
import '../splits/split_editor.dart';
import 'quick_label_card.dart';
import 'receipts_section.dart';
import 'txn_row.dart';
import '../../app/studio.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Thu, 3 Dec 2026 · 19:42".
String fullDateTime(DateTime d) => '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]} ${d.year} · ${hhmm(d)}';

/// "3 Dec 19:42".
String shortDateTime(DateTime d) => '${d.day} ${_months[d.month - 1]} ${hhmm(d)}';

/// Builds the actions at the foot of a transaction's sheet from its loaded
/// detail (e.g. undoing a decision).
typedef TxnActionsBuilder = List<Widget> Function(BuildContext context, TxnDetail detail);

/// Opens the detail sheet of [txn]. Its linked messages are loaded from
/// [details] when the sheet opens (saved state only); without [details] or a
/// `Txn.id` there are none to show. [actions] builds what goes at the foot of
/// the sheet once the detail is loaded. With [decisions], the user's
/// decisions behind the transaction show with Undo ([undoDecisions]). With
/// [splits], it can be split with people ([knownPeople] are suggested), and
/// its split edited or deleted. Its category can be changed: with [payees]
/// (payee memory) for its payee, with [entries] for a payment with no payee.
/// With [entries] a payment entered by hand can be edited ([accounts] and
/// [payeeMemory] feed the entry sheet) or deleted (with Undo). With
/// [openCategory] the category picker opens over it at once (a link from
/// a question about the category). With [reminders], an equal split can
/// go to WhatsApp's own split (F6).
///
/// At its top, the message it was read from with what was read marked, and
/// "Something wrong?" (tester feedback, wave 1): one list of fixes (name,
/// category, "Show it the right words" through [activeFixes], Not a payment
/// or Duplicate with [decisions], a note for the AI). A payment read from a
/// message has Delete too, which asks why. [payments] are the payments it
/// may duplicate.
Future<void> showTxnSheet(
  BuildContext context,
  Txn txn, {
  TxnDetailSource? details,
  ReviewActions? decisions,
  TxnActionsBuilder? actions,
  SplitActions? splits,
  List<String> knownPeople = const [],
  EntryActions? entries,
  ReceiptActions? receipts,
  PayeeActions? payees,
  PayeeMemory? payeeMemory,
  List<AccountChoice> accounts = const [],
  DateTime? trackedFrom,
  bool openCategory = false,
  List<GroupView> groups = const [],
  Reminders? reminders,
  List<Txn> payments = const [],
}) {
  // showAppSheet carries the shell's PrivacyMode over, so amounts (and
  // message text) stay blurred.
  return showAppSheet<void>(
    context,
    builder: (_) => TxnSheet(
      txn: txn,
      details: details,
      // The decisions show under its message ([decisions]).
      actions: actions,
      splits: splits,
      knownPeople: knownPeople,
      entries: entries,
      receipts: receipts,
      payees: payees,
      payeeMemory: payeeMemory,
      accounts: accounts,
      trackedFrom: trackedFrom,
      openCategory: openCategory,
      groups: groups,
      reminders: reminders,
      decisions: decisions,
      payments: payments,
    ),
  );
}

/// A transaction's detail: amount, payee, time, account, category, who read
/// it, whether it is verified, and the messages linked to it.
class TxnSheet extends StatefulWidget {
  const TxnSheet({
    super.key,
    required this.txn,
    this.details,
    this.actions,
    this.splits,
    this.knownPeople = const [],
    this.entries,
    this.receipts,
    this.payees,
    this.payeeMemory,
    this.accounts = const [],
    this.trackedFrom,
    this.openCategory = false,
    this.groups = const [],
    this.reminders,
    this.decisions,
    this.payments = const [],
  });
  final Txn txn;
  final TxnDetailSource? details;
  final TxnActionsBuilder? actions;

  /// Split, edit or delete the split (without it the split is only shown).
  final SplitActions? splits;
  final List<String> knownPeople;

  /// Change the category; edit or delete a payment entered by hand.
  final EntryActions? entries;

  /// Receipt photos and PDFs on it (T19).
  final ReceiptActions? receipts;

  /// Change the category of its payee (payee memory).
  final PayeeActions? payees;
  final PayeeMemory? payeeMemory;
  final List<AccountChoice> accounts;
  final DateTime? trackedFrom;

  /// Groups by id, archived ones too (the snapshot's): names the group a
  /// split payment is in (T14).
  final List<GroupView> groups;

  /// Opens the category picker once the sheet is up.
  final bool openCategory;

  /// "Split on WhatsApp" (F6) opens WhatsApp through it; null: not offered.
  final Reminders? reminders;

  /// Not a payment and Duplicate settle its messages through these (the
  /// Review decisions, which no re-read overrides); null: not offered.
  final ReviewActions? decisions;

  /// The payments it may duplicate ("Same payment as…").
  final List<Txn> payments;

  @override
  State<TxnSheet> createState() => _TxnSheetState();
}

class _TxnSheetState extends State<TxnSheet> {
  late Future<TxnDetail> _detail = _load();

  /// The category shown: changed here, before the screens reload.
  late Category _category = widget.txn.category;
  late bool _chosen = widget.txn.categoryChosen;
  var _busy = false;

  /// The Undo of "This is fine" on the unusual mark (T17), once tapped:
  /// the card then says it was noted.
  Undo? _fineUndo;

  /// Its quick label (T20) as shown: changed here, before the screens
  /// reload; and the Undo of one given here.
  late TxnLabel? _label = widget.txn.label;
  Undo? _labelUndo;

  /// Its note (F5) as shown: changed here, before the screens reload.
  late String? _note = widget.txn.note;

  /// The note removed here, until Undo or the sheet closes: the Undo sits
  /// in the sheet (a snackbar would be under it).
  String? _removedNote;

  /// A name given here for its payee (Rename): shown until the screens
  /// reload; `(null,)` once the app's name is put back.
  (String?,)? _renamed;

  /// The name the message gives the payee (what "Use the app's name"
  /// puts back).
  String get _appName =>
      displayPayee(widget.txn.payee, merchant: widget.txn.merchant) ?? (widget.txn.credit ? 'Money received' : 'Payment');

  /// The name the owner gave its payee, as shown now.
  String? get _given => switch (_renamed) {
    (final n,) => n,
    null => switch (widget.txn.payeeRef) {
      final ref? => widget.payeeMemory?.of(ref).choices.displayName?.trim(),
      null => null,
    },
  };


  /// The name shown: the label's, else the payee's.
  String get _title => switch (_label) {
    null when _renamed != null => _renamed!.$1 ?? _appName,
    final l? => l.name,
    null when widget.txn.label != null =>
      displayPayee(widget.txn.payee, merchant: widget.txn.merchant) ?? (widget.txn.credit ? 'Money received' : 'Payment'),
    null => widget.txn.title,
  };

  /// The name of the group the payment is in (T14), archived ones too.
  String? get _groupName => widget.groups.where((g) => g.id == widget.txn.split?.groupId).firstOrNull?.name;

  @override
  void initState() {
    super.initState();
    if (widget.openCategory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _changeCategory(context);
      });
    }
  }

  /// Where a category picked here is remembered: payee memory for its payee,
  /// else the payment alone; null when neither can be written.
  /// Remembers a category and completes with its Undo.
  Future<Undo> Function(Category?)? get _remember {
    final txn = widget.txn;
    final payeeWide = _payeeOrPayment;
    final (entries, id) = (widget.entries, txn.id);
    if (entries == null || id == null || payeeWide == null) return payeeWide;
    return (c) async {
      if (_giftOnly(c)) {
        await entries.choosePaymentCategory(id, c);
        // A gift on a payee's payment had no choice of its own before (any
        // payee choice made on it cleared it); a labelled one had [before].
        final before = txn.payeeRef != null && !_labelled ? null : (_chosen ? _category : null);
        return () => entries.choosePaymentCategory(id, before);
      }
      return payeeWide(c);
    };
  }

  /// Gifts is for this payment alone (owner 2026-12-18): a payment to a
  /// person reads the same whether it is a gift or not. Its own choice wins
  /// over its payee's; "the app's pick" on a gift forgets only that.
  bool _giftOnly(Category? c) => c == Category.gifts || (c == null && _chosen && _category == Category.gifts);

  /// [_remember] for any category but Gifts: payee memory for its payee,
  /// else the payment alone.
  Future<Undo> Function(Category?)? get _payeeOrPayment {
    final txn = widget.txn;
    // Labelled (T20): this payment alone, as its label set it (other rides
    // with that label keep theirs: "for every payment to Rapido" would not
    // hold).
    final payee = _labelled ? null : txn.payeeRef;
    final payees = widget.payees;
    // Chosen on this payment: its own earlier choice goes (the newer shows).
    if (payee != null) return payees == null ? null : (c) => payees.chooseCategory(payee, c, on: txn);
    final (entries, id) = (widget.entries, txn.id);
    if (entries == null || id == null) return null;
    final before = _chosen ? _category : null;
    return (c) async {
      await entries.choosePaymentCategory(id, c);
      return () => entries.choosePaymentCategory(id, before);
    };
  }

  /// Picks a category for the payment (remembered for its payee); Undo puts
  /// back the user's earlier choice, or the app's pick.
  Future<void> _changeCategory(BuildContext context, {_SaidAt at = _SaidAt.rows}) async {
    final remember = _remember;
    if (remember == null) return;
    final shown = _label != null && widget.txn.label == null ? widget.txn.labelledAs(_label!) : widget.txn;
    final picked = await showCategoryPicker(
      context,
      shown.copyWith(category: _category, categoryChosen: _chosen),
      scoped: _scopePayee != null,
    );
    if (picked == null || !mounted || !context.mounted) return;
    final (category,) = picked;
    final (was, wasChosen) = (_category, _chosen);
    // A category for a payee's payment: which payments it is for.
    final scoped = category != null && !_giftOnly(category) && _scopePayee != null;
    final scope = scoped
        ? await showScopeSheet(
            context,
            change: 'Category: ${category.label}',
            payee: _title,
            credit: widget.txn.credit,
          )
        : FixScope.all;
    if (scope == null || !mounted) return;
    final Undo undo;
    try {
      undo = scoped ? await _categoryFor(scope, category) : await remember(category);
    } on Object catch (e) {
      debugPrint('Category change failed: ${e.runtimeType}');
      _say("Couldn't change the category. Try again.", at: at);
      return;
    }
    if (!mounted) return;
    final toThem = widget.txn.credit ? 'from' : 'to';
    final who = !scoped && (widget.txn.payeeRef == null || _labelled || _giftOnly(category))
        ? ' for this payment'
        : switch (scope) {
            FixScope.thisOne => ' for this payment',
            FixScope.all => ' for every payment $toThem $_title',
            FixScope.future => ' for this and new payments $toThem $_title',
          };
    // "The app's pick" shows once the screens reload.
    setState(() {
      if (category != null) _category = category;
      _chosen = category != null;
    });
    _say(
      category == null ? "Back to the app's category." : 'Category set to ${category.label}$who.',
      at: at,
      undo: () async {
        await undo();
        if (mounted) {
          setState(() {
            _category = was;
            _chosen = wasChosen;
          });
        }
      },
    );
  }

  /// A quick label names it (its own payee); a name given to it alone does
  /// not.
  bool get _labelled => !((_label ?? widget.txn.label)?.nameOnly ?? true);

  /// Its payee, when a change can be for this payment, all theirs or new
  /// ones only ([showScopeSheet]): a payee's payment, not labelled, with
  /// both payee memory and per-payment choices to write.
  PayeeRef? get _scopePayee => widget.payees != null && widget.entries != null && widget.txn.id != null && !_labelled
      ? widget.txn.payeeRef
      : null;

  /// The other loaded payments with the same payee.
  List<Txn> get _samePayee => [
    for (final p in widget.payments)
      if (p.id != null && p.id != widget.txn.id && p.payeeRef == widget.txn.payeeRef && !p.byHand) p,
  ];

  /// A payment's category is its own choice: chosen, and not what its
  /// payee's choice gives (Gifts always is).
  bool _ownCategory(Txn p, Category? payeeChoice) =>
      p.categoryChosen && (p.category == Category.gifts || p.category != payeeChoice);

  /// [category] for this payment ([FixScope.thisOne]), every payment with
  /// its payee ([FixScope.all]: their own choices go, Gifts aside), or this
  /// and new ones ([FixScope.future]: the others keep what they show, as
  /// their own choice). Completes with the Undo of it all.
  Future<Undo> _categoryFor(FixScope scope, Category category) async {
    final (payees, entries, payee, txn) = (widget.payees!, widget.entries!, _scopePayee!, widget.txn);
    final stored = widget.payeeMemory?.of(payee).choices.category;
    final ownBefore = _ownCategory(txn, stored) ? txn.category : null;
    switch (scope) {
      case FixScope.thisOne:
        return entries.choosePaymentCategories({txn.id!: category});
      case FixScope.all:
        final undoPayee = await payees.chooseCategory(payee, category, on: txn);
        final own = {
          for (final p in _samePayee)
            if (_ownCategory(p, stored) && p.category != Category.gifts) p.id!: null,
        };
        final undoOwn = own.isEmpty ? null : await entries.choosePaymentCategories(own);
        return () async {
          await undoOwn?.call();
          await undoPayee();
          if (ownBefore != null) await entries.choosePaymentCategories({txn.id!: ownBefore});
        };
      case FixScope.future:
        final keep = {
          for (final p in _samePayee)
            if (!_ownCategory(p, stored)) p.id!: p.category,
        };
        final undoKeep = keep.isEmpty ? null : await entries.choosePaymentCategories(keep);
        final undoPayee = await payees.chooseCategory(payee, category, on: txn);
        return () async {
          await undoPayee();
          await undoKeep?.call();
          if (ownBefore != null) await entries.choosePaymentCategories({txn.id!: ownBefore});
        };
    }
  }

  /// How "Name" names this payment, or null when it cannot: its payee
  /// (every payment to them), the UPI id a label was remembered for, this
  /// payment alone (no payee to name, or labelled), or its own edit (one
  /// entered by hand).
  _NameScope? get _nameScope {
    final txn = widget.txn;
    if (txn.byHand) return widget.entries == null ? null : _NameScope.entry;
    if (widget.payees != null) {
      if (_label case TxnLabel(remembered: true, payee: _?)) return _NameScope.upi;
      if (!_labelled && txn.payeeRef != null) return _NameScope.payee;
    }
    if (widget.entries != null && txn.id != null && (_label == null || !_label!.remembered)) return _NameScope.payment;
    return null;
  }

  /// What the Name row says under the name: whose name it is.
  String? _nameDetail(_NameScope scope) {
    final toThem = widget.txn.credit ? 'from' : 'to';
    return switch (scope) {
      _NameScope.payee when _label?.nameOnly ?? false => 'Your name for this payment',
      _NameScope.payee when _given != null => 'Your name for every payment $toThem them',
      _NameScope.upi => 'Your name for every payment $toThem this UPI ID',
      _NameScope.payment when _label?.nameOnly ?? false => 'Your name for this payment',
      _ => null,
    };
  }

  /// Changes the name it shows ([_nameScope]): its payee's in payee
  /// memory, the remembered UPI id's, or this payment's alone; one entered
  /// by hand opens its edit. What happened is said in the sheet, with Undo.
  Future<void> _rename(BuildContext context, {_SaidAt at = _SaidAt.rows}) async {
    final scope = _nameScope;
    if (scope == null) return;
    if (scope == _NameScope.entry) return _edit(context);
    final txn = widget.txn;
    final toThem = txn.credit ? 'from' : 'to';
    final label = _label;
    final picked = await showRenameSheet(
      context,
      name: _title,
      given: switch (scope) {
        _NameScope.payee => _given,
        _ => label?.name,
      },
      about: switch (scope) {
        _NameScope.payee when widget.entries != null && txn.id != null =>
          'Next, pick which payments ${txn.credit ? 'from' : 'to'} them show it.',
        _NameScope.payee => 'Every payment $toThem them shows this name.',
        _NameScope.upi => 'Every payment $toThem this UPI ID shows this name.',
        _ => 'Only this payment shows this name.',
      },
    );
    if (picked == null || !mounted || !context.mounted) return;
    final (name,) = picked;
    try {
      switch (scope) {
        case _NameScope.payee:
          final (payees, payee, before) = (widget.payees!, txn.payeeRef!, _given);
          // A name: which payments it is for (back to the app's name is
          // for all of them).
          final scope = name == null || widget.entries == null || txn.id == null
              ? FixScope.all
              : await showScopeSheet(context, change: 'Name: $name', payee: _title, credit: txn.credit);
          if (scope == null || !mounted) return;
          final entries = widget.entries;
          final own = label?.nameOnly ?? false ? label : null;
          switch (scope) {
            case FixScope.thisOne:
              final undo = await entries!.namePayments([(txn, name)]);
              if (!mounted) return;
              setState(() => _label = TxnLabel(name!, payee: label?.payee, nameOnly: true));
              _say(
                'Renamed for this payment only.',
                at: at,
                undo: () async {
                  await undo();
                  if (mounted) setState(() => _label = own);
                },
              );
            case FixScope.all || FixScope.future:
              final all = scope == FixScope.all;
              // All: names given to single payments go (this one's too);
              // new ones only: the others keep the name they show.
              final pins = <(Txn, String?)>[
                if (all) ...[
                  if (own != null) (txn, null),
                  for (final p in _samePayee)
                    if (p.label?.nameOnly ?? false) (p, null),
                ] else
                  for (final p in _samePayee)
                    if (p.label == null) (p, p.title),
              ];
              final undoPins = pins.isEmpty || entries == null ? null : await entries.namePayments(pins);
              await payees.rename(payee, name);
              if (!mounted) return;
              setState(() {
                _renamed = (name,);
                if (all) _label = null;
              });
              _say(
                name == null
                    ? "Back to the app's name."
                    : all
                    ? 'Renamed for every payment $toThem them.'
                    : 'Renamed for this and new payments $toThem them.',
                at: at,
                undo: () async {
                  await payees.rename(payee, before);
                  await undoPins?.call();
                  if (mounted) {
                    setState(() {
                      _renamed = (before,);
                      _label = label;
                    });
                  }
                },
              );
          }
        case _NameScope.upi:
          final payee = label!.payee!;
          await widget.payees!.rename(payee, name);
          if (!mounted) return;
          setState(() => _label = name == null ? null : TxnLabel(name, payee: payee, remembered: true));
          _say(
            name == null ? "Back to the app's name." : 'Renamed for every payment $toThem this UPI ID.',
            at: at,
            undo: () async {
              await widget.payees!.rename(payee, label.name);
              if (mounted) setState(() => _label = label);
            },
          );
        case _NameScope.payment:
          if (name == null) {
            if (!context.mounted) return;
            await _undoLabel(context);
            _say("Back to the app's name.", at: at);
            return;
          }
          final undo = await widget.entries!.namePayments([(txn, name)]);
          if (!mounted) return;
          setState(
            () => _label = TxnLabel(name, payee: label?.payee, nameOnly: label == null || label.nameOnly),
          );
          _say(
            'Renamed for this payment only.',
            at: at,
            undo: () async {
              await undo();
              if (mounted) setState(() => _label = label);
            },
          );
        case _NameScope.entry:
          return;
      }
    } on Object catch (e) {
      debugPrint('Rename failed: ${e.runtimeType}');
      _say("Couldn't change the name. Try again.", at: at);
    }
  }

  /// What the last change here did, said in the sheet (a snackbar would sit
  /// under it): under the rows, or under "Something wrong?" ([at]), with
  /// Undo when it can be taken back.
  ({String text, _SaidAt at, Undo? undo})? _said;

  void _say(String text, {required _SaidAt at, Undo? undo}) {
    if (mounted) setState(() => _said = (text: text, at: at, undo: undo));
  }

  Future<void> _undoSaid() async {
    final undo = _said?.undo;
    if (undo == null) return;
    final at = _said!.at;
    try {
      await undo();
      _say('Undone.', at: at);
    } on Object catch (e) {
      debugPrint('Undo failed: ${e.runtimeType}');
      _say("Couldn't undo that. Try again.", at: at);
    }
  }

  /// [_said] when it belongs [at] here.
  Widget _saidHere(_SaidAt at) => switch (_said) {
    final s? when s.at == at => Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: SaidLine(s.text, onUndo: s.undo == null ? null : _undoSaid),
    ),
    _ => const SizedBox.shrink(),
  };

  /// A note can be written here: the payment has an id and the sheet can
  /// save (F5).
  bool get _canNote => widget.entries != null && widget.txn.id != null;

  /// Adds, changes or removes the payment's note (F5). Removing it offers
  /// Undo in the sheet, until it closes. Nothing of the note is logged.
  Future<void> _editNote(BuildContext context) async {
    final (entries, id) = (widget.entries, widget.txn.id);
    if (entries == null || id == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final before = _note;
    final picked = await showNoteSheet(context, note: before);
    if (picked == null || !mounted) return;
    final (note,) = picked;
    if (note == before) return;
    try {
      await entries.setPaymentNote(id, note);
    } on Object catch (e) {
      debugPrint('Note not saved: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save the note. Try again.")));
      return;
    }
    if (!mounted) return;
    setState(() {
      _note = note;
      _removedNote = note == null ? before : null;
    });
  }

  /// Puts back the note removed here (F5).
  Future<void> _undoRemoveNote(BuildContext context) async {
    final (entries, id, removed) = (widget.entries, widget.txn.id, _removedNote);
    if (entries == null || id == null || removed == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      // The text was stored: it comes back whatever its length.
      await entries.setPaymentNote(id, removed, restoring: true);
    } on Object catch (e) {
      debugPrint('Note undo failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't undo that. Try again.")));
      return;
    }
    if (mounted) {
      setState(() {
        _note = removed;
        _removedNote = null;
      });
    }
  }

  /// "This is fine" for the unusual mark (payee memory learns it, its alert
  /// goes): the card then says what that means, with Undo, which puts the
  /// payee's flags back (in the sheet: a snackbar would sit under it).
  Future<void> _markFine(BuildContext context, UnusualMark mark) async {
    final payees = widget.payees;
    if (payees == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final undo = await payees.markUnusualFine(widget.txn);
      if (mounted) setState(() => _fineUndo = undo);
    } on Object catch (e) {
      debugPrint('Unusual mark not saved: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't save that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A quick label tapped (T20): this payment is that label now, with its
  /// category; the card then says so, with Undo.
  Future<void> _pickLabel(BuildContext context, QuickLabel label) async {
    final entries = widget.entries;
    if (entries == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      final undo = await entries.labelPayment(widget.txn, label);
      if (mounted) {
        setState(() {
          _labelUndo = undo;
          _label = TxnLabel(label.name, payee: label.remember ? upiPayeeOf(widget.txn) : null);
          _category = label.category;
          _chosen = true;
        });
      }
    } on Object catch (e) {
      debugPrint('Quick label not saved: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't label it. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Takes the label back: the one given here by its Undo, one given
  /// earlier (or remembered for the UPI id) through the source.
  Future<void> _undoLabel(BuildContext context) async {
    final entries = widget.entries;
    if (entries == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await (_labelUndo ?? () => entries.unlabelPayment(widget.txn))();
      if (mounted) {
        setState(() {
          _labelUndo = null;
          _label = null;
          // Back to what it showed before the label (the app's pick shows
          // once the screens reload).
          if (widget.txn.label == null) {
            _category = widget.txn.category;
            _chosen = widget.txn.categoryChosen;
          } else {
            _chosen = false;
          }
        });
      }
    } on Object catch (e) {
      debugPrint('Quick label undo failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't undo that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undoFine(BuildContext context) async {
    final undo = _fineUndo;
    if (undo == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    try {
      await undo();
      if (mounted) setState(() => _fineUndo = null);
    } on Object catch (e) {
      debugPrint('Unusual undo failed: ${e.runtimeType}');
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't undo that. Try again.")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Edits the payment entered by hand; the sheet closes after a save (its
  /// transaction is a snapshot; the screens reload).
  Future<void> _edit(BuildContext context) async {
    final navigator = Navigator.of(context);
    final done = await showEntrySheet(
      context,
      actions: widget.entries!,
      accounts: widget.accounts,
      trackedFrom: widget.trackedFrom,
      payees: widget.payeeMemory,
      editing: widget.txn.copyWith(category: _category, categoryChosen: _chosen),
    );
    if (done != null && navigator.mounted) navigator.pop();
  }

  /// Deletes the payment entered by hand (a revision: Undo restores it).
  Future<void> _delete(BuildContext context) async {
    final entries = widget.entries!;
    final id = widget.txn.entry!.id;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await entries.deleteEntry(id);
    } on Object catch (e) {
      debugPrint('Entry delete failed: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't delete the payment. Try again.")));
      return;
    }
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('Payment deleted.'),
        // Goes after a while like any snackbar (one with an action stays by default).
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await entries.restoreEntry(id);
            } on Object catch (e) {
              debugPrint('Entry restore failed: ${e.runtimeType}');
            }
          },
        ),
      ),
    );
  }

  /// "Not the same payment": the entry by hand merged into this payment
  /// becomes its own again (a decision the ledger keeps); Undo merges them.
  Future<void> _notSame(BuildContext context) async {
    final entries = widget.entries!;
    final id = widget.txn.entry!.id;
    final txnId = widget.txn.id;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final List<String> restore;
    try {
      restore = await entries.notSamePayment(id);
    } on Object catch (e) {
      debugPrint('Not the same failed: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't separate them. Try again.")));
      return;
    }
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('Kept as two payments.'),
        // Goes after a while like any snackbar (one with an action stays by default).
        persist: false,
        duration: const Duration(seconds: 6),
        action: txnId == null
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () async {
                  try {
                    await entries.samePayment(id, txnId, restore: restore);
                  } on Object catch (e) {
                    debugPrint('Not the same undo failed: ${e.runtimeType}');
                  }
                },
              ),
      ),
    );
  }

  /// The fixes "What's off?" offers for this payment, from its loaded
  /// [detail]; from Delete ([deleting]) only those that take it away, and
  /// fixing its details instead.
  List<OffChoice> _choices(TxnDetail detail, {bool deleting = false}) {
    final fixes = activeFixes;
    final canFix = fixes != null && _fixableMessage(detail) != null;
    final canHide = widget.decisions != null && widget.txn.id != null && settleableMessages(detail).isNotEmpty;
    if (deleting) {
      return [
        if (canHide) ...[OffChoice.notPayment, OffChoice.duplicate],
        if (canFix) OffChoice.wrongDetails,
      ];
    }
    return [
      if (_nameScope case final s? when s != _NameScope.entry) OffChoice.wrongName,
      if (_remember != null) OffChoice.wrongCategory,
      if (canFix) OffChoice.wrongDetails,
      if (canHide) ...[OffChoice.notPayment, OffChoice.duplicate],
      if (fixes?.notes != null) OffChoice.tellAi,
    ];
  }

  /// The stored message whose format can be fixed: the one it was read
  /// from.
  String? _fixableMessage(TxnDetail detail) => switch (sourceMessage(detail.messages)?.messageId) {
    final id? when activeFixes?.canFix(id) ?? false => id,
    _ => null,
  };

  /// "Something wrong?" (or Delete, [deleting]): asks what is off, then
  /// runs that fix.
  Future<void> _whatsOff(BuildContext context, {bool deleting = false}) async {
    final TxnDetail detail;
    try {
      detail = await _detail;
    } on Object {
      return;
    }
    if (!context.mounted) return;
    final choices = _choices(detail, deleting: deleting);
    if (choices.isEmpty) return;
    final choice = await showWhatsOffSheet(context, choices: choices, deleting: deleting);
    if (choice == null || !context.mounted) return;
    final fixes = activeFixes;
    switch (choice) {
      case OffChoice.wrongName:
        await _rename(context, at: _SaidAt.fix);
      case OffChoice.wrongCategory:
        await _changeCategory(context, at: _SaidAt.fix);
      case OffChoice.wrongDetails:
        final id = _fixableMessage(detail);
        if (fixes == null || id == null) return;
        final said = await fixTheFormat(context, fixes, id);
        if (said != null) _say(said, at: _SaidAt.fix);
      case OffChoice.notPayment:
        final payee = _scopePayee;
        final scope = payee == null
            ? FixScope.thisOne
            : await showScopeSheet(context, change: 'Not a payment', payee: _title, credit: widget.txn.credit);
        if (scope == null || !context.mounted) return;
        if (scope == FixScope.thisOne) {
          await _hide(context, detail, const Settlement.notPayment(), 'Hidden: not a payment.');
          return;
        }
        await _hidePayee(context, detail, payee!, all: scope == FixScope.all);
      case OffChoice.duplicate:
        final picked = await showDuplicatePicker(context, duplicateCandidates(widget.txn, widget.payments));
        if (picked == null || !context.mounted) return;
        switch (picked.$1) {
          case final other?:
            await _hide(context, detail, Settlement.sameAs(other.id!), 'Counted once, with ${other.title}.');
          case null:
            await _hide(context, detail, const Settlement.notPayment(), 'Hidden as a duplicate.');
        }
      case OffChoice.tellAi:
        final notes = fixes?.notes;
        if (notes == null) return;
        final source = sourceMessage(detail.messages);
        final said = await tellTheAi(
          context,
          notes,
          prefill: notePrefill(
            payee: widget.txn.named || _label != null || _renamed != null ? _title : null,
            credit: widget.txn.credit,
            sender: source?.institution ?? source?.sender,
          ),
          // Only messages about this payee are read again (as the message
          // writes them, and as the app names them), not a month of all.
          about: [widget.txn.payee, if (widget.txn.named) _appName],
          aboutName: _title,
        );
        if (said != null) _say(said, at: _SaidAt.fix);
    }
  }

  /// "Not a payment" for its payee: all their payments ([all]), or this one
  /// (settled, as [_hide]) and new ones. The sheet closes; Undo in a
  /// snackbar (over the list now) puts it all back. Settings → Hidden
  /// payees shows them again later.
  Future<void> _hidePayee(BuildContext context, TxnDetail detail, PayeeRef payee, {required bool all}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final toThem = widget.txn.credit ? 'from' : 'to';
    setState(() => _busy = true);
    final Undo undo;
    try {
      final settled = all || widget.decisions == null
          ? null
          : await settleMessages(widget.decisions!, widget.txn.id!, detail, const Settlement.notPayment());
      final unhide = await widget.payees!.hidePayee(payee, all: all);
      undo = () async {
        await unhide();
        await settled?.call();
      };
    } on Object catch (e) {
      debugPrint('Payee not hidden: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      _say("Couldn't hide them. Try again.", at: _SaidAt.fix);
      return;
    }
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          all ? 'Hidden: every payment $toThem $_title.' : 'Hidden: this and new payments $toThem $_title.',
        ),
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await undo();
            } on Object catch (e) {
              debugPrint('Hide undo failed: ${e.runtimeType}');
            }
          },
        ),
      ),
    );
  }

  /// Not a payment, or Duplicate: every message behind it is settled
  /// ([settlement], a decision no re-read overrides), so it leaves the
  /// lists and never comes back; a hand entry merged into it goes too.
  /// The sheet closes; Undo in a snackbar puts it all back.
  Future<void> _hide(BuildContext context, TxnDetail detail, Settlement settlement, String done) async {
    final decisions = widget.decisions!;
    final txn = widget.txn;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final Undo undo;
    try {
      final settled = await settleMessages(decisions, txn.id!, detail, settlement);
      final (entries, entry) = (widget.entries, txn.entry);
      if (settlement.kind == SettleKind.notPayment && entries != null && entry != null) {
        await entries.deleteEntry(entry.id);
        undo = () async {
          await entries.restoreEntry(entry.id);
          await settled();
        };
      } else {
        undo = settled;
      }
    } on Object catch (e) {
      debugPrint('Hide failed: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't change it. Try again.")));
      return;
    }
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(done),
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              await undo();
            } on Object catch (e) {
              debugPrint('Hide undo failed: ${e.runtimeType}');
            }
          },
        ),
      ),
    );
  }

  Future<TxnDetail> _load() async {
    final id = widget.txn.id;
    final source = widget.details;
    if (id == null || source == null) return const TxnDetail();
    try {
      return await source.detail(id);
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Txn detail failed: ${e.runtimeType}');
      rethrow;
    }
  }

  /// "Split on WhatsApp" (F6): a picture of the split with a UPI QR and a
  /// short message, to the chat the owner picks in WhatsApp (else the share
  /// sheet).
  /// What happened, said under the button (a snackbar would sit under the
  /// sheet).
  Future<void> _splitOnWhatsApp() async {
    final reminders = widget.reminders;
    if (reminders == null) return;
    String said;
    try {
      final colors = AppColors.of(context);
      final sent = await reminders.sendSplit(widget.txn, draw: (card) => drawSplitCard(card, colors: colors));
      said = switch (sent) {
        null => 'Nobody owes any of it.',
        (SharedVia.whatsApp, true) => 'Sent to WhatsApp with a QR to pay you. Pick the chat and send it there.',
        (SharedVia.whatsApp, false) => 'Sent to WhatsApp. Add your UPI ID in Settings to put a QR in it.',
        (_, true) => "WhatsApp isn't installed, so pick an app to send it with.",
        (_, false) => "WhatsApp isn't installed, so pick an app to send it with. Add your UPI ID in Settings for a QR.",
      };
    } on Object catch (e) {
      // The type only: never the note or the amount.
      debugPrint('WhatsApp split not started: ${e.runtimeType}');
      said = "Couldn't open WhatsApp or another app. Try again.";
    }
    if (mounted) setState(() => _whatsAppSaid = said);
  }

  /// What the last "Split on WhatsApp" did (F6).
  String? _whatsAppSaid;

  /// Opens the split editor over the sheet; after a save or delete the sheet
  /// closes (its transaction is a snapshot; the screens reload).
  Future<void> _editSplit(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final done = await showSplitEditor(context, widget.txn, actions: widget.splits!, knownPeople: widget.knownPeople);
    if (done == null) return;
    // A deleted split's items go too (F2): reopening them would bring back
    // a split the owner removed.
    if (done == SplitEdit.deleted && widget.txn.id != null) {
      try {
        await widget.receipts?.items?.forget(widget.txn.id!);
      } on Object catch (e) {
        debugPrint('Item split not forgotten: ${e.runtimeType}');
      }
    }
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(SnackBar(content: Text(done == SplitEdit.saved ? 'Split saved.' : 'Split deleted.')));
  }

  /// "Split by items" (F2) over the sheet; after a save the sheet closes,
  /// as after the split editor.
  Future<void> _splitByItems(BuildContext context, List<ReceiptRef> receipts) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    final done = await showItemSplit(
      context,
      widget.txn,
      receipts: receipts,
      items: widget.receipts!.items!,
      splits: widget.splits!,
      knownPeople: widget.knownPeople,
    );
    if (done == null) return;
    if (navigator.mounted) navigator.pop();
    messenger?.showSnackBar(const SnackBar(content: Text('Split saved.')));
  }

  /// The card of the message it was read from, once loaded (a loader
  /// before; Retry after a failed load), with what the owner decided and
  /// "Something wrong?".
  Widget _source(BuildContext context, AsyncSnapshot<TxnDetail> snap) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    if (snap.hasError) {
      return Row(
        children: [
          Expanded(child: Text("Couldn't load the messages.", style: t.bodyMedium)),
          TextButton(
            onPressed: () => setState(() {
              _detail = _load();
            }),
            child: const Text('Retry'),
          ),
        ],
      );
    }
    final detail = snap.data;
    if (detail == null) {
      return Padding(
        padding: const EdgeInsets.all(Space.md),
        child: Center(child: StudioLoader(surface: c.sheet)),
      );
    }
    final message = sourceMessage(detail.messages);
    final choices = _choices(detail);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message != null)
          SourceMessageCard(message: message, txn: widget.txn)
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xs),
            child: Text('No messages linked to this payment.', style: t.bodyMedium?.copyWith(color: c.muted)),
          ),
        // What the owner decided about its messages, each with Undo.
        for (final d in detail.decisions)
          if (widget.decisions case final actions?)
            Padding(
              padding: const EdgeInsets.only(top: Space.sm),
              child: _DecisionRow(d, actions),
            ),
        if (choices.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          TonalButton(
            key: const ValueKey('txn-whats-off'),
            expand: true,
            icon: Icons.flag_outlined,
            label: 'Something wrong?',
            onPressed: _busy ? null : () => _whatsOff(context),
          ),
        ],
        _saidHere(_SaidAt.fix),
      ],
    );
  }

  /// Under the rest: the other linked messages and the actions on its
  /// rows (a statement row, a move between accounts, the caller's).
  Widget _linked(BuildContext context, TxnDetail? detail) {
    if (detail == null) return const SizedBox.shrink();
    final message = sourceMessage(detail.messages);
    final others = [
      for (final m in detail.messages)
        if (!identical(m, message)) m,
    ];
    final statements = activeStatements;
    final actions = [
      ...?widget.actions?.call(context, detail),
      if (statements != null) ...statementTxnActions(context, widget.txn, detail, statements),
      ...moveTxnActions(context, widget.txn, activeMoves),
    ];
    if (others.isEmpty && actions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (others.isNotEmpty) ...[
          const SectionTitle('Also linked'),
          for (final m in others)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.sm),
              child: MessageTile(m),
            ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Wrap(spacing: Space.sm, runSpacing: Space.sm, children: actions),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final txn = widget.txn;
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodyMedium?.copyWith(color: c.muted);
    // The actions on the payment, as tonal buttons (guide §6).
    final buttons = <Widget>[
      if (txn.split == null && widget.splits != null && txn.id != null)
        TonalButton(
          key: const ValueKey('txn-split'),
          onPressed: () => _editSplit(context),
          icon: Icons.call_split,
          label: 'Split this payment',
        ),
      if (txn.byHand && widget.entries != null) ...[
        TonalButton(
          key: const ValueKey('txn-edit'),
          onPressed: _busy ? null : () => _edit(context),
          icon: Icons.edit_outlined,
          label: 'Edit',
        ),
        TonalButton(
          key: const ValueKey('txn-delete'),
          onPressed: _busy ? null : () => _delete(context),
          icon: Icons.delete_outline,
          label: 'Delete',
        ),
      ],
      // Read from a message: Delete asks why (not a payment, a duplicate,
      // or wrong details to fix instead), so the app learns.
      if (!txn.byHand && txn.id != null && widget.details != null && (widget.decisions != null || activeFixes != null))
        TonalButton(
          key: const ValueKey('txn-delete'),
          onPressed: _busy ? null : () => _whatsOff(context, deleting: true),
          icon: Icons.delete_outline,
          label: 'Delete',
        ),
      // A payment entered by hand that the app merged with one read from a
      // message: the user can say they are two.
      if (txn.merged && widget.entries != null)
        TonalButton(
          key: const ValueKey('txn-not-same'),
          onPressed: _busy ? null : () => _notSame(context),
          icon: Icons.call_split,
          label: 'Not the same payment',
        ),
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => SheetFrame(
        child: ListView(
          key: const ValueKey('txn-sheet-list'),
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
          children: [
            SheetHeader(
              leading: CategoryBadge(_category, size: Sizes.sheetBadge),
              title: Text(_title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // As the message wrote it, when the name shown differs.
                  if (txn.payee case final raw? when raw.trim().isNotEmpty && raw != _title)
                    Text(
                      raw,
                      style: t.bodySmall?.copyWith(color: c.muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Text(
                    txn.transfer
                        ? switch (txn) {
                            Txn(:final paysCard?) => 'Card bill ••$paysCard · not counted as spend or income',
                            Txn(move: _?) => 'Moved between your accounts · not spend or income',
                            _ => 'Transfer · not counted as spend or income',
                          }
                        : txn.credit
                        ? 'Received'
                        : 'Paid',
                  ),
                ],
              ),
            ),
            // Shrinks only when a very long figure would not fit the width.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Amount(
                txn.amountMinor,
                credit: txn.credit,
                // As in the list: credits get "+", debits no sign.
                signed: txn.credit,
                style: heroAmountStyle(context, size: 44),
              ),
            ),
            const SizedBox(height: Space.sm),
            Text(fullDateTime(txn.at), key: const ValueKey('txn-when'), style: muted),
            if (txn.account case final account?)
              Text(account, key: const ValueKey('txn-account'), style: muted)
            else
              // No last 4 digits: what the messages call it, once loaded.
              FutureBuilder<TxnDetail>(
                future: _detail,
                builder: (context, snap) => Text(
                  accountFromMessages(snap.data?.messages ?? const []) ??
                      (txn.byHand ? 'Account not said' : 'Account not named'),
                  key: const ValueKey('txn-account'),
                  style: muted,
                ),
              ),
            // No message backs it (yet): the owner's own entry.
            if (txn.byHand) Text('Entered by you', key: const ValueKey('txn-by-hand'), style: muted),
            if (txn.unusual case final mark?) ...[
              const SizedBox(height: Space.xl),
              UnusualCard(
                mark,
                payee: txn.title,
                fine: _fineUndo != null,
                busy: _busy,
                onFine: widget.payees == null || txn.payeeRef == null ? null : () => _markFine(context, mark),
                onUndo: () => _undoFine(context),
              ),
            ],
            // Quick labels (T20, T21): offered on a person-like UPI payment or
            // a spend left as Other; a labelled one says so, with Undo.
            if (widget.entries != null &&
                txn.id != null &&
                !(_label?.nameOnly ?? false) &&
                (_label != null || txn.labelOptions.isNotEmpty)) ...[
              const SizedBox(height: Space.lg),
              QuickLabelCard(
                label: _label,
                options: txn.labelOptions,
                busy: _busy,
                onPick: (l) => _pickLabel(context, l),
                onUndo: () => _undoLabel(context),
              ),
            ],
            const SizedBox(height: Space.xl),
            GroupedRows(
              children: [
                // The name it shows, as Category shows its category: tap to
                // change it.
                if (_nameScope case final scope?)
                  DetailRow(
                    key: const ValueKey('txn-name'),
                    icon: Icons.edit_outlined,
                    label: 'Name',
                    value: _title,
                    detail: _nameDetail(scope),
                    onTap: () => _rename(context),
                  ),
                DetailRow(
                  key: const ValueKey('txn-category'),
                  icon: _category.icon,
                  iconColor: _category.colorIn(context),
                  label: 'Category',
                  value: _category.label,
                  detail: _chosen ? 'Your choice' : null,
                  onTap: _remember == null ? null : () => _changeCategory(context),
                ),
                // The owner's note (F5), on any payment: tap to add or edit.
                if (_note case final note?)
                  DetailRow(
                    key: const ValueKey('txn-note'),
                    icon: Icons.notes,
                    label: 'Note',
                    value: note,
                    onTap: _canNote ? () => _editNote(context) : null,
                  )
                else if (_canNote && _removedNote != null)
                  DetailRow(
                    key: const ValueKey('txn-note-removed'),
                    icon: Icons.notes,
                    label: 'Note',
                    value: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: Space.sm,
                      children: [
                        const Text('Removed.'),
                        TextButton(
                          key: const ValueKey('txn-note-undo'),
                          onPressed: () => _undoRemoveNote(context),
                          child: const Text('Undo'),
                        ),
                      ],
                    ),
                    // Or write a new one.
                    onTap: () => _editNote(context),
                  )
                else if (_canNote)
                  DetailRow(
                    key: const ValueKey('txn-note-add'),
                    icon: Icons.note_add_outlined,
                    label: 'Note',
                    value: Text('Add note', style: TextStyle(color: c.accent)),
                    onTap: () => _editNote(context),
                  ),
                // A friend's payment that settled their split (T13).
                if (txn.payback case final p?)
                  DetailRow(
                    icon: Icons.handshake_outlined,
                    label: 'Paid back',
                    value: p.about,
                    detail: [
                      '${p.person} paid this back. Still counted as money received.',
                      if (p.leftMinor > 0) '${SplitReminder.rupees(p.leftMinor)} was more than they owed.',
                    ].join(' '),
                  ),
              ],
            ),
            _saidHere(_SaidAt.rows),
            if (txn.split case final split?)
              _SplitSection(
                txn: txn,
                split: split,
                groupName: _groupName,
                onEdit: widget.splits == null || txn.id == null ? null : () => _editSplit(context),
                onWhatsApp: widget.reminders != null && offersWhatsAppSplit(txn) ? _splitOnWhatsApp : null,
                whatsAppSaid: _whatsAppSaid,
              ),
            if (buttons.isNotEmpty) ...[
              const SizedBox(height: Space.lg),
              Wrap(spacing: Space.sm, runSpacing: Space.sm, children: buttons),
            ],
            // Photos and PDFs of the bill (T19): the owner's own, so above how
            // it was read.
            if ((widget.receipts, txn.id) case (final receipts?, final id?))
              ReceiptsSection(
                key: ValueKey('receipts-$id'),
                txnId: id,
                actions: receipts,
                onSplitByItems: receipts.items == null || widget.splits == null || txn.credit || txn.transfer
                    ? null
                    : (list) => _splitByItems(context, list),
              ),
            // The other messages linked to it (an email receipt, a second
            // SMS), and actions on them.
            if (!txn.byHand)
              FutureBuilder<TxnDetail>(
                future: _detail,
                builder: (context, snap) => _linked(context, snap.data),
              ),
            // Where it came from, last (tester feedback): the
            // message with what was read marked, how it was read, and
            // "Something wrong?". A payment entered by hand has no message.
            if (!txn.byHand) ...[
              const SizedBox(height: Space.xl),
              FutureBuilder<TxnDetail>(
                future: _detail,
                builder: (context, snap) => _source(context, snap),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens a sheet with one stored message ([message] is its on-demand read,
/// saved state only). Amounts and text blur in privacy mode, as in the
/// transaction sheet. Errors are logged by type only.
Future<void> showMessageSheet(BuildContext context, Future<LinkedMessage?> Function() message) =>
    showAppSheet<void>(context, builder: (_) => _MessageSheet(message));

/// A payment's unusual mark (T17): "Unusual: new payee", one line per
/// reason, and "This is fine" ([onFine]; null: not offered). Once [fine],
/// what that means for [payee] from now on, with Undo ([onUndo]).
class UnusualCard extends StatelessWidget {
  const UnusualCard(
    this.mark, {
    super.key,
    this.payee = '',
    this.fine = false,
    this.busy = false,
    this.onFine,
    this.onUndo,
  });
  final UnusualMark mark;
  final String payee;
  final bool fine;
  final bool busy;
  final VoidCallback? onFine;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final action = fine
        ? TextButton(
            key: const ValueKey('txn-unusual-undo'),
            onPressed: busy ? null : onUndo,
            child: const Text('Undo'),
          )
        : onFine == null
        ? null
        : TextButton(
            key: const ValueKey('txn-unusual-fine'),
            onPressed: busy ? null : onFine,
            child: const Text('This is fine'),
          );
    return Surface(
      key: const ValueKey('txn-unusual'),
      level: SurfaceLevel.raised,
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: Space.xxs),
            child: Icon(
              fine ? Icons.check_circle_outline : Icons.gpp_maybe_outlined,
              size: 20,
              color: fine ? c.positive : c.attention,
            ),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(fine ? 'Marked as fine' : mark.label, style: t.titleSmall),
                const SizedBox(height: Space.xxs),
                if (fine)
                  Text(unusualFineNote(mark, payee), style: t.bodySmall?.copyWith(color: c.muted))
                else
                  for (final line in mark.lines) Text(line, style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: Space.sm), action],
        ],
      ),
    );
  }
}

class _MessageSheet extends StatefulWidget {
  const _MessageSheet(this.read);
  final Future<LinkedMessage?> Function() read;

  @override
  State<_MessageSheet> createState() => _MessageSheetState();
}

class _MessageSheetState extends State<_MessageSheet> {
  late Future<LinkedMessage?> _message = _load();

  Future<LinkedMessage?> _load() async {
    try {
      return await widget.read();
    } on Object catch (e) {
      debugPrint('Message read failed: ${e.runtimeType}');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SheetFrame(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
        child: FutureBuilder<LinkedMessage?>(
          future: _message,
          builder: (context, snap) {
            final Widget body;
            if (snap.hasError) {
              body = Row(
                children: [
                  Expanded(child: Text("Couldn't load the message.", style: t.bodyMedium)),
                  TextButton(
                    onPressed: () => setState(() {
                      _message = _load();
                    }),
                    child: const Text('Retry'),
                  ),
                ],
              );
            } else if (snap.connectionState != ConnectionState.done) {
              body = Center(child: StudioLoader(surface: AppColors.of(context).sheet));
            } else if (snap.data == null) {
              body = Text('This message is no longer stored.', style: t.bodyMedium);
            } else {
              body = MessageTile(snap.data!);
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SheetHeader(title: 'Message'),
                body,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "Decided by you · Undo" for a user decision behind the transaction,
/// under its message. Undo removes the decision ([ReviewActions.undo],
/// which re-decides the message and reloads the screens) and closes the
/// sheet: the transaction may be voided or merged.
class _DecisionRow extends StatefulWidget {
  const _DecisionRow(this.decision, this.actions);
  final TxnDecision decision;
  final ReviewActions actions;

  @override
  State<_DecisionRow> createState() => _DecisionRowState();
}

class _DecisionRowState extends State<_DecisionRow> {
  var _busy = false;

  Future<void> _undo() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.actions.undo(widget.decision.messageId);
      if (navigator.mounted) navigator.pop();
      messenger?.showSnackBar(const SnackBar(content: Text('Undone. The message is checked again.')));
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Undo failed: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
      messenger?.showSnackBar(const SnackBar(content: Text("Couldn't undo. Try again.")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      radius: Radii.tile,
      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.sm, Space.sm),
      child: Row(
        children: [
          const IconDisc(Icons.person_outline, size: 32),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Decided by you', style: t.titleSmall),
                Text(widget.decision.label, style: t.bodySmall?.copyWith(color: c.muted)),
              ],
            ),
          ),
          TextButton(onPressed: _busy ? null : _undo, child: const Text('Undo')),
        ],
      ),
    );
  }
}

/// The split of a transaction in its sheet: your part and each person's,
/// with Edit.
class _SplitSection extends StatelessWidget {
  const _SplitSection({
    required this.txn,
    required this.split,
    this.onEdit,
    this.groupName,
    this.onWhatsApp,
    this.whatsAppSaid,
  });
  final Txn txn;
  final TxnSplit split;
  final VoidCallback? onEdit;

  /// "Split on WhatsApp" (F6, equal splits only); null: not offered.
  final VoidCallback? onWhatsApp;

  /// What the last tap of it did; null: not tapped.
  final String? whatsAppSaid;

  /// The group it is in, when read (T14).
  final String? groupName;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    // In a group a part is netted by the group's settle-up plan: what is
    // owed is the group's line, not this part.
    final open = split.groupId != null
        ? 'In ${groupName ?? 'a group'}'
        : txn.credit
        ? 'You owe'
        : 'Owes you';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Split',
          action: onEdit == null ? null : TextButton(onPressed: onEdit, child: const Text('Edit')),
        ),
        if (split.totalMinor != txn.amountMinor)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.sm),
            child: Text(
              "The payment's amount changed since it was split. Edit the split to match.",
              style: t.bodySmall?.copyWith(color: c.attention),
            ),
          ),
        GroupedRows(
          children: [
            _ShareLine(name: 'You', detail: 'Your part', minor: split.yourMinor),
            for (final x in split.shares)
              _ShareLine(
                name: x.name,
                detail: x.settled
                    ? 'Settled'
                    : x.paidMinor > 0
                    ? '${SplitReminder.rupees(x.paidMinor)} of ${SplitReminder.rupees(x.amountMinor)} paid back'
                    : open,
                minor: x.amountMinor,
                done: x.settled,
              ),
          ],
        ),
        if (onWhatsApp case final whatsApp?) ...[
          const SizedBox(height: Space.md),
          TonalButton(
            key: const ValueKey('txn-split-whatsapp'),
            expand: true,
            onPressed: whatsApp,
            icon: Icons.chat_outlined,
            label: 'Split on WhatsApp',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.sm, Space.xs, 0),
            child: Text(
              whatsAppSaid ?? 'Sends a picture of the split, with a QR to pay you, to the chat you pick.',
              key: const ValueKey('txn-split-whatsapp-hint'),
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ),
        ],
      ],
    );
  }
}

class _ShareLine extends StatelessWidget {
  const _ShareLine({required this.name, required this.detail, required this.minor, this.done = false});
  final String name;
  final String detail;
  final int minor;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w500)),
                Text(detail, style: t.bodySmall?.copyWith(color: done ? c.positive : c.muted)),
              ],
            ),
          ),
          Amount(minor, style: t.bodyMedium?.copyWith(color: done ? c.muted : null)),
        ],
      ),
    );
  }
}

/// One linked message, on a raised tile inside the sheet.
class MessageTile extends StatelessWidget {
  const MessageTile(this.message, {super.key});
  final LinkedMessage message;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final m = message;
    final at = m.at;
    // The institution heads the tile; the sender's code goes in the meta line.
    final heading = m.institution ?? m.sender;
    final meta = [
      m.kind.label,
      if (m.institution != null && m.sender != m.institution) m.sender,
      if (at != null) shortDateTime(at),
      // "Entered by you" is already the kind.
      if (m.kind != MessageKind.manual) readerLabel(m.reader),
    ].join(' · ');
    final body = m.body;
    // The text names the amount: blurred like every Amount in privacy mode.
    final hidden = PrivacyMode.of(context)?.value ?? false;
    Widget text = body == null
        ? Text(
            // A hand entry's note is the payment's (F5), shown above.
            m.kind == MessageKind.manual ? 'Entered in the app.' : 'The message text is no longer stored.',
            style: t.bodySmall?.copyWith(color: c.muted, fontStyle: FontStyle.italic),
          )
        : SelectableText(body, style: t.bodyMedium?.copyWith(height: 1.4));
    if (body != null && hidden) {
      text = Semantics(
        label: 'Message hidden',
        child: ExcludeSemantics(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Text(body, style: t.bodyMedium?.copyWith(height: 1.4)),
          ),
        ),
      );
    }
    return Surface(
      level: SurfaceLevel.raised,
      radius: Radii.tile,
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(m.kind.icon, size: 18, color: c.accent),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(heading, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(meta, style: t.bodySmall?.copyWith(color: c.muted)),
          const SizedBox(height: Space.sm + 2),
          text,
        ],
      ),
    );
  }
}

/// Where a payment came from (tester feedback, wave 1): the message, with
/// the parts the app read marked in place (amount, payee, account) and a
/// key to the marks, and how it was read ("Read by your format.").
/// Privacy mode blurs the text, as in [MessageTile].
class SourceMessageCard extends StatelessWidget {
  const SourceMessageCard({super.key, required this.message, required this.txn});
  final LinkedMessage message;
  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final m = message;
    final body = m.body ?? '';
    final at = m.at;
    final meta = [
      ?m.institution,
      if (m.institution == null || m.sender != m.institution) m.sender,
      if (at != null) shortDateTime(at),
    ].join(' · ');
    final marks = readMarks(body, txn);
    final colors = {
      ReadField.amount: c.highlight(c.accent),
      ReadField.payee: c.highlight(CategoryColors.food),
      ReadField.account: c.highlight(CategoryColors.transport),
    };
    final base = t.bodyMedium?.copyWith(height: 1.45);
    final spans = <InlineSpan>[];
    var from = 0;
    for (final mark in marks) {
      spans.add(TextSpan(text: body.substring(from, mark.start)));
      spans.add(
        TextSpan(
          text: body.substring(mark.start, mark.end),
          style: TextStyle(backgroundColor: colors[mark.field], fontWeight: FontWeight.w600),
        ),
      );
      from = mark.end;
    }
    spans.add(TextSpan(text: body.substring(from)));
    final hidden = PrivacyMode.of(context)?.value ?? false;
    Widget text = SelectableText.rich(TextSpan(style: base, children: spans), key: const ValueKey('txn-source-text'));
    if (hidden) {
      text = Semantics(
        label: 'Message hidden',
        child: ExcludeSemantics(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
            child: Text(body, style: base),
          ),
        ),
      );
    }
    final found = {for (final mark in marks) mark.field};
    return Surface(
      key: const ValueKey('txn-source'),
      level: SurfaceLevel.raised,
      radius: Radii.tile,
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(m.kind.icon, size: Sizes.iconSmall, color: c.accent),
              const SizedBox(width: Space.sm),
              Expanded(child: Text(sourceTitle(m), style: t.titleSmall)),
            ],
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: Space.xxs),
            Text(meta, style: t.bodySmall?.copyWith(color: c.muted)),
          ],
          const SizedBox(height: Space.md),
          text,
          if (found.isNotEmpty && !hidden) ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.md,
              runSpacing: Space.xs,
              children: [
                for (final (field, label) in const [
                  (ReadField.amount, 'Amount'),
                  (ReadField.payee, 'Payee'),
                  (ReadField.account, 'Account'),
                ])
                  if (found.contains(field))
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: colors[field], borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(width: Space.xs),
                        Text(label, style: t.bodySmall?.copyWith(color: c.muted)),
                      ],
                    ),
              ],
            ),
          ],
          const SizedBox(height: Space.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  txn.verified || txn.source == TxnSource.rule ? Icons.verified_outlined : Icons.auto_awesome_outlined,
                  size: Sizes.iconSmall,
                  color: c.muted,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  howRead(txn.source, verified: txn.verified),
                  key: const ValueKey('txn-how-read'),
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Where a change's [_TxnSheetState._said] shows: under the rows, or under
/// "Something wrong?".
enum _SaidAt { rows, fix }

/// How "Name" names a payment ([_TxnSheetState._nameScope]).
enum _NameScope { payee, upi, payment, entry }

/// A change just made, said in the sheet: a tick, what it did and Undo
/// ([onUndo]; null: none).
class SaidLine extends StatelessWidget {
  const SaidLine(this.text, {super.key, this.onUndo});
  final String text;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      key: const ValueKey('txn-fix-said'),
      level: SurfaceLevel.raised,
      padding: EdgeInsets.fromLTRB(Space.md, Space.sm, onUndo == null ? Space.md : Space.xs, Space.sm),
      child: Row(
        children: [
          Icon(Icons.check_circle_outline, size: 18, color: c.accent),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: t.bodyMedium)),
          if (onUndo case final undo?) ...[
            const SizedBox(width: Space.xs),
            TextButton(key: const ValueKey('txn-said-undo'), onPressed: undo, child: const Text('Undo')),
          ],
        ],
      ),
    );
  }
}
