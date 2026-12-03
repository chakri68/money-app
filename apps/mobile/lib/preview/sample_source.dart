import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart' show checkSplit;

import '../app/money_source.dart';
import '../app/review_actions.dart';
import '../app/split_actions.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
import 'sample_snapshot.dart';

/// Which state the preview shows (`?state=` in the preview URL).
enum SampleState { data, empty, loading, unavailable }

/// Sample data for the web preview. Its transactions' detail sheets show
/// made-up messages. Review items can be settled and undone, and payments
/// split, edited, settled and deleted: the changes live in memory only
/// (until the preview reloads), and it notifies so the screens reload, as
/// the ledger source does.
class SampleMoneySource extends ChangeNotifier
    implements MoneySource, TxnDetailSource, ReviewActions, MessageReader, SplitActions {
  SampleMoneySource([this.state = SampleState.data]);
  final SampleState state;

  /// The user's decisions, by review item id.
  final _decisions = <String, Settlement>{};

  /// Splits saved or deleted (null) in the preview, by transaction id.
  final _splits = <String, TxnSplit?>{};

  @override
  Future<MoneySnapshot> load() => switch (state) {
    SampleState.data => Future.value(_settled(sampleSnapshot())),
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

  /// [s] with the user's decisions applied: settled items leave review; "It's
  /// a payment" adds a transaction; "Not a payment" is listed as settled.
  MoneySnapshot _settled(MoneySnapshot s) {
    final items = {for (final i in s.review) i.id: i};
    final paid = [
      for (final MapEntry(:key, :value) in _decisions.entries)
        if (value.kind == SettleKind.payment && items[key] != null) _paymentTxn(key, items[key]!),
    ];
    final txns = [
      for (final t in [...paid, ...s.txns])
        if (t.id != null && _splits.containsKey(t.id)) t.withSplit(_splits[t.id]) else t,
    ];
    final orphans = [
      for (final p in sampleOrphanedSplits())
        if (!_splits.containsKey(p.txnId))
          p
        else if (_splits[p.txnId] case final split?)
          SplitPayment(txnId: p.txnId, title: p.title, at: p.at, orphaned: true, split: split),
    ];
    final names = {...s.knownPeople};
    for (final split in _splits.values.nonNulls) {
      for (final x in split.shares) {
        if (!names.any((n) => n.toLowerCase() == x.name.toLowerCase())) names.add(x.name);
      }
    }
    return MoneySnapshot(
      month: s.month,
      spentMinor: s.spentMinor + paid.fold(0, (a, t) => a + t.amountMinor),
      spentLastMonthMinor: s.spentLastMonthMinor,
      incomeMinor: s.incomeMinor,
      dailySpendMinor: s.dailySpendMinor,
      upcoming: s.upcoming,
      coverage: s.coverage,
      people: balancesOf([...txns.map((t) => t.splitPayment).nonNulls, ...orphans]),
      knownPeople: names.toList(),
      txns: txns,
      review: [for (final i in s.review) if (!_decisions.containsKey(i.id)) i],
      settled: [
        for (final i in s.review)
          if (_decisions[i.id]?.kind == SettleKind.notPayment)
            SettledItem(id: i.id!, title: i.title, detail: 'You said this is not a payment.', amountMinor: i.amountMinor),
      ],
      trackedFrom: s.trackedFrom,
    );
  }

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
    if (txnId.startsWith('decided-')) {
      final id = txnId.substring('decided-'.length);
      return TxnDetail(decisions: [TxnDecision(messageId: id, kind: SettleKind.payment)]);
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
  Future<void> saveSplit(String txnId, TxnSplit split) async {
    checkSplit(split.totalMinor, split.parts);
    _splits[txnId] = split;
    notifyListeners();
  }

  @override
  Future<void> deleteSplit(String txnId) async {
    _splits[txnId] = null;
    notifyListeners();
  }

  @override
  Future<void> settleShare(String txnId, String person, {required bool settled}) async {
    final current = _splits.containsKey(txnId)
        ? _splits[txnId]
        : (sampleSnapshot().txns.where((t) => t.id == txnId).firstOrNull?.split ??
              sampleOrphanedSplits().where((p) => p.txnId == txnId).firstOrNull?.split);
    if (current == null) throw StateError('no such split');
    _splits[txnId] = TxnSplit(
      totalMinor: current.totalMinor,
      method: current.method,
      yourMinor: current.yourMinor,
      yourWeight: current.yourWeight,
      shares: [
        for (final x in current.shares)
          x.name == person ? SplitShare(x.name, x.amountMinor, weight: x.weight, settled: settled) : x,
      ],
    );
    notifyListeners();
  }
}
