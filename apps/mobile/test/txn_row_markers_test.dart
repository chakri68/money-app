import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/activity/txn_row.dart';

/// A row's second line keeps its markers (the split count, how it was read)
/// in view: an ellipsis cuts the account, never them. With the real fonts,
/// on a 360 dp phone at normal text and at 2×.
void main() {
  setUpAll(() async {
    for (final (family, path) in [
      (AppFonts.display, 'assets/fonts/manrope/Manrope-Variable.ttf'),
      (AppFonts.body, 'assets/fonts/geist/Geist-Variable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  final txn = Txn(
    id: 't1',
    at: DateTime(2026, 11, 24, 21, 10),
    title: 'Neighbourhood Groceries and Provisions',
    amountMinor: 118650,
    category: Category.groceries,
    account: 'Card ••2391 · Sample Bank Platinum',
  ).withSplit(
    const TxnSplit(
      totalMinor: 118650,
      method: SplitMethod.equal,
      yourMinor: 29664,
      shares: [SplitShare('Asha', 29662), SplitShare('Ravi', 29662), SplitShare('Zoya', 29662)],
    ),
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('at ${scale}x on 360 dp: the split count and "AI" are laid out, not past the ellipsis', (t) async {
      t.view.physicalSize = const Size(360 * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Padding(padding: const EdgeInsets.all(Space.page), child: TxnRow(txn)),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      final line = find.descendant(
        of: find.byType(TxnRow),
        matching: find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText(includeSemanticsLabels: false).contains(' AI'),
        ),
      );
      final p = t.renderObject<RenderParagraph>(line);
      final text = p.text.toPlainText(includeSemanticsLabels: false);
      bool shown(String part) {
        final i = text.indexOf(part);
        expect(i, greaterThanOrEqualTo(0), reason: part);
        // Text cut by the ellipsis has no boxes.
        final boxes = p.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + part.length));
        return boxes.isNotEmpty && boxes.every((b) => b.right <= p.size.width + 0.5);
      }

      expect(shown('￼ 4'), isTrue, reason: 'the split count (you and three others)');
      expect(shown(' AI'), isTrue, reason: 'read by the model');
      // The line is too long for the row: the account is what gets cut.
      expect(p.didExceedMaxLines, isTrue);
      expect(shown('Platinum'), isFalse);
    });
  }
}
