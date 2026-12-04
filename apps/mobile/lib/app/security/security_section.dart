import 'package:material_ui/material_ui.dart';

import '../prefs.dart';
import '../settings_frame.dart';
import '../theme.dart';
import 'app_lock.dart';

/// Settings → Security (device and preview): the app lock and its timeout,
/// hiding the app in Recents and screenshots, and privacy mode. Reads and
/// writes only through [Prefs]; the lock is turned on only through
/// [AppLock.turnOn] (the phone's unlock first).
class SecuritySection extends StatefulWidget {
  const SecuritySection({super.key, required this.prefs, required this.lock});
  final Prefs prefs;
  final AppLock lock;

  @override
  State<SecuritySection> createState() => _SecuritySectionState();
}

class _SecuritySectionState extends State<SecuritySection> {
  PrefValues? _values;
  LockAvailability? _availability;
  String? _note;
  var _busy = false;
  var _unreadable = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.prefs.addListener(_load);
    // Back from the phone's settings (a screen lock set up): show it.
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
      final availability = await widget.lock.availability();
      if (mounted) {
        setState(() {
          _values = values;
          _availability = availability;
        });
      }
    } on Object catch (e) {
      debugPrint('Security settings unreadable: ${e.runtimeType}');
      if (mounted) setState(() => _unreadable = true);
    }
  }

  Future<void> _write<T>(Pref<T> pref, T value) async {
    try {
      await widget.prefs.write(pref, value);
    } on Object catch (e) {
      debugPrint('Security setting not saved: ${e.runtimeType}');
    }
  }

  Future<void> _setLock(bool on) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    String? note;
    if (on) {
      note = switch (await widget.lock.turnOn()) {
        LockEnableResult.done => null,
        LockEnableResult.noScreenLock => 'Set a screen lock in your phone’s settings first.',
        LockEnableResult.unsupported => "App lock isn't available on this phone.",
        LockEnableResult.notConfirmed => 'App lock stays off: the phone was not unlocked.',
      };
    } else if (!await widget.lock.turnOff()) {
      note = 'App lock stays on: the phone was not unlocked.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _note = note;
      });
    }
  }

  static String _timeoutLabel(Duration d) => d == Duration.zero ? 'At once' : '${d.inMinutes} min';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final muted = AppColors.of(context).muted;
    if (_unreadable) {
      return SettingsSection(
        'Security',
        children: [Text("Security settings aren't part of this build.", style: t.bodyMedium?.copyWith(color: muted))],
      );
    }
    final values = _values;
    final availability = _availability;
    if (values == null || availability == null) {
      return const SettingsSection('Security', children: [LinearProgressIndicator()]);
    }
    final lock = values.get(Prefs.lock);
    final canLock = availability == LockAvailability.available;
    final timeouts = {...LockPref.timeouts, lock.timeout}.toList()..sort();
    return SettingsSection(
      'Security',
      children: [
        SwitchListTile(
          key: const ValueKey('app-lock'),
          contentPadding: EdgeInsets.zero,
          title: const Text('App lock'),
          subtitle: Text(
            switch (availability) {
              LockAvailability.noScreenLock when !lock.on =>
                'Needs a screen lock on this phone (PIN, pattern, password or fingerprint). Set one in the phone’s settings first.',
              _ => 'Ask for your fingerprint, face or screen lock when Money opens.',
            },
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: lock.on,
          onChanged: _busy || (!lock.on && !canLock) ? null : _setLock,
        ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Text(_note!, key: const ValueKey('lock-note'), style: t.bodySmall?.copyWith(color: muted)),
          ),
        if (lock.on) ...[
          const SizedBox(height: Space.sm),
          Text('Lock again after', style: t.bodyMedium),
          const SizedBox(height: Space.xs),
          Text('Time away from Money before it asks again.', style: t.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: Space.md),
          SegmentedButton<Duration>(
            showSelectedIcon: false,
            segments: [for (final d in timeouts) ButtonSegment(value: d, label: Text(_timeoutLabel(d)))],
            selected: {lock.timeout},
            onSelectionChanged: (s) => widget.lock.setTimeout(s.first),
          ),
          const SizedBox(height: Space.sm),
        ],
        const Divider(height: Space.xxl),
        SwitchListTile(
          key: const ValueKey('hide-in-recents'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Hide in Recents and screenshots'),
          subtitle: Text(
            lock.on
                ? 'Always blank in Recents and no screenshots. App lock also blanks Recents on most phones; this is the sure way.'
                : 'Always blank in Recents and no screenshots.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: values.get(Prefs.hideInRecents),
          onChanged: (on) => _write(Prefs.hideInRecents, on),
        ),
        SwitchListTile(
          key: const ValueKey('privacy-mode'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Privacy mode'),
          subtitle: Text(
            'Blurs amounts in the app and hides today’s spend on the home-screen widget. Also a quick-settings tile.',
            style: t.bodySmall?.copyWith(color: muted),
          ),
          value: values.get(Prefs.privacyMode),
          onChanged: (on) => _write(Prefs.privacyMode, on),
        ),
      ],
    );
  }
}
