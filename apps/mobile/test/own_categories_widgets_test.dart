// Every category, payee and amount here is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/category_actions.dart';
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/features/categories/categories_page.dart';
import 'package:money_app/features/entry/entry_sheet.dart' show showCategoryPicker;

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
