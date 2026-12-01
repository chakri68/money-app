import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/capture/ai_jobs.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_app/features/activity/fix_format_page.dart';
import 'package:money_ingestion/money_ingestion.dart';

import 'formats_test.dart' show stored;
import 'process_queue_test.dart' show FakeCaptureApi;

const m1 =
    'Sent Rs.0.44\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\n'
    'Ref 612300004405\nNot You?';
const m2 =
    'Sent Rs.1.20\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 29/11/26\n'
    'Ref 612300004406\nNot You?';

const payeeLabel = 'Paid to / received from';
const refLabel = 'Reference number';

/// The value currently chosen in a field's dropdown.
String? chosen(WidgetTester t, String label) => t
    .widget<DropdownButtonFormField<FieldChoice?>>(
      find.descendant(
        of: find.byKey(ValueKey('field-$label')),
        matching: find.byType(DropdownButtonFormField<FieldChoice?>),
      ),
    )
    .initialValue
    ?.text;

Future<void> selectButton(WidgetTester t, String label) async {
  await t.tap(find.descendant(of: find.byKey(ValueKey('field-$label')), matching: find.byType(IconButton)));
  await t.pump();
}

Future<void> pickFromDropdown(WidgetTester t, String label, String item) async {
  await t.tap(
    find.descendant(
      of: find.byKey(ValueKey('field-$label')),
      matching: find.byType(DropdownButtonFormField<FieldChoice?>),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text(item).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('payee suggestion is the whole phrase, and tapping words selects a range', (t) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final api = FakeCaptureApi(const []);
    final f = unconfirmedFormats([stored(1, m1), stored(2, m2)], RuleBook()).single;
    await t.pumpWidget(
      MaterialApp(
        home: FixFormatPage(api: api, jobs: AiJobs(api), format: f),
      ),
    );

    // Suggested as one whole option.
    await pickFromDropdown(t, payeeLabel, 'HDFC BANK DIGITAL CREDIT');
    expect(chosen(t, payeeLabel), 'HDFC BANK DIGITAL CREDIT');

    // Select in message: tap first and last word.
    await selectButton(t, payeeLabel);
    // Words are keyed by their offset in the message.
    final payeeStart = m1.indexOf('HDFC BANK');
    await t.tap(find.byKey(ValueKey('word-$payeeStart')));
    await t.pump();
    await t.tap(find.byKey(ValueKey('word-${m1.indexOf('DIGITAL')}')));
    await t.pump();
    expect(chosen(t, payeeLabel), 'HDFC BANK DIGITAL');

    // Picking the suggestion instead; the preview reads the other message with it.
    await t.tap(find.text('Done'));
    await t.pump();
    await pickFromDropdown(t, payeeLabel, 'HDFC BANK DIGITAL CREDIT');
    expect(find.textContaining('−₹1.20 · HDFC BANK DIGITAL CREDIT'), findsOneWidget);
  });

  testWidgets('reference and amount can be marked in the message too', (t) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    const n1 =
        'Update! INR 5,000.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26 for NEFT Cr '
        'ref HSBCN33412345678 Avl bal INR 9,000.00';
    const n2 =
        'Update! INR 7,500.00 deposited in HDFC Bank A/c XX7709 on 01-DEC-26 for NEFT Cr '
        'ref HSBCN33499999999 Avl bal INR 16,500.00';
    final api = FakeCaptureApi(const []);
    final f = unconfirmedFormats([stored(1, n1), stored(2, n2)], RuleBook()).single;
    await t.pumpWidget(
      MaterialApp(
        home: FixFormatPage(api: api, jobs: AiJobs(api), format: f),
      ),
    );
    Finder word(String w) => find.byKey(ValueKey('word-${f.sample.body.indexOf(w)}'));
    final body = f.sample.body;

    // Reference: alphanumeric, not suggested, marked by tapping it twice.
    await selectButton(t, refLabel);
    final ref = body.contains('HSBCN33412345678') ? 'HSBCN33412345678' : 'HSBCN33499999999';
    await t.tap(word(ref));
    await t.pump();
    await t.tap(word(ref));
    await t.pump();
    expect(chosen(t, refLabel), ref);
    await t.tap(find.text('Done'));
    await t.pump();

    // Amount: tapping a non-amount is refused; tapping "INR 5,000.00" keeps the number.
    await selectButton(t, 'Amount');
    await t.tap(word('Update'));
    await t.pump();
    expect(find.textContaining('is not an amount'), findsOneWidget);
    final amountToken = tokenize(body).firstWhere((x) => x.kind == TokenKind.amount);
    await t.tap(find.byKey(ValueKey('word-${amountToken.start}')));
    await t.pump();
    final number = amountToken.text.replaceFirst(RegExp(r'^INR\s*'), '');
    expect(chosen(t, 'Amount'), number);
    await t.tap(find.text('Done'));
    await t.pump();

    // The preview reads the other message's reference.
    final other = body == n1 ? 'HSBCN33499999999' : 'HSBCN33412345678';
    expect(find.textContaining('ref $other'), findsOneWidget);
  });
}
