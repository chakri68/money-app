import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show PersonHandles, checkSplit, splitEqually;

import '../app/category_actions.dart' show CategoryForgetting;
import '../app/own_moves.dart';
import '../app/budgets.dart';
import '../app/card_bills.dart';
import '../app/categories.dart';
import '../app/entry_actions.dart';
import '../app/groups.dart';
import '../app/insights.dart' show AnomalyReason, MonthlyBudget, monthToDate, paymentsOf, personKey;
import '../app/money_source.dart';
import '../app/nudges/nudge.dart';
import '../app/paybacks.dart';
import '../app/payee.dart';
import '../app/payee_memory.dart';
import '../app/people.dart';
import '../app/kv.dart';
import '../app/prefs.dart';
import '../app/quick_labels.dart';
import '../app/reminders.dart';
import '../app/review_actions.dart';
import '../app/share.dart';
import '../app/split_actions.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
import '../app/unusual_charges.dart';
import 'sample_people.dart';
import 'sample_snapshot.dart';

/// Which state the preview shows (`?state=` in the preview URL).
enum SampleState { data, empty, loading, unavailable }

/// Sample data for the web preview. Its transactions' detail sheets show
/// made-up messages. Review items can be settled and undone, and payments
/// split, edited, settled and deleted, payments added, edited and deleted by
/// hand, and categories changed: the changes live in memory only
/// (until the preview reloads), and it notifies so the screens reload, as
/// the ledger source does.
class SampleMoneySource extends ChangeNotifier
    implements
        MoneySource,
        TxnDetailSource,
        ReviewActions,
        MessageReader,
        SplitActions,
        EntryActions,
        PayeeActions,
        BudgetActions,
        CardBillActions,
        GroupActions,
        MoveActions,
        CategoryForgetting {
  /// Budgets live in [prefs] (the preview's in-memory settings, as on the
  /// phone); without it, in this source only.
  SampleMoneySource([this.state = SampleState.data, this.prefs]) {
    // One payment entered by hand (cash, with a note), so its sheet shows
    // Edit and Delete.
    if (state == SampleState.data) {
      _entries['manual:1'] = (
        EntryInput(
          amountMinor: 4000,
          credit: false,
          at: DateTime(2026, 11, 24, 7, 50),
          payee: 'Chai stall',
          accountId: sampleCash,
          note: 'Two teas',
        ),
        false,
      );
      // Notes (F5): the entry's (its payment's note) and two on payments
      // read from messages; `?open=txn` shows the first.
      _notes.addAll(sampleNotes);
      _notes['entry-1'] = 'Two teas';
      // A usual amount the user confirmed for one sample payee, so the add
      // sheet's hint shows in the preview.
      _payees[PayeeRef.named('Zomato', credit: false)!] = const PayeeChoices(usualMinor: 45000);
      // Ravi owes and has a number (Remind offers WhatsApp); he was
      // reminded two days ago.
      _book.personWithPhone('98765 01234', name: 'Ravi').then((ravi) {
        _reminded.write(
          '${ReminderLog.prefix}${ravi.id}',
          '{"at":${DateTime(2026, 11, 22, 19).millisecondsSinceEpoch}}',
        );
      });
    }
  }
  final SampleState state;
  final Prefs? prefs;

  /// Budgets when there is no [prefs].
  var _budgets = const <MonthlyBudget>[];

  Future<List<MonthlyBudget>> _readBudgets() async => switch (prefs) {
    final p? => p.read(Prefs.budgets),
    null => _budgets,
  };

  @override
  Future<void> setBudget(Category? category, int? limitMinor) async {
    if (prefs case final p?) {
      await p.setBudget(category?.name, limitMinor);
    } else {
      _budgets = [
        for (final b in _budgets)
          if (b.category != category?.name) b,
        if (limitMinor != null) MonthlyBudget(category: category?.name, limitMinor: limitMinor),
      ];
    }
    notifyListeners();
  }

  /// The account the last payment added by hand named (Prefs on the phone).
  String? _lastEntryAccount;

  /// The accounts a payment entered by hand can name in the preview.
  static const sampleCash = 'acct:cash';
  static const sampleAccounts = [
    AccountChoice(sampleCash, 'Cash'),
    AccountChoice('acct:sample:2391', 'Card ••2391'),
    AccountChoice('acct:sample:2539', 'A/c ••2539'),
  ];

  /// Payments entered by hand, by entry id (`manual:<n>`), and whether each
  /// is deleted.
  final _entries = <String, (EntryInput, bool)>{};

  /// Categories the user chose for one payment (no payee), by transaction id.
  final _paymentChoices = <String, Category>{};

  /// The owner's notes on payments (F5), by transaction id.
  final _notes = <String, String>{};

  /// Sample notes on sample payments (synthetic).
  static const sampleNotes = {
    'sample-1': 'Dinner with Asha and Ravi before the movie',
    'sample-4': 'Monthly stock-up, with snacks for Saturday',
  };

  /// Payee memory: what the user chose per payee.
  final _payees = <PayeeRef, PayeeChoices>{};

  /// The user's decisions, by review item id.
  final _decisions = <String, Settlement>{};

  /// Splits saved or deleted (null) in the preview, by transaction id.
  final _splits = <String, TxnSplit?>{};

  /// People (F7) in memory: the sample's remembered names, and anyone added
  /// (from the sample contact too).
  late final _book = SamplePeople(sampleSnapshot().knownPeople, onChanged: notifyListeners);

  /// People from the preview's contact picker: always [sampleContact].
  @override
  late final People people = People(_book, const FixedContactPicker(sampleContact));

  /// When each person was last reminded (in memory).
  final _reminded = MemoryKeyValueStore();

  /// What the preview shared or opened (nothing leaves it).
  final sharer = MemoryTextSharer();

  /// Reminders in the preview: the owner's UPI id from [prefs] (made up),
  /// shared to nowhere ([MemoryTextSharer]).
  late final Reminders reminders = Reminders(
    prefs: prefs ?? Prefs(MemoryKeyValueStore()),
    log: ReminderLog(_reminded),
    sharer: sharer,
    now: () => sampleSnapshot().asOf,
    onSent: notifyListeners,
  );

  /// What auto-settle decided (T13), in memory: Asha's payment settled her
  /// Zomato part, Ravi's ₹200 paid part of his PVR part (applied by hand),
  /// and his ₹500 matched none of his parts (a suggestion).
  final _paybackStore = MemoryKeyValueStore();
  Future<void>? _paybacksSeeded;

  Future<void> _seedPaybacks() async {
    final ids = {for (final p in await _book.allPeople()) p.name: p.id};
    final at = sampleSnapshot().asOf;
    _paybackStore.entries.addAll(
      paybackStoreOf([
        PaybackRecord(
          creditId: samplePaybackSettled,
          state: PaybackState.settled,
          personId: ids['Asha']!,
          person: 'Asha',
          amountMinor: 30000,
          creditAt: DateTime(2026, 11, 20, 18, 20),
          parts: const [PaybackPart('sample-11', appliedMinor: 30000)],
          about: 'Zomato',
          auto: true,
          appliedAt: DateTime(2026, 11, 20, 18, 21),
          at: at,
        ),
        PaybackRecord(
          creditId: samplePaybackPart,
          state: PaybackState.settled,
          personId: ids['Ravi']!,
          person: 'Ravi',
          amountMinor: 20000,
          creditAt: sampleSnapshot().txns.firstWhere((t) => t.id == samplePaybackPart).at,
          parts: const [PaybackPart('sample-12', appliedMinor: 20000)],
          about: 'PVR Cinemas',
          appliedAt: DateTime(2026, 11, 19, 8, 31),
          at: at,
        ),
        PaybackRecord(
          creditId: samplePaybackSuggested,
          state: PaybackState.suggested,
          personId: ids['Ravi']!,
          person: 'Ravi',
          amountMinor: 50000,
          creditAt: DateTime(2026, 11, 23, 10, 5),
          at: at,
        ),
      ]).entries,
    );
  }

  /// Auto-settle in the preview: Undo and the suggestions' answers change
  /// the sample's splits in memory.
  @override
  late final Paybacks paybacks = Paybacks(
    splits: this,
    people: _book,
    log: PaybackLog(_paybackStore),
    groups: this,
    now: () => sampleSnapshot().asOf,
    onChanged: notifyListeners,
  );

  @override
  Future<MoneySnapshot> load() => switch (state) {
    SampleState.data => _readBudgets().then((b) async {
      await (_paybacksSeeded ??= _seedPaybacks());
      await (_groupsSeeded ??= _seedGroups());
      await (_labelsSeeded ??= _seedLabels());
      return _settled(
        sampleSnapshot(),
        b,
        await _people(),
        paybackMarks((await paybacks.log.all()).values),
        await _book.allPeople(),
        labels: await _labels.all(),
        quickLabels: await prefs?.read(Prefs.quickLabels) ?? QuickLabel.defaults,
      );
    }),
    SampleState.empty => Future.value(MoneySnapshot.empty(month: DateTime(2026, 11), trackedFrom: DateTime(2026, 11))),
    // Never loads: shows the loading card.
    SampleState.loading => Completer<MoneySnapshot>().future,
    SampleState.unavailable => Future.error(
      const MoneyUnavailable(
        'No ledger in this build',
        'This build does not read SMS, so it has no payments to show.',
        canRetry: false,
      ),
    ),
  };

  /// Everyone's id by name, and when each was last reminded.
  Future<(Map<String, int>, Map<int, DateTime>)> _people() async =>
      ({for (final p in await _book.allPeople()) personKey(p.name): p.id}, await ReminderLog(_reminded).all());

  /// [s] with the user's decisions applied: settled items leave review; "It's
  /// a payment" adds a transaction; "Not a payment" is listed as settled.
  MoneySnapshot _settled(
    MoneySnapshot s,
    List<MonthlyBudget> budgets,
    (Map<String, int>, Map<int, DateTime>) people,
    PaybackMarks marks,
    List<KnownPerson> everyone, {
    Map<String, PaymentLabel> labels = const {},
    List<QuickLabel> quickLabels = const [],
  }) {
    final items = {for (final i in s.review) i.id: i};
    final paid = [
      for (final MapEntry(:key, :value) in _decisions.entries)
        if (value.kind == SettleKind.payment && items[key] != null) _paymentTxn(key, items[key]!),
    ];
    final entries = [
      for (final MapEntry(:key, value: (input, deleted)) in _entries.entries)
        if (!deleted) _entryTxn(key, input),
    ];
    // A payment whose message the owner settled from its sheet (Not a
    // payment, Duplicate) leaves the lists, as on the ledger.
    // "Not a payment" for a payee hides its payments too (all, or from then
    // on), counted for Settings.
    final hiddenCounts = <PayeeRef, (String, int)>{};
    bool hidden(Txn t) {
      if (t.payeeRef case final p? when _payees[p]?.hides(t.at) ?? false) {
        final (name, n) = hiddenCounts[p] ?? (_payees[p]?.displayName ?? t.title, 0);
        hiddenCounts[p] = (name, n + 1);
        return true;
      }
      return switch (_decisions[sampleMessageId(t.id)]?.kind) {
        SettleKind.notPayment || SettleKind.sameAs => true,
        _ => false,
      };
    }
    final listed = [
      for (final t in [...paid, ...entries, ...s.txns.where((t) => !hidden(t))]..sort((a, b) => b.at.compareTo(a.at)))
        _chosen(_labelled(t.id != null && _splits.containsKey(t.id) ? t.withSplit(_splits[t.id]) : t, labels))
            .copyWith(
              note: () => _notes[t.id],
              payback: t.id == null ? null : marks.paidBack[t.id],
              unusual: () => unusualMarkOf(
                sampleUnusual[t.id],
                t.payeeRef == null ? null : _payees[t.payeeRef],
                amountMinor: t.amountMinor,
                paidAt: t.at,
              ),
            ),
    ];
    // The quick labels a person-like payment's sheet offers (T20).
    final txns = withLabelOptions(
      listed,
      quickLabels,
      stored: _payees,
      people: [for (final p in everyone) PersonHandles(p.id, phone: p.phone, vpas: p.vpas)],
      names: [for (final p in everyone) p.name],
      now: s.asOf,
    );
    // The sample month's figures plus what the preview added (payments
    // settled from review, entries by hand), by insights.
    final days = s.dailySpendMinor.length;
    final extra = monthToDate(
      paymentsOf([...paid, ...entries]),
      now: DateTime(s.month.year, s.month.month, days < 1 ? 1 : days, 23, 59, 59),
    );
    final daily = [for (final (i, d) in s.dailySpendMinor.indexed) d + (i < extra.daily.length ? extra.daily[i] : 0)];
    final orphans = [
      for (final p in sampleOrphanedSplits())
        if (!_splits.containsKey(p.txnId))
          p
        else if (_splits[p.txnId] case final split?)
          SplitPayment(txnId: p.txnId, title: p.title, at: p.at, orphaned: true, split: split),
    ];
    _txns = txns;
    final splitPayments = [...txns.map((t) => t.splitPayment).nonNulls, ...orphans];
    final groups = _groupViews(splitPayments, {for (final p in everyone) p.id: p.name});
    final names = {...s.knownPeople, ..._book.names};
    for (final split in _splits.values.nonNulls) {
      for (final x in split.shares) {
        if (!names.any((n) => n.toLowerCase() == x.name.toLowerCase())) names.add(x.name);
      }
    }
    return MoneySnapshot(
      hiddenPayees: [
        for (final MapEntry(key: ref, value: (name, n)) in hiddenCounts.entries)
          HiddenPayee(ref, name, all: _payees[ref]!.hiddenAll, from: _payees[ref]!.hiddenFrom, count: n),
      ],
      month: s.month,
      spentMinor: s.spentMinor + extra.spentMinor,
      spentLastMonthMinor: s.spentLastMonthMinor,
      incomeMinor: s.incomeMinor + extra.incomeMinor,
      dailySpendMinor: daily,
      upcoming: s.upcoming,
      coverage: s.coverage,
      people: balancesOf(splitPayments, ids: people.$1, remindedAt: people.$2, paybacks: marks, groups: groups),
      groups: groups,
      knownPeople: names.toList(),
      txns: txns,
      review: [
        for (final i in s.review)
          if (!_decisions.containsKey(i.id)) i,
      ],
      settled: [
        for (final i in s.review)
          if (_decisions[i.id]?.kind == SettleKind.notPayment)
            SettledItem(
              id: i.id!,
              title: i.title,
              detail: 'You said this is not a payment.',
              amountMinor: i.amountMinor,
            ),
      ],
      trackedFrom: s.trackedFrom,
      accounts: sampleAccounts,
      payeeChoices: Map.unmodifiable(_payees),
      lastEntryAccount: _lastEntryAccount,
      budgets: budgets,
      recurrences: s.recurrences,
      recurrencesSaved: s.recurrencesSaved,
      cardBills: [for (final b in s.cardBills) b.withMark(_billMarks[b.key] ?? b.markedPaidAt)],
      asOf: s.asOf,
    );
  }

  /// [t] with the category the user chose for it (or its payee: a
  /// labelled payment's label, else the UPI id's remembered one, T20).
  Txn _chosen(Txn t) {
    final payee = t.payeeRef;
    final own = payee == null ? null : _payees[payee];
    final (category, chosen) = shownCategory(
      forPayment: t.id == null ? null : _paymentChoices[t.id],
      payee: own?.category != null ? own : switch (t.label?.payee) {
        final p? => _payees[p],
        null => own,
      },
      text: null,
      credit: t.credit,
    );
    // A name the owner gave the payee (Rename) over the sample's.
    final given = own?.displayName?.trim();
    final named = given == null || given.isEmpty || t.label != null ? t : t.copyWith(title: given);
    return chosen ? named.copyWith(category: category, categoryChosen: true) : named;
  }

  /// [t] as its quick label names it, if it has one (the loader's rule).
  Txn _labelled(Txn t, Map<String, PaymentLabel> labels) {
    final l = labelFor(
      record: labels[t.id],
      amountMinor: t.amountMinor,
      paidAt: t.at,
      payee: upiPayeeOf(t),
      stored: upiPayeeOf(t) == null ? null : _payees[upiPayeeOf(t)],
      byHand: t.entry != null,
    );
    return l == null ? t : t.labelledAs(l);
  }

  // Quick labels (T20), in memory: one sample payment labelled Auto.

  final _labels = PaymentLabels(MemoryKeyValueStore());
  Future<void>? _labelsSeeded;

  Future<void> _seedLabels() async {
    final t = sampleSnapshot().txns.firstWhere((t) => t.id == sampleLabelled);
    await _labels.save(
      PaymentLabel(
        txnId: sampleLabelled,
        name: 'Auto',
        category: Category.transport,
        at: t.at.add(const Duration(minutes: 2)),
        paidAt: t.at,
        amountMinor: t.amountMinor,
      ),
    );
    _paymentChoices[sampleLabelled] = Category.transport;
  }

  @override
  Future<Undo> labelPayment(Txn txn, QuickLabel label) async {
    await applyLabel(_SampleLabelWrites(this), _labels, txn, label, now: sampleSnapshot().asOf);
    notifyListeners();
    return () => unlabelPayment(txn);
  }

  @override
  Future<Undo> namePayments(List<(Txn, String?)> names) async {
    final undo = await applyNames(_labels, names, now: sampleSnapshot().asOf);
    notifyListeners();
    return () async {
      await undo();
      notifyListeners();
    };
  }

  @override
  Future<void> unlabelPayment(Txn txn) async {
    await removeLabel(_SampleLabelWrites(this), _labels, txn);
    notifyListeners();
  }

  static Txn _entryTxn(String id, EntryInput i) {
    final name = displayPayee(i.payee, merchant: i.payee);
    return Txn(
      id: 'entry-${id.substring('manual:'.length)}',
      at: i.at,
      title: name ?? (i.credit ? 'Money received' : 'Payment'),
      payee: i.payee,
      amountMinor: i.amountMinor,
      credit: i.credit,
      category: categoryOf(i.payee, credit: i.credit),
      account: sampleAccounts.where((a) => a.id == i.accountId).firstOrNull?.label,
      source: TxnSource.manual,
      verified: false,
      entry: TxnEntry(id: id, payee: i.payee, accountId: i.accountId),
      named: name != null,
      payeeRef: PayeeRef.entered(i.payee, credit: i.credit),
    );
  }

  @override
  Future<EntrySaved> addEntry(EntryInput input) async {
    final id = 'manual:${_entries.length + 1}';
    _entries[id] = (input, false);
    _noteEntry(id, input);
    _remember(input, id);
    _lastEntryAccount = input.accountId;
    notifyListeners();
    return EntrySaved(id);
  }

  @override
  Future<EntrySaved> editEntry(String entryId, EntryInput input) async {
    if (!_entries.containsKey(entryId)) throw StateError('no such entry');
    _entries[entryId] = (input, false);
    _noteEntry(entryId, input);
    _remember(input, entryId);
    notifyListeners();
    return EntrySaved(entryId);
  }

  // Sample entries are never merged with a message.
  @override
  Future<List<String>> notSamePayment(String entryId) async => const [];

  @override
  Future<void> samePayment(String entryId, String txnId, {List<String> restore = const []}) async {}

  void _remember(EntryInput input, String id) {
    final category = input.category;
    if (category == null) return;
    final t = _entryTxn(id, input);
    if (t.payeeRef case final payee?) {
      _paymentChoices.remove(t.id);
      _update(payee, (c) => _with(c, category: () => category));
    } else {
      _paymentChoices[t.id!] = category;
    }
  }

  @override
  Future<void> deleteEntry(String entryId) async {
    final e = _entries[entryId];
    if (e == null) throw StateError('no such entry');
    _entries[entryId] = (e.$1, true);
    notifyListeners();
  }

  @override
  Future<void> restoreEntry(String entryId) async {
    final e = _entries[entryId];
    if (e == null) throw StateError('no such entry');
    _entries[entryId] = (e.$1, false);
    notifyListeners();
  }

  /// An entry's note is its payment's (F5), as the ledger keeps it.
  void _noteEntry(String entryId, EntryInput input) {
    final txnId = 'entry-${entryId.substring('manual:'.length)}';
    if (input.note?.trim() case final note? when note.isNotEmpty) {
      _notes[txnId] = note;
    } else {
      _notes.remove(txnId);
    }
  }

  @override
  Future<void> setPaymentNote(String txnId, String? note, {bool restoring = false}) async {
    final text = note?.trim();
    // As the ledger: the limit is on what is typed, a longer stored note
    // can be kept or shortened.
    final before = _notes[txnId]?.runes.length ?? 0;
    if (!restoring && text != null && text.runes.length > maxNoteLength && text.runes.length > before) {
      throw ArgumentError.value('(too long)', 'note');
    }
    if (text == null || text.isEmpty) {
      _notes.remove(txnId);
    } else {
      _notes[txnId] = text;
    }
    notifyListeners();
  }

  @override
  Future<Undo> forgetCategory(Category category) async {
    final payments = {
      for (final MapEntry(:key, :value) in _paymentChoices.entries)
        if (value == category) key: value,
    };
    final payees = {
      for (final MapEntry(:key, :value) in _payees.entries)
        if (value.category == category) key: value.category,
    };
    for (final k in payments.keys) {
      _paymentChoices.remove(k);
    }
    for (final k in payees.keys) {
      _payees[k] = _with(_payees[k]!, category: () => null);
    }
    notifyListeners();
    return () async {
      for (final MapEntry(:key, :value) in payments.entries) {
        _paymentChoices.putIfAbsent(key, () => value);
      }
      for (final MapEntry(:key, :value) in payees.entries) {
        if (_payees[key]?.category == null) _payees[key] = _with(_payees[key] ?? PayeeChoices.none, category: () => value);
      }
      notifyListeners();
    };
  }

  @override
  Future<Undo> choosePaymentCategories(Map<String, Category?> choices) async {
    final before = {for (final id in choices.keys) id: _paymentChoices[id]};
    void set(Map<String, Category?> m) {
      for (final MapEntry(:key, :value) in m.entries) {
        if (value == null) {
          _paymentChoices.remove(key);
        } else {
          _paymentChoices[key] = value;
        }
      }
      notifyListeners();
    }

    set(choices);
    return () async => set(before);
  }

  @override
  Future<void> choosePaymentCategory(String txnId, Category? category) async {
    if (category == null) {
      _paymentChoices.remove(txnId);
    } else {
      _paymentChoices[txnId] = category;
    }
    notifyListeners();
  }

  // Payee memory, in memory (found by name only; the ledger also finds a
  // renamed payee by its raw counterparty).

  @override
  Future<Undo> chooseCategory(PayeeRef payee, Category? category, {Txn? on}) async {
    final before = _payees[payee]?.category;
    final id = on?.id;
    final own = id == null ? null : _paymentChoices.remove(id);
    _update(payee, (c) => _with(c, category: () => category));
    return () async {
      if (id != null && own != null) _paymentChoices[id] = own;
      _update(payee, (c) => _with(c, category: () => before));
    };
  }

  @override
  Future<void> setUsualAmount(PayeeRef payee, int? amountMinor) async {
    if (amountMinor != null && amountMinor <= 0) throw ArgumentError.value(amountMinor, 'amountMinor');
    _update(payee, (c) => _with(c, usualMinor: () => amountMinor));
  }

  @override
  Future<void> rename(PayeeRef payee, String? name) async {
    final n = name?.trim();
    _update(payee, (c) => _with(c, displayName: () => n == null || n.isEmpty ? null : n));
  }

  @override
  Future<void> markAsked(PayeeRef payee) async => _update(payee, (c) => _with(c, askedCategoryAt: DateTime.now));

  @override
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine, int? amountMinor}) async => _update(
    payee,
    (c) => _with(
      c,
      fine: fine ? {...c.fine, reason} : ({...c.fine}..remove(reason)),
      fineUpTo: {
        for (final e in c.fineUpTo.entries)
          if (e.key != reason) e.key: e.value,
        if (fine && amountMinor != null) reason: amountMinor,
      },
    ),
  );

  /// "This is fine" in the preview: payee memory in memory (no alert to
  /// take back).
  @override
  Future<Undo> markUnusualFine(Txn txn) async {
    final (payee, mark) = (txn.payeeRef, txn.unusual);
    if (payee == null || mark == null) return () async {};
    final before = _payees[payee] ?? PayeeChoices.none;
    await acceptUnusual(this, payee, mark.reasons, txn.amountMinor, current: before);
    return () => restoreUnusual(this, payee, mark.reasons, before);
  }

  /// Bills marked paid by hand (by `CardBillView.key`), in memory.
  final _billMarks = <String, DateTime>{};

  @override
  Future<void> setBillPaid(String card, DateTime dueOn, {required bool paid}) async {
    final key = billTagOf(card, dueOn).substring(billTagPrefix.length);
    if (paid) {
      _billMarks[key] = DateTime.now();
    } else {
      _billMarks.remove(key);
    }
    notifyListeners();
  }

  @override
  Future<Undo> hidePayee(PayeeRef payee, {bool all = true, bool hide = true}) async {
    final before = _payees[payee] ?? PayeeChoices.none;
    _update(
      payee,
      (c) => _with(c, hiddenAll: hide && all, hiddenFrom: () => hide && !all ? sampleSnapshot().asOf : null),
    );
    return () async => _update(payee, (c) => _with(c, hiddenAll: before.hiddenAll, hiddenFrom: () => before.hiddenFrom));
  }

  @override
  Future<void> setNotSubscription(PayeeRef payee, {required bool not}) async =>
      _update(payee, (c) => _with(c, notSubscriptionAt: () => not ? DateTime.now() : null));

  void _update(PayeeRef payee, PayeeChoices Function(PayeeChoices) change) {
    _payees[payee] = change(_payees[payee] ?? PayeeChoices.none);
    notifyListeners();
  }

  static PayeeChoices _with(
    PayeeChoices c, {
    Category? Function()? category,
    int? Function()? usualMinor,
    String? Function()? displayName,
    DateTime? Function()? askedCategoryAt,
    Set<AnomalyReason>? fine,
    Map<AnomalyReason, int>? fineUpTo,
    DateTime? Function()? notSubscriptionAt,
    bool? hiddenAll,
    DateTime? Function()? hiddenFrom,
  }) => PayeeChoices(
    category: category == null ? c.category : category(),
    usualMinor: usualMinor == null ? c.usualMinor : usualMinor(),
    displayName: displayName == null ? c.displayName : displayName(),
    askedCategoryAt: askedCategoryAt == null ? c.askedCategoryAt : askedCategoryAt(),
    fine: fine ?? c.fine,
    fineUpTo: fineUpTo ?? c.fineUpTo,
    notSubscriptionAt: notSubscriptionAt == null ? c.notSubscriptionAt : notSubscriptionAt(),
    hiddenAll: hiddenAll ?? c.hiddenAll,
    hiddenFrom: hiddenFrom == null ? c.hiddenFrom : hiddenFrom(),
  );

  static Txn _paymentTxn(String itemId, ReviewItem item) => Txn(
    id: 'decided-$itemId',
    at: DateTime(2026, 11, 24, 20),
    title: item.title,
    amountMinor: item.amountMinor ?? 0,
    category: Category.other,
    source: TxnSource.parser,
    verified: false,
  );

  @override
  Future<TxnDetail> detail(String txnId) async {
    if (txnId.startsWith('entry-')) {
      final id = 'manual:${txnId.substring('entry-'.length)}';
      final input = _entries[id]?.$1;
      return TxnDetail(
        messages: [
          if (input != null)
            LinkedMessage(
              at: input.at,
              sender: 'You',
              kind: MessageKind.manual,
              reader: TxnSource.manual,
              // Its note is the payment's (F5), on the sheet.
            ),
        ],
      );
    }
    if (txnId.startsWith('decided-')) {
      final id = txnId.substring('decided-'.length);
      return TxnDetail(
        decisions: [TxnDecision(messageId: id, kind: SettleKind.payment)],
      );
    }
    final txn = sampleSnapshot().txns.where((t) => t.id == txnId).firstOrNull;
    if (txn == null) return const TxnDetail();
    final base = sampleDetail(txn);
    return TxnDetail(
      messages: base.messages,
      decisions: [
        for (final MapEntry(:key, :value) in _decisions.entries)
          if (value == Settlement.sameAs(txnId)) TxnDecision(messageId: key, kind: SettleKind.sameAs),
      ],
    );
  }

  @override
  Future<LinkedMessage?> message(String messageId) async => sampleReviewMessage(messageId);

  @override
  Future<void> settle(String messageId, Settlement settlement) async {
    _decisions[messageId] = settlement;
    notifyListeners();
  }

  @override
  Future<void> undo(String messageId) async {
    _decisions.remove(messageId);
    notifyListeners();
  }

  /// Moves (F4h): the owner's word, in memory only. The sample data has
  /// none of its own; the preview's move questions are `?review=moves`.
  final moveDecisions = <(String, String), bool>{};

  @override
  Future<void> pairMove(String debitTxnId, String creditTxnId) async {
    moveDecisions[(debitTxnId, creditTxnId)] = true;
    notifyListeners();
  }

  @override
  Future<void> notMove(String debitTxnId, List<String> creditTxnIds) async {
    for (final c in creditTxnIds) {
      moveDecisions[(debitTxnId, c)] = false;
    }
    notifyListeners();
  }

  @override
  Future<void> forgetMove(String debitTxnId, String creditTxnId) async {
    moveDecisions.remove((debitTxnId, creditTxnId));
    notifyListeners();
  }

  @override
  /// Keeps what was paid of each person's share, capped at their new
  /// amount (as the ledger does); then friends' payments follow
  /// ([Paybacks.splitSaved]).
  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    checkSplit(split.totalMinor, split.parts);
    final before = _current(txnId);
    bool same(SplitShare a, SplitShare b) =>
        a.personId != null && b.personId != null ? a.personId == b.personId : personKey(a.name) == personKey(b.name);
    final paidBefore = <int, int>{};
    _splits[txnId] = TxnSplit(
      totalMinor: split.totalMinor,
      method: split.method,
      yourMinor: split.yourMinor,
      yourWeight: split.yourWeight,
      groupId: split.groupId,
      shares: [
        for (final x in split.shares)
          switch (before?.shares.where((b) => same(b, x)).firstOrNull) {
            final b? => SplitShare(
              x.name,
              x.amountMinor,
              weight: x.weight,
              paidMinor: b.paidMinor.clamp(0, x.amountMinor),
              personId: x.personId ?? b.personId,
            ),
            null => x,
          },
      ],
    );
    final ids = {for (final p in await _book.allPeople()) personKey(p.name): p.id};
    for (final b in before?.shares ?? const <SplitShare>[]) {
      if (b.personId ?? ids[personKey(b.name)] case final id?) paidBefore[id] = b.paidMinor;
    }
    notifyListeners();
    await paybacks.splitSaved(txnId, paidBefore: paidBefore);
  }

  /// The split of [txnId] now, if any.
  TxnSplit? _current(String txnId) => _splits.containsKey(txnId)
      ? _splits[txnId]
      : (sampleSnapshot().txns.where((t) => t.id == txnId).firstOrNull?.split ??
            sampleOrphanedSplits().where((p) => p.txnId == txnId).firstOrNull?.split);

  @override
  Future<void> deleteSplit(String txnId) async {
    _splits[txnId] = null;
    notifyListeners();
  }

  @override
  Future<void> settleShare(String txnId, String person, {required bool settled, int? personId}) async {
    _writeShare(txnId, person, personId, (x) => settled ? x.amountMinor : 0);
  }

  @override
  Future<ShareChange> payShare(
    String txnId,
    String person,
    int deltaMinor, {
    int? personId,
    int? expectedPaid,
    DateTime? at,
  }) async {
    final x = _share(txnId, person, personId).$2;
    final key = _stampKey(txnId, x);
    if (expectedPaid != null && x.paidMinor != expectedPaid) {
      return ShareChange(
        appliedMinor: 0,
        paidMinor: x.paidMinor,
        amountMinor: x.amountMinor,
        changed: false,
        settledAt: _settledAt[key],
      );
    }
    final paid = (x.paidMinor + deltaMinor).clamp(0, x.amountMinor);
    if (deltaMinor != 0) _writeShare(txnId, person, personId, (_) => paid, at: at);
    return ShareChange(
      appliedMinor: paid - x.paidMinor,
      paidMinor: paid,
      amountMinor: x.amountMinor,
      settledAt: _settledAt[key],
    );
  }

  // --- Groups and trips (T14), in memory ----------------------------------

  /// The groups feature in the preview: pay links and shared summaries go
  /// to [sharer] (nowhere).
  @override
  late final Groups groups = Groups(
    actions: this,
    splits: this,
    reminders: reminders,
    payLinks: sharer,
    sharer: sharer,
    now: () => sampleSnapshot().asOf,
  );

  final _groups = <int, _SampleGroup>{};

  /// Group entries outside the ledger by id (`entry:<n>`); their parts are
  /// in [_splits] under the same id.
  final _groupEntries = <String, _SampleEntry>{};
  var _nextGroup = 1;
  var _nextEntry = 1;
  Future<void>? _groupsSeeded;

  /// The transactions last loaded (what "Add payments" adds from).
  var _txns = const <Txn>[];

  /// A trip (made up), with people of its own so the other samples keep
  /// their figures: the owner paid Blue Tokai and Zepto (Arjun paid ₹100
  /// of his part back), split four ways; Neha paid the villa and Zoya the
  /// scooters.
  Future<void> _seedGroups() async {
    final members = [
      for (final n in ['Neha', 'Arjun', 'Zoya']) await _book.personNamed(n),
    ];
    final ids = [for (final m in members) m.id];
    final names = {for (final m in members) m.id: m.name};
    final trip = _nextGroup++;
    _groups[trip] = _SampleGroup(
      'Goa trip',
      startsOn: DateTime(2026, 11, 20),
      endsOn: DateTime(2026, 11, 24),
      members: ids,
    );
    TxnSplit equal(int total, {Map<int, int> paid = const {}}) {
      final parts = splitEqually(total, ids.length);
      return TxnSplit(
        totalMinor: total,
        method: SplitMethod.equal,
        yourMinor: parts.yourMinor,
        shares: [
          for (final (i, p) in ids.indexed)
            SplitShare(names[p]!, parts.othersMinor[i], paidMinor: paid[p] ?? 0, personId: p),
        ],
        groupId: trip,
      );
    }

    final txns = {for (final t in sampleSnapshot().txns) t.id: t};
    _splits['sample-3'] = equal(txns['sample-3']!.amountMinor);
    _splits['sample-4'] = equal(txns['sample-4']!.amountMinor, paid: {ids[1]: 10000});
    void expense(String title, DateTime at, int total, int paidBy) {
      final id = 'entry:${_nextEntry++}';
      _groupEntries[id] = _SampleEntry(trip, GroupEntryKind.expense, title, at, paidBy);
      _splits[id] = equal(total);
    }

    expense('Villa, two nights', DateTime(2026, 11, 21, 12), 180000, ids[0]);
    expense('Scooter rental', DateTime(2026, 11, 22, 9, 30), 60000, ids[2]);
  }

  List<GroupView> _groupViews(List<SplitPayment> payments, Map<int, String> names) => [
    for (final MapEntry(key: id, value: g) in _groups.entries.toList().reversed)
      GroupView(
        id: id,
        name: g.name,
        startsOn: g.startsOn,
        endsOn: g.endsOn,
        archived: g.archived,
        members: [
          for (final m in g.members)
            if (names[m] case final n?) GroupMember(m, n),
        ],
        entries: [
          for (final p in payments)
            if (p.split.groupId == id)
              GroupEntry(
                id: p.txnId,
                kind: GroupEntryKind.payment,
                title: p.title,
                at: p.at ?? DateTime(0),
                split: p.split,
                credit: p.credit,
                orphaned: p.orphaned,
              ),
          for (final MapEntry(key: eid, value: e) in _groupEntries.entries)
            if (e.groupId == id && _splits[eid] != null)
              GroupEntry(
                id: eid,
                kind: e.kind,
                title: e.title,
                at: e.at,
                split: _splits[eid]!,
                paidBy: e.paidBy == null ? null : GroupMember(e.paidBy!, names[e.paidBy] ?? ''),
              ),
        ]..sort((a, b) => b.at.compareTo(a.at)),
      ),
  ];

  _SampleGroup _group(int id) => _groups[id] ?? (throw StateError('no such group'));

  _SampleGroup _open(int id) {
    final g = _group(id);
    if (g.archived) throw const GroupProblem(GroupProblemKind.archived);
    return g;
  }

  @override
  Future<List<GroupView>> openGroups() async {
    final names = {for (final p in await _book.allPeople()) p.id: p.name};
    return [
      for (final MapEntry(key: id, value: g) in _groups.entries)
        if (!g.archived)
          GroupView(
            id: id,
            name: g.name,
            members: [
              for (final m in g.members)
                if (names[m] case final n?) GroupMember(m, n),
            ],
          ),
    ];
  }

  @override
  Future<int> createGroup(GroupInput input) async {
    final name = input.name.trim();
    if (name.isEmpty) throw ArgumentError.value(input.name, 'name');
    final id = _nextGroup++;
    _groups[id] = _SampleGroup(name, startsOn: input.startsOn, endsOn: input.endsOn, members: [...input.memberIds]);
    notifyListeners();
    return id;
  }

  @override
  Future<void> updateGroup(int id, GroupInput input) async {
    _group(id)
      ..name = input.name.trim()
      ..startsOn = input.startsOn
      ..endsOn = input.endsOn;
    notifyListeners();
  }

  @override
  Future<void> addMember(int groupId, int personId) async {
    final g = _group(groupId);
    if (!g.members.contains(personId)) g.members.add(personId);
    notifyListeners();
  }

  @override
  Future<void> removeMember(int groupId, int personId) async {
    final g = _group(groupId);
    final busy = [
      for (final MapEntry(key: id, value: split) in _splits.entries)
        if (split != null &&
            split.groupId == groupId &&
            (split.shares.any((x) => x.personId == personId) || _groupEntries[id]?.paidBy == personId))
          id,
    ];
    if (busy.isNotEmpty) throw const GroupProblem(GroupProblemKind.memberHasEntries);
    g.members.remove(personId);
    notifyListeners();
  }

  @override
  Future<void> setArchived(int groupId, {required bool archived}) async {
    _group(groupId).archived = archived;
    notifyListeners();
  }

  @override
  Future<void> deleteGroup(int groupId) async {
    _group(groupId);
    if (_splits.values.any((x) => x?.groupId == groupId)) throw const GroupProblem(GroupProblemKind.notEmpty);
    _groups.remove(groupId);
    notifyListeners();
  }

  @override
  Future<int> addPayments(int groupId, List<String> txnIds) async {
    final g = _open(groupId);
    final names = {for (final p in await _book.allPeople()) p.id: p.name};
    var added = 0;
    for (final id in {...txnIds}) {
      final current = _current(id);
      if (current?.groupId == groupId) continue;
      if (current?.groupId != null) throw const GroupProblem(GroupProblemKind.inAnotherGroup);
      if (current != null) {
        _splits[id] = current.inGroup(groupId);
      } else {
        final t = _txns.where((t) => t.id == id).firstOrNull ?? (throw StateError('no such payment'));
        if (g.members.isEmpty) throw const GroupProblem(GroupProblemKind.noMembers);
        final parts = splitEqually(t.amountMinor, g.members.length);
        _splits[id] = TxnSplit(
          totalMinor: t.amountMinor,
          method: SplitMethod.equal,
          yourMinor: parts.yourMinor,
          shares: [
            for (final (i, m) in g.members.indexed) SplitShare(names[m] ?? '', parts.othersMinor[i], personId: m),
          ],
          groupId: groupId,
        );
      }
      added++;
    }
    notifyListeners();
    return added;
  }

  @override
  Future<void> moveSplit(String txnId, int? groupId) async {
    final current = _current(txnId) ?? (throw StateError('not split'));
    if (groupId != null) _open(groupId);
    _splits[txnId] = current.inGroup(groupId);
    notifyListeners();
  }

  @override
  Future<String> saveExpense(int groupId, ExpenseDraft draft, {String? entryId}) async {
    final g = _open(groupId);
    if (!g.members.contains(draft.paidBy) || !draft.shares.every((x) => g.members.contains(x.personId))) {
      throw const GroupProblem(GroupProblemKind.notMember);
    }
    checkSplit(draft.totalMinor, SplitParts(draft.yourMinor, [for (final x in draft.shares) x.amountMinor]));
    final id = entryId ?? 'entry:${_nextEntry++}';
    final before = _splits[id];
    _groupEntries[id] = _SampleEntry(groupId, GroupEntryKind.expense, draft.title.trim(), draft.at, draft.paidBy);
    _splits[id] = TxnSplit(
      totalMinor: draft.totalMinor,
      method: SplitMethod.amounts,
      yourMinor: draft.yourMinor,
      shares: [
        for (final x in draft.shares)
          switch (before?.shares.where((b) => b.personId == x.personId).firstOrNull) {
            final b? => SplitShare(
              x.name,
              x.amountMinor,
              paidMinor: b.paidMinor.clamp(0, x.amountMinor),
              personId: x.personId,
            ),
            null => x,
          },
      ],
      groupId: groupId,
    );
    notifyListeners();
    return id;
  }

  @override
  Future<String> recordSettlement(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    String? entryId,
  }) async {
    if (entryId != null && _groupEntries.containsKey(entryId)) return entryId;
    _open(groupId);
    if (amountMinor <= 0 || from == to) throw ArgumentError('not a settle-up');
    final g = _group(groupId);
    if (![?from, ?to].every(g.members.contains)) throw const GroupProblem(GroupProblemKind.notMember);
    final names = {for (final p in await _book.allPeople()) p.id: p.name};
    final id = entryId ?? 'entry:${_nextEntry++}';
    _groupEntries[id] = _SampleEntry(groupId, GroupEntryKind.settlement, 'Settled up', at, from);
    _splits[id] = TxnSplit(
      totalMinor: amountMinor,
      method: SplitMethod.amounts,
      yourMinor: to == null ? amountMinor : 0,
      shares: [if (to != null) SplitShare(names[to] ?? '', amountMinor, personId: to)],
      groupId: groupId,
    );
    notifyListeners();
    return id;
  }

  /// As the ledger: the parts that are still what was read are paid, the
  /// rest is a settle-up (checked first, so nothing is half done).
  @override
  Future<SettledLine> settleLine(
    int groupId, {
    int? from,
    int? to,
    required int amountMinor,
    required DateTime at,
    List<PartPay> parts = const [],
  }) async {
    _open(groupId);
    if (amountMinor <= 0 || from == to) throw ArgumentError('not a settle-up');
    final applied = <({String txnId, int personId, int appliedMinor, int paidAfter})>[];
    for (final p in parts) {
      final x = _share(p.txnId, '', p.personId).$2;
      if (x.paidMinor != p.expectedPaid) continue;
      final after = (x.paidMinor + p.deltaMinor).clamp(0, x.amountMinor).toInt();
      if (after == x.paidMinor) continue;
      _writeShare(p.txnId, '', p.personId, (_) => after, at: at);
      applied.add((txnId: p.txnId, personId: p.personId, appliedMinor: after - x.paidMinor, paidAfter: after));
    }
    final rest = amountMinor - applied.fold<int>(0, (a, p) => a + p.appliedMinor);
    final entry = rest > 0 ? await recordSettlement(groupId, from: from, to: to, amountMinor: rest, at: at) : null;
    notifyListeners();
    return SettledLine(parts: applied, entryId: entry, entryMinor: rest, amountMinor: amountMinor);
  }

  @override
  Future<int> undoSettle(SettledLine settled) async {
    var reverted = 0;
    for (final p in settled.parts) {
      final x = _share(p.txnId, '', p.personId).$2;
      if (x.paidMinor != p.paidAfter) continue;
      final after = (x.paidMinor - p.appliedMinor).clamp(0, x.amountMinor).toInt();
      _writeShare(p.txnId, '', p.personId, (_) => after);
      reverted += x.paidMinor - after;
    }
    if (settled.entryId case final id? when _groupEntries.containsKey(id)) {
      reverted += _splits[id]?.totalMinor ?? 0;
      await deleteGroupEntry(id);
    }
    notifyListeners();
    return reverted;
  }

  @override
  Future<bool> deleteGroupEntry(String entryId) async {
    final had = _groupEntries.remove(entryId) != null;
    _splits.remove(entryId);
    notifyListeners();
    return had;
  }

  /// When each share was settled (as storage keeps `settled_at`), by
  /// [_stampKey].
  final _settledAt = <String, DateTime>{};
  String _stampKey(String txnId, SplitShare x) => '$txnId|${x.personId ?? personKey(x.name)}';

  /// The split of [txnId] now and [person]'s share in it.
  (TxnSplit, SplitShare) _share(String txnId, String person, int? personId) {
    final current = _current(txnId);
    final share = current?.shares.where((x) => _isShare(x, person, personId)).firstOrNull;
    if (current == null || share == null) throw StateError('no such share');
    return (current, share);
  }

  bool _isShare(SplitShare x, String person, int? personId) =>
      personId != null && x.personId != null ? x.personId == personId : personKey(x.name) == personKey(person);

  /// [person]'s share of [txnId] with what [paid] says is paid of it.
  void _writeShare(String txnId, String person, int? personId, int Function(SplitShare) paid, {DateTime? at}) {
    final (current, share) = _share(txnId, person, personId);
    final key = _stampKey(txnId, share);
    if (paid(share) >= share.amountMinor) {
      _settledAt[key] ??= at ?? sampleSnapshot().asOf;
    } else {
      _settledAt.remove(key);
    }
    _splits[txnId] = TxnSplit(
      totalMinor: current.totalMinor,
      method: current.method,
      yourMinor: current.yourMinor,
      yourWeight: current.yourWeight,
      groupId: current.groupId,
      shares: [
        for (final x in current.shares)
          _isShare(x, person, personId)
              ? SplitShare(x.name, x.amountMinor, weight: x.weight, paidMinor: paid(x), personId: x.personId)
              : x,
      ],
    );
    notifyListeners();
  }
}

/// The preview's budgets as stored settings (`?budget=`): a monthly total
/// and two categories, on track (default); the total overspent (`over`); or
/// none (`none`). Made-up figures.
Map<String, String> sampleBudgets(String? variant) {
  if (variant == 'none') return const {};
  final budgets = [
    MonthlyBudget(limitMinor: variant == 'over' ? 2200000 : 3200000),
    MonthlyBudget(category: Category.food.name, limitMinor: 200000),
    MonthlyBudget(category: Category.groceries.name, limitMinor: 400000),
  ];
  return {Prefs.budgets.key: Prefs.budgets.encode(budgets)!};
}

/// The preview's spending summary as stored settings (`?digest=`): weekly
/// on Sunday at 21:00 (`weekly`), off (`off`), else the default (daily).
Map<String, String> sampleDigest(String? variant) => switch (variant) {
  'weekly' => {Prefs.digest.key: Prefs.digest.encode(const DigestSchedule(cadence: DigestCadence.weekly))!},
  'off' => {Prefs.nudgeOn(NudgeKind.digest).key: Prefs.nudgeOn(NudgeKind.digest).encode(false)!},
  _ => const {},
};

/// A group in the preview (in memory).
class _SampleGroup {
  _SampleGroup(this.name, {this.startsOn, this.endsOn, required this.members});
  String name;
  DateTime? startsOn;
  DateTime? endsOn;
  final List<int> members;
  bool archived = false;
}

/// A group entry outside the ledger in the preview: what it is, and who
/// paid (null: the owner).
class _SampleEntry {
  const _SampleEntry(this.groupId, this.kind, this.title, this.at, this.paidBy);
  final int groupId;
  final GroupEntryKind kind;
  final String title;
  final DateTime at;
  final int? paidBy;
}

/// Labelling's writes in the preview's memory.
final class _SampleLabelWrites implements LabelWrites {
  const _SampleLabelWrites(this.source);
  final SampleMoneySource source;

  @override
  Future<Category?> paymentCategory(String txnId) async => source._paymentChoices[txnId];

  @override
  Future<void> setPaymentCategory(String txnId, Category? category) async => category == null
      ? source._paymentChoices.remove(txnId)
      : source._paymentChoices[txnId] = category;

  @override
  Future<PayeeChoices?> payeeChoices(PayeeRef payee) async => source._payees[payee];

  @override
  Future<void> setPayeeName(PayeeRef payee, String? name) async =>
      source._payees[payee] = SampleMoneySource._with(source._payees[payee] ?? PayeeChoices.none, displayName: () => name);

  @override
  Future<void> setPayeeCategory(PayeeRef payee, Category? category) async =>
      source._payees[payee] = SampleMoneySource._with(source._payees[payee] ?? PayeeChoices.none, category: () => category);
}
