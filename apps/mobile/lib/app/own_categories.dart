/// The owner's own categories and the built-ins they hid (owner
/// 2026-12-20): stored in Prefs (`settings:categories`), set as
/// `Category.use` in every isolate that builds payments ([useCategoryPrefs]:
/// the app, the snapshot worker, the headless jobs). The model never picks
/// an own category (its prompt keeps the built-in list); the owner does,
/// for a payment or a payee, and payee memory, budgets and filters keep it
/// by its name (`own:<id>`). Removing one (or hiding a built-in) forgets
/// the owner's choices of it, so those payments show the app's pick again
/// ([CategoryActions]); Undo puts them back.
library;

import 'package:material_ui/material_ui.dart';

import 'prefs.dart';
import 'snapshot.dart' show Category;
import 'theme.dart';

/// At most this many own categories.
const maxOwnCategories = 12;

/// The longest name of an own category.
const maxCategoryName = 24;

/// The icons an own category can have (constant, so the icon font keeps
/// them). A category stores its icon's index: only ever append (tester
/// feedback 2026-12-22 asked for more; the second sixteen cover common
/// Indian spending: groceries, delivery, fuel, bills, EMIs, help at home).
const ownCategoryIcons = <IconData>[
  Icons.label_outline,
  Icons.home_outlined,
  Icons.pets,
  Icons.school_outlined,
  Icons.fitness_center,
  Icons.local_hospital_outlined,
  Icons.flight,
  Icons.child_care,
  Icons.sports_esports_outlined,
  Icons.local_cafe_outlined,
  Icons.local_bar_outlined,
  Icons.spa_outlined,
  Icons.build_outlined,
  Icons.work_outline,
  Icons.favorite_border,
  Icons.celebration_outlined,
  // Appended 2026-12-22.
  Icons.shopping_cart_outlined,
  Icons.delivery_dining_outlined,
  Icons.restaurant_outlined,
  Icons.local_gas_station_outlined,
  Icons.directions_car_outlined,
  Icons.two_wheeler,
  Icons.train_outlined,
  Icons.medication_outlined,
  Icons.receipt_long_outlined,
  Icons.bolt_outlined,
  Icons.smartphone_outlined,
  Icons.subscriptions_outlined,
  Icons.shopping_bag_outlined,
  Icons.card_giftcard_outlined,
  Icons.movie_outlined,
  Icons.content_cut,
  Icons.savings_outlined,
  Icons.account_balance_outlined,
  Icons.volunteer_activism_outlined,
  Icons.cleaning_services_outlined,
];

/// What a screen reader says for each of [ownCategoryIcons], in order.
const ownCategoryIconNames = <String>[
  'Label',
  'Home',
  'Pets',
  'School',
  'Fitness',
  'Hospital',
  'Flight',
  'Kids',
  'Games',
  'Cafe',
  'Drinks',
  'Spa',
  'Repairs',
  'Work',
  'Heart',
  'Celebration',
  'Groceries',
  'Delivery',
  'Restaurant',
  'Fuel',
  'Car',
  'Two-wheeler',
  'Train',
  'Medicines',
  'Bills',
  'Electricity',
  'Phone',
  'Subscriptions',
  'Shopping',
  'Gifts',
  'Movies',
  'Haircut',
  'Savings',
  'Bank and EMIs',
  'Donations',
  'Help at home',
];

/// One the owner made: its id (the name is `own:<id>`), what it is called,
/// and its icon and colour (indexes into [ownCategoryIcons] and
/// [CategoryColors.own]).
@immutable
final class OwnCategory {
  const OwnCategory({required this.id, required this.label, this.icon = 0, this.colour = 0});

  final String id;
  final String label;
  final int icon;
  final int colour;

  String get name => '${Category.ownPrefix}$id';

  /// As the screens use it.
  Category get category {
    final (light, dark) = CategoryColors.own[colour % CategoryColors.own.length];
    return Category.own(name, label, ownCategoryIcons[icon % ownCategoryIcons.length], light, dark);
  }

  OwnCategory copyWith({String? label, int? icon, int? colour}) =>
      OwnCategory(id: id, label: label ?? this.label, icon: icon ?? this.icon, colour: colour ?? this.colour);

  Map<String, Object?> toJson() => {'id': id, 'label': label, 'icon': icon, 'colour': colour};

  static OwnCategory? fromJson(Object? j) => switch (j) {
    {'id': final String id, 'label': final String label} when id.isNotEmpty && cleanCategoryName(label).isNotEmpty =>
      OwnCategory(
        id: id,
        label: cleanCategoryName(label),
        icon: switch (j['icon']) {
          final int i when i >= 0 => i,
          _ => 0,
        },
        colour: switch (j['colour']) {
          final int c when c >= 0 => c,
          _ => 0,
        },
      ),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is OwnCategory && other.id == id && other.label == label && other.icon == icon && other.colour == colour;
  @override
  int get hashCode => Object.hash(id, label, icon, colour);
  @override
  String toString() => 'OwnCategory(…)';
}

/// [name] trimmed, inner spaces collapsed, at most [maxCategoryName]
/// characters.
String cleanCategoryName(String name) {
  final s = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  return s.length > maxCategoryName ? s.substring(0, maxCategoryName).trimRight() : s;
}

/// The owner's categories and the built-ins they hid.
@immutable
final class CategorySettings {
  const CategorySettings({this.own = const [], this.hidden = const {}});

  static const none = CategorySettings();

  final List<OwnCategory> own;

  /// Built-in names (never one of `Category.kept`).
  final Set<String> hidden;

  /// Sets them for this isolate (`Category.use`).
  void apply() => Category.use(own: [for (final o in own) o.category], hidden: hidden);

  CategorySettings copyWith({List<OwnCategory>? own, Set<String>? hidden}) =>
      CategorySettings(own: own ?? this.own, hidden: hidden ?? this.hidden);

  Object? toJson() => {
    'own': [for (final o in own) o.toJson()],
    'hidden': hidden.toList()..sort(),
  };

  /// What is stored, read leniently: an unreadable entry is left out, a
  /// second one of the same id or name too.
  static CategorySettings fromJson(Object? j) {
    if (j is! Map) return none;
    final own = <OwnCategory>[];
    final ids = <String>{};
    final names = {for (final c in Category.builtIns) c.label.toLowerCase()};
    for (final o in j['own'] is List ? j['own'] as List : const []) {
      final c = OwnCategory.fromJson(o);
      if (c == null || !ids.add(c.id) || !names.add(c.label.toLowerCase())) continue;
      if (own.length < maxOwnCategories) own.add(c);
    }
    final hidden = {
      for (final h in j['hidden'] is List ? j['hidden'] as List : const [])
        if (h is String && !Category.kept.contains(h) && Category.builtIns.any((c) => c.name == h)) h,
    };
    return CategorySettings(own: List.unmodifiable(own), hidden: Set.unmodifiable(hidden));
  }

  @override
  bool operator ==(Object other) =>
      other is CategorySettings &&
      other.own.length == own.length &&
      [for (final (i, c) in own.indexed) other.own[i] == c].every((x) => x) &&
      other.hidden.length == hidden.length &&
      other.hidden.containsAll(hidden);
  @override
  int get hashCode => Object.hash(Object.hashAll(own), Object.hashAllUnordered(hidden));
}

/// Reads the owner's categories from [prefs] and sets them for this
/// isolate. Never throws (the built-ins alone, then).
Future<CategorySettings> useCategoryPrefs(Prefs prefs) async {
  try {
    final s = await prefs.read(Prefs.categories);
    s.apply();
    return s;
  } on Object catch (e) {
    debugPrint('Categories not read: ${e.runtimeType}');
    return CategorySettings.none;
  }
}

/// Why a name can't be used for a new or renamed category, or null when it
/// can ([except]: the category being renamed).
String? categoryNameProblem(String name, CategorySettings s, {String? except}) {
  final clean = cleanCategoryName(name);
  if (clean.isEmpty) return 'Give it a name.';
  final key = clean.toLowerCase();
  final taken = [
    for (final c in Category.builtIns) c.label.toLowerCase(),
    for (final o in s.own)
      if (o.id != except) o.label.toLowerCase(),
  ];
  if (taken.contains(key)) return 'There is a category called that already.';
  return null;
}

/// A new own category's id: unique among [s]'s, from [now].
String newCategoryId(CategorySettings s, DateTime now) {
  var n = now.microsecondsSinceEpoch;
  String id() => n.toRadixString(36);
  while (s.own.any((o) => o.id == id())) {
    n++;
  }
  return id();
}
