// Every category, payee and amount here is synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:money_app/app/categories.dart';
import 'package:money_app/app/category_actions.dart';
import 'package:money_app/app/insights.dart' show MonthlyBudget;
import 'package:money_app/app/kv.dart';
import 'package:money_app/app/own_categories.dart';
import 'package:money_app/app/payee_memory.dart';
import 'package:money_app/app/prefs.dart';
import 'package:money_app/app/snapshot.dart';

/// Forgetting as a source does it, in memory.
class _Forgetting implements CategoryForgetting {
  final choices = <String, String>{};

  @override
  Future<Undo> forgetCategory(Category category) async {
    final gone = {
      for (final MapEntry(:key, :value) in choices.entries)
        if (value == category.name) key: value,
    };
    choices.removeWhere((k, _) => gone.containsKey(k));
    return () async => choices.addAll(gone);
  }
}

void main() {
  tearDown(Category.use);

  group('stored settings', () {
    test('read back as written; unreadable and repeated entries left out', () {
      const s = CategorySettings(
        own: [OwnCategory(id: 'a', label: 'Pets', icon: 2, colour: 1)],
        hidden: {'investments'},
      );
      expect(CategorySettings.fromJson(s.toJson()), s);
      final messy = CategorySettings.fromJson({
        'own': [
          {'id': 'a', 'label': '  Pets  '},
          {'id': 'a', 'label': 'Again'},
          {'id': 'b', 'label': 'pets'},
          {'id': 'c', 'label': 'Food'},
          {'id': 'd', 'label': ''},
          'nonsense',
          {'id': 'e', 'label': 'Rent', 'icon': -1},
        ],
        'hidden': ['investments', 'other', 'income', 'transfers', 'nope', 3],
      });
      expect([for (final o in messy.own) (o.id, o.label, o.icon)], [('a', 'Pets', 0), ('e', 'Rent', 0)]);
      expect(messy.hidden, {'investments'}, reason: 'the kept ones never hide');
      expect(CategorySettings.fromJson(null), CategorySettings.none);
    });

    test('names: trimmed, unique among all categories, not empty', () {
      const s = CategorySettings(own: [OwnCategory(id: 'a', label: 'Pets')]);
      expect(categoryNameProblem('  ', s), isNotNull);
      expect(categoryNameProblem('food', s), isNotNull);
      expect(categoryNameProblem('PETS', s), isNotNull);
      expect(categoryNameProblem('Pets', s, except: 'a'), isNull, reason: 'its own name, when renaming it');
      expect(categoryNameProblem('Rent', s), isNull);
      expect(cleanCategoryName('  Day   care  '), 'Day care');
      expect(cleanCategoryName('x' * 40), hasLength(maxCategoryName));
    });
  });

  group('the registry', () {
    test("an own category is found by name, equal across copies, offered; hidden ones aren't", () {
      const pets = OwnCategory(id: 'a', label: 'Pets');
      const CategorySettings(own: [pets], hidden: {'investments'}).apply();
      expect(Category.byName('own:a')?.label, 'Pets');
      expect(Category.byName('own:a'), pets.copyWith(colour: 3).category, reason: 'equal by name');
      expect(Category.values, contains(pets.category));
      expect(Category.offered, isNot(contains(Category.investments)));
      expect(Category.investments.hidden, isTrue);
      expect(Category.byName('investments'), Category.investments, reason: 'hidden is still a category');
      Category.use();
      expect(Category.byName('own:a'), isNull);
      expect(Category.investments.hidden, isFalse);
    });

    test("a hidden category is never the app's pick: the model's or the keyword table's", () {
      expect(categoryOf('Zerodha Broking', credit: false), Category.investments);
      expect(categoryOf('Acme', credit: false, suggested: 'investments'), Category.investments);
      Category.use(hidden: {'investments', 'food'});
      expect(categoryOf('Zerodha Broking', credit: false), Category.other);
      expect(categoryOf('Acme', credit: false, suggested: 'investments'), Category.other);
      // The next row that fits: Swiggy Instamart is groceries anyway.
      expect(categoryOf('Swiggy', credit: false), Category.other);
      expect(categoryOf('Swiggy Instamart', credit: false), Category.groceries);
    });
  });

  group('actions', () {
    late Prefs prefs;
    late _Forgetting forgetting;
    late CategoryActions actions;
    setUp(() {
      prefs = Prefs(MemoryKeyValueStore());
      forgetting = _Forgetting();
      actions = CategoryActions(prefs: prefs, forgetting: forgetting, now: () => DateTime(2026, 12, 20));
    });

    test('add, rename and recolour: the name key stays', () async {
      final pets = await actions.add(' Pets ', icon: 2, colour: 1);
      expect(pets.own, isTrue);
      expect(pets.label, 'Pets');
      expect(Category.byName(pets.name)?.label, 'Pets', reason: 'set for this isolate at once');
      await expectLater(actions.add('pets'), throwsArgumentError);
      final id = pets.name.substring(Category.ownPrefix.length);
      await actions.edit(id, label: 'Animals', colour: 4);
      final s = await actions.settings;
      expect(s.own.single.label, 'Animals');
      expect(s.own.single.name, pets.name);
      expect(Category.byName(pets.name)?.label, 'Animals');
    });

    test('at most twelve of your own', () async {
      for (var i = 0; i < maxOwnCategories; i++) {
        await actions.add('Mine $i');
      }
      await expectLater(actions.add('One more'), throwsArgumentError);
    });

    test("remove: its choices and budget go, the Undo brings all of it back", () async {
      final pets = await actions.add('Pets');
      forgetting.choices
        ..['txn:1'] = pets.name
        ..['txn:2'] = 'food';
      await prefs.write(Prefs.budgets, [
        MonthlyBudget(category: pets.name, limitMinor: 100000),
        const MonthlyBudget(category: 'food', limitMinor: 500000),
      ]);
      final undo = await actions.remove(pets);
      expect((await actions.settings).own, isEmpty);
      expect(Category.byName(pets.name), isNull);
      expect(forgetting.choices, {'txn:2': 'food'});
      expect([for (final b in await prefs.read(Prefs.budgets)) b.category], ['food']);

      await undo();
      expect((await actions.settings).own.single.label, 'Pets');
      expect(Category.byName(pets.name)?.label, 'Pets');
      expect(forgetting.choices, {'txn:1': pets.name, 'txn:2': 'food'});
      expect({for (final b in await prefs.read(Prefs.budgets)) b.category}, {pets.name, 'food'});
    });

    test('hide a built-in: not offered, its choices forgotten; Undo or show it again', () async {
      forgetting.choices['txn:1'] = 'investments';
      final undo = await actions.setHidden(Category.investments, hidden: true);
      expect(Category.offered, isNot(contains(Category.investments)));
      expect(forgetting.choices, isEmpty);
      await undo();
      expect(Category.offered, contains(Category.investments));
      expect(forgetting.choices, {'txn:1': 'investments'});

      await actions.setHidden(Category.investments, hidden: true);
      await actions.setHidden(Category.investments, hidden: false);
      expect(Category.investments.hidden, isFalse);
      await expectLater(actions.setHidden(Category.other, hidden: true), throwsArgumentError);
    });
  });
}
