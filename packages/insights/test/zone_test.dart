@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// The package assumes no zone offset or DST rule: run the date-sensitive
/// tests again in zones unlike IST (Santiago skips midnight when DST starts;
/// Chatham is +12:45/+13:45). Skipped inside the runs it starts.
void main() {
  final inner = Platform.environment['MONEY_INSIGHTS_ZONE_RUN'] == '1';
  for (final zone in ['America/Santiago', 'Pacific/Chatham', 'UTC']) {
    test(
      'tests pass with TZ=$zone',
      () async {
        final r = await Process.run(
          Platform.resolvedExecutable,
          [
            'test',
            'test/period_test.dart',
            'test/spend_query_test.dart',
            'test/month_to_date_test.dart',
            'test/budget_test.dart',
            'test/recurrence_test.dart',
            'test/digest_test.dart',
          ],
          environment: {'TZ': zone, 'MONEY_INSIGHTS_ZONE_RUN': '1'},
        );
        expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      },
      skip: inner ? 'inside a zone run' : null,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
