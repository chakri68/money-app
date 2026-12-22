import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'amount.dart';
import 'links.dart';
import 'motion.dart';
import 'perf/perf_log.dart';
import 'prefs.dart';
import 'routes.dart';
import 'security/privacy.dart';
import 'surfaces.dart';
import 'theme.dart';
import 'updates/app_updates.dart';
import 'updates/update_bar.dart';

/// Builds the four tab pages; [go] switches tab (e.g. Overview → Review).
typedef ShellPages = List<Widget> Function(void Function(int tab) go);

const _tabs = [
  (Icons.space_dashboard_outlined, Icons.space_dashboard, 'Overview'),
  (Icons.receipt_long_outlined, Icons.receipt_long, 'Activity'),
  (Icons.workspaces_outlined, Icons.workspaces, 'Spaces'),
  (Icons.inbox_outlined, Icons.inbox, 'Review'),
];

/// Opens what a route names over its tab (a sheet, Settings); see
/// `RouteOpener`. [context] is below the shell's privacy mode.
typedef RouteOpen = Future<void> Function(BuildContext context, AppRoute route);

/// Whether a route may open now: the app lock's `AppLock.gate` (T15). A
/// locked app holds the route until it is unlocked (true), or drops it
/// (false: a newer route came).
typedef RouteGate = Future<bool> Function(AppRoute route);

/// Settings of a sheet with input in it (the add/edit sheet, the split
/// editor): a link does not close it. The route's tab switches beneath it
/// and a route's own sheet or page opens over it, so nothing typed is lost.
const keepOnLink = RouteSettings(name: 'keep-on-link');

/// The tab a route opens on; null keeps the current one (Settings and the
/// add sheet open over whatever is showing).
int? tabOf(AppRoute route) => switch (route) {
  BudgetRoute() || SubscriptionsRoute() || BillRoute() || AskRoute() => 0,
  TxnRoute() || SplitRoute() || ActivityRoute() => 1,
  SplitsRoute() || GroupRoute() => 2,
  ReviewRoute() => 3,
  AddRoute() || SettingsRoute() => null,
};

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.pages,
    this.initialTab = 0,
    this.links,
    this.onRoute,
    this.gate,
    this.prefs,
    this.updates,
  });
  final ShellPages pages;
  final int initialTab;

  /// `money://` links (F4): the one handler for every route is here. It
  /// closes what is open over the tabs, switches tab ([tabOf]) and calls
  /// [onRoute] for the rest. Unknown links never reach it.
  final LinkSource? links;
  final RouteOpen? onRoute;
  final RouteGate? gate;

  /// Privacy mode is `Prefs.privacyMode` when given (saved, shared with the
  /// widget and the tile); else this session only (tests).
  final Prefs? prefs;

  /// Google Play in-app updates: the bar above the tab bar, checked from
  /// when the tabs show (`updates/app_updates.dart`); null: none (tests).
  final AppUpdates? updates;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with SingleTickerProviderStateMixin {
  late int _index = widget.initialTab;
  late final ValueNotifier<bool> _privacy = switch (widget.prefs) {
    final prefs? => PrivacySwitch(prefs),
    null => ValueNotifier(false),
  };
  late final List<Widget> _pages = widget.pages(_select);

  /// A tab switch is a layered push, as on iOS: the new screen slides in
  /// over the old from the side of the tab picked, with a soft shadow on
  /// its leading edge, while the old one drifts back a third of the way
  /// and dims beneath it ([Motion.tab], [Motion.glide]; none with reduced
  /// motion). Each
  /// tab keeps its state: all stay built, offstage when not showing.
  late final _slide = AnimationController(vsync: this, value: 1, duration: Motion.tab);
  late int _previous = _index;

  void _select(int i) {
    if (i == _index) return;
    setState(() {
      _previous = _index;
      _index = i;
    });
    PerfLog.instance.tab = _tabs[i].$3;
    _slide
      ..duration = Motion.of(context, Motion.tab)
      ..value = 0;
    // The first frame of a switch can be slow (a page drawn for the first
    // time in a while): draw it at the start, then start the clock, so the
    // glide never skips ahead.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _slide.value == 0) _slide.forward();
    });
  }

  /// Page [i] in the slide: offstage unless showing or leaving.
  Widget _page(int i, Widget page) {
    final leaving = i == _previous && i != _index;
    // Visibility, not a bare Offstage: a hidden tab reads `Visibility.of`
    // as false and skips snapshot rebuilds until it shows (MoneyView).
    return Visibility(
      visible: i == _index || (leaving && _slide.value < 1),
      maintainState: true,
      child: TickerMode(
        enabled: i == _index,
        child: AnimatedBuilder(
          animation: _slide,
          builder: (context, child) {
            // One structure before, during and after a slide (only values
            // change), so a page is never rebuilt from scratch and keeps
            // its state.
            final c = AppColors.of(context);
            final moving = _slide.value < 1;
            final dir = _index > _previous ? 1.0 : -1.0;
            final width = MediaQuery.sizeOf(context).width;
            final p = moving ? Motion.glide.transform(_slide.value) : 1.0;
            // On top: the whole width, on its own solid page, edge shadowed.
            // Beneath (leaving): back a third of the way, dimming.
            final dx = !moving ? 0.0 : (leaving ? -dir * width * 0.3 * p : dir * width * (1 - p));
            final shadow = moving && !leaving ? c.shadow.a * (1 - p) : 0.0;
            final dim = moving && leaving ? c.scrim.a * 0.35 * p : 0.0;
            return IgnorePointer(
              ignoring: leaving && moving,
              child: Transform.translate(
                offset: Offset(dx, 0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: moving ? c.background : null,
                    boxShadow: [BoxShadow(color: c.shadow.withValues(alpha: shadow), blurRadius: 24)],
                  ),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(color: c.scrim.withValues(alpha: dim)),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: page,
        ),
      ),
    );
  }

  /// How far each tab's list is scrolled (the top bar frosts past its top).
  final _offset = <int, double>{};

  /// Below the privacy mode: sheets opened for a route keep amounts hidden.
  final _body = GlobalKey();
  StreamSubscription<AppRoute>? _links;

  @override
  void initState() {
    super.initState();
    PerfLog.instance.tab = _tabs[_index].$3;
    final links = widget.links;
    if (links != null) {
      _links = links.routes.listen(open);
      // The launching link, once the tabs are on screen.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final first = await links.initial();
        if (first != null) await open(first);
      });
    }
  }

  @override
  void dispose() {
    _links?.cancel();
    _privacy.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// Opens [route]: the gate first (app lock), then closes what is open over
  /// the tabs down to a sheet with input ([keepOnLink]), then the tab, then
  /// [AppShell.onRoute] for a sheet or page.
  Future<void> open(AppRoute route) async {
    final gate = widget.gate;
    if (gate != null && !await gate(route)) return;
    final context = _body.currentContext;
    if (!mounted || context == null || !context.mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst || r.settings.name == keepOnLink.name);
    final tab = tabOf(route);
    if (tab != null) _select(tab);
    await widget.onRoute?.call(context, route);
  }

  bool _onScroll(ScrollNotification n) {
    final offset = pageScrollOffset(n);
    if (offset == null) return false;
    final before = _offset[_index] ?? 0;
    // Rebuild only when the bar's look changes (frost at 4, title at 56).
    bool step(double v) => v > 4;
    bool titled(double v) => v > 56;
    _offset[_index] = offset;
    if (step(before) != step(offset) || titled(before) != titled(offset)) setState(() {});
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return PrivacyMode(
      notifier: _privacy,
      child: Scaffold(
        key: _body,
        // Content scrolls under the floating tab bar and the top bar; pages
        // pad themselves clear of both (pagePadding).
        extendBody: true,
        body: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              // Every tab stays built (its state and scroll position kept);
              // a hidden tab's animations stop. The leaving one is drawn
              // under the arriving one while they slide.
              child: AnimatedBuilder(
                animation: _slide,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final (i, page) in _pages.indexed)
                      if (i != _index) KeyedSubtree(key: ValueKey(i), child: _page(i, page)),
                    KeyedSubtree(key: ValueKey(_index), child: _page(_index, _pages[_index])),
                  ],
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              // Chrome only: taps go through to the page's header.
              child: IgnorePointer(
                child: TopBar(offset: _offset[_index] ?? 0, title: _tabs[_index].$3, height: 44),
              ),
            ),
            if (widget.updates case final updates?)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                // Just above the tab bar (the body's bottom padding).
                child: Builder(
                  builder: (context) {
                    final insets = MediaQuery.paddingOf(context);
                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        insets.left + Space.page,
                        0,
                        insets.right + Space.page,
                        insets.bottom + Space.sm,
                      ),
                      child: UpdateBar(updates: updates),
                    );
                  },
                ),
              ),
          ],
        ),
        bottomNavigationBar: FrostedNavBar(index: _index, onSelect: _select, items: _tabs),
      ),
    );
  }
}
