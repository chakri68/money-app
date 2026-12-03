import 'package:material_ui/material_ui.dart';

import '../capture/session.dart';
import '../capture/setup.dart';
import '../features/activity/transactions_page.dart';
import '../features/overview/overview_page.dart';
import '../features/review/review_page.dart';
import '../features/settings/settings_page.dart';
import '../features/setup/first_run_page.dart';
import '../features/splits/splits_page.dart';
import 'money_source.dart';
import 'money_view.dart';
import 'setup_actions.dart';
import 'shell.dart';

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
  const DeviceShell({super.key, this.session, this.setup});

  /// The session to use (tests); else one is made for the app.
  final DeviceSession? session;

  /// The setup flow's actions (tests); else the phone's ([DeviceSetup]).
  final SetupActions? setup;

  @override
  State<DeviceShell> createState() => _DeviceShellState();
}

class _DeviceShellState extends State<DeviceShell> {
  late final DeviceSession _session = widget.session ?? DeviceSession();
  late final SetupActions _setupActions = widget.setup ?? DeviceSetup(_session.api);
  late final AppLifecycleListener _lifecycle;

  /// Made when the tabs first show (after setup), so nothing loads before.
  MoneyModel? _model;
  MoneyModel get _money => _model ??= MoneyModel(_session.source);

  /// Null while it is being read.
  SetupState? _setup;
  bool get _ready => _setup != null && _setup != SetupState.show;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _session.foreground = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => _session.foreground = s == AppLifecycleState.resumed,
      onResume: () {
        if (_ready) _session.catchUp();
      },
    );
    _start();
  }

  Future<void> _start() async {
    final s = await loadSetupState(_session.api);
    if (!mounted) return;
    setState(() => _setup = s);
    if (_ready) await _session.catchUp();
  }

  void _setupDone() {
    setState(() => _setup = SetupState.done);
    _session.catchUp();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _model?.dispose();
    if (widget.session == null) _session.dispose();
    super.dispose();
  }

  void _openSettings(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SettingsPage(session: _session)));

  @override
  Widget build(BuildContext context) => switch (_setup) {
    null => const Scaffold(body: SizedBox.expand()),
    SetupState.show => FirstRunPage(actions: _setupActions, onDone: _setupDone),
    _ => _tabs(),
  };

  Widget _tabs() => AppShell(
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
            payees: _session.source,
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
          payees: _session.source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Splits',
        builder: (_, data) => SplitsPage(
          people: data.people,
          txns: data.txns,
          actions: _session.source,
          details: _session.source,
          decisions: _session.source,
          knownPeople: data.knownPeople,
          entries: _session.source,
          payees: _session.source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Review',
        builder: (_, data) =>
            ReviewPage(items: data.review, settled: data.settled, actions: _session.source, messages: _session.source),
      ),
    ],
  );
}
