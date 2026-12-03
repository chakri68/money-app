import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../app/theme.dart';
import '../../capture/ai_jobs.dart';
import '../../capture/ai_read.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';
import '../../capture/ledger.dart';
import '../../capture/process_queue.dart';
import '../../capture/track_from.dart';
import 'ai_read_card.dart';
import 'formats_card.dart';
import 'model_card.dart';
import 'rules_card.dart';

/// Spike screen: capture status, local model, formats to confirm and the
/// parsed queue. Replaced by the ledger-backed Activity list in P1.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.api = const CaptureApi()});
  final CaptureApi api;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  CaptureStatus? _status;
  List<(StoredEvent, Observation)> _items = const [];
  List<FormatCluster> _formats = const [];
  List<RuleSummary> _rules = const [];
  bool _hasModel = false;
  ReadStats _reads = const ReadStats(0, 0);
  String? _ledgerLine;
  DateTime? _trackFrom;
  int _readRefreshedAt = 0;
  String? _message;
  bool _busy = false;
  bool _applyRequested = false;
  late final AppLifecycleListener _lifecycle;
  late final AiJobs _jobs = AiJobs(widget.api, onFinished: (kind) {
    // These jobs change stored messages: show the new state.
    if (kind == 'apply' || kind == 'applyVerified' || kind == 'read') _refresh();
  })
    ..addListener(_onJobs);

  /// While the model reads, show its readings every 10 messages.
  void _onJobs() {
    final done = _jobs.progress('read')?.done ?? 0;
    if (done >= _readRefreshedAt + 10) {
      _readRefreshedAt = done;
      _refresh();
    }
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _jobs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      var status = await widget.api.capabilities();
      if (!status.supported) {
        if (mounted) setState(() => _status = status);
        return;
      }
      if (status.pending > 0) {
        // Process here too, so an open app doesn't wait for the worker.
        await processPendingQueue(widget.api);
        status = await widget.api.capabilities();
      }
      final events = await widget.api.events();
      final book = await loadRuleBook(widget.api);
      final models = await widget.api.llmModels();
      final model = models.where((m) => m.active).firstOrNull?.name;
      final trackFrom = await loadTrackFrom(widget.api);
      final reads = readStats(events, await loadReads(widget.api), book, model, from: trackFrom);
      final summary = await loadLedgerSummary(widget.api);
      final items = [
        for (final e in events)
          (e, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
      ];
      if (!mounted) return;
      final formats = formatsToConfirm(events, book, from: trackFrom);
      setState(() {
        _status = status;
        _items = items;
        _formats = formats;
        _rules = ruleSummaries(items, book);
        _hasModel = models.isNotEmpty;
        _reads = reads;
        _trackFrom = trackFrom;
        _ledgerLine = summary == null ? null : ledgerSummaryLine(summary);
      });
      await _jobs.setFormats(formats);
      // Once per app start, the background apply job (ADR-002) recomputes
      // readings stored before kinds and reconciles the ledger with every
      // stored reading (catching up anything a ledger write missed); this
      // screen only starts it.
      if (!_applyRequested) {
        _applyRequested = true;
        await _jobs.requestApply();
      }
    } on MissingPluginException {
      if (mounted) setState(() => _status = const CaptureStatus(supported: false));
    } on PlatformException catch (e) {
      if (mounted) setState(() => _message = 'Error: ${e.code}');
    }
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    try {
      final msg = await action();
      if (msg != null && mounted) setState(() => _message = msg);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _message = 'Error: ${e.code} ${e.message ?? ''}');
    } finally {
      await _refresh();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves the new date. Moving it earlier imports the extra range (done by
  /// Kotlin; the queue worker records it) and starts the apply job, which
  /// records the stored messages that now count (ADR-002: the screen only
  /// starts it).
  Future<String?> _changeTrackFrom(DateTime to) async {
    final c = await changeTrackFrom(widget.api, to);
    if (!c.earlier) return 'Tracking from ${dayLabel(to)}';
    await _jobs.requestApply();
    final r = c.imported;
    return r == null
        ? 'Tracking from ${dayLabel(to)}'
        : 'Tracking from ${dayLabel(to)} · imported ${r.added} new messages';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = _status;
    // Money moved: upcoming, failed and reversed payments are not counted.
    final parsed = _items.where((i) => i.$2.movesMoney).length;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Activity', style: t.headlineMedium),
          const SizedBox(height: 12),
          if (s == null)
            const LinearProgressIndicator()
          else if (!s.supported)
            Text('SMS capture is not included in this build (core).', style: t.bodyMedium)
          else ...[
            Text(
              'SMS ${s.smsGranted ? 'allowed' : 'not allowed'} · '
              'notifications ${s.notificationsGranted ? 'on' : 'off'} · '
              '${s.processed} captured · $parsed parsed · ${s.pending} pending',
              style: t.bodySmall,
            ),
            if (_ledgerLine != null) Text(_ledgerLine!, style: t.bodySmall),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (!s.smsGranted || !s.notificationsGranted)
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final ok = await widget.api.requestPermissions();
                            return ok ? null : 'SMS permission was not granted';
                          }),
                  child: const Text('Allow SMS access'),
                ),
              if (s.smsGranted)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final r = await importTracked(widget.api);
                            return 'Scanned ${r.scanned} SMS · '
                                '${r.candidates} from bank · ${r.added} new';
                          }),
                  child: Text(_trackFrom == null ? 'Import past messages' : 'Import since ${dayLabel(_trackFrom!)}'),
                ),
            ]),
            if (_trackFrom != null) ...[
              const SizedBox(height: 12),
              _TrackFromRow(
                from: _trackFrom!,
                enabled: !_busy,
                onChoose: (c) => _run(() => _changeTrackFrom(trackFromFor(c, DateTime.now()))),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: t.bodySmall),
            ],
            const SizedBox(height: 16),
            ModelCard(api: widget.api, jobs: _jobs, onChanged: _refresh),
            const SizedBox(height: 16),
            AiReadCard(
              jobs: _jobs,
              stats: _reads,
              hasModel: _hasModel,
              review: _items.where((i) => i.$2.status == ObservationStatus.needsReview).length,
            ),
            const SizedBox(height: 16),
            FormatsCard(
              key: ValueKey(_formats.length),
              api: widget.api,
              jobs: _jobs,
              formats: _formats,
              hasModel: _hasModel,
            ),
            const SizedBox(height: 16),
            RulesCard(api: widget.api, jobs: _jobs, rules: _rules),
          ],
          const SizedBox(height: 16),
          for (final (e, o) in _items.take(300)) _ObservationTile(event: e, obs: o),
        ],
      ),
    );
  }
}

/// "Track from" date and its choices. Messages before it are kept but not
/// read, recorded or counted.
class _TrackFromRow extends StatelessWidget {
  const _TrackFromRow({required this.from, required this.enabled, required this.onChoose});
  final DateTime from;
  final bool enabled;
  final ValueChanged<TrackFromChoice> onChoose;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final selected = choiceOf(from, DateTime.now());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Track from ${dayLabel(from)}', style: t.titleSmall),
        Text('Older messages are kept but not read or counted.', style: t.bodySmall),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in TrackFromChoice.values)
            ChoiceChip(
              label: Text(c.label),
              selected: c == selected,
              onSelected: enabled && c != selected ? (_) => onChoose(c) : null,
            ),
        ]),
      ],
    );
  }
}

class _ObservationTile extends StatelessWidget {
  const _ObservationTile({required this.event, required this.obs});
  final StoredEvent event;
  final Observation obs;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    // Only money that moved gets a sign; other kinds show the bare amount.
    final moved = obs.kind == ObservationKind.transaction;
    final amount = obs.amountMinor == null
        ? '—'
        : '${!moved ? '' : obs.direction == Direction.credit ? '+' : obs.direction == Direction.debit ? '−' : ''}'
            '${formatInr(obs.amountMinor!)}';
    final d = event.receivedAt;
    final when = '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    final source = obs.parser.startsWith('ai:')
        ? 'AI'
        : obs.parser.startsWith('rule:')
            ? 'your format'
            : 'basic parser';
    final subtitle = switch (obs.status) {
      ObservationStatus.parsed => [
          when,
          ?kindLabel(obs.kind),
          if (obs.accountLast4 != null) '••${obs.accountLast4}',
          source,
        ].join(' · '),
      ObservationStatus.needsReview => '$when · review: ${obs.reason}',
      ObservationStatus.ignored => '$when · ignored: ${obs.reason}',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(obs.counterparty ?? obs.merchantSuggestion ?? 'Unknown',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, style: t.bodySmall),
      trailing: Text(
        amount,
        style: t.titleMedium?.copyWith(
          fontFeatures: tabularFigures,
          color: obs.movesMoney ? null : scheme.outline,
        ),
      ),
    );
  }
}
