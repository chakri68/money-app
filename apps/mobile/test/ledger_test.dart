// All messages and observations in this file are synthetic test data, not real messages.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('money/capture');
  TestDefaultBinaryMessenger messenger() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('ledger_app_test'));
  tearDown(() {
    messenger().setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });

  void keyIs(String? key) => messenger().setMockMethodCallHandler(
    channel,
    (call) async => call.method == 'ledgerTarget' ? (key == null ? null : {'key': key, 'name': 'ledger.db'}) : throw MissingPluginException(),
  );

  test('openLedger keeps an encrypted ledger in the directory, reopened with the same key', () async {
    keyIs('0f' * 32);
    const api = CaptureApi();
    final o = Observation(
      status: ObservationStatus.parsed,
      parser: 'ai:g',
      amountMinor: 12300,
      direction: Direction.debit,
      occurredAt: DateTime.utc(2026, 11, 30, 9),
      source: MessageSource.sms,
    );
    final m = SourceMessage.sms(
      eventId: 1,
      sender: 'XX-TESTBK',
      sentAt: DateTime.utc(2026, 11, 30, 9),
      receivedAt: DateTime.utc(2026, 11, 30, 9),
      body: 'synthetic',
    );
    var store = await openLedger(api, directory: dir);
    expect(await store.record(m, o), isA<NewTxn>());
    await store.close();

    final file = File('${dir.path}/$ledgerFileName');
    expect(String.fromCharCodes(file.readAsBytesSync().take(15)), isNot('SQLite format 3'));

    store = await openLedger(api, directory: dir);
    expect((await store.summary()).posted, 1);
    await store.close();
  });

  test('no key, no ledger', () async {
    keyIs(null);
    await expectLater(openLedger(const CaptureApi(), directory: dir), throwsStateError);
  });
}
