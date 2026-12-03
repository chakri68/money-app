import 'package:material_ui/material_ui.dart';

import '../app/nudges/nudge.dart';
import '../app/surfaces.dart';
import '../app/theme.dart';

/// A nudge as the phone would show it, for preview screenshots only
/// (`?open=nudge`): its title, text and buttons, and the line the lock
/// screen shows instead. Never used by the app (the phone's notifications
/// are Kotlin's `Notifier`).
class SampleNudgeCard extends StatelessWidget {
  const SampleNudgeCard(this.nudge, {super.key});
  final Nudge nudge;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    Widget shade(String label, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(label),
        Surface(level: SurfaceLevel.raised, radius: Radii.tile, padding: const EdgeInsets.all(Space.lg), child: child),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        shade(
          'Notification',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.account_balance_wallet_outlined, size: 16, color: c.accent),
                  const SizedBox(width: Space.xs),
                  Text('Money · ${nudge.kind.label}', style: t.labelSmall?.copyWith(color: c.muted)),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(nudge.title, style: t.titleSmall),
              const SizedBox(height: Space.xxs),
              Text(nudge.body, style: t.bodyMedium?.copyWith(color: c.muted)),
              if (nudge.actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Wrap(
                    spacing: Space.sm,
                    children: [for (final a in nudge.actions) TextButton(onPressed: () {}, child: Text(a.label))],
                  ),
                ),
            ],
          ),
        ),
        shade('On the lock screen', Text(nudge.kind.lockScreen, style: t.bodyMedium)),
      ],
    );
  }
}
