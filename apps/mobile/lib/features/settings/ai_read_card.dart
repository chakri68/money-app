import 'package:material_ui/material_ui.dart';

import '../../app/surfaces.dart';
import '../../app/theme.dart';
import '../../capture/ai_jobs.dart';
import '../../capture/ai_read.dart';

/// Progress of the local model reading every money message (ADR-003). The
/// reading runs as a background job; this card only starts/stops it.
class AiReadCard extends StatelessWidget {
  const AiReadCard({
    super.key,
    required this.jobs,
    required this.stats,
    required this.review,
    required this.hasModel,
  });
  final AiJobs jobs;
  final ReadStats stats;
  final int review;
  final bool hasModel;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: jobs, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final t = Theme.of(context).textTheme;
    final p = jobs.progress('read');
    final waiting = p?.waiting ?? false;
    final read = p != null && p.total > 0 ? p.done : stats.read;
    final total = p != null && p.total > 0 ? p.total : stats.total;
    final left = total - read;
    // ~8 s per message on a Pixel 8 GPU.
    final minutes = (left * 8 / 60).ceil();
    final readNow = TextButton(
      onPressed: jobs.modelBusy
          ? null
          : () async {
              // A long read at once keeps the phone busy: say so first.
              if (!await confirmReadNow(context, messages: left, minutes: minutes) || !context.mounted) return;
              // False when the model lane is busy (e.g. a read just started).
              if (!await jobs.start('read', now: true) && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('The model is busy; try again in a moment.')),
                );
              }
            },
      child: const Text('Read now'),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('AI reading', style: t.titleMedium),
            Text(
              hasModel
                  ? '$read of $total money messages read'
                        '${review > 0 ? ' · $review need review' : ''}'
                        '${stats.unusable > 0 ? ' · ${stats.unusable} readings unusable' : ''}'
                  : 'Install a local model above: it reads every money message.',
              style: t.bodySmall,
            ),
            if (p != null) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: total == 0 ? (waiting ? 0 : null) : read / total),
            ],
            if (hasModel && (p != null || left > 0)) ...[
              const SizedBox(height: 8),
              if (waiting)
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                      onPressed: () => jobs.cancel('read'),
                    ),
                    readNow,
                  ],
                )
              else if (p != null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.stop),
                  label: Text(
                    p.total == 0 ? 'Loading model… (stop)' : 'Reading — about $minutes min left (stop)',
                  ),
                  onPressed: () => jobs.cancel('read'),
                )
              else
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(
                        left > backlogThreshold
                            ? 'Read $left messages while charging'
                            : 'Read $left messages (about $minutes min)',
                      ),
                      onPressed: jobs.modelBusy ? null : () => jobs.start('read'),
                    ),
                    if (left > backlogThreshold) readNow,
                  ],
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  waiting
                      ? 'Waits for charging and screen off (about $minutes min of reading).'
                      : left > backlogThreshold && p == null
                      ? 'A long read waits for charging and screen off; Read now starts it at once.'
                      : 'Runs in the background; you can leave the app.',
                  style: t.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Read now" on a long read: the model keeps the phone busy for
/// [minutes], so it can feel slow and get warm; otherwise the read waits
/// for charging with the screen off. True to read now.
Future<bool> confirmReadNow(BuildContext context, {required int messages, required int minutes}) async {
  final go = await showAppSheet<bool>(
    context,
    builder: (context) {
      final t = Theme.of(context).textTheme;
      return SheetFrame(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetHeader(
                title: 'Read now?',
                subtitle: Text(
                  'Reading $messages messages takes about $minutes min. Meanwhile your phone may feel slow '
                  'and get warm. If you wait, it reads them while the phone is charging and not in use.',
                ),
              ),
              Text('You can keep using the app either way.', style: t.bodySmall),
              const SizedBox(height: Space.lg),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  TextButton(
                    key: const ValueKey('read-now-wait'),
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Wait for charging'),
                  ),
                  FilledButton(
                    key: const ValueKey('read-now-go'),
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('Read now'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return go ?? false;
}
