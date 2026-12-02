import 'package:material_ui/material_ui.dart';

import '../features/activity/activity_page.dart';
import '../features/splits/splits_page.dart';
import 'amount.dart';
import 'glass.dart';

/// Builds the four tab pages; [go] switches tab (e.g. Overview → Review).
typedef ShellPages = List<Widget> Function(void Function(int tab) go);

/// The device app's tabs until the ledger exists: Activity is still the
/// capture spike screen.
List<Widget> devicePages(void Function(int) go) => const [
      _Placeholder('Overview', 'Spend, upcoming charges, coverage meter'),
      ActivityPage(),
      SplitsPage(),
      _Placeholder('Review', 'Ambiguous matches and unknown formats'),
    ];

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.pages = devicePages, this.initialTab = 0});
  final ShellPages pages;
  final int initialTab;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialTab;
  final _privacy = ValueNotifier(false);
  late final List<Widget> _pages = widget.pages((i) => setState(() => _index = i));

  @override
  void dispose() {
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PrivacyMode(
      notifier: _privacy,
      child: GradientBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // Content scrolls under the floating nav bar.
          extendBody: true,
          // IndexedStack keeps each tab's state and scroll position.
          body: SafeArea(bottom: false, child: IndexedStack(index: _index, children: _pages)),
          bottomNavigationBar: GlassNavBar(
            index: _index,
            onSelect: (i) => setState(() => _index = i),
            items: const [
              (Icons.space_dashboard_outlined, Icons.space_dashboard, 'Overview'),
              (Icons.receipt_long_outlined, Icons.receipt_long, 'Activity'),
              (Icons.call_split_outlined, Icons.call_split, 'Splits'),
              (Icons.inbox_outlined, Icons.inbox, 'Review'),
            ],
          ),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final String title;
  final String subtitle;
  const _Placeholder(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.headlineMedium),
          const SizedBox(height: 8),
          Text(subtitle, style: t.bodyMedium),
        ],
      ),
    );
  }
}
