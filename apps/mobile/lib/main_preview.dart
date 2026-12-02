import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import 'app/shell.dart';
import 'app/theme.dart';
import 'features/activity/transactions_page.dart';
import 'features/overview/overview_page.dart';
import 'features/review/review_page.dart';
import 'features/splits/splits_page.dart';
import 'preview/sample_snapshot.dart';

/// UI preview with made-up data, for working on screens without a phone:
///   flutter run -d chrome -t lib/main_preview.dart
/// No capture, no model, no stored messages.
void main() => runApp(const PreviewApp());

class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key});

  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<PreviewApp> {
  // ?theme=light and ?tab=1 open the preview in that state (screenshots).
  var _mode = Uri.base.queryParameters['theme'] == 'light'
      ? ThemeMode.light
      : ThemeMode.dark;

  @override
  Widget build(BuildContext context) {
    final data = sampleSnapshot();
    return MaterialApp(
      title: 'Money (preview)',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: _mode,
      // Mouse drags scroll too (horizontal rows), as touch does on a phone.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
        },
      ),
      // Phone-sized frame when the browser window is wide; the theme switch
      // sits outside the phone so it never covers content.
      builder: (context, child) => ColoredBox(
        color: const Color(0xFF050605),
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 412),
                child: child,
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              // Outside the Navigator: no Overlay, so no tooltip.
              child: IconButton.filledTonal(
                icon: Icon(
                  _mode == ThemeMode.dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                ),
                onPressed: () => setState(
                  () => _mode = _mode == ThemeMode.dark
                      ? ThemeMode.light
                      : ThemeMode.dark,
                ),
              ),
            ),
          ],
        ),
      ),
      home: AppShell(
        initialTab: int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 0,
        pages: (go) => [
          OverviewPage(
            data: data,
            onSeeAll: () => go(1),
            onReview: () => go(3),
          ),
          TransactionsPage(txns: data.txns, now: DateTime(2026, 11, 24, 21)),
          const SplitsPage(),
          ReviewPage(items: data.review),
        ],
      ),
    );
  }
}
