import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';
import 'bulk_ignore_sheet.dart';
import 'fix_format_page.dart';

/// Unconfirmed message formats. A background job has the local model read one
/// message of each and verify the resulting rule on a second one; verified
/// formats can be applied in bulk, the rest one by one.
class FormatsCard extends StatefulWidget {
  const FormatsCard({
    super.key,
    required this.api,
    required this.jobs,
    required this.formats,
    required this.hasModel,
  });
  final CaptureApi api;
  final AiJobs jobs;
  final List<FormatCluster> formats;
  final bool hasModel;

  @override
  State<FormatsCard> createState() => _FormatsCardState();
}

class _FormatsCardState extends State<FormatsCard> {
  final _errors = <String, String>{};
  final _confirmed = <String>{};

  Future<void> _confirm(FormatCluster f, FormatProposal p) async {
    try {
      await confirmFormat(widget.api, f, p);
      setState(() => _confirmed.add(f.signature));
      await widget.jobs.requestApply();
    } on RuleCompileError catch (e) {
      setState(() => _errors[f.signature] = e.message);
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
    final formats = widget.formats.where((f) => !_confirmed.contains(f.signature)).toList();
    final total = formats.fold<int>(0, (a, f) => a + f.events.length);
    final reading = jobs.progress('formats');
    final applying = jobs.progress('applyVerified') ?? jobs.progress('apply');
    final read = formats.where((f) => jobs.proposals.containsKey(f.signature)).length;
    final verified = formats.where((f) => jobs.proposals[f.signature]?.verified ?? false).toList();
    final verifiedMsgs = verified.fold<int>(0, (a, f) => a + f.events.length);
    final unfinished = formats.length - read;
    final notPayments = formats.where(hasNoTransactionWording).toList();

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${formats.length} formats to confirm', style: t.titleMedium),
            Text('$total messages · $read read by AI · ${verified.length} verified', style: t.bodySmall),
            const SizedBox(height: 8),
            if (!widget.hasModel)
              Text('Install a local model above to read formats automatically.', style: t.bodySmall),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (widget.hasModel && reading != null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.stop),
                  label: Text(reading.total == 0
                      ? 'Loading model… (stop)'
                      : 'Reading ${reading.done}/${reading.total} (stop)'),
                  onPressed: () => jobs.cancel('formats'),
                )
              else if (widget.hasModel && (unfinished > 0 || _hasPendingChecks(formats)))
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(read == 0 ? 'Read with AI' : 'Continue reading with AI'),
                  onPressed: jobs.modelBusy ? null : () => jobs.start('formats'),
                ),
              if (applying != null)
                OutlinedButton.icon(
                  icon: const Icon(Icons.hourglass_top),
                  label: Text(applying.total == 0
                      ? 'Applying…'
                      : 'Applying ${applying.done}/${applying.total}'),
                  onPressed: null,
                )
              else if (verified.isNotEmpty)
                FilledButton.icon(
                  icon: const Icon(Icons.done_all),
                  label: Text('Apply ${verified.length} verified ($verifiedMsgs messages)'),
                  onPressed: () => jobs.start('applyVerified'),
                ),
              if (applying == null && notPayments.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.block),
                  label: Text('Ignore ${notPayments.length} that aren\'t payments'),
                  onPressed: () => showBulkIgnoreSheet(context, api: widget.api, jobs: jobs, formats: notPayments),
                ),
            ]),
            if (reading != null || applying != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Runs in the background — you can leave this screen or lock the phone.',
                    style: t.bodySmall),
              ),
            if (verified.isNotEmpty && applying == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Verified: the model read a second message of the format exactly as the rule '
                  'does. You can undo any rule later under Confirmed formats.',
                  style: t.bodySmall,
                ),
              ),
            if (jobs.error != null) ...[
              const SizedBox(height: 8),
              Text(jobs.error!, style: t.bodySmall),
            ],
            for (final f in formats.take(40))
              _FormatTile(
                format: f,
                proposal: jobs.proposals[f.signature],
                error: _errors[f.signature],
                onConfirm: (p) => _confirm(f, p),
                onFix: () => Navigator.of(context).push(MaterialPageRoute<bool>(
                  builder: (_) => FixFormatPage(
                      api: widget.api, jobs: jobs, format: f, proposal: jobs.proposals[f.signature]),
                )).then((saved) {
                  if (saved ?? false) setState(() => _confirmed.add(f.signature));
                }),
              ),
          ],
        ),
      ),
    );
  }

  bool _hasPendingChecks(List<FormatCluster> formats) => formats.any((f) {
        final p = widget.jobs.proposals[f.signature];
        return p != null && p.rule != null && p.check == FormatCheck.pending;
      });
}

String _describe(SmsObservation o) => [
      '${o.direction == Direction.credit ? '+' : '−'}${formatInr(o.amountMinor!)}',
      if (o.counterparty != null) o.counterparty!,
      if (o.accountLast4 != null) '••${o.accountLast4}',
      if (o.reference != null) 'ref ${o.reference}',
    ].join(' · ');

class _FormatTile extends StatelessWidget {
  const _FormatTile({required this.format, this.proposal, this.error, this.onConfirm, this.onFix});
  final VoidCallback? onFix;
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

    final (IconData icon, Color color, String label)? badge = switch (p?.check) {
      null => null,
      _ when p!.rule == null => null,
      FormatCheck.verified => (Icons.verified, scheme.primary, 'Verified on a second message'),
      FormatCheck.disagrees => (Icons.warning_amber, scheme.error, 'A second message read differently — check'),
      FormatCheck.single => (Icons.info_outline, scheme.outline, 'Only one message — check it yourself'),
      FormatCheck.pending => (Icons.schedule, scheme.outline, 'Second check pending'),
    };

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
              Text(_describe(o), style: t.bodyMedium)
            else
              Text('AI: ${o.reason}', style: t.bodySmall),
            Text('AI-read in ${(p.ms / 1000).toStringAsFixed(1)} s · ${p.model}', style: t.labelSmall),
            if (badge != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Icon(badge.$1, size: 16, color: badge.$2),
                  const SizedBox(width: 4),
                  Expanded(child: Text(badge.$3, style: t.labelMedium?.copyWith(color: badge.$2))),
                ]),
              ),
            if (p.preview.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('The rule reads other messages as:', style: t.labelSmall),
              for (final (_, po) in p.preview)
                Text(po == null ? '  — does not match' : '  ${_describe(po)}',
                    style: t.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ],
          Wrap(spacing: 4, children: [
            if (p != null && p.confirmable)
              TextButton.icon(
                icon: const Icon(Icons.check),
                label: Text('Correct — apply to ${format.events.length}'),
                onPressed: onConfirm == null ? null : () => onConfirm!(p),
              ),
            TextButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: Text(p != null && p.confirmable ? 'Fix' : 'Fix reading'),
              onPressed: onFix,
            ),
          ]),
        ],
      ),
    );
  }
}
