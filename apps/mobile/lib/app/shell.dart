import 'package:material_ui/material_ui.dart';

import 'amount.dart';
import 'surfaces.dart';

/// Builds the four tab pages; [go] switches tab (e.g. Overview → Review).
typedef ShellPages = List<Widget> Function(void Function(int tab) go);

const _tabs = [
  (Icons.space_dashboard_outlined, Icons.space_dashboard, 'Overview'),
  (Icons.receipt_long_outlined, Icons.receipt_long, 'Activity'),
  (Icons.call_split_outlined, Icons.call_split, 'Splits'),
  (Icons.inbox_outlined, Icons.inbox, 'Review'),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.pages, this.initialTab = 0});
  final ShellPages pages;
  final int initialTab;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialTab;
  final _privacy = ValueNotifier(false);
  late final List<Widget> _pages = widget.pages((i) => setState(() => _index = i));

  /// How far each tab's list is scrolled (the top bar frosts past its top).
  final _offset = <int, double>{};

  @override
  void dispose() {
    _privacy.dispose();
    super.dispose();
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
        // Content scrolls under the floating tab bar and the top bar; pages
        // pad themselves clear of both (pagePadding).
        extendBody: true,
        body: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              // IndexedStack keeps each tab's state and scroll position.
              child: IndexedStack(index: _index, children: _pages),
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
        bottomNavigationBar: FrostedNavBar(index: _index, onSelect: (i) => setState(() => _index = i), items: _tabs),
      ),
    );
  }
}
