import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/money_view.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/main.dart';

void main() {
  testWidgets('core build: four tabs, ledger unavailable, Settings from the gear, Splits empty', (tester) async {
    // No native side in widget tests: behave like the core flavor.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('money/capture'),
      // Settings: past the intro (its own tests: onboarding_test).
      (call) async => call.method == 'aiGet'
          ? {Prefs.introSeen.key: Prefs.introSeen.encode(true)}
          : {'supported': false},
    );
    tester.view.physicalSize = const Size(412 * 2, 915 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MoneyApp());
    await tester.pumpAndSettle();

    // Status bar icons readable on the light page (no app bar sets them).
    final bars = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byWidgetPredicate((w) => w is AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(bars.value.statusBarIconBrightness, Brightness.dark);

    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Activity'), findsWidgets);
    expect(find.text('Review'), findsWidgets);
    expect(find.text('No ledger in this build'), findsWidgets);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PageHeader, 'Settings'), findsOneWidget);
    expect(find.text('SMS capture is not included in this build (core).'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Spaces'));
    await tester.pumpAndSettle();
    // The core build has no ledger, so Splits shows the unavailable state too.
    expect(find.text('No ledger in this build'), findsWidgets);
  });
}
