import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/main.dart';

void main() {
  testWidgets('shell shows four tabs and the sample split', (tester) async {
    await tester.pumpWidget(const MoneyApp());

    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Activity'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);

    await tester.tap(find.text('Splits'));
    await tester.pumpAndSettle();

    // Sample order total: ₹789.00, split exactly across three people.
    expect(find.text('Sample order · ₹789.00'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });
}
