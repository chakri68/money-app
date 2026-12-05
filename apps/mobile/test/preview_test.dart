import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/surfaces.dart';
import 'package:money_app/app/theme.dart';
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
    expect(find.text('3 things to look at', skipOffstage: false), findsOneWidget);
    await t.scrollUntilVisible(find.text('Upcoming'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Upcoming'), findsOneWidget);
  });

  testWidgets('Recent: "See all" switches to the Activity tab', (t) async {
    await open(t);
    expect(t.widget<FrostedNavBar>(find.byType(FrostedNavBar)).index, 0);
    expect(find.text('Recent'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('overview-see-all')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('overview-see-all')));
    await t.pumpAndSettle();
    expect(t.widget<FrostedNavBar>(find.byType(FrostedNavBar)).index, 1);
    expect(find.widgetWithText(ChoiceChip, 'Spent'), findsOneWidget);
  });

  testWidgets('"See all" opens Activity; filters narrow the list', (t) async {
    await open(t);
    // Scroll it clear of the floating nav bar.
    await t.drag(find.byType(Scrollable).first, const Offset(0, -800));
    await t.pumpAndSettle();
    // Recent's (Upcoming's opens Subscriptions).
    await t.ensureVisible(find.byKey(const ValueKey('overview-see-all')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('overview-see-all')));
    await t.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Received'));
    await t.pumpAndSettle();
    // Asha sent money twice (one paid back her Zomato part, T13).
    expect(find.text('Asha'), findsNWidgets(2));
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
    // And nothing else blurs the backdrop (a card using BackdropFilter directly).
    expect(find.byType(BackdropFilter), findsNWidgets(2));

    // Each tab keeps its own scroll: an unscrolled tab shows a clear bar.
    await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text('Spaces')));
    await t.pumpAndSettle();
    expect(frost(), 0);
    await t.tap(find.descendant(of: find.byType(FrostedNavBar), matching: find.text('Overview')));
    await t.pumpAndSettle();
    expect(frost(), 1);
  });

  testWidgets('the Settings top bar frosts once its list scrolls', (t) async {
    await open(t);
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    double frost() => t
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.descendant(of: find.byType(TopBar), matching: find.byType(Frosted)),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(frost(), 0);
    await t.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await t.pumpAndSettle();
    expect(frost(), 1);
  });

  testWidgets('Upcoming tiles are sized from their text, also at a 1.3x font scale', (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(const PreviewApp());
    await t.pumpAndSettle();
    // Below the budgets, past the first screen: built once scrolled to.
    await t.scrollUntilVisible(find.text('Upcoming'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(t.takeException(), isNull);
    // Sized from content: a fixed gap under the date, not a stretched one.
    await t.ensureVisible(find.text('Video streaming', skipOffstage: false));
    await t.pumpAndSettle();
    final tile = find.ancestor(of: find.text('Video streaming'), matching: find.byType(Surface)).first;
    final texts = find.descendant(of: tile, matching: find.byType(RichText)).evaluate().toList();
    final date = t.getRect(find.byWidget(texts[0].widget));
    final title = t.getRect(find.byWidget(texts[1].widget));
    expect(title.top - date.bottom, moreOrLessEquals(Space.md, epsilon: 0.5));
  });
}
