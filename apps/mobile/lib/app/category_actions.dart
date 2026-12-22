import 'insights.dart' show MonthlyBudget;
import 'own_categories.dart';
import 'payee_memory.dart' show Undo;
import 'prefs.dart';
import 'snapshot.dart' show Category;

/// Forgetting the owner's choices of a category (a payment source's: the
/// ledger's, the preview's): every payment and payee chosen as it shows the
/// app's pick again. Completes with the Undo.
abstract interface class CategoryForgetting {
  Future<Undo> forgetCategory(Category category);
}

/// Adding, renaming, removing and hiding categories (owner 2026-12-20),
/// one small saved-state write per tap (ADR-002). Removing an own category
/// or hiding a built-in forgets the owner's choices of it and its budget,
/// so its payments show the app's pick; the Undo puts all of it back.
class CategoryActions {
  CategoryActions({required this.prefs, required this.forgetting, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Prefs prefs;
  final CategoryForgetting forgetting;
  final DateTime Function() _now;

  Future<CategorySettings> get settings => prefs.read(Prefs.categories);

  /// Makes a category called [label]. Throws [ArgumentError] when the name
  /// can't be used ([categoryNameProblem]) or there are [maxOwnCategories].
  Future<Category> add(String label, {int icon = 0, int colour = 0}) async {
    final s = await settings;
    if (categoryNameProblem(label, s) case final problem?) throw ArgumentError(problem);
    if (s.own.length >= maxOwnCategories) throw ArgumentError('At most $maxOwnCategories categories of your own.');
    final made = OwnCategory(id: newCategoryId(s, _now()), label: cleanCategoryName(label), icon: icon, colour: colour);
    await _save(s.copyWith(own: [...s.own, made]));
    return made.category;
  }

  /// Renames own category [id] or changes its icon or colour (its name
  /// key stays, so its payments, payees and budget keep it).
  Future<void> edit(String id, {String? label, int? icon, int? colour}) async {
    final s = await settings;
    if (label != null) {
      if (categoryNameProblem(label, s, except: id) case final problem?) throw ArgumentError(problem);
    }
    await _save(
      s.copyWith(
        own: [
          for (final o in s.own)
            o.id == id ? o.copyWith(label: label == null ? null : cleanCategoryName(label), icon: icon, colour: colour) : o,
        ],
      ),
    );
  }

  /// Removes own category [category]: its payments and payees show the
  /// app's pick, its budget goes. Completes with the Undo.
  Future<Undo> remove(Category category) async {
    final s = await settings;
    final at = s.own.indexWhere((o) => o.name == category.name);
    if (at < 0) return () async {};
    final removed = s.own[at];
    await _save(s.copyWith(own: [...s.own]..removeAt(at)));
    final (forgot, budgets) = await _forget(category);
    return () async {
      final now = await settings;
      if (!now.own.any((o) => o.id == removed.id)) {
        final own = [...now.own]..insert(at.clamp(0, now.own.length), removed);
        await _save(now.copyWith(own: own));
      }
      await budgets();
      await forgot();
    };
  }

  /// Hides built-in [category] (never one of `Category.kept`): pickers,
  /// filters and budgets leave it out, its payments show the app's pick
  /// (never it again: the model's and the keyword table's picks of it are
  /// skipped), and its budget goes. [hidden] false shows it again (nothing
  /// forgotten comes back but by the hide's Undo).
  Future<Undo> setHidden(Category category, {required bool hidden}) async {
    if (category.own || Category.kept.contains(category.name)) throw ArgumentError.value(category, 'category');
    final s = await settings;
    if (s.hidden.contains(category.name) == hidden) return () async {};
    await _save(s.copyWith(hidden: hidden ? {...s.hidden, category.name} : ({...s.hidden}..remove(category.name))));
    if (!hidden) return () => setHidden(category, hidden: true).then((_) {});
    final (forgot, budgets) = await _forget(category);
    return () async {
      final now = await settings;
      await _save(now.copyWith(hidden: {...now.hidden}..remove(category.name)));
      await budgets();
      await forgot();
    };
  }

  /// Forgets [category]'s choices and budget; the Undos of both.
  Future<(Undo, Undo)> _forget(Category category) async {
    final before = await prefs.read(Prefs.budgets);
    final gone = [
      for (final b in before)
        if (b.category == category.name) b,
    ];
    if (gone.isNotEmpty) {
      await prefs.write(Prefs.budgets, [
        for (final b in before)
          if (b.category != category.name) b,
      ]);
    }
    Future<void> budgetsBack() async {
      if (gone.isEmpty) return;
      final now = await prefs.read(Prefs.budgets);
      await prefs.write(Prefs.budgets, <MonthlyBudget>[
        ...now,
        for (final b in gone)
          if (!now.any((n) => n.category == b.category)) b,
      ]);
    }

    final forgot = await forgetting.forgetCategory(category);
    return (forgot, budgetsBack);
  }

  /// Saves [s] and sets it for this isolate at once (the screens' next
  /// build sees it; the listeners reload the payments).
  Future<void> _save(CategorySettings s) async {
    await prefs.write(Prefs.categories, s);
    s.apply();
  }
}

/// The app's category actions while it runs, for the category pickers'
/// "New category" (a payment's sheet and the add sheet, opened from many
/// places): set by the device shell and the preview, null in tests that do
/// not set it (then the pickers offer no new one).
CategoryActions? activeCategories;
