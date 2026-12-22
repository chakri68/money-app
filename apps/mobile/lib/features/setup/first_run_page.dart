import 'package:material_ui/material_ui.dart';

import '../../app/backup/backup_service.dart';
import '../../app/backup/restore_page.dart';
import '../../app/controls.dart';
import '../../app/prefs.dart';
import '../../app/setup_actions.dart';
import '../../app/surfaces.dart';
import '../../app/theme.dart';
import 'intro_carousel.dart';
import 'sms_disclosure.dart';

/// First-run setup for a new install: SMS permission → Track from → import
/// → local model → done. Every step can be skipped (the app works with no
/// SMS access, no import and no model; Settings does each later); only the
/// last step's Start ends setup, through [SetupActions.finish], and then
/// [onDone]. Back goes to the previous step (the system back too). A
/// restore from a backup (offered on the first step) brings back the
/// payments, settings and Track-from date, then setup carries on with SMS
/// access, the import of the bank messages since the backup was made (the
/// ones it does not hold; Track from is skipped) and the model.
/// Capture-free, so the preview shows it with sample actions.
///
/// With [prefs], the intro slides ([IntroCarousel]) come first, until they
/// are seen once (`Prefs.introSeen`); the SMS step and its disclosure
/// still come right before the permission prompt.
class FirstRunPage extends StatefulWidget {
  const FirstRunPage({
    super.key,
    required this.actions,
    required this.onDone,
    this.backup,
    this.onRestored,
    this.prefs,
  });
  final SetupActions actions;
  final VoidCallback onDone;

  /// Where the intro's "seen" is kept; null: no intro (tests).
  final Prefs? prefs;

  /// A restore finished: every screen and setting reads again.
  final VoidCallback? onRestored;

  /// Restore from a backup instead of starting fresh (T16); null: not
  /// offered (a build without a ledger).
  final BackupService? backup;

  @override
  State<FirstRunPage> createState() => _FirstRunPageState();
}

enum _Step { sms, trackFrom, import, model, done }

/// A step on screen: title, content, main button, skip button (none: not
/// skippable).
typedef _StepView = (String, List<Widget>, (String, VoidCallback), (String, VoidCallback)?);

class _FirstRunPageState extends State<FirstRunPage> {
  var _step = _Step.sms;
  var _busy = false;
  bool? _granted;
  var _denied = false;
  var _choice = 0;

  /// Restored from a backup: Track from is skipped, the import starts at
  /// the backup's day ([_restoredFrom]).
  var _restored = false;
  DateTime? _restoredFrom;

  /// The saved Track-from choice; null: none saved, or a date that matches
  /// no choice.
  int? _saved;

  /// The saved Track-from date ("1 Oct 2026"); null: the default applies.
  String? _savedDate;
  SetupImport? _imported;
  String? _model;
  var _hasModel = false;

  /// A short note under the step (a failure, "No file chosen").
  String? _note;

  SetupActions get _a => widget.actions;

  /// The intro shows (null: not read yet).
  bool? _intro;

  Future<void> _readIntro() async {
    final prefs = widget.prefs;
    var show = false;
    if (prefs != null) {
      try {
        show = !await prefs.read(Prefs.introSeen);
      } on Object catch (e) {
        debugPrint('Intro state unknown: ${e.runtimeType}');
      }
    }
    if (mounted) setState(() => _intro = show);
  }

  /// Skip or Get started: on to setup, and never shown again.
  Future<void> _introDone() async {
    setState(() => _intro = false);
    try {
      await widget.prefs?.write(Prefs.introSeen, true);
    } on Object catch (e) {
      debugPrint('Intro not saved: ${e.runtimeType}');
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.prefs == null) {
      _intro = false;
    } else {
      _readIntro();
    }
    _guard(() async {
      final granted = await _a.smsGranted();
      final model = await _a.hasModel();
      final saved = await _a.savedTrackFrom();
      if (!mounted) return;
      setState(() {
        _granted = granted;
        _hasModel = model;
        _savedDate = saved?.date;
        _saved = saved?.choice;
        _choice = saved?.choice ?? 0;
      });
    });
  }

  void _go(_Step s) => setState(() {
    _step = s;
    _note = null;
  });

  /// The steps this setup goes through.
  List<_Step> get _steps => _restored ? const [_Step.sms, _Step.import, _Step.model, _Step.done] : _Step.values;

  void _next() => _go(_steps[_steps.indexOf(_step) + 1]);

  void _back() => _go(_steps[_steps.indexOf(_step) - 1]);

  /// Runs [action] with the buttons off. A failure is shown, never thrown: the
  /// step can still be skipped. No content in logs: the error's type only.
  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Setup step failed: ${e.runtimeType}');
      if (mounted) setState(() => _note = "That didn't work. You can skip this step and do it later in Settings.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _allowSms() => _guard(() async {
    final ok = await _a.requestSms();
    if (!mounted) return;
    setState(() {
      _granted = ok;
      _denied = !ok;
    });
    if (ok) _next();
  });

  Future<void> _saveTrackFrom() => _guard(() async {
    await _a.saveTrackFrom(_choice);
    if (!mounted) return;
    _saved = _choice;
    _savedDate = _a.trackChoices[_choice].date;
    _next();
  });

  Future<void> _import() => _guard(() async {
    final from = _restoredFrom;
    final r = await _a.importMessages(since: from == null ? null : DateTime(from.year, from.month, from.day));
    if (mounted) setState(() => _imported = r);
  });

  Future<void> _importModel() => _guard(() async {
    final name = await _a.importModel();
    final has = await _a.hasModel();
    if (!mounted) return;
    setState(() {
      _model = name;
      _hasModel = has;
      _note = name == null ? 'No file chosen.' : null;
    });
  });

  /// Saves that setup is done and opens the app; opens it even when the
  /// save fails (the flow then shows again on the next start).
  Future<void> _finish() async {
    setState(() => _busy = true);
    try {
      await _a.finish();
    } on Object catch (e) {
      debugPrint('Setup finish not saved: ${e.runtimeType}');
    }
    widget.onDone();
  }

  /// Restores a backup (its own page, behind the app lock); once done,
  /// setup carries on from SMS access.
  Future<void> _restore(BackupService backup) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (page) => RestorePage(
        service: backup,
        onDone: (backupAt) {
          Navigator.of(page).pop();
          widget.onRestored?.call();
          setState(() {
            _restored = true;
            _restoredFrom = backupAt;
            _imported = null;
          });
          _go(_Step.sms);
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    switch (_intro) {
      case null:
        return const Scaffold(body: SizedBox.expand());
      case true:
        return IntroCarousel(onDone: _introDone);
      case false:
    }
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final (title, body, primary, skip) = switch (_step) {
      _Step.sms => _sms(t),
      _Step.trackFrom => _trackFrom(t),
      _Step.import => _importStep(t),
      _Step.model => _modelStep(t),
      _Step.done => _done(t),
    };
    return PopScope(
      canPop: _step == _Step.sms,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Everything but the buttons scrolls, so the step's main
                // button and its skip stay reachable at any text size.
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The brand moment (guide §6): the mark and the wordmark,
                        // with the tagline on the first step.
                        Row(
                          children: [
                            const AppMark(size: Sizes.control),
                            const SizedBox(width: Space.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Wordmark(),
                                  if (_step == _Step.sms && !largeText(context))
                                    Text('Money, minus the noise.', style: t.bodyMedium?.copyWith(color: c.muted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xxl),
                        _Dots(count: _steps.length, at: _steps.indexOf(_step)),
                        const SizedBox(height: Space.md),
                        Text(
                          'Set up Money · step ${_steps.indexOf(_step) + 1} of ${_steps.length}',
                          style: labelStyle(context),
                        ),
                        const SizedBox(height: Space.xs),
                        Text(title, style: t.headlineMedium),
                        const SizedBox(height: Space.lg),
                        Surface(
                          padding: const EdgeInsets.all(Space.xl),
                          child: DefaultTextStyle.merge(
                            style: const TextStyle(height: 1.45),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ...body,
                                if (_step == _Step.sms && widget.backup != null && !_restored) ...[
                                  const SizedBox(height: Space.lg),
                                  const Divider(height: 1),
                                  const SizedBox(height: Space.sm),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      key: const ValueKey('setup-restore'),
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: const Size(0, Sizes.target),
                                      ),
                                      onPressed: _busy ? null : () => _restore(widget.backup!),
                                      icon: const Icon(Icons.settings_backup_restore, size: 18),
                                      label: const Text('Restore from a backup'),
                                    ),
                                  ),
                                ],
                                if (_note != null) ...[
                                  const SizedBox(height: Space.md),
                                  Text(_note!, style: t.bodySmall?.copyWith(color: c.negative)),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Space.md),
                // One main button per step, full width; Back and the skip
                // under it, quiet.
                FilledButton(
                  onPressed: _busy ? null : primary.$2,
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(primary.$1),
                ),
                if (_step != _Step.sms || skip != null) ...[
                  const SizedBox(height: Space.xs),
                  Row(
                    // The first step has no Back: its skip sits centred under
                    // the main button rather than alone on the right.
                    mainAxisAlignment: _step == _Step.sms ? MainAxisAlignment.center : MainAxisAlignment.start,
                    children: [
                      if (_step != _Step.sms)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.text,
                            minimumSize: const Size(Sizes.minButtonWidth, Sizes.target),
                          ),
                          onPressed: _busy ? null : _back,
                          child: const Text('Back'),
                        ),
                      if (_step != _Step.sms) const Spacer(),
                      // Neutral: the accent is for the main button.
                      if (skip != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.text,
                            minimumSize: const Size(Sizes.minButtonWidth, Sizes.target),
                          ),
                          onPressed: _busy ? null : skip.$2,
                          child: Text(skip.$1),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  TextStyle? _muted(TextTheme t) => t.bodySmall?.copyWith(color: AppColors.of(context).muted);

  /// A step: its title, its content, its main button, and its skip button.
  _StepView _sms(TextTheme t) {
    final granted = _granted ?? false;
    return (
      'Read your bank messages',
      [
        // What is read, and that it stays here.
        const _Fact(Icons.sms_outlined, '$smsDisclosureWhat $smsDisclosureSkipped'),
        const SizedBox(height: Space.md),
        const _Fact(Icons.phone_android, smsDisclosureWhere),
        const SizedBox(height: Space.lg),
        if (_restored) ...[
          _Status(Icons.settings_backup_restore, 'Restored from your backup. Now let Money read new messages.'),
          const SizedBox(height: 8),
        ],
        if (granted)
          _Status(Icons.check_circle_outline, 'SMS access is allowed.')
        else if (_denied)
          _Status(
            Icons.info_outline,
            'SMS access was not allowed. You can go on: the app works, with nothing captured. '
            'Allow it later in Settings.',
            done: false,
          )
        else
          Text(
            'Android asks you to allow reading and receiving SMS, and notifications so Money can '
            'tell you when a payment comes in.',
            style: _muted(t),
          ),
      ],
      granted || _denied ? ('Continue', _next) : ('Allow SMS access', _allowSms),
      granted ? null : (_denied ? ('Ask again', _allowSms) : ('Not now', _next)),
    );
  }

  _StepView _trackFrom(TextTheme t) {
    final choices = _a.trackChoices;
    return (
      'Track from',
      [
        Text(
          'Payments from this date on are recorded and counted. Older messages stay on the phone, '
          'unread. You can change it in Settings.',
          style: t.bodyMedium,
        ),
        const SizedBox(height: 8),
        RadioGroup<int>(
          groupValue: _choice,
          onChanged: (v) {
            if (!_busy && v != null) setState(() => _choice = v);
          },
          child: Column(
            children: [
              for (final (i, c) in choices.indexed)
                RadioListTile<int>(
                  contentPadding: EdgeInsets.zero,
                  value: i,
                  title: Text(c.label, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                  subtitle: Text(c.date),
                ),
            ],
          ),
        ),
      ],
      ('Continue', _saveTrackFrom),
      // What was saved before (else the default, start of this month) applies.
      (
        'Skip',
        () {
          _choice = _saved ?? 0;
          _next();
        },
      ),
    );
  }

  _StepView _importStep(TextTheme t) {
    final from = _restoredFrom;
    final since = from != null ? dateLabel(from) : _savedDate ?? _a.trackChoices.first.date;
    final r = _imported;
    if (_granted != true) {
      return (
        'Past messages',
        [
          Text(
            'SMS access is off, so there is nothing to import. Once you allow it in Settings, '
            'past messages can be imported there.',
            style: t.bodyMedium,
          ),
        ],
        ('Continue', _next),
        null,
      );
    }
    return (
      'Past messages',
      [
        Text(
          from != null
              ? 'Your backup is from $since. Import the bank messages on this phone since then, so the payments '
                    'after it come back too.'
              : 'Import the bank messages already on this phone since $since.',
          style: t.bodyMedium,
        ),
        if (r != null) ...[
          const SizedBox(height: 12),
          _Status(
            Icons.check_circle_outline,
            'Found ${r.found} bank messages in ${r.scanned} SMS · ${r.added} new. '
            'They are recorded in the background.',
          ),
        ],
      ],
      r == null ? ('Import', _import) : ('Continue', _next),
      r == null ? ('Skip', _next) : null,
    );
  }

  _StepView _modelStep(TextTheme t) => (
    'Local model',
    [
      Text(
        'A model on this phone reads every money message and checks what the basic parser '
        'cannot read. Any LiteRT-LM chat model (.litertlm) works. It is optional: the app works '
        'without it.',
        style: t.bodyMedium,
      ),
      const SizedBox(height: 8),
      Text('Long reads run while the phone charges with the screen off.', style: _muted(t)),
      if (_model != null || _hasModel) ...[
        const SizedBox(height: 12),
        _Status(Icons.check_circle_outline, _model == null ? 'A model is installed.' : 'Installed $_model.'),
      ],
    ],
    _hasModel ? ('Continue', _next) : ('Import a model', _importModel),
    _hasModel ? null : ('Skip', _next),
  );

  _StepView _done(TextTheme t) => (
    "You're set",
    [
      Text(
        _granted == true
            ? 'New payments show up as their messages arrive.'
            : 'SMS access is off: allow it in Settings to start recording payments.',
        style: t.bodyMedium,
      ),
      if (_hasModel) ...[
        const SizedBox(height: 8),
        Text('The model reads your messages on the charger; some may wait on Review until then.', style: t.bodyMedium),
      ],
      const SizedBox(height: 8),
      Text('Everything here can be changed in Settings (the gear on Overview).', style: _muted(t)),
    ],
    ('Start', _finish),
    null,
  );
}

/// A plain fact about what setup asks for: an accent icon on its tint, the
/// sentence beside it.
class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconDisc(icon, color: c.accent, size: Sizes.discSmall),
        const SizedBox(width: Space.md),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.icon, this.text, {this.done = true});
  final IconData icon;
  final String text;

  /// Done (positive), or only a note (muted).
  final bool done;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: done ? c.positive : c.muted),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}

/// Step progress: one segment per step, done and current in the accent.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.at});
  final int count;
  final int at;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          Expanded(
            child: Container(
              height: 4,
              margin: EdgeInsets.only(right: i == count - 1 ? 0 : Space.tight),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: i <= at ? c.accent : c.chart),
            ),
          ),
      ],
    );
  }
}
