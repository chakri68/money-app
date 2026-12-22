import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/capture/ai_jobs.dart';
import 'package:money_app/capture/ai_read.dart';
import 'package:money_app/capture/capture_api.dart';
import 'package:money_app/features/settings/ai_read_card.dart';

import 'formats_test.dart' show JobApi;

/// Native side of the job lanes, as the card sees it.
class CardApi extends JobApi {
  CardApi(this.jobs) : super(const []);
  List<Map> jobs;
  final starts = <(String, bool)>[];
  bool accept = true;
  final cancels = <String>[];

  @override
  Future<AiJobStatus> aiJobStatus() async => AiJobStatus.fromList(jobs);

  @override
  Future<bool> aiJobStart(String kind, {bool now = false}) async {
    starts.add((kind, now));
    return accept;
  }

  @override
  Future<void> aiJobCancel(String kind) async => cancels.add(kind);
}

void main() {
  Future<AiJobs> pump(WidgetTester tester, CardApi api, ReadStats stats) async {
    final jobs = AiJobs(api);
    await jobs.reload();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AiReadCard(jobs: jobs, stats: stats, review: 0, hasModel: true)),
    ));
    return jobs;
  }

  testWidgets('a waiting read says so and offers Read now and Stop', (tester) async {
    final api = CardApi([
      {'kind': 'read', 'done': 0, 'total': 0, 'waiting': true},
    ]);
    final jobs = await pump(tester, api, const ReadStats(10, 50));
    expect(find.textContaining('Waits for charging and screen off'), findsOneWidget);
    expect(jobs.modelBusy, isFalse, reason: 'a waiting read does not lock the model');

    await tester.tap(find.text('Read now'));
    await tester.pumpAndSettle();
    expect(find.text('Read now?'), findsOneWidget, reason: 'a long read warns first');
    await tester.tap(find.byKey(const ValueKey('read-now-go')));
    await tester.pumpAndSettle();
    expect(api.starts, [('read', true)]);
    // Stop, on the read now running.
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pump();
    expect(api.cancels, ['read']);
    jobs.dispose();
  });

  testWidgets('a receipt being read (F2) holds the model like any model job', (tester) async {
    final jobs = await pump(tester, CardApi([
      {'kind': 'receipt', 'done': 0, 'total': 1, 'waiting': false},
    ]), const ReadStats(10, 50));
    expect(jobs.modelBusy, isTrue);
    jobs.dispose();
  });

  testWidgets('unusable readings are counted on the card, only when there are some', (tester) async {
    final jobs = await pump(tester, CardApi([]), const ReadStats(50, 50, unusable: 7));
    expect(find.textContaining('50 of 50 money messages read · 7 readings unusable'), findsOneWidget);
    jobs.dispose();
    final clean = await pump(tester, CardApi([]), const ReadStats(50, 50));
    expect(find.textContaining('unusable'), findsNothing);
    clean.dispose();
  });

  testWidgets('a backlog offers reading while charging, or Read now', (tester) async {
    final api = CardApi([]);
    final jobs = await pump(tester, api, const ReadStats(10, 50));
    await tester.tap(find.text('Read 40 messages while charging'));
    await tester.tap(find.text('Read now'));
    await tester.pumpAndSettle();
    expect(find.text('Read now?'), findsOneWidget, reason: 'a long read warns first');
    await tester.tap(find.byKey(const ValueKey('read-now-go')));
    await tester.pumpAndSettle();
    expect(api.starts, [('read', false), ('read', true)]);
    jobs.dispose();
  });

  testWidgets('a few messages read at once, with no Read now', (tester) async {
    final api = CardApi([]);
    final jobs = await pump(tester, api, const ReadStats(10, 10 + backlogThreshold));
    expect(find.text('Read now'), findsNothing);
    await tester.tap(find.textContaining('Read $backlogThreshold messages'));
    expect(api.starts, [('read', false)]);
    jobs.dispose();
  });

  testWidgets('Read now tells the user when the model is busy', (tester) async {
    final api = CardApi([])..accept = false;
    final jobs = await pump(tester, api, const ReadStats(10, 50));
    await tester.tap(find.text('Read now'));
    await tester.pumpAndSettle();
    expect(find.text('Read now?'), findsOneWidget, reason: 'a long read warns first');
    await tester.tap(find.byKey(const ValueKey('read-now-go')));
    await tester.pumpAndSettle();
    expect(find.textContaining('busy'), findsOneWidget);
    jobs.dispose();
  });
}
