import 'package:material_ui/material_ui.dart';

import '../../features/quick_labels/quick_labels_page.dart' show showQuickLabels;
import '../digest.dart' show digestSumsUpPreviousDay;
import '../jobs/job_kind.dart';
import '../jobs/job_runner.dart';
import '../prefs.dart';
import '../settings_frame.dart';
import '../theme.dart';
import '../unusual_charges.dart' show amountText;
import 'nudge.dart';
import 'nudge_center.dart';

/// Settings → Notifications (device and preview): whether notifications are
/// allowed, a toggle per kind that a feature posts (the spending summary:
/// off, daily or weekly, its time and day), quiet hours and what the lock
/// screen shows. Reads and writes only through [Prefs] and asks for the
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

  /// Off, daily or weekly: off is the kind's toggle, so the scheduler and
  /// NudgeCenter see one setting.
  Future<void> _setDigest(DigestSchedule schedule, DigestCadence? cadence) async {
    if (cadence == null) return _setKind(NudgeKind.digest, false);
    if (cadence != schedule.cadence) await _write(Prefs.digest, schedule.copyWith(cadence: cadence));
    await _setKind(NudgeKind.digest, true);
  }

  Future<void> _pickDigestTime(DigestSchedule schedule) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: schedule.minute ~/ 60, minute: schedule.minute % 60),
      helpText: 'Summary at',
    );
    if (t == null) return;
    await _write(Prefs.digest, schedule.copyWith(minute: t.hour * 60 + t.minute));
  }

  Future<void> _pickDigestDay(DigestSchedule schedule) async {
    final day = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Weekly summary on'),
        children: [
          RadioGroup<int>(
            groupValue: schedule.weekday,
            onChanged: (v) => Navigator.of(context).pop(v),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var d = DateTime.monday; d <= DateTime.sunday; d++)
                  RadioListTile<int>(value: d, title: Text(weekdayName(d))),
              ],
            ),
          ),
        ],
      ),
    );
    if (day == null) return;
    await _write(Prefs.digest, schedule.copyWith(weekday: day));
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
          if (kind == NudgeKind.digest)
            _digest(values, quiet, time)
          else if (kind == NudgeKind.unusual)
            _unusual(values)
          else if (kind == NudgeKind.quickLabel)
            _quickLabels(values)
          else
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
          for (final kind in JobKind.values.where((k) => k.listed))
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

  /// The spending summary: off, daily or weekly; its time, and its day when
  /// weekly; a note when quiet hours will hold it.
  Widget _digest(PrefValues values, QuietHours quiet, String Function(int minute) time) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    final schedule = values.get(Prefs.digest);
    final on = values.get(Prefs.nudgeOn(NudgeKind.digest));
    final at = DateTime(2000, 1, 1, schedule.minute ~/ 60, schedule.minute % 60);
    return Padding(
      key: const ValueKey('digest-settings'),
      padding: const EdgeInsets.symmetric(vertical: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // As the switches' titles above it.
          Text(NudgeKind.digest.label, style: t.bodyLarge),
          const SizedBox(height: 2),
          Text(
            'What you spent and where your budget stands. Nothing is sent on a quiet day.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: Space.md),
          SegmentedButton<DigestCadence?>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: null, label: Text('Off')),
              ButtonSegment(value: DigestCadence.daily, label: Text('Daily')),
              ButtonSegment(value: DigestCadence.weekly, label: Text('Weekly')),
            ],
            selected: {on ? schedule.cadence : null},
            onSelectionChanged: (s) => _setDigest(schedule, s.first),
          ),
          if (on) ...[
            const SizedBox(height: Space.md),
            Wrap(
              spacing: Space.sm,
              runSpacing: Space.sm,
              children: [
                if (schedule.cadence == DigestCadence.weekly)
                  ActionChip(
                    avatar: Icon(Icons.event_outlined, size: 18, color: muted),
                    label: Text('On ${weekdayName(schedule.weekday)}'),
                    onPressed: () => _pickDigestDay(schedule),
                  ),
                ActionChip(
                  avatar: Icon(Icons.schedule, size: 18, color: muted),
                  label: Text('At ${time(schedule.minute)}'),
                  onPressed: () => _pickDigestTime(schedule),
                ),
              ],
            ),
            if (digestSumsUpPreviousDay(schedule)) ...[
              const SizedBox(height: Space.sm),
              Text(
                schedule.cadence == DigestCadence.weekly
                    ? 'Summary of the seven days up to the previous day.'
                    : 'Summary of the previous day.',
                key: const ValueKey('digest-previous-day'),
                style: t.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (quiet.contains(at)) ...[
              const SizedBox(height: Space.sm),
              Text(
                'That is inside quiet hours: it waits until ${time(quiet.endMinute)}.',
                style: t.bodySmall?.copyWith(color: muted),
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// Unusual charges (T17): on or off (the kind's toggle) and, when on, the
  /// new-payee minimum, how far above usual counts, and odd-hour alerts.
  Widget _unusual(PrefValues values) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    final on = values.get(Prefs.nudgeOn(NudgeKind.unusual));
    final min = values.get(Prefs.alertNewPayeeMin);
    final multiple = values.get(Prefs.alertMultiple);
    return Column(
      key: const ValueKey('unusual-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(NudgeKind.unusual.label),
          subtitle: Text(
            'A payment unlike your usual ones, within two days of it. "This is fine" teaches it.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: on,
          onChanged: (v) => _setKind(NudgeKind.unusual, v),
        ),
        if (on) ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              ActionChip(
                key: const ValueKey('unusual-min'),
                avatar: Icon(Icons.storefront_outlined, size: 18, color: muted),
                label: Text('New payee: ${amountText(min)}+'),
                onPressed: () => _pick(
                  'Alert for a new payee from',
                  Prefs.alertNewPayeeMin,
                  [...{...Prefs.alertNewPayeeMins, min}]..sort(),
                  min,
                  amountText,
                ),
              ),
              ActionChip(
                key: const ValueKey('unusual-multiple'),
                avatar: Icon(Icons.trending_up, size: 18, color: muted),
                label: Text('Far above: $multiple×'),
                onPressed: () => _pick(
                  'Far above usual from',
                  Prefs.alertMultiple,
                  [...{...Prefs.alertMultiples, multiple}]..sort(),
                  multiple,
                  (m) => '$m× the usual amount',
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xs),
          SwitchListTile(
            key: const ValueKey('unusual-odd-hour'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('Odd hours', style: t.bodyMedium),
            subtitle: Text(
              'Payments from ₹500 between 00:30 and 05:00, unless that payee is usually paid then.',
              style: t.bodySmall?.copyWith(color: muted),
            ),
            value: values.get(Prefs.alertOddHour),
            onChanged: (v) => _write(Prefs.alertOddHour, v),
          ),
        ],
      ],
    );
  }

  /// Quick labels (T20): on or off (the kind's toggle; the payment's sheet
  /// offers them either way) and the labels, edited on their own page.
  Widget _quickLabels(PrefValues values) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    final labels = values.get(Prefs.quickLabels);
    return Column(
      key: const ValueKey('quick-label-settings'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(NudgeKind.quickLabel.label),
          subtitle: Text(NudgeKind.quickLabel.detail, style: t.bodySmall?.copyWith(color: muted)),
          value: values.get(Prefs.nudgeOn(NudgeKind.quickLabel)),
          onChanged: (v) => _setKind(NudgeKind.quickLabel, v),
        ),
        Wrap(
          spacing: Space.sm,
          runSpacing: Space.sm,
          children: [
            ActionChip(
              key: const ValueKey('quick-labels-edit'),
              avatar: Icon(Icons.sell_outlined, size: 18, color: muted),
              label: Text(
                labels.isEmpty
                    ? 'Add labels'
                    : labels.length <= 3
                    ? labels.map((l) => l.name).join(', ')
                    : '${labels.take(2).map((l) => l.name).join(', ')} and ${labels.length - 2} more',
              ),
              onPressed: () => showQuickLabels(context, prefs: widget.prefs),
            ),
          ],
        ),
        const SizedBox(height: Space.xs),
      ],
    );
  }

  /// A choice of [options] for [pref] in a dialog titled [title].
  Future<void> _pick(String title, Pref<int> pref, List<int> options, int current, String Function(int) label) async {
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          RadioGroup<int>(
            groupValue: current,
            onChanged: (v) => Navigator.of(context).pop(v),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [for (final o in options) RadioListTile<int>(value: o, title: Text(label(o)))],
            ),
          ),
        ],
      ),
    );
    if (picked == null || picked == current) return;
    await _write(pref, picked);
  }

  String _lastRun(JobRun? run, String Function(int minute) time) {
    if (run == null) return 'Not run yet';
    final at = (run.finishedAt ?? run.startedAt).toLocal();
    final when = '${MaterialLocalizations.of(context).formatShortMonthDay(at)}, ${time(at.hour * 60 + at.minute)}';
    return run.finished ? 'Last run $when' : 'Started $when';
  }
}

/// "Monday" … "Sunday" for `DateTime.monday` … `DateTime.sunday`.
String weekdayName(int weekday) =>
    const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][weekday - 1];
