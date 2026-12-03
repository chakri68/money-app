import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

void main() {
  test('in dark mode every category icon reaches 3:1 on its tint, on cards and raised tiles', () {
    const c = AppColors.dark;
    for (final cat in Category.values) {
      final colour = cat.darkColor ?? cat.color;
      for (final under in [c.card, c.raised]) {
        final tint = Color.alphaBlend(c.tint(colour), under);
        expect(_contrast(colour, tint), greaterThanOrEqualTo(3), reason: cat.name);
      }
    }
  });
}
