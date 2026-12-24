import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';

import '../capture/session.dart';
import 'category_actions.dart' show activeCategories;
import 'own_moves.dart' show activeMoves;
import 'statements.dart' show activeStatements;
import 'device_fixes.dart';
import 'message_fixes.dart' show activeFixes;
import '../capture/setup.dart';
import '../features/activity/transactions_page.dart';
import '../features/overview/overview_page.dart';
import '../features/review/review_page.dart';
import '../features/settings/settings_page.dart';
import '../features/setup/first_run_page.dart';
import '../features/setup/intro_carousel.dart' show showIntroOnce;
import '../features/setup/model_nudge_sheet.dart';
import '../features/splits/splits_page.dart';
import 'links.dart';
import 'money_source.dart';
import 'model_nudge.dart';
import 'money_view.dart';
import 'route_focus.dart';
import 'route_opener.dart';
import 'routes.dart';
import 'security/lock_screen.dart';
import 'setup_actions.dart';
import 'shell.dart';
import 'updates/app_updates.dart';
import 'updates/play_updates.dart';
import 'share.dart' show PlatformTextSharer;

/// The device app: the four tabs on the ledger, and Settings from the
/// Overview gear. Device entry point only (imported by lib/main.dart): this
/// reaches the ledger, i.e. storage and dart:ffi, which the web preview must
/// never import. Screens get a plain [MoneySnapshot] from one [MoneyModel]
/// over the session's ledger source.
///
/// A new install first sees the setup flow ([FirstRunPage]); whether to show
/// it is decided from saved settings before anything else runs
/// ([loadSetupState]). The session (catch-up, apply job, ledger loads)
/// starts once setup is done.
class DeviceShell extends StatefulWidget {
  const DeviceShell({super.key, this.session, this.setup, this.links});

  /// The session to use (tests); else one is made for the app.
  final DeviceSession? session;

  /// The setup flow's actions (tests); else the phone's ([DeviceSetup]).
  final SetupActions? setup;

  /// `money://` links (tests); else the phone's ([PlatformLinks]).
  final LinkSource? links;

  @override
  State<DeviceShell> createState() => _DeviceShellState();
}

class _DeviceShellState extends State<DeviceShell> {
  late final DeviceSession _session = widget.session ?? DeviceSession();
  late final SetupActions _setupActions = widget.setup ?? DeviceSetup(_session.api);
  late final AppLifecycleListener _lifecycle;
  PlatformLinks? _platformLinks;
  late final LinkSource _links = widget.links ?? (_platformLinks = PlatformLinks());
  final _activity = RouteFocus<ActivityRoute>();

  /// Google Play in-app updates (capture app from Play only; quiet elsewhere).
  final _play = PlayUpdates();
  late final _updates = AppUpdates(_play);
  late final _opener = RouteOpener(
    money: _money,
    details: _session.source,
    decisions: _session.source,
    splits: _session.source,
    entries: _session.source,
    receipts: _session.receipts,
    payees: _session.source,
    budgets: _session.source,
    bills: _session.source,
    activity: _activity,
    reminders: _session.source.reminders,
    nudges: _session.nudges,
    ask: _session.ask,
    openSettings: _openSettings,
  );

  /// The local model's sheet (once, after setup) and Overview card.
  late final _modelNudge = ModelNudge(prefs: _session.prefs, model: DeviceModel(_session.api));

  /// Made when the tabs first show (after setup), so nothing loads before.
  MoneyModel? _model;
  MoneyModel get _money => _model ??= MoneyModel(_session.source);

  /// Null while it is being read.
  SetupState? _setup;
  bool get _ready => _setup != null && _setup != SetupState.show;

  @override
  void initState() {
    super.initState();
    // The payment sheet's statement-row actions (F4f) find these.
    activeStatements = _session.statements;
    activeMoves = _session.source;
    // "Something wrong?" on a payment and on Review (wave 1).
    activeFixes = DeviceMessageFixes(api: _session.api, jobs: _session.jobs, notes: _session.modelNotes);
    activeCategories = _session.categories;
    final state = WidgetsBinding.instance.lifecycleState;
    _session.foreground = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => _session.foreground = s == AppLifecycleState.resumed,
      onResume: () {
        if (!_ready) return;
        _session.catchUp();
        // A model imported in Settings, or a download finished meanwhile.
        unawaited(_modelNudge.refresh());
      },
    );
    _start();
  }

  Future<void> _start() async {
    try {
      await _session.prefs.migrate();
    } on Object catch (e) {
      // No platform side (tests, core): settings read as defaults.
      debugPrint('Settings not migrated: ${e.runtimeType}');
    }
    final s = await loadSetupState(_session.api);
    if (!mounted) return;
    setState(() => _setup = s);
    if (_ready) {
      unawaited(_modelNudge.refresh());
      // Set up before the intro existed: shown once, over the tabs.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(showIntroOnce(context, _session.prefs));
      });
      await _session.catchUp();
    }
  }

  void _setupDone() {
    setState(() => _setup = SetupState.done);
    _session.catchUp();
    // No model yet: offered once, over the app's first screen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await _modelNudge.takeAfterSetup() && mounted) {
        await showModelNudgeSheet(context, nudge: _modelNudge);
      }
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _platformLinks?.dispose();
    _activity.dispose();
    _updates.dispose();
    _play.dispose();
    _model?.dispose();
    _modelNudge.dispose();
    if (activeCategories == _session.categories) activeCategories = null;
    if (widget.session == null) _session.dispose();
    super.dispose();
  }

  void _openSettings(BuildContext context, {String? section}) => unawaited(
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => SettingsPage(
              session: _session,
              lock: AppLockScope.maybeOf(context),
              section: section,
              onBudgets: () => _opener(context, const BudgetRoute()),
              onSubscriptions: () => _opener(context, const SubscriptionsRoute()),
            ),
          ),
        )
        // A model added or removed there: the Overview card follows.
        .then((_) => _modelNudge.refresh()),
  );

  @override
  Widget build(BuildContext context) => switch (_setup) {
    null => const Scaffold(body: SizedBox.expand()),
    SetupState.show => FirstRunPage(
      actions: _setupActions,
      prefs: _session.prefs,
      onDone: _setupDone,
      backup: _session.backup,
      onRestored: _session.restored,
    ),
    _ => _tabs(),
  };

  Widget _tabs() => AppShell(
    links: _links,
    onRoute: _opener.call,
    // Every route waits for the app lock (T15).
    gate: AppLockScope.maybeOf(context)?.gate,
    prefs: _session.prefs,
    updates: _updates,
    pages: (go) => [
      Builder(
        builder: (context) => MoneyView(
          model: _money,
          title: 'Overview',
          actions: [settingsButton(() => _openSettings(context))],
          builder: (context, data) => OverviewPage(
            data: data,
            onSeeAll: () => go(1),
            onReview: () => go(3),
            onSettings: () => _openSettings(context),
            details: _session.source,
            decisions: _session.source,
            splits: _session.source,
            onSplits: () => go(2),
            entries: _session.source,
            receipts: _session.receipts,
            payees: _session.source,
            onBudget: () => _opener(context, const BudgetRoute()),
            onSubscriptions: () => _opener(context, const SubscriptionsRoute()),
            onBill: (bill) => _opener(context, bill.route),
            onAsk: () => _opener(context, const AskRoute()),
            reminders: _session.source.reminders,
            studio: const PlatformTextSharer(),
            modelNudge: _modelNudge,
          ),
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Activity',
        builder: (_, data) => TransactionsPage(
          txns: data.txns,
          details: _session.source,
          decisions: _session.source,
          splits: _session.source,
          knownPeople: data.knownPeople,
          entries: _session.source,
          receipts: _session.receipts,
          payees: _session.source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          lastEntryAccount: data.lastEntryAccount,
          trackedFrom: data.trackedFrom,
          focus: _activity,
          groups: data.groups,
          reminders: _session.source.reminders,
          prefs: _session.prefs,
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Spaces',
        builder: (_, data) => SplitsPage(
          people: data.people,
          txns: data.txns,
          actions: _session.source,
          details: _session.source,
          decisions: _session.source,
          knownPeople: data.knownPeople,
          entries: _session.source,
          receipts: _session.receipts,
          payees: _session.source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
          reminders: _session.source.reminders,
          groups: data.groups,
          openGroup: _opener.openGroup,
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Review',
        builder: (_, data) =>
            ReviewPage(
              items: data.review,
              settled: data.settled,
              actions: _session.source,
              messages: _session.source,
              statements: _session.statements,
              moves: _session.source,
            ),
      ),
    ],
  );
}
