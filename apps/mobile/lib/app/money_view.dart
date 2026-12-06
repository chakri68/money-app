import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'money_source.dart';
import 'snapshot.dart';
import 'surfaces.dart';
import 'theme.dart';

/// A screen's title row: [title] (Manrope, [PageHeader.style]) and its
/// actions (e.g. the Settings gear). The one page title: the tabs' and, as
/// the large title, a pushed page's (`SettingsFrame`).
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key, this.overline, this.subtitle, this.actions = const []});
  final String title;
  final String? overline;

  /// A muted line under the title.
  final String? subtitle;
  final List<Widget> actions;

  /// The title's style (a group's name on its cover uses it too).
  static TextStyle? style(BuildContext context) => Theme.of(context).textTheme.headlineMedium;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(left: Space.xs, bottom: Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (overline != null) Text(overline!, style: labelStyle(context)),
                Text(title, style: style(context)),
                if (subtitle case final s?)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xxs),
                    child: Text(s, style: t.bodyMedium?.copyWith(color: AppColors.of(context).muted)),
                  ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// How a [StateCard]'s icon is coloured.
enum StateTone {
  /// Good news ("All clear").
  accent,

  /// Nothing here yet, or not in this build.
  muted,

  /// Something went wrong.
  negative,
}

/// A card for an empty, loading or error state.
class StateCard extends StatelessWidget {
  const StateCard({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.action,
    this.busy = false,
    this.tone = StateTone.accent,
    this.mark,
  });
  final IconData icon;

  /// Drawn in place of [icon] (the app's mark for "not in this build").
  final Widget? mark;

  /// The icon's colour.
  final StateTone tone;
  final String title;
  final String? detail;
  final Widget? action;

  /// Shows a progress indicator instead of [icon].
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Surface(
      padding: const EdgeInsets.fromLTRB(Space.xxl, Space.section, Space.xxl, Space.xxl),
      child: Column(
        children: [
          if (busy)
            const SizedBox(
              width: 56,
              height: 56,
              child: Padding(padding: EdgeInsets.all(14), child: CircularProgressIndicator(strokeWidth: 2.5)),
            )
          else if (mark case final m?)
            m
          else
            IconDisc(
              icon,
              size: 56,
              color: switch (tone) {
                StateTone.accent => c.accent,
                StateTone.muted => c.muted,
                StateTone.negative => c.negative,
              },
            ),
          const SizedBox(height: Space.lg),
          Text(title, style: t.titleMedium, textAlign: TextAlign.center),
          if (detail != null) ...[
            const SizedBox(height: Space.xs + 2),
            Text(
              detail!,
              style: t.bodyMedium?.copyWith(color: c.muted, height: 1.4),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: Space.xl), action!],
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
      if (data != null) {
        return RefreshIndicator(
          onRefresh: model.refresh,
          edgeOffset: MediaQuery.paddingOf(context).top,
          child: builder(context, data),
        );
      }
      final error = model.error;
      final Widget card = switch (error) {
        null => const StateCard(icon: Icons.hourglass_empty, title: 'Reading your payments…', busy: true),
        MoneyUnavailable(:final title, :final detail, :final canRetry) => StateCard(
          icon: Icons.cloud_off_outlined,
          tone: StateTone.muted,
          title: title,
          detail: detail,
          mark: const AppMark(muted: true),
          action: canRetry ? TonalButton(onPressed: model.refresh, label: 'Try again') : null,
        ),
        _ => StateCard(
          icon: Icons.error_outline,
          tone: StateTone.negative,
          title: "Couldn't read your payments",
          detail: 'Nothing is lost; try again in a moment.',
          action: TonalButton(onPressed: model.refresh, label: 'Try again'),
        ),
      };
      return ListView(
        padding: pagePadding(context),
        children: [
          PageHeader(title, actions: actions),
          const SizedBox(height: Space.lg),
          card,
        ],
      );
    },
  );
}
