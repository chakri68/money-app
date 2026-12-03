import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app/money_source.dart';
import '../app/snapshot.dart';
import 'sample_snapshot.dart';

/// Which state the preview shows (`?state=` in the preview URL).
enum SampleState { data, empty, loading, unavailable }

/// Sample data for the web preview. Never changes, so it never notifies.
class SampleMoneySource extends ChangeNotifier implements MoneySource {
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
}
