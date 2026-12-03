import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/money_source.dart';
import '../app/snapshot.dart';
import '../app/txn_detail.dart';
import 'sample_snapshot.dart';

/// Which state the preview shows (`?state=` in the preview URL).
enum SampleState { data, empty, loading, unavailable }

/// Sample data for the web preview. Never changes, so it never notifies.
/// Its transactions' detail sheets show made-up messages.
class SampleMoneySource extends ChangeNotifier implements MoneySource, TxnDetailSource {
  SampleMoneySource([this.state = SampleState.data]);
  final SampleState state;

  @override
  Future<MoneySnapshot> load() => switch (state) {
    SampleState.data => Future.value(sampleSnapshot()),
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

  @override
  Future<TxnDetail> detail(String txnId) async {
    final txn = sampleSnapshot().txns.where((t) => t.id == txnId).firstOrNull;
    return txn == null ? const TxnDetail() : sampleDetail(txn);
  }
}
