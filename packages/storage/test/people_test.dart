// All names, phone numbers, UPI ids and amounts in this file are synthetic
// test data.
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions, QueryExecutor;
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';
import 'package:money_storage/money_storage.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'drift/ledger/generated/schema.dart';
import 'drift/ledger/generated/schema_v5.dart' show DatabaseAtV5;
import 'drift/ledger/generated/schema_v6.dart' show DatabaseAtV6;
import 'ledger_store_test.dart' show fixedClock, reading;
import 'splits_test.dart' show post;

const ashaPhone = '+919876543210';

/// `split_shares` as it was before schema 8 (no `paid_minor`).
const v7Shares = 'SELECT split_id, person_id, position, amount_minor, weight, settled_at FROM split_shares';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('people API', () {
    late LedgerStore store;
    setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock));
    tearDown(() => store.close());

    test('by name: found by its key, remembered once; blank refused', () async {
      final a = await store.personNamed('  Asha   Rao ');
      expect((a.name, a.phone), ('Asha Rao', null));
      expect(a.vpas, isEmpty);
      expect(await store.personNamed('asha rao'), a);
      expect(() => store.personNamed('  '), throwsArgumentError);
      expect(await store.people(), [a]);
      expect(await store.person(a.id), a);
      expect(await store.person(999), isNull);
    });

    test('by phone: a person known by that number is reused, however it is written', () async {
      final a = await store.personWithPhone('98765 43210', name: 'Asha');
      expect((a.name, a.phone), ('Asha', ashaPhone));
      for (final raw in ['+91 98765-43210', '09876543210', '919876543210']) {
        expect(await store.personWithPhone(raw, name: 'Asha R (work)'), a, reason: raw);
      }
      expect(await store.people(), hasLength(1));
    });

    test('by phone: a known name without a number gains it; with another number, a new person told apart', () async {
      final named = await store.personNamed('Asha');
      final a = await store.personWithPhone('9876543210', name: 'asha');
      expect((a.id, a.name, a.phone), (named.id, 'Asha', ashaPhone));
      final other = await store.personWithPhone('9123456789', name: 'Asha');
      expect((other.name, other.phone), ('Asha (…6789)', '+919123456789'));
      expect(other.id, isNot(a.id));
      final third = await store.personWithPhone('+44 20 7946 0958', name: 'Ravi');
      expect((third.name, third.phone), ('Ravi', '+442079460958'));
    });

    test('by phone: no name: named by the number; not a number: by name; neither: refused', () async {
      final a = await store.personWithPhone('9876543210');
      expect(a.name, ashaPhone);
      final b = await store.personWithPhone('12345', name: 'Meera');
      expect((b.name, b.phone), ('Meera', null));
      expect(() => store.personWithPhone('12345'), throwsArgumentError);
    });

    test('by UPI id: the person it is on, else the one whose phone it is, else someone new', () async {
      final a = await store.personWithPhone('9876543210', name: 'Asha');
      final byPhone = await store.personWithVpa('9876543210@YBL');
      expect(byPhone.id, a.id);
      expect(byPhone.vpas, {'9876543210@ybl'});
      expect((await store.personWithVpa('9876543210@ybl', name: 'Someone')).id, a.id);
      final r = await store.personWithVpa('ravi.k@okicici');
      expect(r.name, 'ravi.k');
      expect(r.vpas, {'ravi.k@okicici'});
      final m = await store.personWithVpa('meera1@paytm', name: 'Meera');
      expect(m.name, 'Meera');
      expect(m.vpas, {'meera1@paytm'});
      expect(() => store.personWithVpa('not a vpa'), throwsArgumentError);
      expect((await store.personOfVpa('MEERA1@paytm'))?.id, m.id);
      expect((await store.personOfVpa('9876543210@okaxis'))?.id, a.id, reason: 'by phone, read only');
      expect((await store.person(a.id))!.vpas, {'9876543210@ybl'});
      expect(await store.personOfVpa('nobody@ybl'), isNull);
    });

    test('add and remove UPI ids; adding one someone else has moves it', () async {
      final a = await store.personNamed('Asha');
      final b = await store.personNamed('Ravi');
      expect((await store.addPersonVpa(a.id, ' Asha@OkAxis ')).vpas, {'asha@okaxis'});
      expect((await store.addPersonVpa(a.id, 'asha2@ybl')).vpas, {'asha@okaxis', 'asha2@ybl'});
      expect((await store.addPersonVpa(b.id, 'asha2@ybl')).vpas, {'asha2@ybl'});
      expect((await store.person(a.id))!.vpas, {'asha@okaxis'});
      expect((await store.removePersonVpa(a.id, 'ASHA@okaxis')).vpas, isEmpty);
      expect((await store.removePersonVpa(a.id, 'asha2@ybl')).vpas, isEmpty, reason: 'not theirs: nothing');
      expect((await store.person(b.id))!.vpas, {'asha2@ybl'});
      expect(() => store.addPersonVpa(a.id, 'nope'), throwsArgumentError);
      expect(() => store.addPersonVpa(999, 'x1@ybl'), throwsStateError);
    });

    test('rename: splits follow; a name someone else has is a conflict', () async {
      final txn = await post(store, 'sms:1', reading(amount: 1000));
      await store.saveSplit(txn, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('Asha', 500)]);
      final a = (await store.people()).single;
      expect((await store.renamePerson(a.id, ' asha  rao ')).name, 'asha rao');
      expect((await store.renamePerson(a.id, 'Asha Rao')).name, 'Asha Rao', reason: 'a change of case');
      expect((await store.split(txn))!.shares.single.person.name, 'Asha Rao');
      await store.personNamed('Ravi');
      await expectLater(
        store.renamePerson(a.id, 'RAVI'),
        throwsA(isA<PersonConflict>().having((e) => e.kind, 'kind', PersonConflictKind.nameTaken)),
      );
      expect(() => store.renamePerson(a.id, ' '), throwsArgumentError);
      expect((await store.person(a.id))!.name, 'Asha Rao');
    });

    test('a share by person id wins over its name: a stale name never makes a new person', () async {
      final txn = await post(store, 'sms:1', reading(amount: 1000));
      final a = await store.personNamed('Asha');
      await store.renamePerson(a.id, 'Asha Rao');
      final s = await store.saveSplit(
        txn,
        method: SplitMethod.equal,
        yourMinor: 500,
        shares: [ShareInput('Asha', 500, personId: a.id)],
      );
      expect((s.shares.single.person.id, s.shares.single.person.name), (a.id, 'Asha Rao'));
      expect((await store.people()).map((p) => p.name), ['Asha Rao']);
      // An id no longer remembered (merged away) falls back to the name.
      final again = await store.saveSplit(
        txn,
        method: SplitMethod.equal,
        yourMinor: 500,
        shares: const [ShareInput('Asha Rao', 500, personId: 999)],
      );
      expect(again.shares.single.person.id, a.id);
      await expectLater(
        store.saveSplit(
          txn,
          method: SplitMethod.amounts,
          yourMinor: 400,
          shares: [
            ShareInput('X', 300, personId: a.id),
            const ShareInput('asha rao', 300),
          ],
        ),
        throwsA(isA<InvalidSplit>()),
      );
    });

    test('a split\'s people carry their phone and UPI ids', () async {
      final txn = await post(store, 'sms:1', reading(amount: 1000));
      final a = await store.personWithPhone('9876543210', name: 'Asha');
      await store.addPersonVpa(a.id, 'asha@okaxis');
      await store.saveSplit(txn, method: SplitMethod.equal, yourMinor: 500, shares: const [ShareInput('asha', 500)]);
      expect((await store.split(txn))!.shares.single.person, (await store.person(a.id))!);
    });

    group('merge', () {
      Future<String> splitWith(String id, int total, List<(String, int, int?)> shares, SplitMethod method) async {
        final txn = await post(store, id, reading(amount: total, reference: id));
        final theirs = shares.fold(0, (a, s) => a + s.$2);
        await store.saveSplit(
          txn,
          method: method,
          yourMinor: total - theirs,
          yourWeight: method == SplitMethod.shares ? 1 : null,
          shares: [for (final (n, a, w) in shares) ShareInput(n, a, weight: w)],
        );
        return txn;
      }

      test('moves parts, UPI ids and phone; parts of one split add up exactly', () async {
        final only = await splitWith('sms:1', 90001, [('Asha', 30000, null), ('Ravi', 30000, null)], SplitMethod.equal);
        final both = await splitWith('sms:2', 10001, [('Asha', 3333, null), ('A. Rao', 3333, null)], SplitMethod.equal);
        final weighted = await splitWith('sms:3', 1000, [('Asha', 250, 1), ('A. Rao', 500, 2)], SplitMethod.shares);
        final dup = (await store.people()).firstWhere((p) => p.name == 'A. Rao');
        await store.personWithPhone('9876543210', name: 'A. Rao');
        await store.addPersonVpa(dup.id, 'arao@ybl');
        final asha = (await store.people()).firstWhere((p) => p.name == 'Asha');

        final merged = await store.mergePeople(dup.id, into: asha.id);
        expect((merged.id, merged.name, merged.phone), (asha.id, 'Asha', ashaPhone));
        expect(merged.vpas, {'arao@ybl'});
        expect(await store.person(dup.id), isNull);
        expect((await store.people()).map((p) => p.name), ['Asha', 'Ravi']);

        final s1 = (await store.split(only))!;
        expect([for (final x in s1.shares) (x.person.name, x.amountMinor)], [('Asha', 30000), ('Ravi', 30000)]);
        expect(s1.method, SplitMethod.equal, reason: 'untouched');
        final s2 = (await store.split(both))!;
        expect([for (final x in s2.shares) (x.person.name, x.amountMinor)], [('Asha', 6666)]);
        expect(s2.yourMinor + s2.shares.single.amountMinor, 10001);
        expect(s2.method, SplitMethod.amounts, reason: 'the parts are no longer equal');
        final s3 = (await store.split(weighted))!;
        expect([for (final x in s3.shares) (x.amountMinor, x.weight)], [(750, 3)]);
        expect(s3.method, SplitMethod.shares);
        expect(s3.parts.totalMinor, 1000);
      });

      test('both parts settled: one settled part, the later date; a phone on both keeps the target\'s', () async {
        final txn = await splitWith('sms:1', 1000, [('Asha', 300, null), ('A. Rao', 300, null)], SplitMethod.amounts);
        final a = await store.personWithPhone('9876543210', name: 'Asha');
        final d = await store.personWithPhone('9123456789', name: 'A. Rao');
        await store.settleShare(txn, a.id, settled: true);
        await store.settleShare(txn, d.id, settled: true);
        final merged = await store.mergePeople(d.id, into: a.id);
        expect(merged.phone, ashaPhone);
        final s = (await store.split(txn))!;
        expect([for (final x in s.shares) (x.amountMinor, x.settled)], [(600, true)]);
      });

      test('one part settled and the other open: a conflict, nothing changed', () async {
        final txn = await splitWith('sms:1', 1000, [('Asha', 300, null), ('A. Rao', 300, null)], SplitMethod.amounts);
        final people = await store.people();
        final d = people.firstWhere((p) => p.name == 'A. Rao');
        final a = people.firstWhere((p) => p.name == 'Asha');
        await store.addPersonVpa(d.id, 'arao@ybl');
        await store.settleShare(txn, d.id, settled: true);
        final before = await store.split(txn);
        final everyone = await store.people();
        await expectLater(
          store.mergePeople(d.id, into: a.id),
          throwsA(isA<PersonConflict>().having((e) => e.kind, 'kind', PersonConflictKind.splitsDiffer)),
        );
        expect(await store.people(), everyone);
        expect(
          [for (final x in (await store.split(txn))!.shares) (x.person.id, x.amountMinor, x.settled)],
          [for (final x in before!.shares) (x.person.id, x.amountMinor, x.settled)],
        );
        expect((await store.person(d.id))!.vpas, {'arao@ybl'});
      });

      test('refuses itself or someone missing', () async {
        final a = await store.personNamed('Asha');
        expect(() => store.mergePeople(a.id, into: a.id), throwsStateError);
        expect(() => store.mergePeople(a.id, into: 999), throwsStateError);
      });
    });

    test('VPA memory: phone-number UPI ids in payments are added to their person, once', () async {
      final a = await store.personWithPhone('9876543210', name: 'Asha');
      await post(store, 'sms:1', reading(direction: Direction.credit, counterparty: 'UPI/9876543210@ybl/Dinner'));
      final texts = [for (final t in await store.posted()) ?t.counterparty];
      expect(await store.rememberVpas(texts), 1);
      expect((await store.person(a.id))!.vpas, {'9876543210@ybl'});
      expect(await store.rememberVpas(texts), 0);
      expect(await store.rememberVpas(['stranger@okaxis', 'shop@upi']), 0);
    });
  });

  group('people API: phone, not theirs, conflicts', () {
    late LedgerStore store;
    setUp(() => store = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock));
    tearDown(() => store.close());

    test('a removed UPI id is not theirs: VPA memory never adds it back; adding it by hand does', () async {
      final a = await store.personWithPhone('9876543210', name: 'Asha');
      expect(await store.rememberVpas(['UPI/9876543210@ybl/x']), 1);
      await store.removePersonVpa(a.id, '9876543210@YBL');
      expect((await store.person(a.id))!.vpas, isEmpty);
      expect(await store.rememberVpas(['UPI/9876543210@ybl/x']), 0);
      expect(await store.personOfVpa('9876543210@ybl'), isNull);
      expect((await store.personWithVpa('9876543210@ybl', name: 'Shop')).name, 'Shop', reason: 'not matched to Asha');
      expect((await store.addPersonVpa(a.id, '9876543210@ybl')).vpas, {'9876543210@ybl'});
      await store.removePersonVpa(a.id, '9876543210@ybl');
      expect(await store.rememberVpas(['9876543210@ybl']), 0);
      expect(await store.rememberVpas(['9876543210@okaxis']), 1, reason: 'only that UPI id is refused');
    });

    test('change or clear a phone: UPI ids learned from the old number go; a taken number conflicts', () async {
      final a = await store.personWithPhone('9876543210', name: 'Asha');
      await store.rememberVpas(['9876543210@ybl']);
      await store.addPersonVpa(a.id, 'asha@okaxis');
      final changed = await store.setPersonPhone(a.id, '+91 91234 56789');
      expect(changed.phone, '+919123456789');
      expect(changed.vpas, {'asha@okaxis'});
      expect((await store.setPersonPhone(a.id, '91234-56789')).phone, '+919123456789', reason: 'same: no change');
      final r = await store.personWithPhone('9000000001', name: 'Ravi');
      await expectLater(
        store.setPersonPhone(r.id, '09123456789'),
        throwsA(isA<PersonConflict>().having((e) => e.kind, 'kind', PersonConflictKind.numberTaken)),
      );
      expect(() => store.setPersonPhone(r.id, 'abc'), throwsArgumentError);
      final cleared = await store.setPersonPhone(a.id, ' ');
      expect(cleared.phone, isNull);
      expect((await store.personWithPhone('9123456789', name: 'Someone')).id, isNot(a.id));
    });

    test('told apart by the stored name as written, not the contact\'s casing', () async {
      await store.personWithPhone('9876543210', name: 'Asha Rao');
      final other = await store.personWithPhone('9876543211', name: 'asha rao');
      expect(other.name, 'Asha Rao (…3211)');
    });

    test('a merge conflict names every blocking split', () async {
      Future<String> split(String id, int total) async {
        final txn = await post(store, id, reading(amount: total, reference: id));
        await store.saveSplit(
          txn,
          method: SplitMethod.amounts,
          yourMinor: total - 200,
          shares: const [ShareInput('Asha', 100), ShareInput('A. Rao', 100)],
        );
        return txn;
      }

      final t1 = await split('sms:1', 1000);
      final t2 = await split('sms:2', 2000);
      await split('sms:3', 3000);
      final people = await store.people();
      final a = people.firstWhere((p) => p.name == 'Asha');
      final d = people.firstWhere((p) => p.name == 'A. Rao');
      await store.settleShare(t1, d.id, settled: true);
      await store.settleShare(t2, a.id, settled: true);
      final conflict = await store
          .mergePeople(d.id, into: a.id)
          .then<PersonConflict?>((_) => null, onError: (Object e) => e as PersonConflict);
      expect(conflict!.txnIds, [t1, t2]..sort());
    });

    test('property: a merge keeps every split exact and each total of the two people, or changes nothing', () async {
      final rnd = Random(20261204);
      var merged = 0, refused = 0;
      for (var round = 0; round < 40; round++) {
        final s = LedgerStore.open(NativeDatabase.memory(), clock: () => fixedClock);
        final txns = <String>[];
        for (var i = 0; i < 6; i++) {
          final total = 300 + rnd.nextInt(100000);
          final txn = await post(s, 'sms:$i', reading(amount: total, reference: 'r$round-$i'));
          txns.add(txn);
          final names = [
            for (final n in ['A', 'B', 'C'])
              if (rnd.nextBool()) n,
          ];
          if (names.isEmpty) names.add('B');
          final method = SplitMethod.values[rnd.nextInt(SplitMethod.values.length)];
          final parts = switch (method) {
            SplitMethod.equal => splitEqually(total, names.length),
            SplitMethod.shares => splitByShares(total, you: 1, others: [for (final _ in names) 1 + rnd.nextInt(3)]),
            SplitMethod.amounts => splitByAmounts(total, [
              for (final _ in names) 1 + rnd.nextInt(total ~/ (names.length + 1)),
            ]),
          };
          final weights = method == SplitMethod.shares ? [for (final _ in names) 1 + rnd.nextInt(3)] : null;
          await s.saveSplit(
            txn,
            method: method,
            yourMinor: parts.yourMinor,
            yourWeight: weights == null ? null : 1,
            shares: [for (final (k, n) in names.indexed) ShareInput(n, parts.othersMinor[k], weight: weights?[k])],
          );
          for (final x in (await s.split(txn))!.shares) {
            if (rnd.nextInt(3) == 0) await s.settleShare(txn, x.person.id, settled: true);
          }
        }
        final people = {for (final p in await s.people()) p.name: p.id};
        if (!people.containsKey('A') || !people.containsKey('B')) {
          await s.close();
          continue;
        }
        Future<Map<int, (int, int)>> totals() async {
          final out = <int, (int, int)>{};
          for (final split in await s.splits()) {
            for (final x in split.shares) {
              final (settled, open) = out[x.person.id] ?? (0, 0);
              out[x.person.id] = x.settled ? (settled + x.amountMinor, open) : (settled, open + x.amountMinor);
            }
          }
          return out;
        }

        Future<List<String>> state() async => [
          for (final split in await s.splits())
            '${split.txnId} ${split.method} ${split.yourMinor} ${[for (final x in split.shares) '${x.person.id}:${x.amountMinor}:${x.settled}']}',
        ];
        final before = await totals();
        final beforeState = await state();
        final a = people['A']!, b = people['B']!;
        try {
          await s.mergePeople(b, into: a);
          merged++;
          final after = await totals();
          final (aSettled, ao) = before[a] ?? (0, 0);
          final (bs, bo) = before[b] ?? (0, 0);
          expect(after[a], (aSettled + bs, ao + bo), reason: 'round $round');
          expect(after.containsKey(b), isFalse);
          if (people['C'] case final c?) expect(after[c], before[c]);
        } on PersonConflict {
          refused++;
          expect(await state(), beforeState, reason: 'round $round: nothing changed');
        }
        for (final split in await s.splits()) {
          expect(split.parts.totalMinor, split.totalMinor, reason: 'round $round');
        }
        await s.close();
      }
      expect(merged, greaterThan(5));
      expect(refused, greaterThan(0));
    });
  });

  group('schema versions 6 and 7 (people: phone, UPI ids, not theirs) on a file', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('people_test');
      path = '${dir.path}/ledger.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// A ledger with people and splits at schema 5: its tables, indexes and
    /// version are exactly those of a v5 file (checked against one created
    /// from the v5 schema).
    Future<String> v5File({String? key}) async {
      void setup(Database db) => key == null ? null : prepareLedgerConnection(db, hexKey: key);
      final s = LedgerStore.open(NativeDatabase(File(path), setup: setup), clock: () => fixedClock);
      final txn = await post(s, 'sms:1', reading(amount: 1000));
      await s.saveSplit(
        txn,
        method: SplitMethod.equal,
        yourMinor: 334,
        shares: const [ShareInput('Asha', 333), ShareInput('Ravi', 333)],
      );
      await s.settleShare(txn, (await s.people()).first.id, settled: true);
      await s.setPayeeCategory(const PayeeKey(Direction.debit, 'shop'), 'food');
      await s.close();
      final raw = sqlite3.open(path);
      setup(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('DROP TABLE person_vpas');
      raw.execute('DROP INDEX people_phone');
      raw.execute('ALTER TABLE people DROP COLUMN phone');
      raw.execute('PRAGMA user_version = 5');
      raw.close();
      return txn;
    }

    Set<String> schemaOf(String file) {
      final db = sqlite3.open(file);
      try {
        final out = <String>{};
        for (final r in db.select("SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")) {
          final name = r['name'] as String;
          if (r['type'] == 'table') {
            final cols = db
                .select('PRAGMA table_info("$name")')
                .map((c) => '${c['name']} ${c['type']} ${c['notnull']} ${c['pk']}');
            out.add('table $name ${cols.join(', ')}');
          } else {
            final unique = db.select('PRAGMA index_list("${r['tbl_name']}")').where((i) => i['name'] == name);
            final cols = db.select('PRAGMA index_info("$name")').map((c) => c['name']);
            out.add('${r['type']} $name on ${r['tbl_name']} (${cols.join(', ')}) unique ${unique.single['unique']}');
          }
        }
        return out;
      } finally {
        db.close();
      }
    }

    const tables = [
      'observations',
      'accounts',
      'txns',
      'evidence',
      'upcoming',
      'user_decisions',
      'people',
      'splits',
      'split_shares',
      'manual_entries',
      'category_choices',
      'payee_profiles',
      'payee_raw_keys',
    ];

    Map<String, List<String>> dump(String file, {bool withoutPhone = false}) {
      final db = sqlite3.open(file);
      try {
        return {
          for (final t in tables)
            t: db
                .select(switch (t) {
                  'people' when withoutPhone => 'SELECT id, name, name_key, created_at FROM people ORDER BY 1',
                  // Schema 8 adds paid_minor (checked on its own).
                  'split_shares' => '$v7Shares ORDER BY 1',
                  _ => 'SELECT * FROM "$t" ORDER BY 1',
                })
                .map((r) => r.values.toString())
                .toList(),
        };
      } finally {
        db.close();
      }
    }

    int version() {
      final raw = sqlite3.open(path);
      try {
        return raw.select('PRAGMA user_version').single.values.single! as int;
      } finally {
        raw.close();
      }
    }

    test('the test file is a real v5 file', () async {
      await v5File();
      final reference = '${dir.path}/v5.db';
      final v5 = DatabaseAtV5(NativeDatabase(File(reference)));
      await v5.customSelect('SELECT 1').get();
      await v5.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 5);
    });

    Future<void> expectUpgraded(LedgerStore s, String txn) async {
      final people = await s.people();
      expect([for (final p in people) (p.name, p.phone, p.vpas.length)], [('Asha', null, 0), ('Ravi', null, 0)]);
      final split = (await s.split(txn))!;
      expect(
        [for (final x in split.shares) (x.person.name, x.amountMinor, x.settled, x.paidMinor)],
        [('Asha', 333, true, 333), ('Ravi', 333, false, 0)],
        reason: 'a share settled before schema 8 counts as paid in full',
      );
      // The new columns and table work.
      final a = await s.personWithPhone('98765 43210', name: 'asha');
      expect((a.id, a.phone), (people.first.id, ashaPhone));
      expect((await s.addPersonVpa(a.id, 'asha@okaxis')).vpas, {'asha@okaxis'});
    }

    test('a v5 ledger upgrades in place: every row kept, people gain no phone until given', () async {
      final txn = await v5File();
      final before = dump(path);
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect([for (final p in await s.people()) p.phone], [null, null]);
      await s.close();
      expect(version(), 8);
      expect(dump(path, withoutPhone: true), before, reason: 'no row of the v5 tables changed');
      final again = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectUpgraded(again, txn);
      await again.close();
    });

    test('a 5 → 6 upgrade cut short (column added, index and table not made, version 5) completes', () async {
      final txn = await v5File();
      final raw = sqlite3.open(path);
      raw.execute('ALTER TABLE people ADD COLUMN phone TEXT NULL');
      raw.close();
      final s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectUpgraded(s, txn);
      await s.close();
      expect(version(), 8);
      final reference = '${dir.path}/fresh.db';
      final fresh = LedgerStore.open(NativeDatabase(File(reference)), clock: () => fixedClock);
      await fresh.people();
      await fresh.close();
      expect(schemaOf(path), schemaOf(reference));
    });

    test('a 5 → 6 upgrade run again (everything made, version 5) changes nothing', () async {
      final txn = await v5File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      await expectUpgraded(s, txn);
      await s.close();
      final before = dump(path);
      final raw = sqlite3.open(path);
      raw.execute('PRAGMA user_version = 5');
      raw.close();
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.people()).first.vpas, {'asha@okaxis'});
      await s.close();
      expect(dump(path), before);
      expect(version(), 8);
    });

    test('two engines opening an encrypted v5 ledger at once both upgrade it, rows kept', () async {
      const key = 'd4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4d4';
      void setup(Database db) => prepareLedgerConnection(db, hexKey: key);
      for (var round = 0; round < 5; round++) {
        final txn = await v5File(key: key);
        QueryExecutor connect() => NativeDatabase.createInBackground(File(path), setup: setup);
        final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
        await Future.wait([stores[0].personWithPhone('9123456789', name: 'Ravi'), stores[1].people()]);
        expect((await stores[1].people()).last.phone, '+919123456789', reason: 'round $round');
        final split = (await stores[1].split(txn))!;
        expect(
          [for (final x in split.shares) (x.person.name, x.amountMinor, x.settled)],
          [('Asha', 333, true), ('Ravi', 333, false)],
        );
        for (final x in stores) {
          await x.close();
        }
        final raw = sqlite3.open(path);
        setup(raw);
        expect(raw.select('PRAGMA user_version').single.values.single, 8);
        expect(raw.select('PRAGMA integrity_check').single.values.single, 'ok');
        raw.close();
        final plain = sqlite3.open(path);
        expect(() => plain.select('SELECT count(*) FROM people'), throwsA(anything), reason: 'still encrypted');
        plain.close();
        for (final f in dir.listSync()) {
          f.deleteSync();
        }
      }
    });

    /// A ledger with people (a phone, UPI ids), splits and a settled share
    /// at schema 6, encrypted with [key] when given.
    Future<String> v6File({String? key}) async {
      void setup(Database db) => key == null ? null : prepareLedgerConnection(db, hexKey: key);
      final txn = await v5File(key: key);
      final s = LedgerStore.open(NativeDatabase(File(path), setup: setup), clock: () => fixedClock);
      final a = await s.personWithPhone('9876543210', name: 'Asha');
      await s.addPersonVpa(a.id, 'asha@okaxis');
      await s.rememberVpas(['9876543210@ybl']);
      await s.close();
      final raw = sqlite3.open(path);
      setup(raw);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('PRAGMA user_version = 6');
      raw.close();
      return txn;
    }

    test('the v6 test file is a real v6 file', () async {
      await v6File();
      final reference = '${dir.path}/v6.db';
      final v6 = DatabaseAtV6(NativeDatabase(File(reference)));
      await v6.customSelect('SELECT 1').get();
      await v6.close();
      expect(schemaOf(path), schemaOf(reference));
      expect(version(), 6);
    });

    test('an encrypted 6 → 7 upgrade cut short (table made, version 6) completes; nothing changed', () async {
      const key = 'e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5e5';
      void setup(Database db) => prepareLedgerConnection(db, hexKey: key);
      final txn = await v6File(key: key);
      var raw = sqlite3.open(path);
      setup(raw);
      raw.execute(
        'CREATE TABLE person_vpa_refusals (vpa TEXT NOT NULL, person_id INTEGER NOT NULL, '
        'refused_at INTEGER NOT NULL, PRIMARY KEY (vpa, person_id))',
      );
      raw.close();
      final s = LedgerStore.open(NativeDatabase(File(path), setup: setup), clock: () => fixedClock);
      final asha = (await s.people()).firstWhere((p) => p.name == 'Asha');
      expect(asha.vpas, {'asha@okaxis', '9876543210@ybl'});
      await s.removePersonVpa(asha.id, '9876543210@ybl');
      expect(await s.rememberVpas(['9876543210@ybl']), 0);
      expect((await s.split(txn))!.shares, hasLength(2));
      await s.close();
      raw = sqlite3.open(path);
      setup(raw);
      expect(raw.select('PRAGMA user_version').single.values.single, 8);
      expect(raw.select('PRAGMA integrity_check').single.values.single, 'ok');
      raw.close();
    });

    test('two engines opening a v6 ledger at once both upgrade it', () async {
      for (var round = 0; round < 5; round++) {
        final txn = await v6File();
        final before = dump(path);
        QueryExecutor connect() => NativeDatabase.createInBackground(File(path), setup: _plainForTests);
        final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
        final asha = (await stores[0].people()).firstWhere((p) => p.name == 'Asha');
        await Future.wait([stores[0].removePersonVpa(asha.id, '9876543210@ybl'), stores[1].people()]);
        expect(await stores[1].rememberVpas(['9876543210@ybl']), 0, reason: 'round $round');
        expect((await stores[1].split(txn))!.shares, hasLength(2));
        for (final x in stores) {
          await x.close();
        }
        expect(version(), 8);
        final after = dump(path);
        for (final t in tables) {
          if (t != 'people') expect(after[t], before[t], reason: '$t, round $round');
        }
        for (final f in dir.listSync()) {
          f.deleteSync();
        }
      }
    });

    test('a v6 ledger gains the not-theirs table (6 → 7), every row kept', () async {
      final txn = await v5File();
      var s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      final a = await s.personWithPhone('9876543210', name: 'Asha');
      await s.addPersonVpa(a.id, 'asha@okaxis');
      await s.close();
      var raw = sqlite3.open(path);
      raw.execute('ALTER TABLE split_shares DROP COLUMN paid_minor');
      raw.execute('DROP TABLE person_vpa_refusals');
      raw.execute('PRAGMA user_version = 6');
      raw.close();
      final before = dump(path);
      s = LedgerStore.open(NativeDatabase(File(path)), clock: () => fixedClock);
      expect((await s.person(a.id))!.vpas, {'asha@okaxis'});
      await s.removePersonVpa(a.id, '9876543210@ybl');
      expect(await s.rememberVpas(['9876543210@ybl']), 0);
      expect((await s.split(txn))!.shares, hasLength(2));
      await s.close();
      expect(dump(path), before);
      expect(version(), 8);
    });

    test('two engines opening a v5 ledger at once both upgrade it', () async {
      for (var round = 0; round < 5; round++) {
        final txn = await v5File();
        QueryExecutor connect() => NativeDatabase.createInBackground(File(path), setup: _plainForTests);
        final stores = await Future.wait([LedgerStore.openReady(connect), LedgerStore.openReady(connect)]);
        await Future.wait([stores[0].personWithPhone('9123456789', name: 'Ravi'), stores[1].people()]);
        expect((await stores[1].people()).last.phone, '+919123456789', reason: 'round $round');
        expect((await stores[1].split(txn))!.shares, hasLength(2));
        for (final x in stores) {
          await x.close();
        }
        for (final f in dir.listSync()) {
          f.deleteSync();
        }
      }
    });
  });

  test('migrations from every version (1 to 7) give exactly the version-8 schema', () async {
    final verifier = SchemaVerifier(GeneratedHelper());
    for (final from in [1, 2, 3, 4, 5, 6, 7]) {
      final schema = await verifier.schemaAt(from);
      final db = LedgerDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 8);
      await db.close();
    }
  });
}

/// Test-only plaintext connection (production code always passes a key).
void _plainForTests(Database db) {
  db.execute('PRAGMA busy_timeout = 5000');
  db.execute('PRAGMA journal_mode = WAL');
}
