// All messages and observations in this file are synthetic test data, not real messages.
import 'dart:io';
import 'dart:math';

import 'package:drift/native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart' hide Skip;

final t0 = DateTime.utc(2026, 11, 20, 10);
final fixedClock = DateTime.utc(2026, 12, 1);
const bodyMarker = 'SYNTHETIC-BODY-MARKER-Q7Z';

Observation reading({
  ObservationStatus status = ObservationStatus.parsed,
  ObservationKind kind = ObservationKind.transaction,
  String parser = 'rule:r1',
  int? amount = 50000,
  Direction? direction = Direction.debit,
  String? account = '1234',
  String? reference,
  String? counterparty = 'shop@upi',
  DateTime? at,
  bool noTime = false,
  String? institution = 'hdfc',
  MessageSource source = MessageSource.sms,
}) => Observation(
  status: status,
  parser: parser,
  kind: kind,
  amountMinor: amount,
  direction: direction,
  accountLast4: account,
  reference: reference,
  counterparty: counterparty,
  occurredAt: noTime ? null : (at ?? t0),
  institutionId: institution,
  source: source,
);

SourceMessage message(String id, Observation o) => SourceMessage(
  id: id,
  source: o.source ?? MessageSource.sms,
  sender: 'XX-TESTBK',
  senderKey: 'TESTBK',
  institutionId: o.institutionId,
  sentAt: o.occurredAt ?? t0,
  receivedAt: o.occurredAt ?? t0,
  body: 'Synthetic $bodyMarker Rs ${o.amountMinor} debited',
);

typedef Step = (String id, Observation o);

/// Task 6 scenarios (decide_test.dart) as reading sequences.
final scenarios = <String, List<Step>>{
  'upcoming never posts': [
    ('sms:1', reading(kind: ObservationKind.upcoming)),
    (
      'sms:2',
      Observation.fromJson({
        'status': 'needsReview',
        'parser': 'ai:g',
        'amountMinor': 600000,
        'direction': 'debit',
        'reason': 'not a completed transaction (upcoming)',
      }),
    ),
  ],
  'failed and ignored never post': [
    ('sms:1', reading(kind: ObservationKind.failed)),
    ('sms:2', reading(kind: ObservationKind.reversal)),
    ('sms:3', reading(status: ObservationStatus.ignored, kind: ObservationKind.balance)),
    ('sms:4', reading(status: ObservationStatus.needsReview)),
    ('sms:5', reading(amount: null)),
    ('sms:6', reading(direction: null)),
  ],
  'same reference attaches': [
    ('sms:1', reading(reference: 'UTR123')),
    ('sms:2', reading(reference: ' utr123 ', at: t0.add(const Duration(hours: 1)))),
  ],
  'same reference from another institution': [
    ('sms:1', reading(reference: 'R9')),
    ('sms:2', reading(reference: 'R9', institution: 'icici')),
    ('sms:3', reading(reference: 'R9', institution: null)),
  ],
  'same reference different amount or direction → review': [
    ('sms:1', reading(reference: 'UTR123')),
    ('sms:2', reading(reference: 'UTR123', amount: 70000)),
    ('sms:3', reading(reference: 'UTR123', direction: Direction.credit)),
  ],
  'two same-amount sms are two payments': [
    ('sms:1', reading()),
    ('sms:2', reading(at: t0.add(const Duration(minutes: 3)))),
  ],
  'sms and email within 30 min attach': [
    ('sms:1', reading()),
    (
      'email:1',
      reading(
        source: MessageSource.email,
        parser: 'ai:g',
        at: t0.add(const Duration(minutes: 25)),
        counterparty: 'Shop Pvt Ltd',
      ),
    ),
  ],
  'email with unknown account attaches': [
    ('sms:1', reading()),
    ('email:1', reading(source: MessageSource.email, account: null, at: t0.add(const Duration(minutes: 5)))),
  ],
  'email with a different card does not attach': [
    ('sms:1', reading()),
    ('email:1', reading(source: MessageSource.email, account: '9999', at: t0.add(const Duration(minutes: 5)))),
  ],
  'a txn that has an sms takes no second sms': [
    ('sms:1', reading()),
    ('email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 20)))),
    ('sms:2', reading(at: t0.add(const Duration(minutes: 40)))),
  ],
  'sms and email 2 h apart': [
    ('sms:1', reading()),
    ('email:1', reading(source: MessageSource.email, at: t0.add(const Duration(hours: 2)))),
  ],
  'statement matches within 3 days': [
    ('sms:1', reading()),
    ('statement:1', reading(source: MessageSource.statement, at: DateTime.utc(2026, 11, 22))),
    ('statement:2', reading(source: MessageSource.statement, at: DateTime.utc(2026, 11, 25))),
  ],
  'two candidates → review': [
    ('sms:1', reading()),
    ('sms:2', reading(at: t0.add(const Duration(minutes: 10)))),
    ('email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 5)))),
  ],
  'a message without a time cannot window-match': [
    ('sms:1', reading()),
    ('email:1', reading(source: MessageSource.email, parser: 'ai:g', counterparty: null, noTime: true)),
  ],
  'reread keeps the transaction id': [
    ('sms:1', reading(parser: genericParserId, counterparty: 'SHOP')),
    ('sms:1', reading(parser: 'ai:gemma', counterparty: 'shop@upi', reference: 'UTR5')),
  ],
  'a reference found on re-read merges a re-sent sms': [
    ('sms:1', reading(parser: genericParserId)),
    ('sms:2', reading(parser: genericParserId, at: t0.add(const Duration(hours: 1)))),
    ('sms:1', reading(parser: 'ai:g', reference: 'UTR123456789')),
    ('sms:2', reading(parser: 'ai:g', reference: 'UTR123456789', at: t0.add(const Duration(hours: 1)))),
  ],
  'reread with a different amount detaches and voids': [
    ('sms:1', reading(parser: genericParserId)),
    ('sms:1', reading(parser: 'ai:gemma', amount: 5000)),
  ],
  'reread as upcoming detaches into an upcoming item, and back': [
    ('sms:1', reading(parser: genericParserId)),
    ('sms:1', reading(parser: 'ai:g', kind: ObservationKind.upcoming)),
    ('sms:1', reading(parser: 'ai:g')),
  ],
  'detaching one of two messages keeps the transaction': [
    ('sms:1', reading(reference: 'R1')),
    ('email:1', reading(source: MessageSource.email, at: t0.add(const Duration(minutes: 2)))),
    ('email:1', reading(source: MessageSource.email, amount: 1)),
  ],
  'replay is idempotent': [
    ('sms:1', reading(reference: 'R1')),
    ('sms:1', reading(reference: 'R1')),
    ('sms:1', reading(reference: 'R1')),
  ],
  'a review is decided again on the next record': [
    ('sms:1', reading(reference: 'R1')),
    ('sms:2', reading(reference: 'R1', amount: 1)),
    ('sms:2', reading(reference: 'R2', amount: 1)),
  ],
  'txn fields come from the most trusted evidence': [
    ('email:1', reading(source: MessageSource.email, parser: genericParserId, counterparty: 'GENERIC')),
    ('sms:1', reading(parser: 'rule:x', counterparty: 'ruled', at: t0.add(const Duration(minutes: 1)))),
  ],
  'different institutions with the same mask are different accounts': [
    ('sms:1', reading(institution: 'hdfc')),
    ('sms:2', reading(institution: 'icici', at: t0.add(const Duration(days: 1)))),
    ('sms:3', reading(institution: 'hdfc', at: t0.add(const Duration(days: 2)))),
  ],
};

/// Everything a ledger holds, as comparable lines.
typedef State = ({
  List<String> txns,
  List<String> evidence,
  List<String> accounts,
  List<String> upcoming,
  Map<String, String> reviews,
});

String txnLine(LedgerTxn t) =>
    '${t.id}|${t.amountMinor}|${t.currency}|${t.direction.name}|${t.occurredAt.millisecondsSinceEpoch}|'
    '${t.accountId}|${t.counterparty}|${t.reference}|${t.state.name}|${t.verified}';

String evidenceLine(Evidence e) =>
    '${e.messageId}|${e.txnId}|${e.source.name}|${e.reader}|${e.createdBy.name}|'
    '${e.removedAt?.millisecondsSinceEpoch}|${e.observation.toJson()}';

State stateOf({
  required Iterable<LedgerTxn> txns,
  required Iterable<Evidence> evidence,
  required Iterable<Account> accounts,
  required Iterable<UpcomingItem> upcoming,
  required Map<String, Review> reviews,
}) => (
  txns: txns.map(txnLine).toList()..sort(),
  evidence: evidence.map(evidenceLine).toList()..sort(),
  accounts: accounts.map((a) => '${a.id}|${a.institutionId}|${a.mask}|${a.type.name}').toList()..sort(),
  upcoming:
      upcoming
          .map(
            (u) =>
                '${u.messageId}|${u.amountMinor}|${u.occurredAt?.millisecondsSinceEpoch}|'
                '${u.counterparty}|${u.institutionId}',
          )
          .toList()
        ..sort(),
  reviews: {for (final e in reviews.entries) e.key: '${e.value}'},
);

State memoryState(MemoryLedger l) =>
    stateOf(txns: l.txns, evidence: l.evidence, accounts: l.accounts, upcoming: l.upcoming, reviews: l.reviews);

Future<State> storeState(LedgerStore s) async => stateOf(
  txns: await s.txns(),
  evidence: await s.evidence(),
  accounts: await s.accounts(),
  upcoming: await s.upcoming(),
  reviews: await s.reviews(),
);

/// Records [steps] in a MemoryLedger and a LedgerStore; every decision and
/// the state after every step must match.
Future<LedgerStore> sameAsMemory(List<Step> steps, {String? why}) async {
  final mem = MemoryLedger(clock: () => fixedClock);
  final store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock);
  for (final (i, (id, o)) in steps.indexed) {
    final reason = '${why ?? ''} step $i ($id)';
    final expected = mem.record(id, o, reader: o.parser);
    final got = await store.record(message(id, o), o);
    expect(got, expected, reason: reason);
    final s = await storeState(store);
    final m = memoryState(mem);
    expect(s.txns, m.txns, reason: reason);
    expect(s.evidence, m.evidence, reason: reason);
    expect(s.accounts, m.accounts, reason: reason);
    expect(s.upcoming, m.upcoming, reason: reason);
    expect(s.reviews, m.reviews, reason: reason);
  }
  return store;
}

/// Random corpus as in replay_property_test.dart: SMS readings, some with
/// references, the generic parser's reading sometimes first.
List<Step> randomSteps(Random r) {
  const amounts = [10000, 25000, 50000];
  const refs = ['R1', 'R2', 'R3', null, null];
  const banks = ['hdfc', 'icici', null];
  final base = DateTime.utc(2026, 11, 1);
  final msgs = <List<Step>>[];
  for (var n = r.nextInt(8) + 1; n > 0; n--) {
    final id = '${r.nextInt(5) == 0 ? 'email' : 'sms'}:$n';
    final source = id.startsWith('email') ? MessageSource.email : MessageSource.sms;
    final at = base.add(Duration(minutes: r.nextInt(240)));
    final amount = amounts[r.nextInt(amounts.length)];
    final dir = r.nextInt(4) == 0 ? Direction.credit : Direction.debit;
    final bank = banks[r.nextInt(banks.length)];
    final ref = refs[r.nextInt(refs.length)];
    final mask = r.nextBool() ? '1234' : null;
    Observation read(String parser, String? reference, {int? amt}) => Observation(
      status: ObservationStatus.parsed,
      parser: parser,
      amountMinor: amt ?? amount,
      direction: dir,
      accountLast4: mask,
      reference: reference,
      occurredAt: at,
      institutionId: bank,
      source: source,
    );
    msgs.add([
      if (r.nextBool()) (id, read(genericParserId, null)),
      if (r.nextInt(6) == 0) (id, read('ai:g', ref, amt: 777)),
      (id, read('ai:g', ref)),
    ]);
  }
  final steps = <Step>[];
  final queues = [for (final m in msgs) List.of(m)];
  while (queues.any((q) => q.isNotEmpty)) {
    final open = queues.where((q) => q.isNotEmpty).toList();
    steps.add(open[r.nextInt(open.length)].removeAt(0));
  }
  return steps;
}

/// Every TEXT value in every table of the SQLite file at [path].
List<String> allText(String path) {
  final db = sqlite3.open(path);
  try {
    final out = <String>[];
    final tables = db.select("SELECT name FROM sqlite_master WHERE type = 'table'").map((r) => r['name'] as String);
    for (final t in tables) {
      for (final row in db.select('SELECT * FROM "$t"')) {
        for (final v in row.values) {
          if (v is String) out.add(v);
        }
      }
    }
    return out;
  } finally {
    db.close();
  }
}

void main() {
  group('same outcomes as MemoryLedger', () {
    for (final s in scenarios.entries) {
      test(s.key, () async {
        final store = await sameAsMemory(s.value);
        await store.close();
      });
    }

    test('random replays', () async {
      final r = Random(20261203);
      for (var run = 0; run < 60; run++) {
        final store = await sameAsMemory(randomSteps(r), why: 'run $run');
        await store.close();
      }
    });
  });

  test('reread keeps the transaction id and verifies it', () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    final generic = reading(parser: genericParserId, counterparty: 'SHOP');
    expect(await store.record(message('sms:1', generic), generic), isA<NewTxn>());
    final id = (await store.posted()).single.id;
    final ai = reading(parser: 'ai:gemma', reference: 'UTR5');
    expect(await store.record(message('sms:1', ai), ai), KeepAndRefresh(id));
    final txn = (await store.posted()).single;
    expect(txn.id, id);
    expect(txn.verified, isTrue);
    expect(txn.reference, 'UTR5');
    await store.close();
  });

  test('a review is stored on the observation row with reason and candidates', () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    final a = reading(reference: 'UTR1');
    await store.record(message('sms:1', a), a);
    final id = (await store.posted()).single.id;
    final b = reading(reference: 'UTR1', amount: 1);
    await store.record(message('sms:2', b), b);
    final row = await store.observation('sms:2');
    expect(row!.decision, 'review');
    expect(row.reason, reviewSameReferenceConflict);
    expect(row.candidateTxnIds, [id]);
    expect(row.reader, 'rule:r1');
    expect(row.observation.amountMinor, 1);
    expect((await store.observation('sms:1'))!.decision, 'newTxn');
    await store.close();
  });

  test('summary counts', () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    Future<void> rec(String id, Observation o) => store.record(message(id, o), o);
    await rec('sms:1', reading(parser: genericParserId));
    await rec('sms:2', reading(parser: 'ai:g', reference: 'R1', at: t0.add(const Duration(days: 1))));
    await rec('sms:3', reading(parser: 'ai:g', reference: 'r1', at: t0.add(const Duration(days: 1, hours: 1))));
    await rec('sms:4', reading(reference: 'R1', amount: 7));
    await rec('sms:5', reading(kind: ObservationKind.upcoming));
    await rec('sms:6', reading(kind: ObservationKind.failed));
    final s = await store.summary();
    expect(s.posted, 2);
    expect(s.verified, 1);
    expect(s.linkedMessages, 3);
    expect(s.review, 1);
    expect(s.upcoming, 1);
    await store.close();
  });

  group('on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('ledger_store_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('stores no message body', () async {
      final store = LedgerStore.open(NativeDatabase(File(path)));
      for (final (id, o) in scenarios.values.expand((s) => s)) {
        await store.record(message(id, o), o);
      }
      await store.close();
      final text = allText(path);
      expect(text, isNotEmpty);
      expect(text.where((v) => v.contains(bodyMarker)), isEmpty);
      expect(text.where((v) => v.contains('debited')), isEmpty);
    });

    test('re-opening keeps the data', () async {
      var store = LedgerStore.open(NativeDatabase(File(path)));
      final o = reading(reference: 'R1');
      await store.record(message('sms:1', o), o);
      await store.close();

      store = LedgerStore.open(NativeDatabase(File(path)));
      expect(await store.posted(), hasLength(1));
      expect(await store.record(message('sms:1', o), o), const Skip());
      final o2 = reading(at: t0.add(const Duration(days: 1)));
      await store.record(message('sms:2', o2), o2);
      expect((await store.posted()).map((t) => t.id), unorderedEquals(['txn:1', 'txn:2']));
      await store.close();
    });

    test('encrypted: keyed connection with WAL; unreadable without the key', () async {
      final key = 'a1' * 32;
      final store = LedgerStore.open(NativeDatabase(File(path), setup: (db) => prepareLedgerConnection(db, hexKey: key)));
      final o = reading(reference: 'R1');
      await store.record(message('sms:1', o), o);
      expect(await store.posted(), hasLength(1));
      await store.close();

      final raw = sqlite3.open(path);
      expect(() => raw.select('SELECT count(*) FROM sqlite_master'), throwsA(isA<SqliteException>()));
      raw.close();

      final again = sqlite3.open(path);
      prepareLedgerConnection(again, hexKey: key);
      expect(again.select('PRAGMA journal_mode').single.values.single, 'wal');
      expect(again.select('PRAGMA busy_timeout').single.values.single, 5000);
      expect(again.select('SELECT count(*) AS n FROM txns').single['n'], 1);
      again.close();

      final wrong = sqlite3.open(path);
      expect(() => prepareLedgerConnection(wrong, hexKey: 'b2' * 32), throwsA(anything));
      wrong.close();
    });

    test('a key that is not 64 lowercase hex is refused', () {
      final db = sqlite3.openInMemory();
      expect(() => prepareLedgerConnection(db, hexKey: "x'; DROP TABLE t; --"), throwsArgumentError);
      expect(() => prepareLedgerConnection(db, hexKey: 'AB' * 32), throwsArgumentError);
      db.close();
    });
  });
}
