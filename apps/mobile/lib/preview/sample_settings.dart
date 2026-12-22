import '../app/statements.dart';
import '../features/hidden_payees/hidden_payees.dart';
import 'sample_source.dart' show SampleMoneySource;
import '../features/categories/categories_page.dart' show CategoriesSettingsSection;
import '../features/statements/statements_page.dart' show StatementsSettingsSection;

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../app/backup/backup_section.dart';
import '../app/backup/backup_service.dart';
import '../app/controls.dart';
import '../app/jobs/job_kind.dart';
import '../app/jobs/job_plan.dart';
import '../app/jobs/job_runner.dart';
import '../app/model_notes.dart';
import '../app/nudges/notifications_section.dart';
import '../app/nudges/nudge_center.dart';
import '../app/prefs.dart';
import '../app/routes.dart';
import '../app/security/app_lock.dart';
import '../app/security/security_section.dart';
import '../app/settings_frame.dart';
import '../app/share.dart' show MemoryTextSharer;
import '../app/studio.dart';
import '../app/category_actions.dart' show CategoryActions;
import '../features/budgets/budgets_page.dart' show BudgetsSettingsSection;
import '../features/model_notes/model_notes_page.dart';
import '../features/splits/remind.dart' show PayToSettingsSection;
import '../features/subscriptions/subscriptions_page.dart' show SubscriptionsSettingsSection;

/// The Settings page with made-up state, from the capture-free pieces (the
/// device page, `lib/features/settings/`, reaches capture and the ledger).
class SampleSettingsPage extends StatefulWidget {
  const SampleSettingsPage({
    super.key,
    this.themeMode,
    required this.prefs,
    required this.nudges,
    this.jobs,
    this.section,
    this.onBudgets,
    this.onSubscriptions,
    this.lock,
    this.backup,
    this.modelNotes,
    this.statements,
    this.categories,
    this.source,
  });

  /// The preview's payments (Settings → Hidden payees).
  final SampleMoneySource? source;

  /// Settings → Categories over the preview's settings and payments.
  final CategoryActions? categories;

  /// The preview's statement imports (Settings → Statements, F4f).
  final StatementActions? statements;

  /// The preview's notes for the model (Settings → Reading, F3).
  final ModelNotes? modelNotes;

  /// The preview's backups (Settings → Backup).
  final BackupService? backup;

  /// The preview's app lock (Settings → Security).
  final AppLock? lock;

  /// Opens the Budgets page (the Budgets section).
  final VoidCallback? onBudgets;

  /// Opens the Subscriptions page (`money://subscriptions`).
  final VoidCallback? onSubscriptions;

  /// The preview's theme, switched here at phone width (preview only).
  final ValueNotifier<ThemeMode>? themeMode;

  /// In-memory settings and a sample notifier (nothing is shown).
  final Prefs prefs;
  final NudgeCenter nudges;

  /// Made-up last runs of the background checks ([sampleJobRuns]).
  final JobLog? jobs;

  /// Scrolled to this section on open.
  final String? section;

  @override
  State<SampleSettingsPage> createState() => _SampleSettingsPageState();
}

class _SampleSettingsPageState extends State<SampleSettingsPage> {
  /// The studio footer's link (the preview opens nothing).
  final _studio = MemoryTextSharer();
  var _choice = 0;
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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final mode = widget.themeMode;
    return SettingsFrame(
      focus: _focus,
      children: [
        if (mode != null)
          SettingsSection(
            'Preview',
            children: [
              ValueListenableBuilder(
                valueListenable: mode,
                builder: (context, m, _) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dark theme'),
                  value: m == ThemeMode.dark,
                  onChanged: (dark) => mode.value = dark ? ThemeMode.dark : ThemeMode.light,
                ),
              ),
            ],
          ),
        SettingsSection(
          'Messages',
          children: [
            Text('SMS allowed · notifications on · 412 captured · 268 parsed · 0 pending', style: t.bodySmall),
            Text(
              '231 transactions · 260 messages linked · 2 to review · 4 upcoming · 12 unverified',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TonalButton(onPressed: () {}, label: 'Import since 1 Nov 2026'),
            ),
            const SizedBox(height: 12),
            TrackFromRow(
              dateLabel: _choice == 0 ? '1 Nov 2026' : '1 Sep 2026',
              choices: const ['Start of this month', 'Last 3 months', "Don't import past messages"],
              selected: _choice,
              enabled: true,
              onChoose: (i) => setState(() => _choice = i),
            ),
          ],
        ),
        if (widget.onBudgets case final open?) BudgetsSettingsSection(prefs: widget.prefs, onOpen: open),
        if (widget.categories case final actions?) CategoriesSettingsSection(actions: actions),
        if (widget.source case final source?) HiddenPayeesSettingsSection(source: source, payees: source),
        if (widget.onSubscriptions case final open?) SubscriptionsSettingsSection(onOpen: open),
        PayToSettingsSection(prefs: widget.prefs),
        if (widget.lock case final lock?) SecuritySection(key: _security, prefs: widget.prefs, lock: lock),
        if (widget.backup case final backup?) BackupSection(key: _backup, service: backup),
        if (widget.statements case final s?) StatementsSettingsSection(actions: s),
        NotificationsSection(key: _notifications, prefs: widget.prefs, nudges: widget.nudges, jobs: widget.jobs),
        SettingsSection(
          'Reading',
          children: [
            Text('Local model', style: t.titleMedium),
            Text('sample-model.litertlm · active', style: t.bodySmall),
            const Divider(height: 24),
            Text('AI reading', style: t.titleMedium),
            Text('248 of 268 messages read · waiting for the charger', style: t.bodySmall),
            if (widget.modelNotes case final notes?) ...[
              const Divider(height: 24),
              ModelNotesRow(
                notes: notes,
                onOpen: () => showModelNotes(context, notes: notes),
              ),
            ],
          ],
        ),
        SettingsSection(
          'Formats',
          children: [
            Text('3 formats need your help', style: t.titleMedium),
            Text('9 confirmed formats', style: t.bodySmall),
          ],
        ),
        StudioFooter(opener: _studio),
      ],
    );
  }
}

/// Made-up last runs of the background checks on the evening of [now]
/// (preview only), as entries of the in-memory store.
Map<String, String> sampleJobRuns(DateTime now) {
  DateTime at(int h, int m) => DateTime(now.year, now.month, now.day, h, m);
  return {
    for (final (kind, done) in [
      (JobKind.insights, at(20, 42)),
      (JobKind.digest, at(21, 0)),
      (JobKind.reminders, at(9, 0)),
      (JobKind.nudgeFlush, at(8, 0)),
      (JobKind.ask, at(19, 15)),
      (JobKind.nudgeAction, at(18, 20)),
    ])
      JobLog.keyOf(kind): jsonEncode(
        JobRun(kind: kind, period: dayKey(done), startedAt: done, finishedAt: done).toJson(),
      ),
  };
}

/// A made-up pay-link page (F6, preview only; `example.com` is reserved),
/// so reminders show the tappable link; `?paypage=none`: off (`upi://`).
Map<String, String> samplePayPage(String? param) =>
    param == 'none' ? const {} : {Prefs.payPage.key: Prefs.payPage.encode('https://pay.example.com/')!};

/// The owner's made-up UPI id and name for reminders (preview only), unless
/// [param] is `none` (`?upi=none`: the first reminder asks for it).
Map<String, String> sampleOwnerUpi(String? param) => param == 'none'
    ? const {}
    : {
        Prefs.ownerUpiId.key: Prefs.ownerUpiId.encode('me@okexample')!,
        Prefs.ownerName.key: Prefs.ownerName.encode('Sam')!,
      };
