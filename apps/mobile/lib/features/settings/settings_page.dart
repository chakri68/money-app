import 'dart:convert';

import '../hidden_payees/hidden_payees.dart';
import '../categories/categories_page.dart' show CategoriesSettingsSection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_domain/money_domain.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../app/backup/backup_section.dart';
import '../../app/controls.dart';
import '../../app/nudges/notifications_section.dart';
import '../../app/routes.dart';
import '../../app/security/app_lock.dart';
import '../../app/security/security_section.dart';
import '../../app/surfaces.dart';
import '../../app/settings_frame.dart';
import '../../app/share.dart' show PlatformTextSharer;
import '../../app/studio.dart';
import '../../app/theme.dart';
import '../../capture/ai_jobs.dart';
import '../../capture/ai_read.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';
import '../../capture/ledger.dart';
import '../../capture/off_ui.dart';
import '../../capture/process_queue.dart';
import '../../capture/session.dart';
import '../../capture/setup.dart' show requestSmsAndNotifications;
import '../setup/sms_disclosure.dart';
import '../../capture/track_from.dart';
import '../budgets/budgets_page.dart' show BudgetsSettingsSection;
import '../statements/statements_page.dart' show StatementsSettingsSection;
import '../model_notes/model_notes_page.dart';
import '../splits/remind.dart' show PayToSettingsSection;
import '../subscriptions/subscriptions_page.dart' show SubscriptionsSettingsSection;
import 'ai_read_card.dart';
import 'formats_card.dart';
import 'model_card.dart';
import 'rules_card.dart';

/// Settings (device only; opened from the Overview gear or a
/// `money://settings` link): capture status, SMS permission and import, the
/// Track-from date, security (app lock, privacy), notifications, the local model, AI reading, formats to
/// confirm, confirmed formats and the latest readings.
/// The former Activity spike screen, regrouped. Reads saved state and starts
/// or stops jobs only (ADR-002); the session ([DeviceSession]) owns the jobs
/// and starts the apply job once per app start.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.session,
    this.section,
    this.onBudgets,
    this.onSubscriptions,
    this.lock,
  });
  final DeviceSession session;

  /// The app lock (Settings → Security); null: no section (tests).
  final AppLock? lock;

  /// Opens the Budgets page (the Budgets section); null: no section.
  final VoidCallback? onBudgets;

  /// Opens the Subscriptions page (`money://subscriptions`).
  final VoidCallback? onSubscriptions;

  /// Scrolled to this section on open (`SettingsRoute.notifications`).
  final String? section;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  CaptureStatus? _status;
  List<FormatCluster> _formats = const [];
  List<RuleSummary> _rules = const [];
  bool _hasModel = false;
  ReadStats _reads = const ReadStats(0, 0);
  String? _ledgerLine;
  DateTime? _trackFrom;
  String? _message;
  bool _busy = false;
  int _parsed = 0;
  int _review = 0;
  int _total = 0;
  final _notifications = GlobalKey();
  final _security = GlobalKey();
  final _backup = GlobalKey();

  /// The section a link names (`money://settings/<section>`).
  GlobalKey? get _focus => switch (widget.section) {
    SettingsRoute.notifications => _notifications,
    SettingsRoute.security => _security,
    SettingsRoute.backup => _backup,
    _ => null,
  };

  CaptureApi get _api => widget.session.api;
  AiJobs get _jobs => widget.session.jobs;

  @override
  void initState() {
    super.initState();
    // Jobs finishing, read progress and the app coming back all show here.
    widget.session.source.addListener(_onChanged);
    _refresh();
  }

  @override
  void dispose() {
    widget.session.source.removeListener(_onChanged);
    _loads.close();
    super.dispose();
  }

  /// An action of this page refreshes itself (see [_run]).
  void _onChanged() {
    if (!_busy) _refresh();
  }

  /// One load at a time; notices meanwhile become one more (a model
  /// reading notifies every ten messages).
  late final _loads = CoalescedLoad(_load);

  Future<void> _refresh() => _loads();

  Future<void> _load() async {
    try {
      final data = await _settingsOffUi(_api);
      if (!mounted) return;
      if (data.items == null) {
        setState(() => _status = data.status);
        return;
      }
      setState(() {
        _status = data.status;
        _parsed = data.parsed;
        _review = data.review;
        _total = data.total;
        _formats = data.formats;
        _rules = data.rules;
        _hasModel = data.hasModel;
        _reads = data.reads;
        _trackFrom = data.trackFrom;
        _ledgerLine = data.ledgerLine;
      });
      await _jobs.setFormats(data.formats);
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
      // The other screens read the ledger again (this page is busy: no
      // second refresh here).
      widget.session.source.changed();
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Saves the new date. Moving it earlier imports the extra range (done by
  /// Kotlin; the queue worker records it) and starts the apply job, which
  /// records the stored messages that now count (ADR-002: the screen only
  /// starts it).
  Future<String?> _changeTrackFrom(DateTime to) async {
    final c = await changeTrackFrom(_api, to);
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
    final parsed = _parsed;
    return SettingsFrame(
      onRefresh: _refresh,
      focus: _focus,
      children: [
        SettingsSection('Messages', children: [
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
            // Said before Android's prompt, here as on first run (Play's disclosure rule).
            if (!s.smsGranted) ...[
              const SizedBox(height: 12),
              Text('$smsDisclosureWhat $smsDisclosureSkipped $smsDisclosureWhere', style: t.bodyMedium),
            ],
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              // Notifications have their own section (asked in context there).
              if (!s.smsGranted)
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final ok = await requestSmsAndNotifications(_api);
                            return ok ? null : 'SMS permission was not granted';
                          }),
                  child: const Text('Allow SMS access'),
                ),
              if (s.smsGranted)
                TonalButton(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final r = await importTracked(_api);
                            return 'Scanned ${r.scanned} SMS · '
                                '${r.candidates} from bank · ${r.added} new';
                          }),
                  label: _trackFrom == null ? 'Import past messages' : 'Import since ${dayLabel(_trackFrom!)}',
                ),
            ]),
            if (_trackFrom != null) ...[
              const SizedBox(height: 12),
              TrackFromRow(
                dateLabel: dayLabel(_trackFrom!),
                choices: [for (final c in TrackFromChoice.values) c.label],
                selected: choiceOf(_trackFrom!, DateTime.now())?.index,
                enabled: !_busy,
                onChoose: (i) =>
                    _run(() => _changeTrackFrom(trackFromFor(TrackFromChoice.values[i], DateTime.now()))),
              ),
            ],
          ],
          if (_message != null) ...[
            const SizedBox(height: 8),
            Text(_message!, style: t.bodySmall),
          ],
        ]),
        if (widget.onBudgets case final open?) BudgetsSettingsSection(prefs: widget.session.prefs, onOpen: open),
        CategoriesSettingsSection(actions: widget.session.categories),
        HiddenPayeesSettingsSection(source: widget.session.source, payees: widget.session.source),
        if (widget.onSubscriptions case final open?) SubscriptionsSettingsSection(onOpen: open),
        PayToSettingsSection(prefs: widget.session.prefs),
        if (widget.lock case final lock?) SecuritySection(key: _security, prefs: widget.session.prefs, lock: lock),
        BackupSection(key: _backup, service: widget.session.backup, onRestored: widget.session.restored),
        StatementsSettingsSection(actions: widget.session.statements),
        NotificationsSection(
          key: _notifications,
          prefs: widget.session.prefs,
          nudges: widget.session.nudges,
          jobs: widget.session.jobLog,
        ),
        if (s != null && s.supported) ...[
          const SectionHeading('Reading'),
          ModelCard(api: _api, jobs: _jobs, onChanged: _refresh),
          const SizedBox(height: 16),
          // F3: the owner's notes for the model (names and categories).
          GroupedRows(
            children: [
              ModelNotesRow(
                notes: widget.session.modelNotes,
                onOpen: () => showModelNotes(context, notes: widget.session.modelNotes),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AiReadCard(
            jobs: _jobs,
            stats: _reads,
            hasModel: _hasModel,
            review: _review,
          ),
          const SectionHeading('Formats'),
          FormatsCard(
            key: ValueKey(_formats.length),
            api: _api,
            jobs: _jobs,
            formats: _formats,
            hasModel: _hasModel,
          ),
          const SizedBox(height: 16),
          RulesCard(api: _api, jobs: _jobs, rules: _rules),
          // Read only when opened: 300 readings with Settings made it lag
          // (tester feedback, 2026-12-22).
          if (_total > 0) ...[
            const SizedBox(height: 16),
            GroupedRows(
              children: [
                ListRow(
                  key: const ValueKey('settings-readings-all'),
                  title: 'Latest readings',
                  subtitle: _total == 1 ? '1 message read' : '$_total messages read',
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => _ReadingsPage(api: _api)),
                  ),
                ),
              ],
            ),
          ],
        ],
        const StudioFooter(opener: PlatformTextSharer()),
      ],
    );
  }
}

/// Readings shown on the Latest readings page (newest first).
const latestKept = 300;

/// The latest [latestKept] readings, newest first, read off the UI thread.
@visibleForTesting
Future<List<(StoredEvent, Observation)>> loadLatestReadings(CaptureApi api) => runOffUiOrHere(
  (_) async => [
    for (final e in (await api.events()).take(latestKept))
      (e, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
  ],
  debugName: 'money-readings',
);

/// The latest readings, loaded when opened, one lazily built list.
class _ReadingsPage extends StatefulWidget {
  const _ReadingsPage({required this.api});
  final CaptureApi api;

  @override
  State<_ReadingsPage> createState() => _ReadingsPageState();
}

class _ReadingsPageState extends State<_ReadingsPage> {
  late final _items = loadLatestReadings(widget.api);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Latest readings')),
    body: FutureBuilder(
      future: _items,
      builder: (context, snap) {
        final items = snap.data;
        if (items == null) {
          return snap.hasError
              ? const Center(child: Text("Couldn't load the readings."))
              : const Center(child: CircularProgressIndicator());
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl, vertical: Space.md),
          itemCount: items.length,
          itemBuilder: (context, i) => _ObservationTile(event: items[i].$1, obs: items[i].$2),
        );
      },
    ),
  );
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

/// What the capture part of Settings shows, read and worked out in one go.
@visibleForTesting
final class SettingsData {
  const SettingsData(
    this.status, {
    this.items,
    this.formats = const [],
    this.rules = const [],
    this.hasModel = false,
    this.reads = const ReadStats(0, 0),
    this.trackFrom,
    this.ledgerLine,
    this.parsed = 0,
    this.review = 0,
    this.total = 0,
  });

  final CaptureStatus status;

  /// Readings of money that moved (upcoming, failed and reversed payments
  /// are not counted), readings waiting for review, and all readings: of
  /// every stored message, though [items] keeps only the latest.
  final int parsed;
  final int review;
  final int total;

  /// Always empty when capture is supported (the readings load on their own
  /// page); null: capture is not supported (nothing else read).
  final List<(StoredEvent, Observation)>? items;
  final List<FormatCluster> formats;
  final List<RuleSummary> rules;
  final bool hasModel;
  final ReadStats reads;
  final DateTime? trackFrom;
  final String? ledgerLine;
}

/// Settings' capture state: drains the pending queue first (so an open app
/// doesn't wait for the worker), then the stored readings, the read stats,
/// formats to confirm, rules and the ledger's counts. [sameIsolate]: SQLite
/// opened on this isolate (a worker).
@visibleForTesting
Future<SettingsData> loadSettingsData(CaptureApi api, {bool sameIsolate = false}) async {
  var status = await api.capabilities();
  if (!status.supported) return SettingsData(status);
  if (status.pending > 0) {
    await processPendingQueue(api, sameIsolate: sameIsolate);
    status = await api.capabilities();
  }
  final events = await api.events();
  final book = await loadRuleBook(api);
  final models = await api.llmModels();
  final model = models.where((m) => m.active).firstOrNull?.name;
  final trackFrom = await loadTrackFrom(api);
  // A re-read with the owner's notes (F3) shows as messages still to read.
  final notes = await loadNotes(api);
  final reads = readStats(
    events,
    await loadReads(api),
    book,
    model,
    from: trackFrom,
    countUnusable: true,
    reread: notes.reread,
    notes: notes.signature,
  );
  final summary = await loadLedgerSummary(api, sameIsolate: sameIsolate);
  final items = [
    for (final e in events) (e, Observation.fromJson(jsonDecode(e.resultJson) as Map<String, Object?>)),
  ];
  return SettingsData(
    status,
    // Only the counts: the readings themselves load on their own page.
    items: const [],
    parsed: items.where((i) => i.$2.movesMoney).length,
    review: items.where((i) => i.$2.status == ObservationStatus.needsReview).length,
    total: items.length,
    formats: formatsToConfirm(events, book, from: trackFrom),
    rules: ruleSummaries(items, book),
    hasModel: models.isNotEmpty,
    reads: reads,
    trackFrom: trackFrom,
    ledgerLine: summary == null ? null : ledgerSummaryLine(summary),
  );
}

/// [loadSettingsData] on a worker isolate on the phone (PERF-1: the queue
/// pass, up to 5 000 stored readings decoded and the read stats held up
/// frames when Settings opened); here if the worker fails. Top-level, so the
/// worker gets only [api].
Future<SettingsData> _settingsOffUi(CaptureApi api) => runOffUiOrHere(
  (inWorker) => loadSettingsData(api, sameIsolate: inWorker),
  debugName: 'money-settings',
);
