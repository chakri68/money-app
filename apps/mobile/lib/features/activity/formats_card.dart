import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../capture/capture_api.dart';
import '../../capture/formats.dart';

/// Unconfirmed message formats: AI reads one sample each, the user confirms
/// once, and the confirmation becomes a rule for every message in the format.
class FormatsCard extends StatefulWidget {
  const FormatsCard({
    super.key,
    required this.api,
    required this.formats,
    required this.hasModel,
    required this.onConfirmed,
  });
  final CaptureApi api;
  final List<FormatCluster> formats;
  final bool hasModel;
  final Future<void> Function() onConfirmed;

  @override
  State<FormatsCard> createState() => _FormatsCardState();
}

class _FormatsCardState extends State<FormatsCard> {
  final _proposals = <String, FormatProposal>{};
  final _errors = <String, String>{};
  bool _reading = false;
  String? _status;

  Future<void> _readAll() async {
    setState(() => _reading = true);
    final todo = widget.formats.where((f) => !_proposals.containsKey(f.signature)).toList();
    for (var i = 0; i < todo.length && mounted && _reading; i++) {
      setState(() => _status = 'Reading format ${i + 1}/${todo.length}…');
      try {
        final p = await proposeFormat(widget.api, todo[i]);
        if (mounted) setState(() => _proposals[todo[i].signature] = p);
      } on PlatformException catch (e) {
        if (mounted) setState(() => _errors[todo[i].signature] = e.message ?? e.code);
        if (e.code == 'STATE') break; // e.g. no model
      }
    }
    if (mounted) {
      setState(() {
        _reading = false;
        _status = null;
      });
    }
  }

  Future<void> _confirm(FormatCluster f, FormatProposal p) async {
    try {
      final n = await confirmFormat(widget.api, f, p);
      _proposals.remove(f.signature);
      if (mounted) setState(() => _status = 'Rule saved · $n messages parsed');
      await widget.onConfirmed();
    } on RuleCompileError catch (e) {
      if (mounted) setState(() => _errors[f.signature] = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final total = widget.formats.fold<int>(0, (a, f) => a + f.events.length);
    if (widget.formats.isEmpty) return const SizedBox.shrink();

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${widget.formats.length} formats to confirm', style: t.titleMedium),
            Text('$total messages · confirm each format once', style: t.bodySmall),
            const SizedBox(height: 8),
            if (!widget.hasModel)
              Text('Install a local model above to read formats automatically.',
                  style: t.bodySmall)
            else
              FilledButton.tonalIcon(
                icon: Icon(_reading ? Icons.stop : Icons.auto_awesome),
                label: Text(_reading ? 'Stop' : 'Read with AI'),
                onPressed: () => _reading ? setState(() => _reading = false) : _readAll(),
              ),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(_status!, style: t.bodySmall),
            ],
            for (final f in widget.formats.take(40))
              _FormatTile(
                format: f,
                proposal: _proposals[f.signature],
                error: _errors[f.signature],
                onConfirm: _reading ? null : (p) => _confirm(f, p),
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
          Text(format.sample.body,
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 4,
              overflow: TextOverflow.ellipsis),
          if (error != null) Text(error!, style: t.bodySmall?.copyWith(color: scheme.error)),
          if (o != null) ...[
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
            Text('AI-read in ${(p!.ms / 1000).toStringAsFixed(1)} s', style: t.labelSmall),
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
