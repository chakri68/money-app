import 'package:material_ui/material_ui.dart';

import '../../app/surfaces.dart';
import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';

/// Checklist of formats with no money-movement wording (offers, notices).
/// All ticked by default; the user unticks anything that is a payment.
Future<void> showBulkIgnoreSheet(
  BuildContext context, {
  required CaptureApi api,
  required AiJobs jobs,
  required List<FormatCluster> formats,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _BulkIgnoreSheet(api: api, jobs: jobs, formats: formats),
);

class _BulkIgnoreSheet extends StatefulWidget {
  const _BulkIgnoreSheet({required this.api, required this.jobs, required this.formats});
  final CaptureApi api;
  final AiJobs jobs;
  final List<FormatCluster> formats;

  @override
  State<_BulkIgnoreSheet> createState() => _BulkIgnoreSheetState();
}

class _BulkIgnoreSheetState extends State<_BulkIgnoreSheet> {
  late final Set<String> ticked = {for (final f in widget.formats) f.signature};
  bool saving = false;

  Future<void> _ignore() async {
    setState(() => saving = true);
    for (final f in widget.formats.where((f) => ticked.contains(f.signature))) {
      await ignoreFormat(widget.api, f);
    }
    await widget.jobs.requestApply();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final chosen = widget.formats.where((f) => ticked.contains(f.signature)).toList();
    final msgs = chosen.fold<int>(0, (a, f) => a + f.events.length);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (context, scroll) => SheetFrame(
        child: Column(
          children: [
            const Padding(padding: EdgeInsets.only(top: 12), child: SheetHandle()),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Ignore formats that aren\'t payments', style: t.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'None of these messages say money was sent, spent, debited or received. '
                    'Untick anything that is a real payment. You can undo each one later.',
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  for (final f in widget.formats)
                    CheckboxListTile(
                      value: ticked.contains(f.signature),
                      onChanged: (v) => setState(() => v! ? ticked.add(f.signature) : ticked.remove(f.signature)),
                      title: Text(
                        f.sample.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      subtitle: Text('${f.events.length} messages', style: t.labelSmall),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: chosen.isEmpty || saving ? null : _ignore,
                  child: Text('Ignore ${chosen.length} formats ($msgs messages)'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
