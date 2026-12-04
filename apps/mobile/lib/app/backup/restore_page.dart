import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../settings_frame.dart';
import '../surfaces.dart';
import '../theme.dart';
import 'backup_service.dart';
import 'backup_state.dart';

/// Restore from a backup (T16; Settings → Backup, and first-run setup):
/// pick the files (one, or both of the pair A and B), type the passphrase,
/// see what is in the newest one that opens (when it was made, counts) and
/// confirm "This replaces everything in Money on this phone". Then the
/// restore job runs; this page only shows what it saved, so leaving it
/// does not stop it (ADR-002). Behind the app lock like every page. Pops
/// `true` once a restore finished ([onDone] instead, when given, with when
/// the restored backup was made).
class RestorePage extends StatefulWidget {
  const RestorePage({super.key, required this.service, this.onDone, this.inspected, this.now});
  final BackupService service;

  /// The clock (stale detection; preview and tests), else the time of each read.
  final DateTime Function()? now;
  final void Function(DateTime? backupAt)? onDone;

  /// Opens on the confirm step with this backup (preview).
  final InspectedBackup? inspected;

  @override
  State<RestorePage> createState() => _RestorePageState();
}

enum _Step { choose, passphrase, confirm, running }

class _RestorePageState extends State<RestorePage> {
  late var _step = widget.inspected != null ? _Step.confirm : _Step.choose;
  var _files = const <PickedBackup>[];
  late InspectedBackup? _inspected = widget.inspected;
  final _passphrase = TextEditingController();
  var _hidden = true;
  var _busy = false;
  String? _note;
  RestoreRun? _run;
  Timer? _poll;

  BackupService get _s => widget.service;

  @override
  void initState() {
    super.initState();
    _passphrase.addListener(() => setState(() {}));
    // A restore already under way (the page was left): show it.
    _load(resume: true);
  }

  @override
  void dispose() {
    _poll?.cancel();
    _passphrase.dispose();
    super.dispose();
  }

  Future<void> _load({bool resume = false}) async {
    try {
      final run = await _s.restoreStatus();
      if (!mounted) return;
      if (resume && run == null) return;
      setState(() {
        _run = run;
        if (run != null) _step = _Step.running;
      });
      if (run != null && run.phase.running) {
        _poll ??= Timer.periodic(const Duration(seconds: 1), (_) => _load());
      } else {
        _poll?.cancel();
        _poll = null;
      }
    } on Object catch (e) {
      debugPrint('Restore state unreadable: ${e.runtimeType}');
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      await action();
    } on BackupProblem catch (p) {
      if (mounted) setState(() => _note = p.error.message);
    } on Object catch (e) {
      debugPrint('Restore step failed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "That didn't work. Try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose() => _guard(() async {
    final files = await _s.pickBackups();
    if (!mounted) return;
    if (files.isEmpty) {
      setState(() => _note = 'No file chosen.');
      return;
    }
    setState(() {
      _files = files;
      _step = _Step.passphrase;
    });
  });

  Future<void> _open() => _guard(() async {
    final inspected = await _s.inspect(_files, _passphrase.text);
    if (mounted) {
      setState(() {
        _inspected = inspected;
        _step = _Step.confirm;
      });
    }
  });

  Future<void> _start() => _guard(() async {
    final i = _inspected!;
    await _s.startRestore(i.file, _passphrase.text, i.summary);
    _passphrase.clear();
    await _load();
  });

  Future<void> _again() async {
    await _s.clearRestore();
    setState(() {
      _run = null;
      _files = const [];
      _inspected = null;
      _passphrase.clear();
      _step = _Step.choose;
    });
  }

  Future<void> _finish() async {
    final backupAt = _run?.summary?.createdAt;
    await _s.clearRestore();
    if (!mounted) return;
    if (widget.onDone case final done?) {
      done(backupAt);
    } else {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsFrame(
    title: 'Restore',
    children: [
      const SizedBox(height: Space.md),
      ...switch (_step) {
        _Step.choose => _chooseStep(context),
        _Step.passphrase => _passphraseStep(context),
        _Step.confirm => _confirmStep(context),
        _Step.running => _runningStep(context),
      },
      if (_note != null) ...[
        const SizedBox(height: Space.md),
        Text(
          _note!,
          key: const ValueKey('restore-note'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.of(context).negative),
        ),
      ],
    ],
  );

  Widget _busyLabel(String label) =>
      _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label);

  List<Widget> _chooseStep(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return [
      _Card(
        icon: Icons.settings_backup_restore,
        title: 'Bring back a backup',
        children: [
          Text(
            'Pick your backup files from Drive, a USB stick or Downloads (Money backup A and B, or one '
            'of them), then type the passphrase. The newer one that opens is used.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: Space.sm),
          Text('Nothing changes until you confirm.', style: t.bodySmall?.copyWith(color: c.muted)),
        ],
      ),
      const SizedBox(height: Space.xl),
      FilledButton(
        key: const ValueKey('restore-choose'),
        onPressed: _busy ? null : _choose,
        child: _busyLabel('Choose backup files'),
      ),
    ];
  }

  List<Widget> _passphraseStep(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final files = _files;
    return [
      _Card(
        icon: Icons.insert_drive_file_outlined,
        title: files.length == 1 ? files.single.name : '${files.length} backup files',
        subtitle: files.length == 1 ? sizeLabel(files.single.bytes) : files.map((f) => f.name).join(' · '),
        children: [
          TextField(
            key: const ValueKey('restore-passphrase'),
            controller: _passphrase,
            obscureText: _hidden,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onSubmitted: (_) {
              if (_passphrase.text.isNotEmpty && !_busy) _open();
            },
            decoration: InputDecoration(
              labelText: 'Passphrase',
              suffixIcon: IconButton(
                tooltip: _hidden ? 'Show' : 'Hide',
                icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Text(
            'The one chosen when the backup was made.',
            style: t.bodySmall?.copyWith(color: AppColors.of(context).muted),
          ),
        ],
      ),
      const SizedBox(height: Space.xl),
      FilledButton(
        key: const ValueKey('restore-open'),
        onPressed: _busy || _passphrase.text.isEmpty ? null : _open,
        child: _busyLabel('Open backup'),
      ),
      TextButton(
        onPressed: _busy ? null : () => setState(() => _step = _Step.choose),
        child: const Text('Choose other files'),
      ),
    ];
  }

  List<Widget> _confirmStep(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final i = _inspected!;
    final s = i.summary;
    return [
      _Card(
        icon: Icons.inventory_2_outlined,
        title: 'Backup from ${dateLabel(s.createdAt)}',
        subtitle: i.file.name,
        children: [
          RowGroup(
            children: [
              _Count('Payments', s.payments),
              if (s.entries > 0) _Count('Entered by hand', s.entries),
              _Count('People', s.people),
              _Count('Splits', s.splits),
              if (s.groups > 0) _Count('Groups and trips', s.groups),
              _Count('Settings and records', s.settings),
              if (s.messages case final m?) _Count('Message texts', m),
            ],
          ),
          if (i.othersLine case final line?) ...[
            const SizedBox(height: Space.sm),
            Text(
              line,
              key: const ValueKey('restore-others'),
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ],
        ],
      ),
      const SizedBox(height: Space.lg),
      Container(
        key: const ValueKey('restore-warning'),
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(color: c.negativeSoft, borderRadius: BorderRadius.circular(Radii.tile)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 20, color: c.onNegativeSoft),
            const SizedBox(width: Space.md),
            Expanded(
              child: Text(
                'This replaces everything in Money on this phone: payments, people, splits and settings. '
                'Bank messages already on the phone are kept.',
                style: t.bodyMedium?.copyWith(color: c.onNegativeSoft),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: Space.xl),
      FilledButton(
        key: const ValueKey('restore-confirm'),
        style: FilledButton.styleFrom(backgroundColor: c.negative, foregroundColor: c.onAccent),
        onPressed: _busy ? null : _start,
        child: _busyLabel('Replace and restore'),
      ),
      TextButton(
        style: TextButton.styleFrom(foregroundColor: c.text),
        onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
        child: const Text('Cancel'),
      ),
    ];
  }

  List<Widget> _runningStep(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final run = _run;
    final phase = run?.phase ?? RestorePhase.waiting;
    if (phase == RestorePhase.failed) {
      return [
        _Card(
          icon: Icons.error_outline,
          tone: c.negative,
          title: "Couldn't restore",
          children: [
            Text((run?.error ?? BackupError.restoreFailed).message, style: t.bodyMedium),
            if (run?.error != BackupError.restoreFailed) ...[
              const SizedBox(height: Space.sm),
              Text('What was on this phone is unchanged.', style: t.bodySmall?.copyWith(color: c.muted)),
            ],
          ],
        ),
        const SizedBox(height: Space.xl),
        FilledButton(onPressed: _again, child: const Text('Try again')),
      ];
    }
    final done = phase == RestorePhase.done;
    final now = widget.now?.call() ?? DateTime.now();
    final stale = run != null && run.stale(now);
    const steps = [
      (RestorePhase.verifying, 'Checking the backup'),
      (RestorePhase.writing, 'Writing your payments'),
      (RestorePhase.switching, 'Switching over'),
      (RestorePhase.settings, 'Settings and records'),
    ];
    return [
      _Card(
        icon: done
            ? Icons.check_circle_outline
            : stale
            ? Icons.pause_circle_outline
            : Icons.sync,
        tone: stale ? c.attention : null,
        title: done
            ? 'Restored'
            : stale
            ? 'Restore interrupted'
            : 'Restoring…',
        subtitle: run?.summary?.line,
        children: [
          for (final (p, label) in steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: phase.index > p.index
                        ? Icon(Icons.check, size: 18, color: c.accent)
                        : phase == p && !stale
                        ? const CircularProgressIndicator(strokeWidth: 2)
                        : Icon(Icons.circle_outlined, size: 14, color: c.faint),
                  ),
                  const SizedBox(width: Space.md),
                  Text(label, style: t.bodyMedium?.copyWith(color: phase.index >= p.index ? c.text : c.muted)),
                ],
              ),
            ),
          if (stale) ...[
            const SizedBox(height: Space.sm),
            Text(
              'It stopped part way. It carries on the next time Money starts, or now.',
              key: const ValueKey('restore-stale'),
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ] else if (!done) ...[
            const SizedBox(height: Space.sm),
            Text(
              "Until it finishes, payments, splits and people can't be changed.",
              key: const ValueKey('restore-wait'),
              style: t.bodySmall?.copyWith(color: c.muted),
            ),
          ],
          if (done) ...[
            const SizedBox(height: Space.sm),
            Text(
              run?.lockWasOn ?? false
                  ? 'App lock was on in your backup. Turn it on for this phone in Settings → Security; the '
                        'lock, privacy mode and hiding from Recents are set on each phone.'
                  : 'The app lock, privacy mode and hiding from Recents are set on each phone: check them in '
                        'Settings → Security.',
              key: const ValueKey('restore-device-hint'),
              style: t.bodySmall?.copyWith(color: run?.lockWasOn ?? false ? c.attention : c.muted),
            ),
          ],
          if (done && (run?.skipped ?? 0) > 0) ...[
            const SizedBox(height: Space.sm),
            Text(
              "Some settings or records couldn't be put back; your payments are restored.",
              key: const ValueKey('restore-skipped'),
              style: t.bodySmall?.copyWith(color: c.attention),
            ),
          ],
        ],
      ),
      if (stale) ...[
        const SizedBox(height: Space.xl),
        FilledButton(
          key: const ValueKey('restore-resume'),
          onPressed: () async {
            await _s.resumeRestore();
            await _load();
          },
          child: const Text('Carry on now'),
        ),
      ],
      if (done) ...[
        const SizedBox(height: Space.xl),
        FilledButton(key: const ValueKey('restore-done'), onPressed: _finish, child: const Text('Open Money')),
      ],
    ];
  }
}

/// A step's card: an icon, a title, and its content.
class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, this.subtitle, this.tone, required this.children});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? tone;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Surface(
      padding: const EdgeInsets.all(Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconDisc(icon, color: tone),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                    if (subtitle case final s?)
                      Text(s, style: t.bodySmall?.copyWith(color: AppColors.of(context).muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          ...children,
        ],
      ),
    );
  }
}

/// "Payments          231".
class _Count extends StatelessWidget {
  const _Count(this.label, this.n);
  final String label;
  final int n;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.bodyMedium)),
          Text('$n', style: t.titleSmall?.copyWith(fontFeatures: tabularFigures)),
        ],
      ),
    );
  }
}
