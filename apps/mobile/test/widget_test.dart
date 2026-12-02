import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/main.dart';

void main() {
  testWidgets('shell shows four tabs and the sample split', (tester) async {
    // No native side in widget tests: behave like the core flavor.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('money/capture'),
      (call) async => {'supported': false},
    );
    await tester.pumpWidget(const MoneyApp());

    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);

    await tester.tap(find.text('Splits'));
    await tester.pumpAndSettle();

    // Sample order total: ₹789.00, split exactly across three people.
    expect(find.text('Sample order · '), findsOneWidget);
    expect(find.text('₹789.00'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });
}
