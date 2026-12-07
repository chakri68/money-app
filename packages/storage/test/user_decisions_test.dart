// All messages and observations in this file are synthetic test data, not real messages.
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show QueryExecutor, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_reconciliation/money_reconciliation.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart' hide Skip;

import 'drift/ledger/generated/schema.dart';
import 'ledger_store_test.dart' show fixedClock, memoryState, message, randomSteps, reading, storeState, t0, Step;

/// One step: record a reading, or settle a message (null decision: undo).
sealed class Op {}

final class Rec extends Op {
  Rec(this.id, this.o);
  final String id;
  final Observation o;
}

final class Settle extends Op {
  Settle(this.id, this.decision);
  final String id;
  final UserDecision? decision;
}

/// Runs [ops] on a MemoryLedger and a LedgerStore; every decision and the
/// state (user decisions included) after every step must match.
Future<LedgerStore> sameAsMemory(List<Op> ops, {String? why, QueryExecutor? executor}) async {
  final mem = MemoryLedger(clock: () => fixedClock);
  final store = LedgerStore.open(executor ?? NativeDatabase.memory(), clock: () => fixedClock);
  final readings = <String, Observation>{};
  for (final (i, op) in ops.indexed) {
    final reason = '${why ?? ''} step $i';
    switch (op) {
      case Rec(:final id, :final o):
        final m = message(id, o);
        readings[id] = o.withMessage(m);
        expect(await store.record(m, o), mem.record(id, readings[id]!, reader: o.parser), reason: reason);
      case Settle(:final id, :final decision):
        final o = readings[id]!;
        expect(await store.settle(id, decision), mem.settle(id, decision, o, reader: o.parser), reason: reason);
    }
    final s = await storeState(store);
    final ms = memoryState(mem);
    expect(s.txns, ms.txns, reason: reason);
    expect(s.evidence, ms.evidence, reason: reason);
    expect(s.accounts, ms.accounts, reason: reason);
    expect(s.upcoming, ms.upcoming, reason: reason);
    expect(s.reviews, ms.reviews, reason: reason);
    expect(await store.userDecisionsOf(readings.keys), mem.userDecisions, reason: reason);
  }
  return store;
}

final at5 = t0.add(const Duration(minutes: 5));
final at10 = t0.add(const Duration(minutes: 10));
Observation emailReading({int? amount = 50000, String parser = 'ai:g'}) =>
    reading(source: MessageSource.email, parser: parser, amount: amount, counterparty: 'C', at: at5);

/// Two posted SMS payments and an email matching both (in review).
List<Op> twoCandidates() => [
  Rec('sms:1', reading(counterparty: 'A')),
  Rec('sms:2', reading(counterparty: 'B', at: at10)),
  Rec('email:1', emailReading()),
];

void main() {
  // The schema verifier opens the database class more than once on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('same outcomes as MemoryLedger', () {
    final cases = <String, List<Op>>{
      "It's a payment, re-read, undo": [
        ...twoCandidates(),
        Settle('email:1', const ItsPayment()),
        Rec('email:1', emailReading()),
        Rec('email:1', emailReading(parser: 'rule:r9')),
        Rec('email:1', emailReading(parser: 'rule:r9', amount: null)),
        Rec('email:1', emailReading(parser: 'rule:r9')),
        Settle('email:1', null),
      ],
      'Same as, re-read, change, undo': [
        ...twoCandidates(),
        Settle('email:1', const SameAs('txn:2')),
        Rec('email:1', emailReading(parser: 'rule:r9')),
        Rec('email:1', emailReading(amount: 1)),
        Rec('email:1', emailReading()),
        Settle('email:1', const SameAs('txn:1')),
        Settle('email:1', const ItsPayment()),
        Settle('email:1', null),
      ],
      'a disputed re-read under a decision posts nothing (never its amount)': [
        ...twoCandidates(),
        Settle('email:1', const ItsPayment()),
        Rec(
          'email:1',
          reading(
            status: ObservationStatus.needsReview,
            parser: 'ai:g',
            amount: 990000,
            source: MessageSource.email,
            counterparty: 'C',
            at: at5,
          ),
        ),
        Settle('email:1', const SameAs('txn:2')),
        Rec('email:1', emailReading()),
      ],
      'Not a payment on a posted message, then undo': [
        Rec('sms:1', reading()),
        Settle('sms:1', const NotPayment()),
        Rec('sms:1', reading(parser: 'ai:g')),
        Settle('sms:1', null),
      ],
      'Same as a transaction not in the window (loaded by the decision)': [
        Rec('sms:1', reading()),
        Rec('sms:2', reading(at: t0.add(const Duration(days: 30)))),
        Settle('sms:2', const SameAs('txn:1')),
        Rec('sms:2', reading(parser: 'ai:g', at: t0.add(const Duration(days: 30)))),
      ],
    };
    for (final c in cases.entries) {
      test(c.key, () async => (await sameAsMemory(c.value)).close());
    }

    test('random readings and decisions', () async {
      final r = Random(20261203);
      for (var run = 0; run < 60; run++) {
        final steps = randomSteps(r);
        final ops = <Op>[];
        final seen = <String>[];
        for (final (id, o) in steps) {
          ops.add(Rec(id, o));
          seen.add(id);
          if (r.nextInt(3) == 0) {
            final target = seen[r.nextInt(seen.length)];
            ops.add(
              Settle(target, switch (r.nextInt(4)) {
                0 => const ItsPayment(),
                1 => SameAs('txn:${1 + r.nextInt(4)}'),
                2 => const NotPayment(),
                _ => null,
              }),
            );
          }
        }
        // Then every reading again, as reconcile-all would.
        for (final (id, o) in steps) {
          ops.add(Rec(id, o));
        }
        await (await sameAsMemory(ops, why: 'run $run')).close();
      }
    });
  });

  test('settling a message never recorded throws and writes nothing', () async {
    final store = LedgerStore.open(NativeDatabase.memory());
    await expectLater(store.settle('sms:9', const ItsPayment()), throwsStateError);
    expect(await store.userDecision('sms:9'), isNull);
    expect(await store.observation('sms:9'), isNull);
    await store.close();
  });

  test('decided lists settled messages with their reading; undo removes them; summary follows', () async {
    final store = await sameAsMemory([
      ...twoCandidates(),
      Rec('sms:3', reading(counterparty: 'D', at: t0.add(const Duration(days: 2)), amount: 700)),
    ]);
    expect((await store.summary()).review, 1);
    await store.settle('email:1', const NotPayment());
    await store.settle('sms:3', const SameAs('txn:1'));
    final s = await store.summary();
    expect(s.review, 1, reason: 'sms:3 differs from txn:1: asked again, never merged');
    expect(s.posted, 2, reason: "sms:3's own txn voided");
    expect(await store.reviews(), {
      'sms:3': const Review(['txn:1'], reviewChosenPaymentDiffers),
    });
    final all = await store.decided();
    expect(all.map((d) => d.record.messageId), ['sms:3', 'email:1'], reason: 'newest first');
    expect(all.last.decision, const NotPayment());
    expect(all.last.record.observation.amountMinor, 50000);
    expect(all.last.record.decision, 'skip');
    expect(all.last.decidedAt, fixedClock.toUtc());
    expect((await store.decided(since: t0.add(const Duration(days: 1)))).map((d) => d.record.messageId), ['sms:3']);
    await store.settle('email:1', null);
    expect(await store.userDecision('email:1'), isNull);
    expect((await store.decided()).map((d) => d.record.messageId), ['sms:3']);
    expect((await store.reviews()).keys, unorderedEquals(['email:1', 'sms:3']));
    await store.close();
  });

  group('on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('user_decisions_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a decision persists across opens and re-reads', () async {
      var store = await sameAsMemory(twoCandidates(), executor: NativeDatabase(File(path)));
      await store.settle('email:1', const ItsPayment());
      final id = (await store.observation('email:1'))!.txnId!;
      await store.close();

      store = LedgerStore.open(NativeDatabase(File(path)));
      expect(await store.userDecision('email:1'), const ItsPayment());
      final o = emailReading(parser: 'rule:r9');
      expect(await store.record(message('email:1', o), o), KeepAndRefresh(id));
      expect((await store.posted()).map((t) => t.id), ['txn:1', 'txn:2', id]);
      expect(await store.reviews(), isEmpty);
      await store.close();
    });

    /// A version-1 ledger with data, written by the real code: every table
    /// but `user_decisions` is unchanged in version 2.
    Future<String> v1File({String? at}) async {
      final steps = <Step>[
        for (final op in twoCandidates().cast<Rec>()) (op.id, op.o),
        ('sms:3', reading(reference: 'R1', at: t0.add(const Duration(days: 1)))),
        ('sms:4', reading(kind: ObservationKind.upcoming, at: t0.add(const Duration(days: 2)))),
        ('sms:5', reading(parser: genericParserId, amount: 1200, at: t0.add(const Duration(days: 3)))),
      ];
      final store = LedgerStore.open(NativeDatabase(File(at ?? path)), clock: () => fixedClock);
      for (final (id, o) in steps) {
        await store.record(message(id, o), o);
      }
      await store.close();
      final raw = sqlite3.open(at ?? path);
      for (final t in [
        'user_decisions',
        'split_shares',
        'splits',
        'people',
        'manual_entries',
        'category_choices',
        'payee_profiles',
        'payee_raw_keys',
        'person_vpas',
        'person_vpa_refusals',
        'group_members',
        'split_groups',
      ]) {
        raw.execute('DROP TABLE $t');
      }
      raw.execute('PRAGMA user_version = 1');
      raw.close();
      return at ?? path;
    }

    test('a version-1 ledger upgrades in place: data kept, decisions work', () async {
      await v1File();
      final raw = sqlite3.open(path);
      final before = {
        for (final t in ['observations', 'accounts', 'txns', 'evidence', 'upcoming'])
          t: raw.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(),
      };
      raw.close();
      expect(before['txns'], isNotEmpty);

      final store = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final reviewsBefore = await store.reviews();
      expect(reviewsBefore, contains('email:1'));
      expect(await store.userDecision('email:1'), isNull);
      // Recording again changes nothing: the upgrade kept every row.
      expect(await store.record(message('sms:1', reading(counterparty: 'A')), reading(counterparty: 'A')), isA<Skip>());
      await store.settle('email:1', const NotPayment());
      expect(await store.reviews(), isNot(contains('email:1')));
      await store.close();

      final after = sqlite3.open(path);
      // Upgraded to the current version (2 → 3 adds the split tables).
      expect(after.select('PRAGMA user_version').single.values.single, ledgerSchemaVersion);
      for (final t in ['accounts', 'txns', 'evidence', 'upcoming']) {
        expect(after.select('SELECT * FROM "$t" ORDER BY 1').map((r) => r.values.toString()).toList(), before[t]);
      }
      expect(after.select('SELECT message_id, decision FROM user_decisions').map((r) => r.values), [
        ['email:1', 'notPayment'],
      ]);
      after.close();
    });

    test('two engines opening a version-1 ledger at once both upgrade it', () async {
      final file = path; // this test's file, whatever setUp does after a timeout
      for (var round = 0; round < 5; round++) {
        if (path != file) return;
        await v1File(at: file);
        QueryExecutor connect() => NativeDatabase.createInBackground(File(file), setup: _plainForTests);
        final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
        await Future.wait([stores[0].settle('email:1', const ItsPayment()), stores[1].userDecision('email:1')]);
        expect(await stores[1].userDecision('email:1'), const ItsPayment(), reason: 'round $round');
        for (final s in stores) {
          await s.close();
        }
        File(file).deleteSync();
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  test('migration 1 → 2 gives exactly the version-2 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    final schema = await verifier.schemaAt(1);
    final db = LedgerDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 2);
    await db.close();
  });
}

/// Test-only plaintext connection (production code always passes a key).
void _plainForTests(Database db) {
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}
