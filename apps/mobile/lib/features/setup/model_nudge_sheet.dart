import 'package:material_ui/material_ui.dart';

import '../../app/controls.dart' show IntelligenceMark;
import '../../app/model_nudge.dart';
import '../../app/share.dart' show ShareUnavailable;
import '../../app/surfaces.dart';
import '../../app/theme.dart';

/// Download: the browser opens the model's file; nothing opens it: said.
Future<void> _download(BuildContext context, ModelNudge nudge) async {
  try {
    await nudge.openDownload();
  } on ShareUnavailable {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('No browser to open $modelDownloadSite'), persist: false),
      );
    }
  }
}

/// Import: the file picker; the model's name, or null (no file, or failed:
/// said in a snackbar).
Future<String?> _import(BuildContext context, ModelNudge nudge) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final name = await nudge.importModel();
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(name == null ? 'No file chosen.' : 'Model added. Large batches of messages are read while your phone charges.'),
        persist: false,
      ),
    );
    return name;
  } on Object catch (e) {
    debugPrint('Model import failed: ${e.runtimeType}');
    messenger?.showSnackBar(
      const SnackBar(content: Text("Couldn't import it. Try again, or in Settings."), persist: false),
    );
    return null;
  }
}

/// The sheet offering the local model, once right after setup when none is
/// installed: what it does, its size, Download (the browser), Import a
/// model (the file picker), Not now.
Future<void> showModelNudgeSheet(BuildContext context, {required ModelNudge nudge}) =>
    showAppSheet<void>(context, builder: (_) => ModelNudgeSheet(nudge: nudge));

class ModelNudgeSheet extends StatefulWidget {
  const ModelNudgeSheet({super.key, required this.nudge});
  final ModelNudge nudge;

  @override
  State<ModelNudgeSheet> createState() => _ModelNudgeSheetState();
}

class _ModelNudgeSheetState extends State<ModelNudgeSheet> {
  var _busy = false;

  Future<void> _importThen() async {
    setState(() => _busy = true);
    final name = await _import(context, widget.nudge);
    if (!mounted) return;
    setState(() => _busy = false);
    if (name != null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    // The facts scroll; the three buttons stay in reach at any text size.
    return SheetFrame(
      child: Column(
        key: const ValueKey('model-nudge-sheet'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.sm),
              children: [
                const SheetHeader(
                  leading: IntelligenceMark(size: Sizes.disc),
                  title: 'Add the AI model?',
                  subtitle: Text('Optional. The app works without it.'),
                ),
                const ModelFact(
                  Icons.auto_awesome_outlined,
                  "Reads bank messages the app doesn't recognise yet, and receipt photos.",
                ),
                const SizedBox(height: Space.md),
                const ModelFact(Icons.phone_android, 'Runs on this phone, offline. Nothing is uploaded.'),
                const SizedBox(height: Space.md),
                const ModelFact(Icons.wifi, 'A one-time download, $modelDownloadSize. Use Wi-Fi.'),
                const SizedBox(height: Space.lg),
                Text(
                  'Download it in your browser, then import the file here.',
                  style: t.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const ValueKey('model-download'),
                  onPressed: _busy ? null : () => _download(context, widget.nudge),
                  icon: const Icon(Icons.download_outlined, size: Sizes.iconSmall),
                  label: const Text('Download'),
                ),
                const SizedBox(height: Space.sm),
                OutlinedButton(
                  key: const ValueKey('model-import'),
                  onPressed: _busy ? null : _importThen,
                  child: _busy
                      ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Import a model'),
                ),
                const SizedBox(height: Space.xs),
                TextButton(
                  key: const ValueKey('model-not-now'),
                  style: TextButton.styleFrom(foregroundColor: c.text, minimumSize: const Size(0, Sizes.target)),
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Not now'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One line about the model: a tinted icon, the sentence beside it.
class ModelFact extends StatelessWidget {
  const ModelFact(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconDisc(icon, color: c.intelligence, size: Sizes.discSmall),
        const SizedBox(width: Space.md),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: Space.sm),
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      ],
    );
  }
}

/// Overview's card offering the local model while none is installed and it
/// was not closed ([ModelNudge.showCard]): the same two actions as the
/// sheet, and a close button. Nothing when it should not show.
class ModelNudgeCard extends StatefulWidget {
  const ModelNudgeCard({super.key, required this.nudge, this.top = Space.xxl});
  final ModelNudge nudge;

  /// The gap above it, when it shows.
  final double top;

  @override
  State<ModelNudgeCard> createState() => _ModelNudgeCardState();
}

class _ModelNudgeCardState extends State<ModelNudgeCard> {
  var _busy = false;

  Future<void> _importHere() async {
    setState(() => _busy = true);
    await _import(context, widget.nudge);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.nudge,
    builder: (context, _) {
      if (!widget.nudge.showCard) return const SizedBox.shrink();
      final t = Theme.of(context).textTheme;
      final c = AppColors.of(context);
      return Padding(
        padding: EdgeInsets.only(top: widget.top),
        child: Surface(
          key: const ValueKey('model-nudge-card'),
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.xs, Space.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(padding: EdgeInsets.only(top: Space.xs), child: IntelligenceMark(size: Sizes.discSmall)),
                  const SizedBox(width: Space.md),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: Space.xs),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Add the AI model', style: t.titleSmall),
                          const SizedBox(height: Space.xxs),
                          Text(
                            "Reads bank messages the app doesn't recognise yet, and receipts. Works offline. "
                            'The download is $modelDownloadSize, so use Wi-Fi.',
                            style: t.bodySmall?.copyWith(color: c.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('model-card-close'),
                    tooltip: 'Close',
                    style: IconButton.styleFrom(minimumSize: const Size.square(Sizes.target)),
                    icon: Icon(Icons.close, size: Sizes.icon, color: c.muted),
                    onPressed: _busy ? null : widget.nudge.closeCard,
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.only(right: Space.md),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    TextButton(
                      key: const ValueKey('model-card-import'),
                      style: TextButton.styleFrom(foregroundColor: c.text, minimumSize: const Size(0, Sizes.target)),
                      onPressed: _busy ? null : _importHere,
                      child: const Text('Import a model'),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('model-card-download'),
                      onPressed: _busy ? null : () => _download(context, widget.nudge),
                      icon: const Icon(Icons.download_outlined, size: Sizes.iconSmall),
                      label: const Text('Download'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
