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

  /// The tab content fades in on a switch ([Motion.standard]; none with
  /// reduced motion). Each tab keeps its state (IndexedStack).
  late final _fade = AnimationController(vsync: this, value: 1);
  late final _fadeIn = CurvedAnimation(parent: _fade, curve: Motion.enter);

  void _select(int i) {
    if (i == _index) return;
    setState(() => _index = i);
    PerfLog.instance.tab = _tabs[i].$3;
    _fade
      ..duration = Motion.of(context, Motion.standard)
      ..forward(from: 0);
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
    _fadeIn.dispose();
    _fade.dispose();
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
              // IndexedStack keeps each tab's state and scroll position; a
              // hidden tab's animations stop (it no longer mutes them).
              child: FadeTransition(
                opacity: _fadeIn,
                child: IndexedStack(
                  index: _index,
                  children: [
                    for (final (i, page) in _pages.indexed) TickerMode(enabled: i == _index, child: page),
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
          ],
        ),
        bottomNavigationBar: FrostedNavBar(index: _index, onSelect: _select, items: _tabs),
      ),
    );
  }
}
