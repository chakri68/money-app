// F4g statement names pass in the read job. Every narration, name and
// amount here is synthetic.
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/capture/ledger_snapshot.dart' show snapshotFromLedger;
import 'package:money_app/capture/statement_names_job.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart' show AccountType, NotPayment;
import 'package:money_storage/money_storage.dart';

import 'formats_test.dart' show JobApi, stored, upiA;

const _mapping = '{"v":2,"roles":{},"directionConfirmed":true}';

/// [JobApi] whose model also answers the names pass, by narration.
class _NamesApi extends JobApi {
  _NamesApi([super.base = const [], int? cancelAfter]) : super(cancelAfter: cancelAfter);
  final names = <String>[];

  /// What the model was asked, in order: 'sms' or 'name'.
  final order = <String>[];

  /// Called after each names call (the test adds an SMS mid-pass).
  void Function(int calls)? onName;
  final inputs = <String>[];
  Map<String, String> answers = {};
  Set<String> failNames = {};
  void Function(String prefix)? aiGetHook;

  @override
  Future<Map<String, String>> aiGet(String prefix) {
    aiGetHook?.call(prefix);
    return super.aiGet(prefix);
  }

  @override
  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    if (system != statementNamesSystemPrompt) {
      order.add('sms');
      return super.llmPropose(system, message);
    }
    proposeCalls++;
    order.add('name');
    inputs.add(message);
    final narration = RegExp('<narration>(.*)</narration>').firstMatch(message)!.group(1)!;
    names.add(narration);
    onName?.call(names.length);
    if (failNames.contains(narration)) throw StateError('model failed');
    return (raw: answers[narration] ?? '{"merchant_name":null,"category":"other"}', ms: 5);
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final today = DateTime(2026, 12, 31, 10);
  late LedgerStore ledger;
  late List<Duration> pauses;
  late List<String> logs;
  final print0 = debugPrint;
  Future<void> pause(Duration d) async => pauses.add(d);

  setUp(() {
    ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => today);
    pauses = [];
    logs = [];
    debugPrint = (m, {wrapWidth}) => logs.add(m ?? '');
  });
  tearDown(() async {
    debugPrint = print0;
    await ledger.close();
  });

  /// A checked import of [rows] (narration, amount, direction) on day 5+i.
  Future<void> import(List<(String, int, Direction)> rows, {StatementImportMode mode = StatementImportMode.checked}) async {
    final f = await ledger.saveStatementFormat(
      signature: 'shape-1',
      name: 'Acme savings',
      institutionId: 'acme',
      accountMask: '2222',
      accountType: AccountType.bank,
      mappingJson: _mapping,
    );
    final inputs = [
      for (final (i, (narration, amount, direction)) in rows.indexed)
        () {
          final at = DateTime(2026, 12, 5 + i, 12);
          final m = SourceMessage(
            id: 'stmt:${mode.name}$amount',
            source: MessageSource.statement,
            sender: f.name,
            senderKey: 'statement',
            institutionId: 'acme',
            sentAt: at,
            receivedAt: at,
            body: narration,
          );
          return StatementRowInput(
            message: m,
            reading: Observation(
              status: ObservationStatus.parsed,
              parser: f.readerFor(mode),
              amountMinor: amount,
              direction: direction,
              accountLast4: '2222',
              counterparty: narration,
              amountChecked: true,
            ).withMessage(m),
          );
        }(),
    ];
    final id = await ledger.stageImportUnverified(formatId: f.id, mode: mode, fileKind: 'csv', rows: inputs);
    while (true) {
      final p = await ledger.decideImportRows(id, max: 50);
      if (p.done >= p.total) break;
    }
  }

  Future<Map<String, (String?, String?)>> shown() async => {
    for (final p in await ledger.postedBetween()) '${p.txn.amountMinor}': (p.merchant, p.category),
  };

  test('after the messages, statement-only payments get grounded names; nothing invented, nothing logged', () async {
    await import([
      ('POS 512345XXXXXX1111 SAMPLE MART', 124050, Direction.debit),
      ('UPI-ACME KITCHEN-acmekitchen@okbank-612345678901', 64800, Direction.debit),
      ('NEFT CR-ACME CORP-SALARY NOV', 12000000, Direction.credit),
      ('612345678901', 5000, Direction.debit),
    ]);
    final api = _NamesApi([stored(1, upiA)])
      ..answers = {
        'POS 512345XXXXXX1111 SAMPLE MART': '{"merchant_name":"Sample Mart","category":"shopping"}',
        // Not in the narration: not taken. Income for money out: dropped.
        'UPI-ACME KITCHEN-acmekitchen@okbank-612345678901': '{"merchant_name":"Zomato","category":"income"}',
        'NEFT CR-ACME CORP-SALARY NOV': '{"merchant_name":"Acme Corp","category":"income"}',
      };
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.senders, hasLength(1), reason: 'the SMS was read first');
    expect(api.names, hasLength(3), reason: 'a bare reference is never asked');
    expect(await shown(), {
      '124050': ('Sample Mart', 'shopping'),
      '64800': (null, null),
      '12000000': ('Acme Corp', null),
      '5000': (null, null),
      // The SMS's own payment.
      for (final p in await ledger.postedBetween())
        if (p.readers.every((r) => r.startsWith('ai:'))) '${p.txn.amountMinor}': (p.merchant, p.category),
    });
    // Saved per row: a second run asks nothing.
    final calls = api.proposeCalls;
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.proposeCalls, calls);
    for (final l in logs) {
      expect(l, isNot(contains('SAMPLE')));
      expect(l, isNot(contains('Sample Mart')));
    }
  });

  test('rows waiting in Review are named too; a lost name comes back without a call', () async {
    await import([('ATM WDL SAMPLE CITY', 200000, Direction.debit)], mode: StatementImportMode.matchOnly);
    final api = _NamesApi()..answers = {'ATM WDL SAMPLE CITY': '{"merchant_name":"Sample City","category":"other"}'};
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect((await ledger.statementRowsToName()).single.merchant, 'Sample City');
    // Review shows the name, not the narration (F4f review M9).
    final review = (await snapshotFromLedger(ledger, trackFrom: DateTime(2026, 11), now: today)).review.single;
    expect(review.detail, startsWith('Sample City · '));
    expect(review.detail, isNot(contains('ATM WDL')));
    await ledger.nameStatementRow('stmt:matchOnly200000');
    // As after an undo and a re-import: the imports changed, so the pass
    // looks again (its done marker no longer holds).
    api.store.remove(statementNamesDoneKey);
    final calls = api.proposeCalls;
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.proposeCalls, calls);
    expect((await ledger.statementRowsToName()).single.merchant, 'Sample City');
  });

  test('a backlog waits for the charger and pauses; Stop ends it between rows, and it resumes', () async {
    await import([for (var i = 0; i < 8; i++) ('UPI-SAMPLE SHOP $i', 1000 + i, Direction.debit)]);
    final api = _NamesApi();
    await runReadJob(api, ledger: ledger, pause: pause, clock: () => today);
    expect(api.names, isEmpty);
    expect(api.defers, 1);
    final idle = _NamesApi()..device = () => const DeviceState(screenOn: false, charging: true);
    idle.store.addAll(api.store);
    await runReadJob(idle, ledger: ledger, pause: pause, clock: () => today);
    expect(idle.names, hasLength(8));
    expect(pauses, hasLength(8));

    // Stop after 3 calls, then a new run asks only for the rest.
    await import([for (var i = 0; i < 6; i++) ('UPI-OTHER SHOP $i', 3000 + i, Direction.debit)]);
    final cut = _NamesApi(const [], 3)..device = () => const DeviceState(screenOn: false, charging: true);
    cut.store.addAll(idle.store);
    await runReadJob(cut, ledger: ledger, pause: pause, clock: () => today);
    expect(cut.names, hasLength(3));
    final rest = _NamesApi()..device = () => const DeviceState(screenOn: false, charging: true);
    rest.store.addAll(cut.store);
    await runReadJob(rest, ledger: ledger, pause: pause, clock: () => today);
    expect(rest.names, hasLength(3));
  });

  test('the owner\'s notes go in the same call; a failing model stops after 3 in a row', () async {
    await import([for (var i = 0; i < 4; i++) ('UPI-SAMPLE SHOP $i', 1000 + i, Direction.debit)]);
    final api = _NamesApi()
      ..failNames = {for (var i = 0; i < 4; i++) 'UPI-SAMPLE SHOP $i'};
    api.store[Prefs.modelNotes.key] = Prefs.modelNotes.encode(['Sample Shop is groceries'])!;
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.names, hasLength(3));
    expect(api.inputs.first, contains('- Sample Shop is groceries'));
    expect(api.store.keys.where((k) => k.startsWith(statementNameKey)), isEmpty, reason: 'nothing saved for a failure');
    expect(jsonEncode(logs), isNot(contains('SAMPLE')));
  });

  test('I1: an SMS arriving mid-pass is read before the next batch of names', () async {
    await import([for (var i = 0; i < 15; i++) ('UPI-SAMPLE SHOP $i', 1000 + i, Direction.debit)]);
    final events = <StoredEvent>[];
    final api = _NamesApi(events)..device = () => const DeviceState(screenOn: false, charging: true);
    api.onName = (n) {
      if (n == 2) events.add(stored(99, upiA));
    };
    await runReadJob(api, ledger: ledger, pause: pause, clock: () => today);
    expect(api.order, [for (var i = 0; i < 10; i++) 'name', 'sms', for (var i = 0; i < 5; i++) 'name']);
  });

  test('I2: Read now never runs a names backlog on battery; a few rows it names at once', () async {
    await import([for (var i = 0; i < 8; i++) ('UPI-SAMPLE SHOP $i', 1000 + i, Direction.debit)]);
    final api = _NamesApi();
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.names, isEmpty, reason: 'in use, on battery');
    expect(api.defers, 1);
    await ledger.close();
    ledger = LedgerStore.open(NativeDatabase.memory(), clock: () => today);
    await import([for (var i = 0; i < 3; i++) ('UPI-SAMPLE SHOP $i', 1000 + i, Direction.debit)]);
    final few = _NamesApi();
    await runReadJob(few, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(few.names, hasLength(3));
    expect(pauses, isEmpty);
  });

  test('M6: once done, a read job skips the names scan until the imports change', () async {
    await import([('UPI-SAMPLE SHOP', 1000, Direction.debit)]);
    final api = _NamesApi();
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.names, hasLength(1));
    var asked = 0;
    final saved = Map.of(api.store);
    final again = _NamesApi()..store.addAll(saved);
    again.aiGetHook = (prefix) {
      if (prefix == statementNameKey) asked++;
    };
    await runReadJob(again, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(asked, 0, reason: 'saved answers not even loaded');
    await import([('UPI-OTHER SHOP', 2000, Direction.debit)]);
    await runReadJob(again, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(again.names, hasLength(1));
  });

  test('F4g re-review: a payment that loses its message (Not a payment) is named, the marker notwithstanding', () async {
    // An SMS (₹777) and a checked row that attaches to it.
    final at = DateTime(2026, 12, 5, 9);
    await ledger.record(
      SourceMessage(id: 'sms:777', source: MessageSource.sms, sender: 'AX-ACMEBK', senderKey: 'acmebk', institutionId: 'acme', sentAt: at, receivedAt: at, body: ''),
      const Observation(status: ObservationStatus.parsed, parser: 'ai:g', amountMinor: 77700, direction: Direction.debit, accountLast4: '2222', counterparty: 'acmestore@okbank'),
    );
    await import([('UPI-SAMPLE STORE-store@okbank', 77700, Direction.debit)]);
    expect(await ledger.statementRowsToName(), isEmpty, reason: 'a message backs it');
    final api = _NamesApi()
      ..answers = {'UPI-SAMPLE STORE-store@okbank': '{"merchant_name":"Sample Store","category":"shopping"}'};
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.names, isEmpty);
    expect(api.store.containsKey(statementNamesDoneKey), isTrue);
    // The SMS was not a payment: the row's payment is statement-only now.
    await ledger.settle('sms:777', const NotPayment());
    expect(await ledger.statementRowsToName(), hasLength(1));
    await runReadJob(api, ledger: ledger, now: true, pause: pause, clock: () => today);
    expect(api.names, ['UPI-SAMPLE STORE-store@okbank']);
    expect((await ledger.postedBetween()).single.merchant, 'Sample Store');
  });
}
