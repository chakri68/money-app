import 'package:material_ui/material_ui.dart';

import '../features/activity/activity_page.dart';
import '../features/splits/splits_page.dart';

/// The device app's tabs (device entry points only: this reaches the ledger,
/// i.e. storage and dart:ffi, which the web preview must never import).
/// Activity is still the
/// capture spike screen.
List<Widget> devicePages(void Function(int) go) => const [
      _Placeholder('Overview', 'Spend, upcoming charges, coverage meter'),
      ActivityPage(),
      SplitsPage(),
      _Placeholder('Review', 'Ambiguous matches and unknown formats'),
    ];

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
