import 'package:material_ui/material_ui.dart';

import '../shell.dart' show keepOnLink;
import '../surfaces.dart';
import '../theme.dart';
import 'backup_state.dart';

/// Asks for a new backup passphrase, typed twice (T16): at least
/// [passphraseMinLength] characters, with a strength hint and the warning
/// that a lost passphrase means an unreadable backup. The passphrase, or
/// null when dismissed. It is never stored here; the caller hands it to the
/// phone's Keystore-wrapped slot. Behind the app lock like every page.
Future<String?> showNewPassphraseSheet(
  BuildContext context, {
  String title = 'Choose a passphrase',
  String action = 'Back up',
  String? note,
}) => showModalBottomSheet<String>(
  context: context,
  routeSettings: keepOnLink,
  isScrollControlled: true,
  useSafeArea: true,
  elevation: 0,
  builder: (_) => NewPassphraseSheet(title: title, action: action, note: note),
);

/// The sheet of [showNewPassphraseSheet].
class NewPassphraseSheet extends StatefulWidget {
  const NewPassphraseSheet({super.key, required this.title, required this.action, this.note});
  final String title;
  final String action;

  /// An extra line under the warning (automatic backups keep it).
  final String? note;

  @override
  State<NewPassphraseSheet> createState() => _NewPassphraseSheetState();
}

class _NewPassphraseSheetState extends State<NewPassphraseSheet> {
  final _first = TextEditingController();
  final _again = TextEditingController();
  var _hidden = true;

  @override
  void initState() {
    super.initState();
    _first.addListener(() => setState(() {}));
    _again.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _first.dispose();
    _again.dispose();
    super.dispose();
  }

  PassphraseStrength get _strength => passphraseStrength(_first.text);
  bool get _matches => _again.text == _first.text;
  bool get _ok => _strength.usable && _matches;

  void _submit() {
    if (_ok) Navigator.of(context).pop(_first.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    return SheetFrame(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(widget.title, style: t.titleLarge),
            const SizedBox(height: Space.xs),
            Text(
              'The backup is encrypted with it. You need it to restore.',
              style: t.bodyMedium?.copyWith(color: c.muted),
            ),
            const SizedBox(height: Space.xl),
            TextField(
              key: const ValueKey('passphrase'),
              controller: _first,
              obscureText: _hidden,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              // Never learnt by the keyboard, even while shown.
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.next,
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
            StrengthMeter(strength: _first.text.isEmpty ? null : _strength),
            const SizedBox(height: Space.lg),
            TextField(
              key: const ValueKey('passphrase-again'),
              controller: _again,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              // Never learnt by the keyboard, even while shown.
              enableIMEPersonalizedLearning: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Type it again',
                errorText: _again.text.isNotEmpty && !_matches ? "Doesn't match" : null,
              ),
            ),
            const SizedBox(height: Space.xl),
            Surface(
              level: SurfaceLevel.raised,
              radius: Radii.tile,
              padding: const EdgeInsets.all(Space.lg),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.key_outlined, size: 20, color: c.attention),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Text(
                      [
                        "Money can't recover a lost passphrase. Without it, this backup can't be opened by anyone.",
                        ?widget.note,
                      ].join(' '),
                      style: t.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: _ok ? _submit : null, child: Text(widget.action)),
          ],
        ),
      ),
    );
  }
}

/// Four segments filled by strength, and its label.
class StrengthMeter extends StatelessWidget {
  const StrengthMeter({super.key, required this.strength});

  /// Null: nothing typed yet.
  final PassphraseStrength? strength;

  static const _segments = 4;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final s = strength;
    final filled = switch (s) {
      null => 0,
      PassphraseStrength.tooShort || PassphraseStrength.refused => 1,
      PassphraseStrength.weak => 2,
      PassphraseStrength.fair => 3,
      PassphraseStrength.strong => _segments,
    };
    final color = switch (s) {
      null || PassphraseStrength.tooShort || PassphraseStrength.refused => c.negative,
      PassphraseStrength.weak => c.attention,
      PassphraseStrength.fair || PassphraseStrength.strong => c.accent,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var i = 0; i < _segments; i++)
              Expanded(
                child: Container(
                  height: Space.xs,
                  margin: EdgeInsets.only(right: i == _segments - 1 ? 0 : Space.xs),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(Radii.pill),
                    color: i < filled ? color : c.chart,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: Space.xs),
        Text(
          s?.label ?? 'At least 8 characters. A few unrelated words work well.',
          key: const ValueKey('strength'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: s == null ? c.muted : color),
        ),
      ],
    );
  }
}
