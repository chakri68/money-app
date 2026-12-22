import 'package:material_ui/material_ui.dart';

import '../../app/prefs.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// Activity's one-time tip (tester feedback, wave 1): where payments come
/// from, and that a tap shows the message to fix. Shown until dismissed;
/// the dismissal is a setting (F5, [Prefs.activityTipSeen]). Nothing shows
/// while the setting is read.
class ActivityTip extends StatefulWidget {
  const ActivityTip({super.key, required this.prefs});
  final Prefs prefs;

  static const text =
      'Payments read from your bank messages show up here. Tap one to see the message it came from, '
      'or to fix anything that looks wrong.';

  @override
  State<ActivityTip> createState() => _ActivityTipState();
}

class _ActivityTipState extends State<ActivityTip> {
  /// Null while read.
  bool? _seen;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    bool seen;
    try {
      seen = await widget.prefs.read(Prefs.activityTipSeen);
    } on Object catch (e) {
      debugPrint('Tip setting unreadable: ${e.runtimeType}');
      seen = true;
    }
    if (mounted) setState(() => _seen = seen);
  }

  Future<void> _dismiss() async {
    setState(() => _seen = true);
    try {
      await widget.prefs.write(Prefs.activityTipSeen, true);
    } on Object catch (e) {
      debugPrint('Tip not saved: ${e.runtimeType}');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_seen != false) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Space.md),
      child: Surface(
        key: const ValueKey('activity-tip'),
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.xs, Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: Space.xxs),
              child: Icon(Icons.lightbulb_outline, size: Sizes.icon, color: c.accent),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: Space.xxs),
                child: Text(ActivityTip.text, style: t.bodyMedium?.copyWith(height: 1.4)),
              ),
            ),
            IconButton(
              key: const ValueKey('activity-tip-close'),
              tooltip: 'Got it',
              icon: Icon(Icons.close, size: Sizes.icon, color: c.muted),
              onPressed: _dismiss,
            ),
          ],
        ),
      ),
    );
  }
}
