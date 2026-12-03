import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import 'app/jobs/job_runner.dart';
import 'app/kv.dart';
import 'app/links.dart';
import 'app/money_source.dart';
import 'app/money_view.dart';
import 'app/nudges/nudge_center.dart';
import 'app/prefs.dart';
import 'app/route_opener.dart';
import 'app/shell.dart';
import 'app/theme.dart';
import 'features/activity/transactions_page.dart';
import 'features/activity/txn_sheet.dart';
import 'features/entry/entry_sheet.dart';
import 'features/overview/overview_page.dart';
import 'features/review/review_page.dart';
import 'features/setup/first_run_page.dart';
import 'features/splits/split_editor.dart';
import 'features/splits/splits_page.dart';
import 'preview/sample_settings.dart';
import 'preview/sample_setup.dart';
import 'preview/sample_source.dart';

/// UI preview with made-up data, for working on screens without a phone:
///   flutter run -d chrome -t lib/main_preview.dart
/// No capture, no model, no stored messages.
void main() => runApp(const PreviewApp());

class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key, this.state, this.firstRun});

  /// The state to show; else `?state=` (data, empty, loading, unavailable).
  final SampleState? state;

  /// Start on the first-run setup flow (sample actions), then the app; else
  /// `?state=firstrun`.
  final bool? firstRun;

  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

/// "Now" in the sample data (payments added in the preview land there).
final _sampleNow = DateTime(2026, 11, 24, 21);

/// Width of the preview's phone frame.
const _phoneWidth = 412.0;

class _PreviewAppState extends State<PreviewApp> {
  // ?theme=light and ?tab=1 open the preview in that state (screenshots).
  late final _mode = ValueNotifier(Uri.base.queryParameters['theme'] == 'light' ? ThemeMode.light : ThemeMode.dark)
    ..addListener(() => setState(() {}));

  void _toggleTheme() => _mode.value = _mode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;

  late final _source = SampleMoneySource(
    widget.state ?? SampleState.values.asNameMap()[Uri.base.queryParameters['state']] ?? SampleState.data,
  );
  late final _money = MoneyModel(_source);

  // Settings and notifications in memory: nothing is stored or shown.
  final _kv = MemoryKeyValueStore(sampleJobRuns(_sampleNow));
  late final _prefs = Prefs(_kv);
  late final _nudges = NudgeCenter(prefs: _prefs, store: _kv, notifier: MemoryNudgeNotifier(), interactive: true);

  // ?link=money://… opens as if the app were started by that link.
  final _links = StaticLinks.parse(Uri.base.queryParameters['link']);
  late final _opener = RouteOpener(
    money: _money,
    details: _source,
    decisions: _source,
    splits: _source,
    entries: _source,
    payees: _source,
    openSettings: _openSettings,
    now: () => _sampleNow,
  );
  late var _firstRun = widget.firstRun ?? Uri.base.queryParameters['state'] == 'firstrun';
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // ?open=settings|txn|message|split|add|entry|category opens that page or
    // sheet (screenshots).
    final open = Uri.base.queryParameters['open'];
    if (open != null) WidgetsBinding.instance.addPostFrameCallback((_) => _open(open));
  }

  Future<void> _open(String what) async {
    await _money.refresh();
    final context = _nav.currentContext;
    final data = _money.snapshot;
    if (context == null || !context.mounted || data == null) return;
    switch (what) {
      case 'settings':
        _openSettings(context);
      case 'txn' when data.txns.isNotEmpty:
        showTxnSheet(
          context,
          data.txns.first,
          details: _source,
          decisions: _source,
          splits: _source,
          knownPeople: data.knownPeople,
        );
      case 'split' when data.txns.isNotEmpty:
        // The split editor on a split payment (screenshots).
        final txn = data.txns.firstWhere((t) => t.split != null, orElse: () => data.txns.first);
        showSplitEditor(context, txn, actions: _source, knownPeople: data.knownPeople);
      case 'add':
        showEntrySheet(
          context,
          actions: _source,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
          payees: data.payees,
          lastAccount: data.lastEntryAccount,
          payee: Uri.base.queryParameters['payee'],
          now: () => _sampleNow,
        );
      case 'entry' || 'category':
        // A payment entered by hand (Edit, Delete), or a payee's category.
        final txn = what == 'entry' ? data.txns.firstWhere((t) => t.byHand) : data.txns.first;
        showTxnSheet(
          context,
          txn,
          details: _source,
          decisions: _source,
          splits: _source,
          knownPeople: data.knownPeople,
          entries: _source,
          payees: _source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
        );
        if (what == 'category') {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (context.mounted) showCategoryPicker(context, txn);
        }
      case 'message':
        final id = data.review.map((i) => i.id).nonNulls.firstOrNull;
        if (id != null) showMessageSheet(context, () => _source.message(id));
    }
  }

  @override
  void dispose() {
    _money.dispose();
    _source.dispose();
    _mode.dispose();
    _links.dispose();
    _prefs.dispose();
    super.dispose();
  }

  void _openSettings(BuildContext context, {String? section}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SampleSettingsPage(
        themeMode: _mode,
        prefs: _prefs,
        nudges: _nudges,
        jobs: JobLog(_kv),
        section: section,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    NavigatorLinkGuard.install();
    return MaterialApp(
      title: 'Money (preview)',
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: _mode.value,
      // Mouse drags scroll too (horizontal rows), as touch does on a phone.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.trackpad},
      ),
      // Phone-sized frame when the browser window is wide; the theme switch
      // floats outside the phone only when there is room for it, so it never
      // covers content (at phone width it is in Settings).
      builder: (context, child) => ColoredBox(
        color: const Color(0xFF050605),
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _phoneWidth),
                child: child,
              ),
            ),
            if (MediaQuery.sizeOf(context).width > _phoneWidth + 64)
              Positioned(
                top: 12,
                right: 12,
                // Outside the Navigator: no Overlay, so no tooltip.
                child: IconButton.filledTonal(
                  icon: Icon(_mode.value == ThemeMode.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                  onPressed: _toggleTheme,
                ),
              ),
          ],
        ),
      ),
      home: _firstRun
          ? FirstRunPage(actions: SampleSetup(), onDone: () => setState(() => _firstRun = false))
          : AppShell(
              initialTab: int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 0,
              links: _links,
              onRoute: _opener.call,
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
                      details: _source,
                      decisions: _source,
                      splits: _source,
                      onSplits: () => go(2),
                      entries: _source,
                      payees: _source,
                      now: _sampleNow,
                    ),
                  ),
                ),
                MoneyView(
                  model: _money,
                  title: 'Activity',
                  builder: (_, data) => TransactionsPage(
                    txns: data.txns,
                    now: _sampleNow,
                    details: _source,
                    decisions: _source,
                    splits: _source,
                    knownPeople: data.knownPeople,
                    entries: _source,
                    payees: _source,
                    payeeMemory: data.payees,
                    accounts: data.accounts,
                    lastEntryAccount: data.lastEntryAccount,
                    trackedFrom: data.trackedFrom,
                  ),
                ),
                MoneyView(
                  model: _money,
                  title: 'Splits',
                  builder: (_, data) => SplitsPage(
                    people: data.people,
                    txns: data.txns,
                    actions: _source,
                    details: _source,
                    decisions: _source,
                    knownPeople: data.knownPeople,
                    entries: _source,
                    payees: _source,
                    payeeMemory: data.payees,
                    accounts: data.accounts,
                    trackedFrom: data.trackedFrom,
                  ),
                ),
                MoneyView(
                  model: _money,
                  title: 'Review',
                  builder: (_, data) =>
                      ReviewPage(items: data.review, settled: data.settled, actions: _source, messages: _source),
                ),
              ],
            ),
    );
  }
}
