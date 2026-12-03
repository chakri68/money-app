import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show checkSplit;

import '../app/budgets.dart';
import '../app/card_bills.dart';
import '../app/categories.dart';
import '../app/entry_actions.dart';
import '../app/insights.dart' show AnomalyReason, MonthlyBudget, monthToDate, paymentsOf, personKey;
import '../app/money_source.dart';
import '../app/nudges/nudge.dart';
import '../app/paybacks.dart';
import '../app/payee.dart';
import '../app/payee_memory.dart';
import '../app/people.dart';
import '../app/kv.dart';
import '../app/prefs.dart';
import '../app/reminders.dart';
import '../app/review_actions.dart';
import '../app/share.dart';
import '../app/split_actions.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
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
        CardBillActions {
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
      // A usual amount the user confirmed for one sample payee, so the add
      // sheet's hint shows in the preview.
      _payees[PayeeRef.named('Zomato', credit: false)!] = const PayeeChoices(usualMinor: 45000);
      // Ravi owes and has a number (Remind offers WhatsApp); he was
      // reminded two days ago.
      _book.personWithPhone('98765 01234', name: 'Ravi').then((ravi) {
        _reminded.write('${ReminderLog.prefix}${ravi.id}', '{"at":${DateTime(2026, 11, 22, 19).millisecondsSinceEpoch}}');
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

  /// Reminders in the preview: the owner's UPI id from [prefs] (made up),
  /// shared to nowhere ([MemoryTextSharer]).
  late final Reminders reminders = Reminders(
    prefs: prefs ?? Prefs(MemoryKeyValueStore()),
    log: ReminderLog(_reminded),
    sharer: MemoryTextSharer(),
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
    now: () => sampleSnapshot().asOf,
    onChanged: notifyListeners,
  );

  @override
  Future<MoneySnapshot> load() => switch (state) {
    SampleState.data => _readBudgets().then((b) async {
      await (_paybacksSeeded ??= _seedPaybacks());
      return _settled(sampleSnapshot(), b, await _people(), paybackMarks((await paybacks.log.all()).values));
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
  Future<(Map<String, int>, Map<int, DateTime>)> _people() async => (
    {for (final p in await _book.allPeople()) personKey(p.name): p.id},
    await ReminderLog(_reminded).all(),
  );

  /// [s] with the user's decisions applied: settled items leave review; "It's
  /// a payment" adds a transaction; "Not a payment" is listed as settled.
  MoneySnapshot _settled(
    MoneySnapshot s,
    List<MonthlyBudget> budgets,
    (Map<String, int>, Map<int, DateTime>) people,
    PaybackMarks marks,
  ) {
    final items = {for (final i in s.review) i.id: i};
    final paid = [
      for (final MapEntry(:key, :value) in _decisions.entries)
        if (value.kind == SettleKind.payment && items[key] != null) _paymentTxn(key, items[key]!),
    ];
    final entries = [
      for (final MapEntry(:key, value: (input, deleted)) in _entries.entries)
        if (!deleted) _entryTxn(key, input),
    ];
    final txns = [
      for (final t in [...paid, ...entries, ...s.txns]..sort((a, b) => b.at.compareTo(a.at)))
        _chosen(t.id != null && _splits.containsKey(t.id) ? t.withSplit(_splits[t.id]) : t).copyWith(
          payback: t.id == null ? null : marks.paidBack[t.id],
        ),
    ];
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
    final names = {...s.knownPeople, ..._book.names};
    for (final split in _splits.values.nonNulls) {
      for (final x in split.shares) {
        if (!names.any((n) => n.toLowerCase() == x.name.toLowerCase())) names.add(x.name);
      }
    }
    return MoneySnapshot(
      month: s.month,
      spentMinor: s.spentMinor + extra.spentMinor,
      spentLastMonthMinor: s.spentLastMonthMinor,
      incomeMinor: s.incomeMinor + extra.incomeMinor,
      dailySpendMinor: daily,
      upcoming: s.upcoming,
      coverage: s.coverage,
      people: balancesOf(
        [...txns.map((t) => t.splitPayment).nonNulls, ...orphans],
        ids: people.$1,
        remindedAt: people.$2,
        paybacks: marks,
      ),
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

  /// [t] with the category the user chose for it (or its payee).
  Txn _chosen(Txn t) {
    final payee = t.payeeRef;
    final (category, chosen) = shownCategory(
      forPayment: t.id == null ? null : _paymentChoices[t.id],
      payee: payee == null ? null : _payees[payee],
      text: null,
      credit: t.credit,
    );
    return chosen ? t.copyWith(category: category, categoryChosen: true) : t;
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
      entry: TxnEntry(id: id, payee: i.payee, accountId: i.accountId, note: i.note),
      named: name != null,
      payeeRef: PayeeRef.entered(i.payee, credit: i.credit),
    );
  }

  @override
  Future<EntrySaved> addEntry(EntryInput input) async {
    final id = 'manual:${_entries.length + 1}';
    _entries[id] = (input, false);
    _remember(input, id);
    _lastEntryAccount = input.accountId;
    notifyListeners();
    return EntrySaved(id);
  }

  @override
  Future<EntrySaved> editEntry(String entryId, EntryInput input) async {
    if (!_entries.containsKey(entryId)) throw StateError('no such entry');
    _entries[entryId] = (input, false);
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
  Future<void> setFine(PayeeRef payee, AnomalyReason reason, {required bool fine}) async =>
      _update(payee, (c) => _with(c, fine: fine ? {...c.fine, reason} : ({...c.fine}..remove(reason))));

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
    DateTime? Function()? notSubscriptionAt,
  }) => PayeeChoices(
    category: category == null ? c.category : category(),
    usualMinor: usualMinor == null ? c.usualMinor : usualMinor(),
    displayName: displayName == null ? c.displayName : displayName(),
    askedCategoryAt: askedCategoryAt == null ? c.askedCategoryAt : askedCategoryAt(),
    fine: fine ?? c.fine,
    notSubscriptionAt: notSubscriptionAt == null ? c.notSubscriptionAt : notSubscriptionAt(),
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
              body: input.note,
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

  @override
  /// Keeps what was paid of each person's share, capped at their new
  /// amount (as the ledger does); then friends' payments follow
  /// ([Paybacks.splitSaved]).
  @override
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    checkSplit(split.totalMinor, split.parts);
    final before = _current(txnId);
    bool same(SplitShare a, SplitShare b) => a.personId != null && b.personId != null
        ? a.personId == b.personId
        : personKey(a.name) == personKey(b.name);
    final paidBefore = <int, int>{};
    _splits[txnId] = TxnSplit(
      totalMinor: split.totalMinor,
      method: split.method,
      yourMinor: split.yourMinor,
      yourWeight: split.yourWeight,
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
