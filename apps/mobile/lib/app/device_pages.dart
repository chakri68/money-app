import 'package:material_ui/material_ui.dart';

import '../capture/session.dart';
import '../features/activity/transactions_page.dart';
import '../features/overview/overview_page.dart';
import '../features/review/review_page.dart';
import '../features/settings/settings_page.dart';
import '../features/splits/splits_page.dart';
import 'money_source.dart';
import 'money_view.dart';
import 'shell.dart';

/// The device app: the four tabs on the ledger, and Settings from the
/// Overview gear. Device entry point only (imported by lib/main.dart): this
/// reaches the ledger, i.e. storage and dart:ffi, which the web preview must
/// never import. Screens get a plain [MoneySnapshot] from one [MoneyModel]
/// over the session's ledger source.
class DeviceShell extends StatefulWidget {
  const DeviceShell({super.key, this.session});

  /// The session to use (tests); else one is made for the app.
  final DeviceSession? session;

  @override
  State<DeviceShell> createState() => _DeviceShellState();
}

class _DeviceShellState extends State<DeviceShell> {
  late final DeviceSession _session = widget.session ?? DeviceSession();
  late final MoneyModel _money = MoneyModel(_session.source);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _session.foreground = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (s) => _session.foreground = s == AppLifecycleState.resumed,
      onResume: _session.catchUp,
    );
    _session.catchUp();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _money.dispose();
    if (widget.session == null) _session.dispose();
    super.dispose();
  }

  void _openSettings(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => SettingsPage(session: _session)));

  @override
  Widget build(BuildContext context) => AppShell(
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
          ),
        ),
      ),
      MoneyView(
        model: _money,
        title: 'Activity',
        builder: (_, data) => TransactionsPage(txns: data.txns, details: _session.source, decisions: _session.source),
      ),
      MoneyView(model: _money, title: 'Splits', builder: (_, data) => SplitsPage(people: data.people)),
      MoneyView(
        model: _money,
        title: 'Review',
        builder: (_, data) => ReviewPage(
          items: data.review,
          settled: data.settled,
          actions: _session.source,
          messages: _session.source,
        ),
      ),
    ],
  );
}
