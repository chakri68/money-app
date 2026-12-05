import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../settings_frame.dart';
import '../surfaces.dart';
import '../theme.dart';
import 'backup_service.dart';
import 'backup_state.dart';
import 'passphrase_sheet.dart';
import 'restore_page.dart';

/// Settings → Backup (T16, device and preview): the last backup (when,
/// where, size) and the date of each of the pair of backup files (A and B,
/// written in turn), Back up now, weekly backups, whether message texts go
/// in, and Restore. Starts jobs and shows what they saved ([BackupService]);
/// while a backup runs it reads that state again every second.
class BackupSection extends StatefulWidget {
  const BackupSection({super.key, required this.service, this.onRestored, this.now});
  final BackupService service;

  /// A restore finished (the screens read everything again).
  final VoidCallback? onRestored;

  /// The clock (preview and tests); else the time of each read.
  final DateTime Function()? now;

  @override
  State<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends State<BackupSection> {
  BackupStatus? _status;
  var _busy = false;
  String? _note;
  Timer? _poll;

  BackupService get _s => widget.service;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final status = await _s.status();
      if (!mounted) return;
      setState(() => _status = status);
      if (status.running) {
        _poll ??= Timer.periodic(const Duration(seconds: 1), (_) => _load());
      } else {
        _poll?.cancel();
        _poll = null;
      }
    } on Object catch (e) {
      debugPrint('Backup state unreadable: ${e.runtimeType}');
      if (mounted) setState(() => _status = const BackupStatus(supported: false));
    }
  }

  /// Runs [action] with the buttons off; a failure is a note, never thrown.
  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await action();
    } on BackupProblem catch (p) {
      if (mounted) setState(() => _note = p.error.message);
    } on Object catch (e) {
      debugPrint('Backup action failed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "That didn't work. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  /// The place, choosing one first when there is none; null when cancelled.
  Future<BackupPlace?> _place() async => _status?.place ?? await _s.choosePlace();

  /// The file the next backup replaces, read again (a place was just chosen).
  Future<String> _nextName() async => (await _s.status()).nextName ?? 'the older backup file';

  Future<void> _backUpNow() => _act(() async {
    if (await _place() == null || !mounted) return;
    if (_status?.auto ?? false) {
      await _s.backUpNow();
      return;
    }
    final status = await _s.status();
    if (!mounted) return;
    final replaced = status.next == BackupSlot.a ? status.a : status.b;
    final passphrase = await showNewPassphraseSheet(
      context,
      note: replaced == null
          ? null
          : 'It replaces ${replaced.place}, the older of your two backups, which then opens only with this '
                'passphrase. The newer one is kept.',
    );
    if (passphrase != null) await _s.backUpNow(passphrase: passphrase);
  });

  Future<void> _setAuto(bool on) => _act(() async {
    if (!on) return _s.setAuto(false);
    if (await _place() == null || !mounted) return;
    final next = await _nextName();
    if (!mounted) return;
    final passphrase = await showNewPassphraseSheet(
      context,
      title: 'Passphrase for weekly backups',
      action: 'Turn on',
      note:
          'It is kept on this phone, locked by its secure hardware, so backups run on their own. Each one '
          'replaces the older of your two backup files (next: $next), which then opens with this passphrase.',
    );
    if (passphrase != null) await _s.setAuto(true, passphrase: passphrase);
  });

  Future<void> _restore() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => RestorePage(service: _s)));
    if (done ?? false) widget.onRestored?.call();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final s = _status;
    if (s == null) return const SettingsSection('Backup', children: [LinearProgressIndicator()]);
    if (!s.supported) {
      return SettingsSection(
        'Backup',
        children: [Text("Backups aren't part of this build.", style: t.bodyMedium?.copyWith(color: c.muted))],
      );
    }
    final now = widget.now?.call() ?? s.now ?? DateTime.now();
    final last = s.last;
    final error = s.error;
    final (icon, tone, title, detail) = switch ((s.running, last)) {
      (true, _) => (Icons.sync, c.accent, 'Backing up…', 'Encrypting and copying to ${s.nextName ?? 'your place'}'),
      (false, final l?) => (
        Icons.cloud_done_outlined,
        c.accent,
        'Backed up ${agoLabel(l.at, now)}',
        '${sizeLabel(l.bytes)} · ${l.place}',
      ),
      (false, null) => (
        Icons.cloud_off_outlined,
        c.attention,
        'Not backed up yet',
        'Keep an encrypted copy of your payments, people and settings on Drive, a USB stick or Downloads. '
            'You pick two files once (A and B); backups take turns, so a good one is always there.',
      ),
    };
    return SettingsSection(
      'Backup',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconDisc(icon, color: tone),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, key: const ValueKey('backup-title'), style: t.titleMedium),
                  const SizedBox(height: Space.xxs),
                  Text(detail, style: t.bodySmall?.copyWith(color: c.muted)),
                  if (last != null && !s.running) ...[
                    const SizedBox(height: Space.xxs),
                    Text(last.summary.line, style: t.bodySmall?.copyWith(color: c.muted)),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (s.place case final place?) ...[
          const SizedBox(height: Space.md),
          _Pair(place: place, a: s.a, b: s.b, next: s.next, now: now),
        ],
        if (s.running) ...[
          const SizedBox(height: Space.md),
          ClipRRect(borderRadius: BorderRadius.circular(Radii.pill), child: const LinearProgressIndicator()),
        ],
        if (error != null || _note != null) ...[
          const SizedBox(height: Space.md),
          Text(
            _note ?? error!.message,
            key: const ValueKey('backup-error'),
            style: t.bodySmall?.copyWith(color: c.negative),
          ),
        ],
        const SizedBox(height: Space.lg),
        Row(
          children: [
            FilledButton.icon(
              key: const ValueKey('backup-now'),
              onPressed: _busy || s.running || s.restoring ? null : _backUpNow,
              icon: const Icon(Icons.backup_outlined, size: 18),
              label: const Text('Back up now'),
            ),
            const SizedBox(width: Space.sm),
            if (s.place != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: c.text),
                onPressed: _busy || s.running ? null : () => _act(() async => _s.choosePlace()),
                child: const Text('Change place'),
              ),
          ],
        ),
        const Divider(height: Space.xxl),
        SwitchListTile(
          key: const ValueKey('backup-auto'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Back up every week'),
          subtitle: Text(
            s.auto
                ? 'To your two backup files in turn, with the passphrase kept on this phone.'
                : 'To your two backup files in turn. The passphrase is kept on this phone, locked by its '
                      'secure hardware.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          value: s.auto,
          onChanged: _busy ? null : _setAuto,
        ),
        SwitchListTile(
          key: const ValueKey('backup-messages'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Include message texts'),
          subtitle: Text(
            'Off: your bank SMS stay on this phone; payments, people and settings are backed up. '
            'On: the SMS texts go in the backup too.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          value: s.includeMessages,
          onChanged: _busy ? null : (on) => _act(() => _s.setIncludeMessages(on)),
        ),
        const Divider(height: Space.xxl),
        ListTile(
          key: const ValueKey('backup-restore'),
          contentPadding: EdgeInsets.zero,
          // It replaces what is here: said in red (its page confirms).
          leading: Icon(Icons.settings_backup_restore, color: c.negative),
          title: Text('Restore from a backup', style: TextStyle(color: c.negative)),
          subtitle: Text(
            s.restoring ? 'Restoring… tap to see how far it got.' : 'Replaces what is in Money on this phone.',
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
          trailing: Icon(Icons.chevron_right, color: c.muted),
          onTap: _busy || s.running ? null : _restore,
        ),
      ],
    );
  }
}

/// The pair of backup files: each one's name and when it was last written
/// (or that it is still empty), and which the next backup replaces.
class _Pair extends StatelessWidget {
  const _Pair({required this.place, required this.a, required this.b, required this.next, required this.now});
  final BackupPlace place;
  final BackupRecord? a;
  final BackupRecord? b;
  final BackupSlot next;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    Widget row(BackupSlot slot, BackupRecord? r) => Padding(
      key: ValueKey('backup-slot-${slot.name}'),
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        children: [
          Icon(Icons.insert_drive_file_outlined, size: 16, color: c.muted),
          const SizedBox(width: Space.sm),
          Expanded(
            child: Text(
              place.of(slot).name.replaceFirst(RegExp(r'\.moneybackup$'), ''),
              style: t.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Space.sm),
          Text(
            r == null ? 'empty' : _when(r.at),
            style: t.bodySmall?.copyWith(color: r == null ? c.faint : c.muted, fontFeatures: tabularFigures),
          ),
          if (slot == next) ...[
            const SizedBox(width: Space.xs),
            Text('· next', style: t.bodySmall?.copyWith(color: c.faint)),
          ],
        ],
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [row(BackupSlot.a, a), row(BackupSlot.b, b)]);
  }

  String _when(DateTime at) {
    final ago = agoLabel(at, now);
    return ago.startsWith('on ') ? ago.substring(3) : ago;
  }
}
