import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/settings/ai_read_card.dart';

/// "Read now" on a long read warns first (owner, 2026-12-22): the phone can
/// feel slow; waiting reads while charging and not in use.
void main() {
  for (final (key, want) in [('read-now-go', true), ('read-now-wait', false)]) {
    testWidgets('Read now? $key', (t) async {
      bool? got;
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => got = await confirmReadNow(context, messages: 120, minutes: 16),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.textContaining('Reading 120 messages takes about 16 min'), findsOneWidget);
      await t.tap(find.byKey(ValueKey(key)));
      await t.pumpAndSettle();
      expect(got, want);
    });
  }
}
