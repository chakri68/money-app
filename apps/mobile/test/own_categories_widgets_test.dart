// Every category, payee and amount here is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/category_actions.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/own_categories.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/surfaces.dart' show Pressable;
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/categories/categories_page.dart';
import 'package:money_app/features/entry/entry_sheet.dart' show showCategoryPicker, showEntrySheet;

import 'entry_widgets_test.dart' show FakeEntries;

class _Forgetting implements CategoryForgetting {
  final forgot = <String>[];
  final undone = <String>[];

  @override
  Future<Undo> forgetCategory(Category category) async {
    forgot.add(category.name);
    return () async => undone.add(category.name);
  }
}

void main() {
  group('New category', newCategoryTests);
  tearDown(Category.use);

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  late Prefs prefs;
  late _Forgetting forgetting;
  late CategoryActions actions;

  Future<void> open(WidgetTester t) async {
    phone(t);
    prefs = Prefs(MemoryKeyValueStore());
    forgetting = _Forgetting();
    actions = CategoryActions(prefs: prefs, forgetting: forgetting, now: () => DateTime(2026, 12, 20));
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: CategoriesPage(actions: actions),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> add(WidgetTester t, String name, {int colour = 0}) async {
    await t.tap(find.byKey(const ValueKey('categories-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('category-name')), name);
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('category-colour-$colour')));
    await t.tap(find.byKey(const ValueKey('category-save')));
    await t.pumpAndSettle();
  }

  testWidgets('add one, rename it, remove it, Undo', (t) async {
    await open(t);
    expect(find.textContaining('Make your own'), findsOneWidget);
    await add(t, 'Pets', colour: 2);
    expect(find.text('Added Pets.'), findsOneWidget);
    expect(find.text('Pets'), findsOneWidget);
    final pets = (await actions.settings).own.single;
    expect(pets.colour, 2);

    // A name already taken can't be saved.
    await t.tap(find.byKey(const ValueKey('categories-add')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('category-name')), 'food');
    await t.pumpAndSettle();
    expect(find.text('There is a category called that already.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('category-save'))).onPressed, isNull);
    await t.tapAt(const Offset(200, 40));
    await t.pumpAndSettle();

    await t.tap(find.byKey(ValueKey('categories-own-${pets.id}')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('category-name')), 'Animals');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('category-save')));
    await t.pumpAndSettle();
    expect(find.text('Animals'), findsOneWidget);
    expect(Category.byName(pets.name)?.label, 'Animals');

    await t.tap(find.byKey(ValueKey('categories-own-${pets.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('category-remove')));
    await t.pumpAndSettle();
    expect(find.text("Removed Animals. Its payments show the app's pick."), findsOneWidget);
    expect(find.text('Animals'), findsNothing);
    expect(forgetting.forgot, [pets.name]);
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(find.text('Animals'), findsOneWidget);
    expect(forgetting.undone, [pets.name]);
  });

  testWidgets("hide a built-in: the picker leaves it out; Other, Income and Transfers can't be hidden", (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('categories-shown-other')), findsNothing);
    expect(find.byKey(const ValueKey('categories-shown-income')), findsNothing);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('categories-shown-investments')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.byKey(const ValueKey('categories-shown-investments')));
    await t.pumpAndSettle();
    expect(find.text("Hid Investments. Its payments show the app's pick."), findsOneWidget);
    expect(t.widget<Switch>(find.byKey(const ValueKey('categories-shown-investments'))).value, isFalse);
    expect(forgetting.forgot, ['investments']);
    await actions.add('Pets');

    // The picker: Pets offered, Investments not (unless the payment's now).
    final txn = Txn(at: DateTime(2026, 12, 18), title: 'Acme', amountMinor: 1000, category: Category.food);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(onPressed: () => showCategoryPicker(context, txn), child: const Text('pick')),
          ),
        ),
      ),
    );
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    expect(find.text('Pets'), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-investments')), findsNothing);
    expect(find.byKey(const ValueKey('pick-food')), findsOneWidget);
  });
}

/// "New category" in the pickers (tester feedback 2026-12-22).
void newCategoryTests() {
  late Prefs prefs;
  late CategoryActions actions;
  final txn = Txn(at: DateTime(2026, 12, 18), title: 'Acme', amountMinor: 1000, category: Category.food);

  setUp(() {
    prefs = Prefs(MemoryKeyValueStore());
    actions = CategoryActions(prefs: prefs, forgetting: _Forgetting(), now: () => DateTime(2026, 12, 20));
    activeCategories = actions;
  });
  tearDown(() {
    activeCategories = null;
    Category.use();
  });

  Future<(Category?,)? Function()> picker(WidgetTester t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    (Category?,)? picked;
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showCategoryPicker(context, txn),
              child: const Text('pick'),
            ),
          ),
        ),
      ),
    );
    return () => picked;
  }

  testWidgets('the picker makes a category with the same sheet and picks it', (t) async {
    final picked = await picker(t);
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    final tile = find.byKey(const ValueKey('pick-new'));
    await t.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).last);
    expect(find.text('New category'), findsOneWidget);
    await t.tap(tile);
    await t.pumpAndSettle();
    // The Settings sheet: name, an icon (one of the new ones), a colour.
    expect(find.text('New category'), findsWidgets);
    await t.enterText(find.byKey(const ValueKey('category-name')), 'Fuel');
    await t.pumpAndSettle();
    final fuel = ownCategoryIcons.indexOf(Icons.local_gas_station_outlined);
    await t.ensureVisible(find.byKey(ValueKey('category-icon-$fuel')));
    await t.tap(find.byKey(ValueKey('category-icon-$fuel')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('category-save')));
    await t.pumpAndSettle();
    // Saved through CategoryActions, and picked for the payment.
    final made = (await actions.settings).own.single;
    expect(made.label, 'Fuel');
    expect(made.icon, fuel);
    final result = picked();
    expect(result?.$1?.name, made.name);
    expect(find.byKey(const ValueKey('pick-new')), findsNothing, reason: 'the picker closed');
  });

  testWidgets('closing the sheet picks nothing; no actions: no tile', (t) async {
    final picked = await picker(t);
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    final tile = find.byKey(const ValueKey('pick-new'));
    await t.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).last);
    await t.tap(tile);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('sheet-close')).last);
    await t.pumpAndSettle();
    expect((await actions.settings).own, isEmpty);
    expect(tile, findsOneWidget, reason: 'still picking');
    expect(picked(), isNull);

    activeCategories = null;
    await t.tap(find.byKey(const ValueKey('sheet-close')).last);
    await t.pumpAndSettle();
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pick-new')), findsNothing);
  });

  testWidgets('at the most of their own, the tile does nothing', (t) async {
    for (var i = 0; i < maxOwnCategories; i++) {
      await actions.add('Mine $i');
    }
    await picker(t);
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    final tile = find.byKey(const ValueKey('pick-new'));
    await t.ensureVisible(tile);
    await t.pumpAndSettle();
    expect(t.widget<Pressable>(tile).onTap, isNull);
    await t.tap(tile);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('category-name')), findsNothing);
  });

  testWidgets("the add sheet's New chip makes one and picks it", (t) async {
    t.view.physicalSize = const Size(412 * 2, 915 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final entries = FakeEntries();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEntrySheet(context, actions: entries, now: () => DateTime(2026, 12, 3, 9)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('key-7')));
    await t.pump();
    final chip = find.byKey(const ValueKey('entry-category-new'));
    await t.dragUntilVisible(chip, find.byKey(const ValueKey('entry-category-food')), const Offset(-200, 0));
    await t.tap(chip);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('category-name')), 'Help at home');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('category-save')));
    await t.pumpAndSettle();
    final made = (await actions.settings).own.single;
    expect(t.widget<ChoiceChip>(find.byKey(ValueKey('entry-category-${made.name}'))).selected, isTrue);
    await t.tap(find.byKey(const ValueKey('entry-save')));
    await t.pumpAndSettle();
    expect(entries.added.single.category?.name, made.name);
  });

  test('icons: only appended (stored indexes keep their icon), each named', () {
    expect(ownCategoryIcons.length, 36);
    expect(ownCategoryIconNames.length, ownCategoryIcons.length);
    expect(ownCategoryIcons.take(4), [Icons.label_outline, Icons.home_outlined, Icons.pets, Icons.school_outlined]);
    expect(ownCategoryIcons[15], Icons.celebration_outlined);
    expect(ownCategoryIcons.toSet().length, ownCategoryIcons.length, reason: 'no icon twice');
  });
}
