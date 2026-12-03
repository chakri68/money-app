import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/capture/ai_jobs.dart';
import 'package:money_app/capture/formats.dart';
import 'package:money_app/features/settings/fix_format_page.dart';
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

/// Selects [start, end) of the message as a long-press and drag would, then
/// taps [menuItem] in the selection toolbar.
Future<void> selectAndChoose(WidgetTester t, int start, int end, String menuItem) async {
  final state = t.state<EditableTextState>(
    find.descendant(of: find.byKey(const ValueKey('message')), matching: find.byType(EditableText)),
  );
  state.userUpdateTextEditingValue(
    state.textEditingValue.copyWith(selection: TextSelection(baseOffset: start, extentOffset: end)),
    SelectionChangedCause.longPress,
  );
  await t.pump();
  state.showToolbar();
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(TextSelectionToolbarTextButton, menuItem));
  await t.pumpAndSettle();
}

Future<FormatCluster> open(WidgetTester t, List<String> bodies) async {
  t.view.physicalSize = const Size(1080, 4000);
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final api = FakeCaptureApi(const []);
  final f = unconfirmedFormats([
    for (final (i, b) in bodies.indexed) stored(i + 1, b),
  ], RuleBook()).single;
  await t.pumpWidget(
    MaterialApp(
      home: FixFormatPage(api: api, jobs: AiJobs(api), format: f),
    ),
  );
  return f;
}

void main() {
  testWidgets('payee is suggested whole; a selection, even a sloppy one, sets it', (t) async {
    final f = await open(t, [m1, m2]);
    final body = f.sample.body;

    await pickFromDropdown(t, payeeLabel, 'HDFC BANK DIGITAL CREDIT');
    expect(chosen(t, payeeLabel), 'HDFC BANK DIGITAL CREDIT');

    // Drag from the middle of "HDFC" to the middle of "DIGITAL": snaps to whole words.
    final from = body.indexOf('HDFC BANK') + 2;
    final to = body.indexOf('DIGITAL') + 3;
    await selectAndChoose(t, from, to, 'Payee');
    expect(chosen(t, payeeLabel), 'HDFC BANK DIGITAL');

    await pickFromDropdown(t, payeeLabel, 'HDFC BANK DIGITAL CREDIT');
    final other = body == m1 ? '1.20' : '0.44';
    expect(find.textContaining('−₹$other · HDFC BANK DIGITAL CREDIT'), findsOneWidget);
  });

  testWidgets('reference and amount can be selected in the message too', (t) async {
    const n1 =
        'Update! INR 5,000.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26 for NEFT Cr '
        'PQR-HSBCN33412345678 Avl bal INR 9,000.00';
    const n2 =
        'Update! INR 7,500.00 deposited in HDFC Bank A/c XX7709 on 01-DEC-26 for NEFT Cr '
        'XYZ-HSBCN33499999999 Avl bal INR 16,500.00';
    final f = await open(t, [n1, n2]);
    final body = f.sample.body;

    // Only the code after the hyphen.
    final ref = RegExp(r'HSBCN\d+').firstMatch(body)!;
    await selectAndChoose(t, ref.start, ref.end, 'Reference');
    expect(chosen(t, refLabel), ref.group(0));

    // Not an amount: refused, amount unchanged.
    final before = chosen(t, 'Amount');
    await selectAndChoose(t, 0, 6, 'Amount');
    expect(find.textContaining('is not an amount'), findsOneWidget);
    expect(chosen(t, 'Amount'), before);

    // "INR 5,000.00" keeps just the number.
    final amt = RegExp(r'INR [\d,]+\.\d\d').firstMatch(body)!;
    await selectAndChoose(t, amt.start, amt.end, 'Amount');
    expect(chosen(t, 'Amount'), amt.group(0)!.substring(4));

    final other = body == n1 ? 'HSBCN33499999999' : 'HSBCN33412345678';
    expect(find.textContaining('ref $other'), findsOneWidget);
  });
}
