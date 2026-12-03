import 'package:material_ui/material_ui.dart';

import 'glass.dart';

/// The Settings page's frame and its capture-free pieces, shared by the
/// device Settings page (`lib/features/settings/`, device-only) and the
/// preview's sample Settings page.
class SettingsFrame extends StatelessWidget {
  const SettingsFrame({super.key, required this.children, this.onRefresh});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    Widget list = ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: children);
    if (onRefresh != null) list = RefreshIndicator(onRefresh: onRefresh!, child: list);
    return GradientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Settings'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        body: list,
      ),
    );
  }
}

/// A titled group of settings on one glass surface.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ],
  );
}

/// "Track from" date and its choices. Messages before it are kept but not
/// read, recorded or counted.
class TrackFromRow extends StatelessWidget {
  const TrackFromRow({
    super.key,
    required this.dateLabel,
    required this.choices,
    required this.selected,
    required this.enabled,
    required this.onChoose,
  });

  /// "1 Dec 2026".
  final String dateLabel;
  final List<String> choices;

  /// Index into [choices], or null when the date matches none of them.
  final int? selected;
  final bool enabled;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Track from $dateLabel', style: t.titleSmall),
        Text('Older messages are kept but not read or counted.', style: t.bodySmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, label) in choices.indexed)
              ChoiceChip(
                label: Text(label),
                selected: i == selected,
                onSelected: enabled && i != selected ? (_) => onChoose(i) : null,
              ),
          ],
        ),
      ],
    );
  }
}
