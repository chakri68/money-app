import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'surfaces.dart';
import 'theme.dart';

/// The Settings page's frame and its capture-free pieces, shared by the
/// device Settings page (`lib/features/settings/`, device-only) and the
/// preview's sample Settings page. Other pushed pages of sections (Budgets)
/// use the frame too, with their [title].
class SettingsFrame extends StatefulWidget {
  const SettingsFrame({
    super.key,
    required this.children,
    this.onRefresh,
    this.title = 'Settings',
    this.actions = const [],
    this.focus,
  });
  final List<Widget> children;

  /// A section to scroll to on open (a `money://settings/<section>` link):
  /// the key of one of [children]. The list builds lazily, so it steps down
  /// until that section is built, then brings it to the top.
  final GlobalKey? focus;
  final String title;

  /// The top bar's buttons at the end.
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  @override
  State<SettingsFrame> createState() => _SettingsFrameState();
}

class _SettingsFrameState extends State<SettingsFrame> {
  var _offset = 0.0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.focus != null) WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocus());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _scrollToFocus() async {
    final scroll = Motion.of(context, Motion.standard);
    final settle = Motion.of(context, Motion.fast);
    // Sections above it read their settings first (their height changes).
    await Future<void>.delayed(const Duration(milliseconds: 300));
    for (var step = 0; step < 40 && mounted && _scroll.hasClients; step++) {
      final c = widget.focus?.currentContext;
      if (c != null && c.mounted) {
        await Scrollable.ensureVisible(c, duration: scroll, curve: Motion.move, alignment: 0.02);
        // Once more, in case a section above it grew meanwhile (a late read).
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final again = widget.focus?.currentContext;
        if (again != null && again.mounted) {
          await Scrollable.ensureVisible(again, duration: settle, curve: Motion.move, alignment: 0.02);
        }
        return;
      }
      final p = _scroll.position;
      if (p.pixels >= p.maxScrollExtent) return;
      _scroll.jumpTo((p.pixels + p.viewportDimension / 2).clamp(0, p.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  bool _onScroll(ScrollNotification n) {
    final offset = pageScrollOffset(n);
    if (offset != null && (offset > 4) != (_offset > 4)) setState(() => _offset = offset);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The list scrolls under the top bar, which frosts once it does.
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: TopBar(
          offset: _offset,
          title: widget.title,
          alwaysTitle: true,
          height: kToolbarHeight,
          leading: Navigator.canPop(context) ? const BackButton() : null,
          actions: widget.actions,
        ),
      ),
      body: Builder(
        builder: (context) {
          // The first section's own title gap is enough under the top bar.
          Widget list = ListView(
            controller: _scroll,
            padding: pagePadding(context, top: 0),
            children: widget.children,
          );
          if (widget.onRefresh != null) {
            list = RefreshIndicator(
              onRefresh: widget.onRefresh!,
              edgeOffset: MediaQuery.paddingOf(context).top,
              child: list,
            );
          }
          return NotificationListener<ScrollNotification>(onNotification: _onScroll, child: list);
        },
      ),
    );
  }
}

/// A titled group of settings on one card.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      Surface(
        padding: const EdgeInsets.all(Space.xl),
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
        const SizedBox(height: 2),
        Text(
          'Older messages are kept but not read or counted.',
          style: t.bodySmall?.copyWith(color: AppColors.of(context).muted),
        ),
        const SizedBox(height: Space.md),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, label) in choices.indexed)
              ChoiceChip(
                label: Text(label, style: TextStyle(fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500)),
                selected: i == selected,
                // The chosen one stays enabled (so it looks chosen) but does nothing.
                onSelected: enabled
                    ? (_) {
                        if (i != selected) onChoose(i);
                      }
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}
