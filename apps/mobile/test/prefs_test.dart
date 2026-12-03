import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget;
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/nudges/nudge.dart';
import 'package:money_app/app/prefs.dart';

void main() {
  group('back-compat with settings stored before Prefs', () {
    // Exactly what track_from.dart and setup.dart wrote (Task 2 / first run).
    final dec1 = DateTime(2026, 12);
    final old = {
      'settings:trackFrom': '{"at":${dec1.millisecondsSinceEpoch}}',
      'settings:setup': '{"done":true}',
    };

    test('reads the same values from the same keys', () async {
      final prefs = Prefs(MemoryKeyValueStore({...old}));
      expect(await prefs.read(Prefs.trackFrom), dec1);
      expect(await prefs.read(Prefs.setupDone), isTrue);
      expect(Prefs.trackFrom.key, 'settings:trackFrom');
      expect(Prefs.setupDone.key, 'settings:setup');
    });

    test('writes them byte for byte as before', () async {
      final kv = MemoryKeyValueStore();
      final prefs = Prefs(kv);
      await prefs.write(Prefs.trackFrom, dec1);
      await prefs.write(Prefs.setupDone, true);
      expect(kv.entries, old);
      await prefs.write(Prefs.setupDone, false);
      expect(kv.entries['settings:setup'], '{"done":false}');
    });

    test('unreadable values: no track-from date, setup counts as done', () async {
      final prefs = Prefs(MemoryKeyValueStore({'settings:trackFrom': 'nonsense', 'settings:setup': '{oops'}));
      expect(await prefs.read(Prefs.trackFrom), isNull);
      expect(await prefs.read(Prefs.setupDone), isTrue);
      final empty = Prefs(MemoryKeyValueStore());
      expect(await empty.read(Prefs.setupDone), isNull, reason: 'a new install');
    });

    test('migrate saves the schema version once and keeps every value', () async {
      final kv = MemoryKeyValueStore({...old});
      final prefs = Prefs(kv);
      await prefs.migrate();
      await prefs.migrate();
      expect(kv.entries, {...old, 'settings:version': '{"v":${Prefs.version}}'});
    });
  });

  group('defaults', () {
    test('every setting has its documented default', () async {
      final all = await Prefs(MemoryKeyValueStore()).readAll();
      for (final k in NudgeKind.values) {
        expect(all.get(Prefs.nudgeOn(k)), isTrue, reason: k.name);
      }
      expect(all.get(Prefs.lockScreenDetails), isFalse, reason: 'redacted by default');
      expect(all.get(Prefs.notificationsAsked), isFalse);
      expect(all.get(Prefs.quietHours), const QuietHours(on: true, startMinute: 22 * 60 + 30, endMinute: 8 * 60));
      expect(all.get(Prefs.digest), const DigestSchedule(cadence: DigestCadence.daily, minute: 21 * 60));
      expect(all.get(Prefs.budgets), isEmpty);
      expect(all.get(Prefs.alertThresholds), [80, 100]);
      expect(all.get(Prefs.lock).on, isFalse);
      expect(all.get(Prefs.privacyMode), isFalse);
      expect(all.get(Prefs.lastEntryAccount), isNull);
      expect(all.has(Prefs.quietHours), isFalse);
    });

    test('values round-trip, and bad stored values read as defaults', () async {
      final kv = MemoryKeyValueStore();
      final prefs = Prefs(kv);
      var notified = 0;
      prefs.addListener(() => notified++);
      const q = QuietHours(on: false, startMinute: 23 * 60, endMinute: 6 * 60 + 15);
      const budgets = [MonthlyBudget(limitMinor: 2000000), MonthlyBudget(category: 'food', limitMinor: 500000)];
      await prefs.write(Prefs.quietHours, q);
      await prefs.write(Prefs.budgets, budgets);
      await prefs.write(Prefs.alertThresholds, [100, 50]);
      await prefs.write(Prefs.digest, const DigestSchedule(cadence: DigestCadence.weekly, minute: 9 * 60, weekday: 1));
      await prefs.write(Prefs.lock, const LockPref(on: true, timeout: Duration(minutes: 5)));
      await prefs.write(Prefs.nudgeOn(NudgeKind.digest), false);
      expect(notified, 6);
      final all = await prefs.readAll();
      expect(all.get(Prefs.quietHours), q);
      expect(all.get(Prefs.budgets), budgets);
      expect(all.get(Prefs.alertThresholds), [50, 100]);
      expect(all.get(Prefs.digest).cadence, DigestCadence.weekly);
      expect(all.get(Prefs.lock), const LockPref(on: true, timeout: Duration(minutes: 5)));
      expect(all.get(Prefs.nudgeOn(NudgeKind.digest)), isFalse);
      expect(all.get(Prefs.nudgeOn(NudgeKind.budget)), isTrue);

      kv.entries['settings:quietHours'] = '{"on":true,"start":5000,"end":1}';
      kv.entries['settings:alertThresholds'] = '{"v":["80"]}';
      kv.entries['settings:budgets'] = '{"v":[{"limit":-5},{"limit":100}]}';
      expect(await prefs.read(Prefs.quietHours), const QuietHours());
      expect(await prefs.read(Prefs.alertThresholds), [80, 100]);
      expect(await prefs.read(Prefs.budgets), const [MonthlyBudget(limitMinor: 100)]);
      // The stored format (kept stable: headless engines read it too).
      kv.entries['settings:budgets'] = '{"v":[{"category":null,"limit":2000000},{"category":"food","limit":500000}]}';
      expect(await prefs.read(Prefs.budgets), budgets);

      await prefs.write(Prefs.lastEntryAccount, 'acct:cash');
      expect(kv.entries['settings:entry.lastAccount'], '{"v":"acct:cash"}');
      expect(await prefs.read(Prefs.lastEntryAccount), 'acct:cash');
      await prefs.write(Prefs.lastEntryAccount, null);
      expect(kv.entries.containsKey('settings:entry.lastAccount'), isFalse);
      kv.entries['settings:entry.lastAccount'] = '{"v":7}';
      expect(await prefs.read(Prefs.lastEntryAccount), isNull);
    });

    test('setBudget sets, replaces and removes one budget, keeping the rest', () async {
      final prefs = Prefs(MemoryKeyValueStore());
      await prefs.setBudget(null, 2000000);
      await prefs.setBudget('food', 500000);
      await prefs.setBudget('shopping', 300000);
      await prefs.setBudget('food', 600000);
      expect(await prefs.read(Prefs.budgets), const [
        MonthlyBudget(limitMinor: 2000000),
        MonthlyBudget(category: 'shopping', limitMinor: 300000),
        MonthlyBudget(category: 'food', limitMinor: 600000),
      ]);
      await prefs.setBudget(null, null);
      await prefs.setBudget('shopping', null);
      expect(await prefs.read(Prefs.budgets), const [MonthlyBudget(category: 'food', limitMinor: 600000)]);
      expect(() => prefs.setBudget('food', 0), throwsArgumentError);
    });

    test('a digest schedule changes one field at a time', () {
      const s = DigestSchedule();
      expect(s.copyWith(cadence: DigestCadence.weekly), const DigestSchedule(cadence: DigestCadence.weekly));
      expect(s.copyWith(minute: 600, weekday: 3), const DigestSchedule(minute: 600, weekday: 3));
      expect(s.copyWith(), s);
    });

    test('settings keys are plain and short (keys are not encrypted)', () {
      final keys = [
        Prefs.trackFrom.key,
        Prefs.setupDone.key,
        Prefs.quietHours.key,
        Prefs.digest.key,
        Prefs.budgets.key,
        Prefs.alertThresholds.key,
        Prefs.lock.key,
        Prefs.privacyMode.key,
        Prefs.lockScreenDetails.key,
        Prefs.notificationsAsked.key,
        Prefs.lastEntryAccount.key,
        for (final k in NudgeKind.values) Prefs.nudgeOn(k).key,
      ];
      expect(keys.toSet(), hasLength(keys.length));
      for (final k in keys) {
        expect(k, matches(RegExp(r'^settings:[A-Za-z0-9:._-]{1,100}$')));
      }
    });
  });

  group('quiet hours', () {
    const q = QuietHours();

    test('span midnight', () {
      expect(q.contains(DateTime(2026, 12, 3, 22, 29)), isFalse);
      expect(q.contains(DateTime(2026, 12, 3, 22, 30)), isTrue);
      expect(q.contains(DateTime(2026, 12, 4, 3)), isTrue);
      expect(q.contains(DateTime(2026, 12, 4, 7, 59)), isTrue);
      expect(q.contains(DateTime(2026, 12, 4, 8)), isFalse);
      expect(const QuietHours(on: false).contains(DateTime(2026, 12, 4, 3)), isFalse);
    });

    test('end at the next end time', () {
      expect(q.endAfter(DateTime(2026, 12, 3, 23)), DateTime(2026, 12, 4, 8));
      expect(q.endAfter(DateTime(2026, 12, 4, 2)), DateTime(2026, 12, 4, 8));
      // Month end.
      expect(q.endAfter(DateTime(2026, 12, 31, 23)), DateTime(2027, 1, 1, 8));
      const day = QuietHours(startMinute: 13 * 60, endMinute: 14 * 60);
      expect(day.contains(DateTime(2026, 12, 3, 13, 30)), isTrue);
      expect(day.endAfter(DateTime(2026, 12, 3, 13, 30)), DateTime(2026, 12, 3, 14));
      expect(day.contains(DateTime(2026, 12, 3, 23)), isFalse);
    });
  });
}
