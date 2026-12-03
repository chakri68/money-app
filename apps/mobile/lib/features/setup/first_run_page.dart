import 'package:material_ui/material_ui.dart';

import '../../app/glass.dart';
import '../../app/setup_actions.dart';

/// First-run setup for a new install: SMS permission → Track from → import
/// → local model → done. Every step can be skipped (the app works with no
/// SMS access, no import and no model; Settings does each later); only the
/// last step's Start ends setup, through [SetupActions.finish], and then
/// [onDone]. Back goes to the previous step (the system back too).
/// Capture-free, so the preview shows it with sample actions.
class FirstRunPage extends StatefulWidget {
  const FirstRunPage({super.key, required this.actions, required this.onDone});
  final SetupActions actions;
  final VoidCallback onDone;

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

  @override
  void initState() {
    super.initState();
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

  void _next() => _go(_Step.values[_step.index + 1]);

  void _back() => _go(_Step.values[_step.index - 1]);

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
    final r = await _a.importMessages();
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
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
      child: GradientBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Set up Money · step ${_step.index + 1} of ${_Step.values.length}',
                    style: t.labelLarge?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  _Dots(count: _Step.values.length, at: _step.index),
                  const SizedBox(height: 20),
                  Text(title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Glass(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...body,
                            if (_note != null) ...[
                              const SizedBox(height: 12),
                              Text(_note!, style: t.bodySmall?.copyWith(color: scheme.error)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (_step != _Step.sms) TextButton(onPressed: _busy ? null : _back, child: const Text('Back')),
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (skip != null) TextButton(onPressed: _busy ? null : skip.$2, child: Text(skip.$1)),
                            FilledButton(
                              onPressed: _busy ? null : primary.$2,
                              child: _busy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Text(primary.$1),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A step: its title, its content, its main button, and its skip button.
  _StepView _sms(TextTheme t) {
    final granted = _granted ?? false;
    return (
      'Read your bank messages',
      [
        Text(
          'Money records your payments from the SMS your banks, cards and wallets send. '
          'It reads them on this phone only; nothing is uploaded.',
          style: t.bodyMedium,
        ),
        const SizedBox(height: 12),
        if (granted)
          _Status(Icons.check_circle_outline, 'SMS access is allowed.')
        else if (_denied)
          _Status(
            Icons.info_outline,
            'SMS access was not allowed. You can go on: the app works, with nothing captured. '
            'Allow it later in Settings.',
          )
        else
          Text('Android asks you to allow reading and receiving SMS.', style: t.bodySmall),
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
                  title: Text(c.label),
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
    final since = _savedDate ?? _a.trackChoices.first.date;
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
        Text('Import the bank messages already on this phone since $since.', style: t.bodyMedium),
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
      Text('Long reads run while the phone charges with the screen off.', style: t.bodySmall),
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
      Text('Everything here can be changed in Settings (the gear on Overview).', style: t.bodySmall),
    ],
    ('Start', _finish),
    null,
  );
}

class _Status extends StatelessWidget {
  const _Status(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: scheme.primary),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}

/// Step dots: done and current filled, the rest outlined.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.at});
  final int count;
  final int at;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        for (var i = 0; i < count; i++)
          Container(
            width: i == at ? 22 : 8,
            height: 8,
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              color: i <= at ? scheme.primary : scheme.outlineVariant,
            ),
          ),
      ],
    );
  }
}
