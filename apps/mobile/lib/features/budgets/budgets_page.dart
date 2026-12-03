import 'package:material_ui/material_ui.dart';

import '../../app/amount.dart';
import '../../app/budgets.dart';
import '../../app/insights.dart';
import '../../app/keypad.dart';
import '../../app/money_source.dart';
import '../../app/prefs.dart';
import '../../app/settings_frame.dart';
import '../../app/snapshot.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../activity/txn_row.dart' show CategoryBadge;
import '../overview/overview_page.dart' show monthName;
import 'budget_widgets.dart';

/// Opens the Budgets page over [context] (a `money://budget` link, the
/// Overview's spend card, Settings).
Future<void> showBudgets(BuildContext context, {required MoneyModel money, required BudgetActions actions}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => BudgetsPage(money: money, actions: actions)),
    );

/// The Budgets page (T8): the monthly total and a budget per category, each
/// with where it stands (insights' figures over the screens' snapshot).
/// Setting one is a short write through [actions]; the page follows [money].
class BudgetsPage extends StatelessWidget {
  const BudgetsPage({super.key, required this.money, required this.actions});
  final MoneyModel money;
  final BudgetActions actions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: money,
    builder: (context, _) => switch (money.snapshot) {
      final data? => BudgetsView(data: data, actions: actions),
      null => const SettingsFrame(title: 'Budgets', children: []),
    },
  );
}

/// The Budgets page over one snapshot.
class BudgetsView extends StatelessWidget {
  const BudgetsView({super.key, required this.data, required this.actions});
  final MoneySnapshot data;
  final BudgetActions actions;

  Future<void> _edit(BuildContext context, Category? category, MonthlyBudget? current) => showBudgetSheet(
    context,
    category: category,
    current: current?.limitMinor,
    suggestion: budgetSuggestion(data, category),
    lastMonth: DateTime(data.asOf.year, data.asOf.month - 1),
    actions: actions,
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final lines = budgetLinesOf(data);
    final total = totalBudgetOf(lines);
    final byCategory = {for (final l in categoryBudgetsOf(lines)) l.budget.category: l};
    return SettingsFrame(
      title: 'Budgets',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, Space.xs, 0),
          child: Text(
            'Budgets start again on the 1st. With budget alerts on (Settings, Notifications), you hear when one '
            'nears its limit and when it runs out.',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
        ),
        const SectionTitle('This month'),
        Surface(
          key: const ValueKey('budget-total'),
          padding: const EdgeInsets.all(Space.xl),
          onTap: () => _edit(context, null, total?.budget),
          child: total == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('No monthly budget', style: t.titleSmall),
                    const SizedBox(height: Space.xs),
                    Text(
                      'One figure for all your spending. The Overview then shows what is left each day.',
                      style: t.bodySmall?.copyWith(color: c.muted),
                    ),
                    const SizedBox(height: Space.md),
                    FilledButton(
                      key: const ValueKey('budget-total-set'),
                      onPressed: () => _edit(context, null, null),
                      child: const Text('Set a monthly budget'),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('All spending', style: labelStyle(context))),
                        Icon(Icons.edit_outlined, size: 18, color: c.muted),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: SpentOfLimit(total.state, style: t.titleLarge),
                    ),
                    const SizedBox(height: Space.md),
                    BudgetBar(total.state),
                    const SizedBox(height: Space.sm),
                    BudgetSummary(total.state, style: t.bodyMedium),
                  ],
                ),
        ),
        const SectionTitle('By category'),
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
          child: RowGroup(
            indent: 48,
            children: [
              for (final (cat, recent) in budgetCategoriesBySpend(data))
                if (byCategory[cat.name] case final line?)
                  CategoryBudgetRow(
                    line,
                    key: ValueKey('budget-cat-${cat.name}'),
                    badge: CategoryBadge(cat, size: 36),
                    onTap: () => _edit(context, cat, line.budget),
                  )
                else
                  _UnsetRow(
                    key: ValueKey('budget-cat-${cat.name}'),
                    category: cat,
                    recentMinor: recent,
                    onTap: () => _edit(context, cat, null),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A category without a budget: its spend in the last three months, "Set".
class _UnsetRow extends StatelessWidget {
  const _UnsetRow({super.key, required this.category, required this.recentMinor, required this.onTap});
  final Category category;
  final int recentMinor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final muted = t.bodySmall?.copyWith(color: c.muted);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.tile),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.md),
        child: Row(
          children: [
            CategoryBadge(category, size: 36),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(category.label, style: t.titleSmall),
                  if (recentMinor > 0)
                    Row(
                      children: [
                        Amount(recentMinor, compact: true, style: muted),
                        Flexible(child: Text(' in the last 3 months', style: muted, overflow: TextOverflow.ellipsis)),
                      ],
                    )
                  else
                    Text('No spending lately', style: muted),
                ],
              ),
            ),
            Text('Set', style: t.labelLarge?.copyWith(color: c.accent)),
          ],
        ),
      ),
    );
  }
}

/// The sheet to set (or change, or remove) one monthly budget: the amount
/// on the keypad (whole rupees), [suggestion] (last month's spend rounded
/// up, from insights) as a hint to tap, never filled in by itself.
Future<void> showBudgetSheet(
  BuildContext context, {
  required BudgetActions actions,
  Category? category,
  int? current,
  int? suggestion,
  DateTime? lastMonth,
}) {
  final privacy = PrivacyMode.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    elevation: 0,
    builder: (_) {
      final sheet = BudgetSheet(
        actions: actions,
        category: category,
        current: current,
        suggestion: suggestion,
        lastMonth: lastMonth,
      );
      return privacy == null ? sheet : PrivacyMode(notifier: privacy, child: sheet);
    },
  );
}

class BudgetSheet extends StatefulWidget {
  const BudgetSheet({
    super.key,
    required this.actions,
    this.category,
    this.current,
    this.suggestion,
    this.lastMonth,
  });
  final BudgetActions actions;

  /// Null: the monthly total.
  final Category? category;

  /// The budget set now, if any.
  final int? current;
  final int? suggestion;

  /// The month [suggestion] is from (its name on the hint).
  final DateTime? lastMonth;

  @override
  State<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<BudgetSheet> {
  late TypedAmount _typed = TypedAmount.of(widget.current ?? 0);
  var _busy = false;

  Future<void> _set(int? minor) async {
    setState(() => _busy = true);
    try {
      await widget.actions.setBudget(widget.category, minor);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      debugPrint('Budget not saved: ${e.runtimeType}');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final name = widget.category?.label;
    final hint = widget.suggestion;
    final minor = _typed.minor;
    return SheetFrame(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.lg),
        children: [
          const SheetHandle(),
          Row(
            children: [
              if (widget.category case final cat?) ...[CategoryBadge(cat, size: 32), const SizedBox(width: Space.md)],
              Expanded(child: Text(name == null ? 'Monthly budget' : '$name budget', style: t.titleLarge)),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(
            name == null ? 'For all spending, every month.' : 'For $name, every month.',
            style: t.bodyMedium?.copyWith(color: c.muted),
          ),
          const SizedBox(height: Space.lg),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                key: const ValueKey('budget-amount'),
                _typed.shown,
                style: heroAmountStyle(context).copyWith(color: _typed.isEmpty ? c.faint : null),
              ),
            ),
          ),
          if (hint != null && hint != minor)
            Center(
              child: ActionChip(
                key: const ValueKey('budget-hint'),
                tooltip: "Use last month's spend",
                avatar: Icon(Icons.history, size: 16, color: c.muted),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Amount(hint, compact: true),
                    Flexible(
                      child: Text(
                        widget.lastMonth == null ? ' · last month' : ' · based on ${monthName(widget.lastMonth!)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                onPressed: () => setState(() => _typed = TypedAmount.of(hint)),
              ),
            ),
          const SizedBox(height: Space.lg),
          AmountKeypad(decimals: false, onKey: (k) => setState(() => _typed = _typed.key(k))),
          const SizedBox(height: Space.md),
          FilledButton(
            key: const ValueKey('budget-save'),
            onPressed: _busy || minor <= 0 || minor == widget.current ? null : () => _set(minor),
            child: const Text('Save'),
          ),
          if (widget.current != null)
            TextButton(
              key: const ValueKey('budget-remove'),
              style: TextButton.styleFrom(foregroundColor: c.negative),
              onPressed: _busy ? null : () => _set(null),
              child: const Text('Remove budget'),
            ),
        ],
      ),
    );
  }
}

/// Settings → Budgets: what is set, from Prefs; a tap opens the page.
class BudgetsSettingsSection extends StatelessWidget {
  const BudgetsSettingsSection({super.key, required this.prefs, required this.onOpen});
  final Prefs prefs;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => FutureBuilder(
        future: prefs.read(Prefs.budgets),
        builder: (context, snap) {
          final budgets = snap.data ?? const <MonthlyBudget>[];
          final total = budgets.where((b) => b.category == null).firstOrNull;
          final cats = budgets.length - (total == null ? 0 : 1);
          final line = [
            if (total != null) 'All spending',
            if (cats > 0) cats == 1 ? '1 category' : '$cats categories',
          ].join(' · ');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Budgets'),
              Surface(
                key: const ValueKey('settings-budgets'),
                onTap: onOpen,
                padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.lg),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Monthly budgets', style: t.titleSmall),
                          const SizedBox(height: Space.xxs),
                          Text(
                            line.isEmpty ? 'None set' : line,
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.muted),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
