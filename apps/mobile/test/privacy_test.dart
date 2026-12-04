// All amounts here are synthetic test data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/home_widget.dart';
import 'package:money_app/app/jobs/job_kind.dart';
import 'package:money_app/app/jobs/job_runner.dart';
import 'package:money_app/app/jobs/saved_insights.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/security/privacy.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/theme.dart';

void main() {
  group('the privacy tile contract (Kotlin PrivacyPref writes the same)', () {
    final rows = [
      for (final l in File('test/contracts/privacy_pref.tsv').readAsLinesSync())
        if (l.trim().isNotEmpty && !l.startsWith('#')) l.split('\t'),
    ];

    test('key and encoding', () {
      expect(Prefs.privacyMode.key, rows.singleWhere((r) => r[0] == 'key')[1]);
      final encodes = rows.where((r) => r[0] == 'encode').toList();
      expect(encodes, hasLength(2));
      for (final r in encodes) {
        expect(Prefs.privacyMode.encode(r[1] == 'true'), r[2]);
      }
    });

    test("the app lock's on, as the tile reads it (fails closed)", () {
      expect(Prefs.lock.key, rows.singleWhere((r) => r[0] == 'lockkey')[1]);
      final rowsOn = rows.where((r) => r[0] == 'lockon').toList();
      expect(rowsOn.length, greaterThanOrEqualTo(5));
      for (final r in rowsOn) {
        expect(Prefs.lock.decode(r[1] == '-' ? null : r[1]).on, r[2] == 'true', reason: r[1]);
      }
    });

    test('decoding', () {
      final decodes = rows.where((r) => r[0] == 'decode').toList();
      expect(decodes.length, greaterThanOrEqualTo(5));
      for (final r in decodes) {
        expect(Prefs.privacyMode.decode(r[1] == '-' ? null : r[1]), r[2] == 'true', reason: r[1]);
      }
    });
  });

  group('PrivacySwitch', () {
    test('round trip: the eye writes the setting; a write elsewhere shows', () async {
      final kv = MemoryKeyValueStore({Prefs.privacyMode.key: '{"v":true}'});
      final prefs = Prefs(kv);
      final privacy = PrivacySwitch(prefs);
      addTearDown(privacy.dispose);
      await Future<void>.delayed(Duration.zero);
      expect(privacy.value, isTrue, reason: 'remembered across starts');

      privacy.value = false;
      await Future<void>.delayed(Duration.zero);
      expect(kv.entries[Prefs.privacyMode.key], '{"v":false}');

      // The tile (Kotlin) writes the store, then tells the app.
      kv.entries[Prefs.privacyMode.key] = '{"v":true}';
      prefs.changedElsewhere();
      await Future<void>.delayed(Duration.zero);
      expect(privacy.value, isTrue);
    });

    test('a write publishes the widget hidden, and shown again (the UI engine listener)', () async {
      final now = DateTime(2026, 12, 3, 12);
      final kv = MemoryKeyValueStore({
        JobLog.keyOf(JobKind.insights): jsonEncode(
          JobRun(
            kind: JobKind.insights,
            period: '2026-12-03',
            startedAt: now,
            finishedAt: now,
            state: SavedInsights(computedAt: now, todaySpentMinor: 125000).toJson(),
          ).toJson(),
        ),
      });
      final prefs = Prefs(kv);
      var redraws = 0;
      final widget = HomeWidget(store: kv, prefs: prefs, refresh: () async => redraws++);
      // As DeviceSession: any settings write publishes.
      prefs.addListener(widget.publish);
      final privacy = PrivacySwitch(prefs);
      addTearDown(privacy.dispose);
      await widget.publish();
      expect(jsonDecode(kv.entries[HomeWidgetFigure.key]!)['text'], '₹1,250');

      privacy.value = true;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(jsonDecode(kv.entries[HomeWidgetFigure.key]!), {'v': 1, 'day': '2026-12-03'});

      privacy.value = false;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(jsonDecode(kv.entries[HomeWidgetFigure.key]!)['text'], '₹1,250');
      expect(redraws, 3);
    });

    testWidgets("the shell's eye is the saved setting", (t) async {
      final kv = MemoryKeyValueStore();
      final prefs = Prefs(kv);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: AppShell(
            prefs: prefs,
            pages: (go) => [
              for (var i = 0; i < 4; i++)
                Builder(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => PrivacyMode.of(context)!.value = !PrivacyMode.of(context)!.value,
                      child: const Amount(12345),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Amount hidden'), findsNothing);
      await t.tap(find.byType(TextButton).first);
      await t.pumpAndSettle();
      expect(await prefs.read(Prefs.privacyMode), isTrue);
      expect(find.bySemanticsLabel('Amount hidden'), findsWidgets);

      // Settings → Security (or the tile) turns it off.
      await prefs.write(Prefs.privacyMode, false);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Amount hidden'), findsNothing);
    });
  });
}
