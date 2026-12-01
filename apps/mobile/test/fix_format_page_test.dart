import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/capture/ai_jobs.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_app/features/activity/fix_format_page.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'formats_test.dart' show stored;
import 'process_queue_test.dart' show FakeCaptureApi;

const m1 = 'Sent Rs.0.44\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\n'
    'Ref 612300004405\nNot You?';
const m2 = 'Sent Rs.1.20\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 29/11/26\n'
    'Ref 612300004406\nNot You?';

void main() {
  testWidgets('payee suggestion is the whole phrase, and tapping words selects a range', (t) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final api = FakeCaptureApi(const []);
    final f = unconfirmedFormats([stored(1, m1), stored(2, m2)], RuleBook()).single;
    await t.pumpWidget(MaterialApp(
      home: FixFormatPage(api: api, jobs: AiJobs(api), format: f),
    ));

    // Suggested as one chip.
    expect(find.widgetWithText(ChoiceChip, 'HDFC BANK DIGITAL CREDIT'), findsOneWidget);

    // Select in message: tap first and last word.
    await t.tap(find.text('Select in message').first);
    await t.pump();
    // Words are keyed by their offset in the message.
    final payeeStart = m1.indexOf('HDFC BANK');
    await t.tap(find.byKey(ValueKey('word-$payeeStart')));
    await t.pump();
    await t.tap(find.byKey(ValueKey('word-${m1.indexOf('DIGITAL')}')));
    await t.pump();
    expect(find.widgetWithText(ChoiceChip, 'HDFC BANK DIGITAL'), findsOneWidget);
    expect(
        t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'HDFC BANK DIGITAL')).selected, isTrue);

    // Picking the suggestion instead; the preview reads the other message with it.
    await t.tap(find.text('Done'));
    await t.pump();
    await t.tap(find.widgetWithText(ChoiceChip, 'HDFC BANK DIGITAL CREDIT'));
    await t.pump();
    expect(find.textContaining('−₹1.20 · HDFC BANK DIGITAL CREDIT'), findsOneWidget);
  });
}
