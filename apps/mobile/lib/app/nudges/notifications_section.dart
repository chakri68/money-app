import 'package:material_ui/material_ui.dart';

import '../jobs/job_kind.dart';
import '../jobs/job_runner.dart';
import '../prefs.dart';
import '../settings_frame.dart';
import '../theme.dart';
import 'nudge.dart';
import 'nudge_center.dart';

/// Settings → Notifications (device and preview): whether notifications are
/// allowed, a toggle per kind that a feature posts, quiet hours and what the
/// lock screen shows. Reads and writes only through [Prefs] and asks for the
/// permission only through [NudgeCenter], in context: when a toggle is
/// turned on or "Turn on" is tapped, never when the page opens. With [jobs],
/// one line per background check (F6) says when it last ran (saved state:
/// nothing here runs them).
class NotificationsSection extends StatefulWidget {
  const NotificationsSection({super.key, required this.prefs, required this.nudges, this.jobs});
  final Prefs prefs;
  final NudgeCenter nudges;
  final JobLog? jobs;

  @override
  State<NotificationsSection> createState() => _NotificationsSectionState();
}

class _NotificationsSectionState extends State<NotificationsSection> {
  PrefValues? _values;
  NotifyPermission? _permission;
  Map<JobKind, JobRun> _runs = const {};
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.prefs.addListener(_load);
    // Back from the system's notification settings: show what holds now.
    _lifecycle = AppLifecycleListener(onResume: _load);
    _load();
  }

  @override
  void dispose() {
    widget.prefs.removeListener(_load);
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final values = await widget.prefs.readAll();
      final permission = await widget.nudges.permission();
      final runs = await _jobRuns();
      if (mounted) {
        setState(() {
          _values = values;
          _permission = permission;
          _runs = runs;
        });
      }
    } on Object catch (e) {
      debugPrint('Notification settings unreadable: ${e.runtimeType}');
      if (mounted) setState(() => _permission = NotifyPermission.unsupported);
    }
  }

  Future<Map<JobKind, JobRun>> _jobRuns() async {
    try {
      return await widget.jobs?.all() ?? const {};
    } on Object catch (e) {
      debugPrint('Job runs unreadable: ${e.runtimeType}');
      return const {};
    }
  }

  Future<void> _write<T>(Pref<T> pref, T value) async {
    try {
      await widget.prefs.write(pref, value);
    } on Object catch (e) {
      debugPrint('Notification setting not saved: ${e.runtimeType}');
    }
  }

  Future<void> _turnOn({bool again = false}) async {
    final p = await widget.nudges.askPermission(again: again);
    if (mounted) setState(() => _permission = p);
  }

  Future<void> _setKind(NudgeKind kind, bool on) async {
    await _write(Prefs.nudgeOn(kind), on);
    // Turning one on is the moment to ask (once).
    if (on && _permission == NotifyPermission.denied) await _turnOn();
  }

  Future<void> _pickTime(QuietHours q, {required bool start}) async {
    final m = start ? q.startMinute : q.endMinute;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
      helpText: start ? 'Quiet from' : 'Quiet until',
    );
    if (t == null) return;
    final picked = t.hour * 60 + t.minute;
    await _write(Prefs.quietHours, start ? q.copyWith(startMinute: picked) : q.copyWith(endMinute: picked));
  }

  @override
  Widget build(BuildContext context) {
    final values = _values;
    final permission = _permission;
    if (values == null || permission == null) {
      return const SettingsSection('Notifications', children: [LinearProgressIndicator()]);
    }
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    if (permission == NotifyPermission.unsupported) {
      return SettingsSection(
        'Notifications',
        children: [Text("Notifications aren't part of this build.", style: t.bodyMedium?.copyWith(color: muted))],
      );
    }
    final quiet = values.get(Prefs.quietHours);
    final allowed = permission == NotifyPermission.granted;
    final asked = values.get(Prefs.notificationsAsked);
    String time(int m) => MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay(hour: m ~/ 60, minute: m % 60), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    return SettingsSection(
      'Notifications',
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(allowed ? 'Allowed' : 'Off for Money', style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    allowed ? 'Turn kinds off below.' : 'Nothing below shows until notifications are allowed.',
                    style: t.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
            if (!allowed) ...[
              const SizedBox(width: Space.md),
              FilledButton.tonal(onPressed: () => _turnOn(again: true), child: Text(asked ? 'Open settings' : 'Turn on')),
            ],
          ],
        ),
        const Divider(height: Space.xxl),
        for (final kind in NudgeKind.values.where((k) => k.live))
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(kind.label),
            subtitle: Text(kind.detail, style: t.bodySmall?.copyWith(color: muted)),
            value: values.get(Prefs.nudgeOn(kind)),
            onChanged: (on) => _setKind(kind, on),
          ),
        const Divider(height: Space.xxl),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Quiet hours'),
          subtitle: Text(
            'Other alerts are held until quiet hours end. Payments and unusual charges still show.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: quiet.on,
          onChanged: (on) => _write(Prefs.quietHours, quiet.copyWith(on: on)),
        ),
        if (quiet.on)
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              ActionChip(
                label: Text('From ${time(quiet.startMinute)}'),
                onPressed: () => _pickTime(quiet, start: true),
              ),
              ActionChip(
                label: Text('Until ${time(quiet.endMinute)}'),
                onPressed: () => _pickTime(quiet, start: false),
              ),
            ],
          ),
        const Divider(height: Space.xxl),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Details on the lock screen'),
          subtitle: Text(
            'Off: on a phone locked with a PIN, pattern or fingerprint, notifications hide amounts and payees.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: values.get(Prefs.lockScreenDetails),
          onChanged: (on) => _write(Prefs.lockScreenDetails, on),
        ),
        // Capture build only, as the widget: core (unsupported) returned above.
        SwitchListTile(
          key: const ValueKey('widget-amount'),
          contentPadding: EdgeInsets.zero,
          title: const Text("Today's spend on the home-screen widget"),
          subtitle: Text(
            'Off: the widget hides the amount. It never shows payees.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: values.get(Prefs.widgetShowsAmount),
          onChanged: (on) => _write(Prefs.widgetShowsAmount, on),
        ),
        if (widget.jobs != null) ...[
          const Divider(height: Space.xxl),
          Text('Background checks', style: t.titleSmall),
          const SizedBox(height: Space.sm),
          for (final kind in JobKind.values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Row(
                children: [
                  Expanded(child: Text(kind.label, style: t.bodyMedium)),
                  const SizedBox(width: Space.md),
                  Text(_lastRun(_runs[kind], time), style: t.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
        ],
      ],
    );
  }

  String _lastRun(JobRun? run, String Function(int minute) time) {
    if (run == null) return 'Not run yet';
    final at = (run.finishedAt ?? run.startedAt).toLocal();
    final when = '${MaterialLocalizations.of(context).formatShortMonthDay(at)}, ${time(at.hour * 60 + at.minute)}';
    return run.finished ? 'Last run $when' : 'Started $when';
  }
}
