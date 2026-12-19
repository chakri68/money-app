import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import 'money_view.dart' show PageHeader;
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
    this.largeTitle = true,
    this.header,
  });
  final List<Widget> children;

  /// The page's title large above its content (UI-3b: Manrope, as the
  /// tabs' titles), the top bar's own title fading in once it scrolls away.
  /// False: the top bar shows the title all along.
  final bool largeTitle;

  /// In place of the large title (a group's cover header); it should name
  /// the page itself.
  final Widget? header;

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
        await _bringToTop(c, scroll);
        // Once more, in case a section above it grew meanwhile (a late read).
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final again = widget.focus?.currentContext;
        if (again != null && again.mounted) {
          await _bringToTop(again, settle);
        }
        return;
      }
      final p = _scroll.position;
      if (p.pixels >= p.maxScrollExtent) return;
      _scroll.jumpTo((p.pixels + p.viewportDimension / 2).clamp(0, p.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  /// Scrolls [target]'s top to just under the top bar (the list runs
  /// behind the bar, so plain `ensureVisible` would tuck its heading under
  /// it).
  Future<void> _bringToTop(BuildContext target, Duration duration) async {
    final box = target.findRenderObject();
    if (box == null || !_scroll.hasClients) return;
    final reveal = RenderAbstractViewport.of(box).getOffsetToReveal(box, 0).offset;
    final p = _scroll.position;
    final bar = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final to = (reveal - bar).clamp(p.minScrollExtent, p.maxScrollExtent);
    if (duration == Duration.zero) {
      _scroll.jumpTo(to);
    } else {
      await _scroll.animateTo(to, duration: duration, curve: Motion.move);
    }
  }

  bool _onScroll(ScrollNotification n) {
    final offset = pageScrollOffset(n);
    // Rebuilt only when the bar changes: it frosts past 4, and the large
    // title's place in it shows past 56 (TopBar).
    if (offset != null && ((offset > 4) != (_offset > 4) || (offset > 56) != (_offset > 56))) {
      setState(() => _offset = offset);
    }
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
          alwaysTitle: !widget.largeTitle,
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
            children: [
              if (widget.largeTitle) widget.header ?? PageHeader(widget.title),
              ...widget.children,
            ],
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

/// A titled group of settings on one card (UI-3b): a Manrope section
/// heading ([SectionHeading]) over one [Surface] whose rows (switch tiles,
/// [ListRow]s) run edge to edge inside its padding.
class SettingsSection extends StatelessWidget {
  const SettingsSection(this.title, {super.key, required this.children, this.action});
  final String title;
  final List<Widget> children;

  /// At the end of the heading.
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeading(title, action: action),
      Surface(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.lg, Space.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ],
  );
}

/// A settings row that changes what can't be taken back (delete, remove,
/// forget): red text, the action's own confirmation unchanged.
class DestructiveButton extends StatelessWidget {
  const DestructiveButton({super.key, required this.label, this.onPressed, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// The destructive colour, for an icon-only action (delete a model).
  static Color colorOf(BuildContext context) => AppColors.of(context).negative;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(
      foregroundColor: colorOf(context),
      minimumSize: const Size(Sizes.minButtonWidth, Sizes.target),
    );
    return icon == null
        ? TextButton(onPressed: onPressed, style: style, child: Text(label))
        : TextButton.icon(onPressed: onPressed, style: style, icon: Icon(icon, size: Sizes.iconSmall), label: Text(label));
  }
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

/// Runs [load] for a page that reloads on every change notice, at most one
/// at a time: notices that arrive while a load runs become one more load,
/// [gap] after it ends (a model reading notifies every few messages, and
/// each load was a whole page rebuild: Settings' frame drops). Each call
/// completes once a load that started after it has ended (a pull-to-refresh
/// spinner waits for it); the first load's error goes to its caller, a
/// follow-up's is dropped (the next notice loads again).
class CoalescedLoad {
  CoalescedLoad(this.load, {this.gap = const Duration(seconds: 1)});
  final Future<void> Function() load;
  final Duration gap;

  var _running = false;

  /// The load still to start, shared by every notice waiting for it.
  Completer<void>? _queued;
  var _closed = false;

  /// Whether a load is running now.
  bool get running => _running;

  Future<void> call() {
    if (_closed) return Future.value();
    if (_queued case final q?) return q.future;
    if (_running) return (_queued = Completer<void>()).future;
    return _go();
  }

  Future<void> _go() async {
    _running = true;
    try {
      await load();
    } finally {
      _running = false;
      if (_queued case final q?) {
        unawaited(
          Future<void>.delayed(gap, () async {
            // Cleared first: a notice during this load queues the next one.
            _queued = null;
            try {
              if (!_closed) await _go();
            } on Object catch (e) {
              debugPrint('Reload failed: ${e.runtimeType}');
            } finally {
              q.complete();
            }
          }),
        );
      }
    }
  }

  /// No more loads (the page is gone); anyone waiting is let go.
  void close() {
    _closed = true;
  }
}
