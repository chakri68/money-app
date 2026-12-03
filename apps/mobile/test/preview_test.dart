import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/main_preview.dart';

void main() {
  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(const PreviewApp());
    await t.pumpAndSettle();
  }

  testWidgets('overview shows the month, spend and upcoming charges', (t) async {
    await open(t);
    expect(find.text('November'), findsOneWidget);
    expect(find.text('Spent this month'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('4 things to check'), findsOneWidget);
  });

  testWidgets('"See all" opens Activity; filters narrow the list', (t) async {
    await open(t);
    // Scroll it clear of the floating nav bar.
    await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await t.pumpAndSettle();
    await t.tap(find.text('See all'));
    await t.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Received'));
    await t.pumpAndSettle();
    expect(find.text('Asha'), findsOneWidget);
    expect(find.text('Rapido'), findsNothing);
  });

  testWidgets('privacy mode blurs every amount', (t) async {
    await open(t);
    expect(find.byType(ImageFiltered), findsNothing);
    await t.tap(find.byTooltip('Hide amounts'));
    await t.pumpAndSettle();
    final amounts = find.byType(Amount).evaluate().length;
    expect(amounts, greaterThan(5));
    expect(
      find.byType(ImageFiltered),
      findsNWidgets(amounts),
    );
  });
}
