import 'package:material_ui/material_ui.dart';

import '../motion.dart';
import '../surfaces.dart';
import '../controls.dart' show largeText;
import '../theme.dart';
import 'app_updates.dart';

/// The flexible update's bar (`app_updates.dart`): floating chrome just
/// above the tab bar, frosted like it. "Update ready" with Update, a
/// download's progress, then "Update downloaded" with Restart. The close
/// button hides it for this session (until the next stage). Placed by the
/// shell under its Navigator's sheets and pages, so Restart can't be tapped
/// with a sheet open.
class UpdateBar extends StatefulWidget {
  const UpdateBar({super.key, required this.updates});
  final AppUpdates updates;

  @override
  State<UpdateBar> createState() => _UpdateBarState();
}

class _UpdateBarState extends State<UpdateBar> {
  @override
  void initState() {
    super.initState();
    // A forced update waits while a sheet or page is open over the tabs.
    widget.updates.canInterrupt = () => mounted && (ModalRoute.of(context)?.isCurrent ?? true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.updates.start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.updates;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) {
        final duration = Motion.of(context, Motion.standard);
        return AnimatedSwitcher(
          duration: duration,
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
              child: child,
            ),
          ),
          child: u.visible
              ? _Bar(key: ValueKey(u.stage), updates: u)
              : const SizedBox.shrink(key: ValueKey('none')),
        );
      },
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.updates});
  final AppUpdates updates;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = Theme.of(context).textTheme;
    final stage = updates.stage;
    final (icon, label, action, onAction) = switch (stage) {
      UpdateStage.downloaded => (Icons.download_done_rounded, 'Update downloaded', 'Restart', updates.restart),
      UpdateStage.downloading => (Icons.downloading_rounded, 'Downloading update', null, null),
      _ => (Icons.system_update_outlined, 'Update ready', 'Update', updates.update),
    };
    final stacked = largeText(context);
    final lead = Icon(icon, size: Sizes.icon, color: c.accent);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyMedium?.copyWith(color: c.text)),
        if (stage == UpdateStage.downloading) ...[
          const SizedBox(height: Space.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.pill),
            child: LinearProgressIndicator(
              value: updates.progress,
              minHeight: Space.xs,
              color: c.accent,
              backgroundColor: c.border,
            ),
          ),
        ],
      ],
    );
    final button = action == null
        ? null
        : FilledButton(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              backgroundColor: c.accent,
              foregroundColor: c.onAccent,
              // A little under the row's height, so it sits inside the pill with even room around it.
              minimumSize: const Size(Sizes.minButtonWidth, Sizes.control - Space.xs),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(action),
          );
    final close = IconButton(
      tooltip: 'Not now',
      onPressed: updates.dismiss,
      icon: Icon(Icons.close_rounded, size: Sizes.iconSmall, color: c.muted),
    );
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Radii.pill),
          boxShadow: [BoxShadow(color: c.shadow, blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Frosted(
          borderRadius: BorderRadius.circular(Radii.pill),
          child: Padding(
            padding: EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.xs, stacked ? Space.md : Space.sm),
            // Large text: the action goes under the label, the width's own.
            child: stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [lead, const SizedBox(width: Space.md), Expanded(child: text), close]),
                      if (button != null) Padding(padding: const EdgeInsets.only(right: Space.md), child: button),
                    ],
                  )
                : Row(
                    children: [
                      lead,
                      const SizedBox(width: Space.md),
                      Expanded(child: text),
                      if (button != null) ...[const SizedBox(width: Space.sm), button],
                      close,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
