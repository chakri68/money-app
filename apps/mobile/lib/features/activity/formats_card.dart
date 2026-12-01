import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';

/// Unconfirmed message formats: a background job has the local model read one
/// sample of each, the user confirms once, and the confirmation becomes a rule
/// for every message in the format.
class FormatsCard extends StatefulWidget {
  const FormatsCard({
    super.key,
    required this.api,
    required this.jobs,
    required this.formats,
    required this.hasModel,
    required this.onConfirmed,
  });
  final CaptureApi api;
  final AiJobs jobs;
  final List<FormatCluster> formats;
  final bool hasModel;
  final Future<void> Function() onConfirmed;

  @override
  State<FormatsCard> createState() => _FormatsCardState();
}

class _FormatsCardState extends State<FormatsCard> {
  final _errors = <String, String>{};
  String? _status;
  String? _confirming;

  Future<void> _confirm(FormatCluster f, FormatProposal p) async {
    setState(() => _confirming = f.signature);
    try {
      final n = await confirmFormat(widget.api, f, p);
      if (mounted) setState(() => _status = 'Rule saved · $n messages parsed');
      await widget.onConfirmed();
    } on RuleCompileError catch (e) {
      if (mounted) setState(() => _errors[f.signature] = e.message);
    } finally {
      if (mounted) setState(() => _confirming = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.formats.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(listenable: widget.jobs, builder: (context, _) => _card(context));
  }

  Widget _card(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final jobs = widget.jobs;
    final total = widget.formats.fold<int>(0, (a, f) => a + f.events.length);
    final reading = jobs.runningKind('formats');
    final read = widget.formats.where((f) => jobs.proposals.containsKey(f.signature)).length;
    final unread = widget.formats.length - read;

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.formats.length} formats to confirm', style: t.titleMedium),
            Text('$total messages · $read read by AI · confirm each format once', style: t.bodySmall),
            const SizedBox(height: 8),
            if (!widget.hasModel)
              Text('Install a local model above to read formats automatically.', style: t.bodySmall)
            else if (reading)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.stop),
                label: Text(jobs.status.total == 0
                    ? 'Loading model… (stop)'
                    : 'Reading ${jobs.status.done}/${jobs.status.total} (stop)'),
                onPressed: jobs.cancel,
              )
            else if (unread > 0)
              FilledButton.tonalIcon(
                icon: const Icon(Icons.auto_awesome),
                label: Text(read == 0 ? 'Read with AI' : 'Read remaining $unread with AI'),
                onPressed: jobs.running ? null : () => jobs.start('formats'),
              ),
            if (reading)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Runs in the background — you can leave this screen or lock the phone.',
                  style: t.bodySmall,
                ),
              ),
            if (_status != null || jobs.error != null) ...[
              const SizedBox(height: 8),
              Text(_status ?? jobs.error!, style: t.bodySmall),
            ],
            for (final f in widget.formats.take(40))
              _FormatTile(
                format: f,
                proposal: jobs.proposals[f.signature],
                error: _errors[f.signature],
                onConfirm: _confirming != null ? null : (p) => _confirm(f, p),
              ),
          ],
        ),
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  const _FormatTile({required this.format, this.proposal, this.error, this.onConfirm});
  final FormatCluster format;
  final FormatProposal? proposal;
  final String? error;
  final void Function(FormatProposal)? onConfirm;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final p = proposal;
    final o = p?.validated.observation;

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${format.events.length} messages like:', style: t.labelMedium),
          const SizedBox(height: 4),
          Text(p?.body ?? format.sample.body,
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 4,
              overflow: TextOverflow.ellipsis),
          if (error != null) Text(error!, style: t.bodySmall?.copyWith(color: scheme.error)),
          if (p != null && o != null) ...[
            const SizedBox(height: 6),
            if (o.status == ObservationStatus.parsed)
              Text(
                [
                  '${o.direction == Direction.credit ? '+' : '−'}${formatInr(o.amountMinor!)}',
                  if (o.merchantSuggestion != null) o.merchantSuggestion!,
                  if (o.counterparty != null) o.counterparty!,
                  if (o.accountLast4 != null) '••${o.accountLast4}',
                  if (o.reference != null) 'ref ${o.reference}',
                ].join(' · '),
                style: t.bodyMedium,
              )
            else
              Text('AI: ${o.reason}', style: t.bodySmall),
            Text('AI-read in ${(p.ms / 1000).toStringAsFixed(1)} s · ${p.model}', style: t.labelSmall),
            if (p.confirmable)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.check),
                  label: Text('Correct — apply to ${format.events.length}'),
                  onPressed: onConfirm == null ? null : () => onConfirm!(p),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
