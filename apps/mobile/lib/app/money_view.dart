import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'money_source.dart';
import 'snapshot.dart';

/// A screen's title row: [title] and its actions (e.g. the Settings gear).
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key, this.overline, this.actions = const []});
  final String title;
  final String? overline;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (overline != null) Text(overline!, style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
              Text(title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        ...actions,
      ],
    );
  }
}

/// A glass card for an empty, loading or error state.
class StateCard extends StatelessWidget {
  const StateCard({super.key, required this.icon, required this.title, this.detail, this.action, this.busy = false});
  final IconData icon;
  final String title;
  final String? detail;
  final Widget? action;

  /// Shows a progress indicator instead of [icon].
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Glass(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: Column(
        children: [
          if (busy)
            const SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3))
          else
            Icon(icon, size: 36, color: scheme.primary),
          const SizedBox(height: 12),
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail!,
              style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

/// Shows [builder]'s screen once [model] has a snapshot, with pull to
/// refresh; until then a loading card, or the error ("ledger unavailable" on
/// the core build) with Retry. The header ([title], [actions]) stays, so the
/// Settings gear is reachable in every state.
class MoneyView extends StatelessWidget {
  const MoneyView({
    super.key,
    required this.model,
    required this.title,
    this.actions = const [],
    required this.builder,
  });
  final MoneyModel model;
  final String title;
  final List<Widget> actions;
  final Widget Function(BuildContext context, MoneySnapshot data) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final data = model.snapshot;
      if (data != null) return RefreshIndicator(onRefresh: model.refresh, child: builder(context, data));
      final error = model.error;
      final Widget card = switch (error) {
        null => const StateCard(icon: Icons.hourglass_empty, title: 'Reading your payments…', busy: true),
        MoneyUnavailable(:final title, :final detail, :final canRetry) => StateCard(
          icon: Icons.cloud_off_outlined,
          title: title,
          detail: detail,
          action: canRetry ? OutlinedButton(onPressed: model.refresh, child: const Text('Try again')) : null,
        ),
        _ => StateCard(
          icon: Icons.error_outline,
          title: "Couldn't read your payments",
          detail: 'Nothing is lost; try again in a moment.',
          action: OutlinedButton(onPressed: model.refresh, child: const Text('Try again')),
        ),
      };
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          PageHeader(title, actions: actions),
          const SizedBox(height: 16),
          card,
        ],
      );
    },
  );
}
