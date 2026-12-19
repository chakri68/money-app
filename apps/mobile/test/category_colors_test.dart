import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// Distance in 8-bit RGB: a coarse "can these be told apart" check.
double _distance(Color a, Color b) {
  double ch(double x) => x * 255;
  return math.sqrt(
    math.pow(ch(a.r) - ch(b.r), 2) + math.pow(ch(a.g) - ch(b.g), 2) + math.pow(ch(a.b) - ch(b.b), 2),
  );
}

/// Closer than this reads as the same colour in a dot or a bar segment.
const _apart = 35.0;

void main() {
  for (final (c, dark) in [(AppColors.light, false), (AppColors.dark, true)]) {
    final name = c.brightness.name;
    Color colourOf(Category cat) => dark ? cat.darkColor : cat.color;

    test('$name: every category icon reaches 3:1 on its tint, on cards and raised tiles', () {
      for (final cat in Category.values) {
        final colour = colourOf(cat);
        for (final under in [c.card, c.raised]) {
          final tint = Color.alphaBlend(c.tint(colour), under);
          expect(_contrast(colour, tint), greaterThanOrEqualTo(3), reason: cat.name);
        }
      }
    });

    test('$name: categories stay distinct from each other (but transfers and other)', () {
      final cats = Category.values.where((x) => x != Category.other).toList();
      for (final (i, a) in cats.indexed) {
        for (final b in cats.skip(i + 1)) {
          expect(_distance(colourOf(a), colourOf(b)), greaterThanOrEqualTo(_apart), reason: '${a.name} / ${b.name}');
        }
      }
    });

    test('$name: no category reads as the action, the brand, the model (lavender) or a status', () {
      for (final cat in Category.values) {
        for (final (what, token) in [
          ('accent', c.accent),
          ('brand', c.brand),
          ('intelligence', c.intelligence),
          // Statuses: a category must not read as a warning or a result.
          ('attention', c.attention),
          ('negative', c.negative),
          ('positive', c.positive),
        ]) {
          // Income is money coming in: it shares positive's hue on purpose.
          if (cat == Category.income && what == 'positive') continue;
          expect(_distance(colourOf(cat), token), greaterThanOrEqualTo(_apart), reason: '${cat.name} ≈ $what');
        }
      }
    });

    test('$name: own category colours reach 3:1 on their tint, stay apart, and read as no token', () {
      final colours = [for (final (l, d) in CategoryColors.own) dark ? d : l];
      for (final (i, colour) in colours.indexed) {
        for (final under in [c.card, c.raised]) {
          expect(_contrast(colour, Color.alphaBlend(c.tint(colour), under)), greaterThanOrEqualTo(3), reason: 'own $i');
        }
        for (final other in colours.skip(i + 1)) {
          expect(_distance(colour, other), greaterThanOrEqualTo(_apart), reason: 'own $i');
        }
        for (final (what, token) in [
          ('accent', c.accent),
          ('brand', c.brand),
          ('intelligence', c.intelligence),
          ('attention', c.attention),
          ('negative', c.negative),
          ('positive', c.positive),
        ]) {
          expect(_distance(colour, token), greaterThanOrEqualTo(_apart), reason: 'own $i ≈ $what');
        }
      }
    });
  }
}
