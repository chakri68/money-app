import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/surfaces.dart';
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
    expect(find.text('3 things to check'), findsOneWidget);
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
    expect(find.byType(ImageFiltered), findsNWidgets(amounts));
  });

  testWidgets('the top bar is clear at the top and frosts with the tab name once the page scrolls', (t) async {
    await open(t);
    double frost() => t
        .widget<AnimatedOpacity>(find.ancestor(of: find.byType(Frosted), matching: find.byType(AnimatedOpacity)).first)
        .opacity;
    double title() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.descendant(of: find.byType(TopBar), matching: find.text('Overview')),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(frost(), 0);
    expect(title(), 0);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(frost(), 1);
    expect(title(), 1);
    // Cards are solid: the only frosted surfaces are the top bar and the tab bar.
    expect(find.byType(Frosted), findsNWidgets(2));
  });
}
