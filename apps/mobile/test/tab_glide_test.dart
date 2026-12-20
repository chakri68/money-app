import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/shell.dart';
import 'package:money_app/app/theme.dart';

void main() {
  Widget shell(void Function(void Function(int)) onGo) => MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: AppShell(
      pages: (go) {
        onGo(go);
        return [
          for (final tab in ['A', 'B'])
            ListView(children: [for (var i = 0; i < 60; i++) SizedBox(height: 60, child: Text('$tab $i'))]),
        ];
      },
    ),
  );

  testWidgets('a tab keeps its scroll position through the glide there and back', (t) async {
    late void Function(int) go;
    await t.pumpWidget(shell((g) => go = g));
    await t.drag(find.byType(ListView).first, const Offset(0, -900));
    await t.pumpAndSettle();
    expect(find.text('A 0'), findsNothing);
    final at = find.text('A 20');
    expect(at, findsOneWidget);

    go(1);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    // Mid-glide: both screens are drawn, the new one on top.
    expect(find.text('B 0'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('A 20'), findsNothing, reason: 'the left tab is hidden');

    go(0);
    await t.pumpAndSettle();
    expect(find.text('A 20'), findsOneWidget);
    expect(find.text('A 0'), findsNothing, reason: 'still scrolled where it was left');
  });

  testWidgets('under reduced motion the switch is instant', (t) async {
    late void Function(int) go;
    await t.pumpWidget(MediaQuery(data: const MediaQueryData(disableAnimations: true), child: shell((g) => go = g)));
    go(1);
    await t.pump();
    await t.pump();
    expect(find.text('B 0'), findsOneWidget);
    expect(find.text('A 0'), findsNothing);
  });
}
