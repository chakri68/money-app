import 'dart:async' show unawaited;
import 'app/category_actions.dart';
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';

import 'app/ask.dart';
import 'app/backup/passphrase_sheet.dart';
import 'app/backup/restore_page.dart';
import 'app/budgets.dart';
import 'app/fonts.dart';
import 'app/groups.dart' show Groups;
import 'app/insights.dart' show AskVocabulary;
import 'app/item_split.dart';
import 'app/model_notes.dart';
import 'app/model_nudge.dart';
import 'app/jobs/job_runner.dart';
import 'app/kv.dart';
import 'app/links.dart';
import 'app/money_source.dart';
import 'app/money_view.dart';
import 'app/nudges/nudge_center.dart';
import 'app/paybacks.dart';
import 'app/own_categories.dart';
import 'app/prefs.dart';
import 'app/route_focus.dart';
import 'app/route_opener.dart';
import 'app/routes.dart';
import 'app/security/app_lock.dart';
import 'app/security/lock_screen.dart';
import 'app/snapshot.dart' show Category;
import 'app/shell.dart';
import 'app/surfaces.dart';
import 'app/theme.dart';
import 'features/activity/activity_filters.dart';
import 'features/activity/note_sheet.dart' show showNoteSheet;
import 'features/activity/receipt_viewer.dart';
import 'features/activity/receipts_section.dart' show showAddReceiptSheet;
import 'features/activity/transactions_page.dart';
import 'features/activity/txn_sheet.dart';
import 'features/categories/categories_page.dart' show CategoriesPage, showCategoryEditSheet;
import 'features/budgets/budgets_page.dart';
import 'features/entry/entry_sheet.dart';
import 'features/overview/overview_page.dart';
import 'features/quick_labels/quick_labels_page.dart';
import 'features/model_notes/model_notes_page.dart';
import 'features/review/review_page.dart';
import 'features/setup/first_run_page.dart';
import 'features/setup/intro_carousel.dart';
import 'features/setup/model_nudge_sheet.dart';
import 'features/splits/group_sheets.dart';
import 'features/splits/item_split_sheet.dart';
import 'features/splits/remind.dart';
import 'features/splits/split_editor.dart';
import 'features/splits/splits_page.dart';
import 'preview/sample_ask.dart';
import 'preview/sample_backup.dart';
import 'preview/sample_item_split.dart';
import 'preview/sample_model_notes.dart';
import 'preview/sample_nudge.dart';
import 'preview/sample_receipts.dart';
import 'preview/sample_statements.dart';
import 'preview/sample_moves.dart';
import 'app/own_moves.dart' show activeMoves;
import 'app/message_fixes.dart' show activeFixes;
import 'app/controls.dart' show TonalButton;
import 'preview/sample_fixes.dart';
import 'app/statements.dart';
import 'features/statements/import_flow.dart';
import 'features/statements/statements_page.dart';
import 'preview/sample_security.dart';
import 'preview/sample_settings.dart';
import 'preview/sample_setup.dart';
import 'preview/sample_source.dart';
import 'preview/sample_updates.dart';
import 'app/updates/app_updates.dart';
import 'app/share.dart' show MemoryTextSharer;

/// UI preview with made-up data, for working on screens without a phone:
///   flutter run -d chrome -t lib/main_preview.dart
/// No capture, no model, no stored messages.
void main() {
  registerFontLicences();
  runApp(const PreviewApp());
}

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

/// Activity's filters for `?open=filters|filtered` (spent on food or
/// transport, ₹200–1,000) and `?open=nomatch` (received food: nothing).
ActivityFilters _sampleFilters(String? open) => switch (open) {
  'filters' || 'filtered' => ActivityFilters(
    direction: Direction.spent,
    categories: {Category.food, Category.transport},
    amount: AmountRange.from200to1000,
  ),
  'nomatch' => ActivityFilters(direction: Direction.received, categories: {Category.food}),
  _ => ActivityFilters.none,
};

/// Width of the preview's phone frame.
const _phoneWidth = 412.0;

class _PreviewAppState extends State<PreviewApp> {
  /// The studio sign-off's link (the preview opens nothing).
  final _studio = MemoryTextSharer();
  // ?theme=light and ?tab=1 open the preview in that state (screenshots).
  late final _mode = ValueNotifier(Uri.base.queryParameters['theme'] == 'light' ? ThemeMode.light : ThemeMode.dark)
    ..addListener(() => setState(() {}));

  void _toggleTheme() => _mode.value = _mode.value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;

  late final _source = SampleMoneySource(
    widget.state ?? SampleState.values.asNameMap()[Uri.base.queryParameters['state']] ?? SampleState.data,
    _prefs,
  );
  late final _money = MoneyModel(_source);

  // Settings and notifications in memory: nothing is stored or shown.
  // ?budget=none|over: no budget, or the monthly one overspent (else a
  // total and two categories, on track).
  final _kv = MemoryKeyValueStore({
    ...sampleJobRuns(_sampleNow),
    ...sampleBudgets(Uri.base.queryParameters['budget']),
    // ?digest=weekly|off: the spending summary's setting.
    ...sampleDigest(Uri.base.queryParameters['digest']),
    // ?upi=none: no UPI id of the owner's yet (the first reminder asks).
    ...sampleOwnerUpi(Uri.base.queryParameters['upi']),
    // ?paypage=none: reminders without the pay page (upi:// links, F6).
    ...samplePayPage(Uri.base.queryParameters['paypage']),
    // ?state=locked: the app lock on, so the preview opens locked; ?lock=on:
    // on, and unlocked at once (Settings → Security with the lock on).
    ...sampleLock(locked: Uri.base.queryParameters['state'] == 'locked' || Uri.base.queryParameters['lock'] == 'on'),
    // ?open=ask|askunknown|askfresh: Ask's saved question (T18).
    ...sampleAskRuns(Uri.base.queryParameters['open'], _sampleNow),
    // Notes for the model (F3): three sample notes; ?open=modelnotes-try
    // adds a finished try of them.
    ...sampleModelNotesEntries(Uri.base.queryParameters['open'], _sampleNow),
    // Activity's one-time tip: dismissed, unless ?tip=activity (screenshots).
    if (Uri.base.queryParameters['tip'] != 'activity') Prefs.activityTipSeen.key: Prefs.activityTipSeen.encode(true)!,
    // Quick labels (T20): the defaults and two more, one remembering its UPI ID.
    Prefs.quickLabels.key: Prefs.quickLabels.encode([
      ...QuickLabel.defaults,
      QuickLabel('Auto', Category.transport),
      QuickLabel('Chai stall', Category.food, remember: true),
    ])!,
  });
  late final _prefs = Prefs(_kv);

  // The app lock with a sample unlock (always succeeds); it waits for
  // "Unlock" instead of asking at once.
  /// ?update=ready|downloading|downloaded: the Play update bar above the
  /// tab bar at that stage (Update "downloads" in two seconds).
  late final _updates = AppUpdates(SampleUpdatePlatform(Uri.base.queryParameters['update']));

  late final AppLock _lock = AppLock(prefs: _prefs, platform: SampleLockPlatform(), autoPrompt: false)
    ..start().then((_) {
      if (Uri.base.queryParameters['lock'] == 'on') _lock.unlock();
    });
  late final _nudges = NudgeCenter(prefs: _prefs, store: _kv, notifier: MemoryNudgeNotifier(), interactive: true);

  // ?backup=never|running|restoring|restored: no backup yet, one being written, a restore part way, or
  // one done (else backups three and ten days ago in files A and B, weekly on).
  late final _backup = SampleBackup(Uri.base.queryParameters['backup'], now: _sampleNow);
  late final _receipts = SampleReceipts(items: _items);
  final _statements = SampleStatements();

  /// Splitting by items (F2) with a faked reading job (two seconds; never
  /// for `?open=itemsplit-reading`).
  late final ItemSplits _items = ItemSplits(
    store: _kv,
    job: SampleReceiptReadJob(
      _kv,
      never: Uri.base.queryParameters['open'] == 'itemsplit-reading',
      done: () => _items.changed(),
    ),
  );

  /// Notes for the model (F3) with a faked try job (two seconds).
  late final ModelNotes _modelNotes = ModelNotes(
    prefs: _prefs,
    store: _kv,
    jobs: SampleNotesJobs(_kv, done: () => _modelNotes.changed()),
    clock: () => _sampleNow,
  );

  // ?link=money://… opens as if the app were started by that link.
  final _links = StaticLinks.parse(Uri.base.queryParameters['link']);
  final _activity = RouteFocus<ActivityRoute>();
  // Ask (T18) with a faked model: three sample questions get a reading.
  late final AskService _ask = AskService(
    store: _kv,
    clock: () => _sampleNow,
    model: SampleAskModel(
      _kv,
      now: _sampleNow,
      vocab: () async {
        if (_money.snapshot == null) await _money.refresh();
        final data = _money.snapshot;
        return data == null ? const AskVocabulary() : askVocabularyOf(data);
      },
      done: () => _ask.changed(),
    ),
  );

  late final _opener = RouteOpener(
    money: _money,
    details: _source,
    decisions: _source,
    splits: _source,
    entries: _source,
    receipts: _receipts,
    payees: _source,
    budgets: _source,
    bills: _source,
    activity: _activity,
    reminders: _source.reminders,
    ask: _ask,
    openSettings: _openSettings,
    now: () => _sampleNow,
  );
  late var _firstRun = widget.firstRun ?? Uri.base.queryParameters['state'] == 'firstrun';

  // First run's sample actions; the intro slides come first (?state=firstrun).
  final _setup = SampleSetup();

  // The local model: installed, unless ?model=none (Overview's card) or on
  // first run (setup's model step, then the sheet once after it).
  late final _localModel = SampleModel(installed: Uri.base.queryParameters['model'] != 'none' && !_firstRun);
  late final _modelNudge = ModelNudge(prefs: _prefs, model: _localModel);

  Future<void> _firstRunDone() async {
    setState(() => _firstRun = false);
    if (await _setup.hasModel()) _localModel.installed = true;
    if (await _modelNudge.takeAfterSetup()) {
      final context = _nav.currentContext;
      if (context != null && context.mounted) await showModelNudgeSheet(context, nudge: _modelNudge);
    }
  }
  final _nav = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // The owner's categories, now and whenever the settings change (the
    // device session does the same).
    unawaited(_useCategories());
    _prefs.addListener(_categoriesChanged);
    activeStatements = _statements;
    activeMoves = _source;
    activeFixes = SampleMessageFixes(notes: _modelNotes);
    activeCategories = _categoryActions;
    unawaited(_modelNudge.refresh());
    // ?open=statements|stmtrunning|stmtfailed|stmtresults|stmtresults-unchecked|stmtpassword|stmtpassword-wrong
    // |stmtsheet|stmtmap|stmtconfirm|stmtambiguous|stmtchecks|stmtchecksfailed|stmtoverlap (F4f; ?review=statements on tab 3)
    // |move|cash (F4h; ?review=moves on tab 3)
    // ?open=settings|security|notifications|backup|restore|restoreconfirm|passphrase|txn|unusual|message|split|splitask|person|payback|nudge|remind|add|entry|category|budget|budgetsheet|subscriptions|bill|billpaid
    // |group|groupsettle|groupadd|groupexpense|newgroup|ask|askunknown|askfresh|label|labelled|quicklabels|receipt|receiptadd
    // |itemsplit|itemsplit-summary|itemsplit-mismatch|itemsplit-reading (F2)
    // |modelnotes|modelnotes-edit|modelnotes-try (F3)
    // |filters|filtered|nomatch (Activity, set up by the page itself)
    // |note (F5: the note editor over the first payment's sheet)
    // |categories (own and hidden categories)
    // |whatsoff|deletewhy (wave 1: "Something wrong?" and Delete on a payment read from a message)
    // |newcategory (the picker's New category sheet)|intro (the slides before setup)|modelnudge (the local model's sheet, as once after setup)
    // (&scroll=receipts on txn; &receipt=<n> on receipt)
    // opens that page or sheet (screenshots).
    final open = Uri.base.queryParameters['open'];
    if (open == 'txn' || open == 'receipt') _receipts.warm();
    if (open != null) WidgetsBinding.instance.addPostFrameCallback((_) => _open(open));
  }

  CategorySettings? _categories;

  Future<void> _useCategories() async => _categories = await useCategoryPrefs(_prefs);

  void _categoriesChanged() {
    unawaited(() async {
      final before = _categories;
      await _useCategories();
      if (_categories != before && mounted) await _money.refresh();
    }());
  }

  /// The element under [root] with [key] (screenshots scroll to it).
  static BuildContext? _find(BuildContext root, Key key) {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget.key == key) {
        found = e;
        return;
      }
      e.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
    return found;
  }

  Future<void> _open(String what) async {
    await _money.refresh();
    final context = _nav.currentContext;
    final data = _money.snapshot;
    if (context == null || !context.mounted || data == null) return;
    switch (what) {
      case 'settings':
        _openSettings(context);
      case 'security':
        _openSettings(context, section: SettingsRoute.security);
      case 'notifications':
        _openSettings(context, section: SettingsRoute.notifications);
      case 'backup':
        _openSettings(context, section: SettingsRoute.backup);
      case 'restore' || 'restoreconfirm':
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<bool>(
              builder: (_) => what == 'restore'
                  ? RestorePage(service: _backup, now: () => _sampleNow)
                  : RestorePage(service: _backup, inspected: sampleInspected(_sampleNow)),
            ),
          ),
        );
      case 'passphrase':
        unawaited(showNewPassphraseSheet(context));
      case 'cash':
        showTxnSheet(context, sampleCashTxn(), details: _source, decisions: _source);
      case 'move':
        showTxnSheet(context, sampleMovedTxn(), details: _source, decisions: _source);
      case 'note' when data.txns.isNotEmpty:
        // The note editor (F5) over the first payment's sheet.
        showTxnSheet(context, data.txns.first, details: _source, entries: _source);
        await Future<void>.delayed(const Duration(milliseconds: 600));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        unawaited(showNoteSheet(top, note: data.txns.first.note));
      case 'whatsoff' || 'deletewhy' when data.txns.any((t) => !t.byHand && t.id != null):
        // A payment read from a message, then "Something wrong?" or Delete
        // tapped (wave 1).
        final txn = data.txns.firstWhere((t) => !t.byHand && t.id != null);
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
          groups: data.groups,
          payments: data.txns,
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        final key = ValueKey(what == 'whatsoff' ? 'txn-whats-off' : 'txn-delete');
        // The list builds lazily: step down until the button is built.
        for (var step = 0; step < 12; step++) {
          if (!top.mounted) return;
          final button = _find(top, key)?.widget;
          if (button is TonalButton) {
            button.onPressed?.call();
            return;
          }
          ScrollableState? list;
          void visit(Element e) {
            if (list != null) return;
            if (e is StatefulElement && e.state is ScrollableState) {
              list = e.state as ScrollableState;
              return;
            }
            e.visitChildren(visit);
          }

          _find(top, const ValueKey('txn-sheet-list'))?.visitChildElements(visit);
          final p = list?.position;
          if (p == null) return;
          p.jumpTo((p.pixels + p.viewportDimension * 0.7).clamp(0, p.maxScrollExtent));
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      case 'txn' when data.txns.isNotEmpty:
        showTxnSheet(
          context,
          data.txns.first,
          details: _source,
          decisions: _source,
          splits: _source,
          knownPeople: data.knownPeople,
          entries: _source,
          receipts: _receipts,
          payees: _source,
          payeeMemory: data.payees,
          groups: data.groups,
          // Its equal split offers "Split on WhatsApp" (F6).
          reminders: _source.reminders,
          payments: data.txns,
        );
        if (Uri.base.queryParameters['scroll'] == 'receipts') {
          // Screenshots: the sheet scrolled to its receipts (built: they
          // sit within the sheet's first screens).
          await Future<void>.delayed(const Duration(milliseconds: 800));
          final top = _nav.currentContext;
          if (top == null || !top.mounted) return;
          // The list builds lazily (large text pushes them further down):
          // step down until they are built, then bring them up.
          for (var step = 0; step < 12; step++) {
            if (!top.mounted) return;
            if (_find(top, const ValueKey('receipts-sample-1')) case final at? when at.mounted) {
              await Scrollable.ensureVisible(at, alignment: 0.1);
              return;
            }
            ScrollableState? list;
            void visit(Element e) {
              if (list != null) return;
              if (e is StatefulElement && e.state is ScrollableState) {
                list = e.state as ScrollableState;
                return;
              }
              e.visitChildren(visit);
            }

            _find(top, const ValueKey('txn-sheet-list'))?.visitChildElements(visit);
            final p = list?.position;
            if (p == null) return;
            p.jumpTo((p.pixels + p.viewportDimension * 0.7).clamp(0, p.maxScrollExtent));
            await Future<void>.delayed(const Duration(milliseconds: 150));
          }
        }
      case 'receipt' when data.txns.isNotEmpty:
        // The receipt viewer over a payment's first receipt (T19).
        final r = await _receipts.receipts(data.txns.first.id!);
        if (!context.mounted || r.attached.isEmpty) return;
        final index = int.tryParse(Uri.base.queryParameters['receipt'] ?? '') ?? 0;
        unawaited(showReceiptViewer(context, receipts: r.attached, initial: index.clamp(0, r.attached.length - 1), actions: _receipts));
      case 'itemsplit' || 'itemsplit-summary' || 'itemsplit-mismatch' || 'itemsplit-reading' when data.txns.isNotEmpty:
        // Split by items (F2) on the first sample payment's food bill.
        final txn = data.txns.first;
        final r = await _receipts.receipts(txn.id!);
        await seedSampleItemSplits(_items, what, txnId: txn.id!, hash: r.attached.first.hash, split: txn.split);
        if (!context.mounted) return;
        unawaited(
          showItemSplit(
            context,
            txn,
            receipts: [for (final x in r.attached) if (!x.missing) x],
            items: _items,
            splits: _source,
            knownPeople: data.knownPeople,
          ),
        );
        if (what == 'itemsplit-summary') {
          // Screenshots: the sheet scrolled to who pays what.
          await Future<void>.delayed(const Duration(milliseconds: 900));
          final top = _nav.currentContext;
          if (top == null || !top.mounted) return;
          ScrollableState? list;
          void visit(Element e) {
            if (list != null) return;
            if (e is StatefulElement && e.state is ScrollableState) {
              list = e.state as ScrollableState;
              return;
            }
            e.visitChildren(visit);
          }

          _find(top, const ValueKey('itemsplit-list'))?.visitChildElements(visit);
          final p = list?.position;
          if (p != null) p.jumpTo(p.maxScrollExtent);
        }
      case 'receiptadd':
        unawaited(showAddReceiptSheet(context));
      case 'unusual' when data.txns.any((t) => t.unusual != null):
        // A payment the sample marks unusual (T17), with "This is fine".
        showTxnSheet(
          context,
          data.txns.firstWhere((t) => t.unusual != null),
          details: _source,
          decisions: _source,
          splits: _source,
          knownPeople: data.knownPeople,
          payees: _source,
          payeeMemory: data.payees,
          groups: data.groups,
        );
      case 'label' || 'labelled':
        // A person-like UPI payment with its quick labels, or one labelled
        // Auto (T20).
        final txn = data.txns
            .where((t) => what == 'label' ? t.labelOptions.isNotEmpty : t.label != null)
            .firstOrNull;
        if (txn == null) return;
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
          groups: data.groups,
        );
      // Statement import (F4f).
      case 'statements' || 'stmtrunning' || 'stmtfailed':
        if (what == 'stmtrunning') _statements.showRunning();
        if (what == 'stmtfailed') _statements.showFailed();
        unawaited(showStatements(context, actions: _statements));
      case 'stmtresults' || 'stmtresults-unchecked':
        unawaited(showStatements(context, actions: _statements));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (_nav.currentContext case final c? when c.mounted) {
          unawaited(showStatementResult(c, actions: _statements, importId: what == 'stmtresults' ? 4 : 3));
        }
      case 'stmtpassword' || 'stmtpassword-wrong':
        unawaited(showStatementPasswordSheet(context, wrong: what == 'stmtpassword-wrong'));
      case 'stmtsheet':
        unawaited(showStatementSheetPicker(context, _statements.draft(sheets: const ['Summary', 'Statement', 'Notes'])));
      case 'stmtmap' || 'stmtconfirm' || 'stmtambiguous':
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => StatementMappingPage(
                actions: _statements,
                draft: _statements.draft(needsConfirm: what == 'stmtconfirm', ambiguous: what == 'stmtambiguous'),
                account: _statements.recentAccounts.first,
              ),
            ),
          ),
        );
      case 'stmtchecks' || 'stmtchecksfailed':
        unawaited(
          showStatementChecks(
            context,
            period: '1–30 Nov 2026',
            checks: what == 'stmtchecks'
                ? const StatementChecksView(rows: 212, checked: true, continuity: 1)
                : const StatementChecksView(rows: 212, checked: false, continuity: -1, firstBadRow: 37),
          ),
        );
      case 'stmtoverlap':
        unawaited(
          showStatementOverlap(
            context,
            overlap: StatementOverlapView(
              from: DateTime(2026, 11, 1),
              to: DateTime(2026, 11, 15),
              added: 4,
              missing: 2,
              changed: 1,
              otherKeys: 2,
            ),
          ),
        );
      case 'intro':
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (page) => IntroCarousel(onDone: () => Navigator.of(page).pop()),
            ),
          ),
        );
      case 'modelnudge':
        await showModelNudgeSheet(context, nudge: _modelNudge);
      case 'quicklabels':
        unawaited(showQuickLabels(context, prefs: _prefs));
      case 'categories':
        unawaited(
          Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => CategoriesPage(actions: _categoryActions))),
        );
      case 'modelnotes' || 'modelnotes-edit' || 'modelnotes-try':
        unawaited(showModelNotes(context, notes: _modelNotes, editFirst: what == 'modelnotes-edit'));
      case 'split' when data.txns.isNotEmpty:
        // The split editor on a split payment (screenshots).
        final txn = data.txns.firstWhere((t) => t.split != null, orElse: () => data.txns.first);
        showSplitEditor(context, txn, actions: _source, knownPeople: data.knownPeople);
      case 'splitask' when data.txns.isNotEmpty:
        // The editor asking whether the sample contact is a remembered person.
        final txn = data.txns.firstWhere((t) => t.split == null, orElse: () => data.txns.first);
        final pick = await _source.people.pickContact();
        if (pick != null && context.mounted) {
          showSplitEditor(context, txn, actions: _source, knownPeople: data.knownPeople, contactQuestion: pick);
        }
      case 'person':
        // A person's sheet (balance, rename, phone, UPI ids, merge).
        final asha = await _source.people.actions.personWithPhone('98765 43210', name: 'Asha');
        await _source.people.actions.addVpa(asha.id, '9876543210@ybl');
        if (context.mounted) await _opener(context, SplitsRoute(personId: '${asha.id}'));
      case 'payback':
        // Ravi's sheet: his ₹500 matched none of his splits (T13).
        final ravi = (await _source.people.actions.allPeople()).firstWhere((p) => p.name == 'Ravi');
        if (context.mounted) await _opener(context, SplitsRoute(personId: '${ravi.id}'));
      case 'nudge':
        // The settled notification (T13) for Asha's sample payment, and its
        // lock-screen line.
        final record = (await _source.paybacks.log.all()).values.firstWhere((r) => r.state == PaybackState.settled);
        if (!context.mounted) return;
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          elevation: 0,
          builder: (_) => SheetFrame(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.md, Space.xl, Space.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SheetHandle(),
                  SampleNudgeCard(settledNudge(record, now: _sampleNow)),
                ],
              ),
            ),
          ),
        );
      case 'remind':
        // Ravi's sheet (money://splits/<id>), then Remind: the message, or
        // with ?upi=none the first-time question for the owner's UPI id.
        final ravi = (await _source.people.actions.allPeople()).firstWhere((p) => p.name == 'Ravi');
        final balance = data.people.firstWhere((b) => b.personId == ravi.id);
        if (!context.mounted) return;
        unawaited(_opener(context, SplitsRoute(personId: '${ravi.id}')));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        await showRemindSheet(top, reminders: _source.reminders, balance: balance, person: ravi);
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
      case 'newcategory':
        // The payment's category picker, then its "New category" sheet.
        showCategoryPicker(context, data.txns.first);
        final settings = await _categoryActions.settings;
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final top = _nav.currentContext;
        if (top != null && top.mounted) await showCategoryEditSheet(top, settings: settings);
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
          receipts: _receipts,
          payees: _source,
          payeeMemory: data.payees,
          accounts: data.accounts,
          trackedFrom: data.trackedFrom,
          groups: data.groups,
        );
        if (what == 'category') {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          if (context.mounted) showCategoryPicker(context, txn);
        }
      case 'remindgroup':
        // The sample trip's page, then "Remind the group" (F6): one
        // message, each member's amount and pay link.
        final trip = data.groups.firstWhere((g) => !g.archived);
        unawaited(_opener(context, GroupRoute(trip.id)));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        await showGroupRemindSheet(
          top,
          reminders: _source.reminders,
          group: trip.name,
          asks: Groups.asks(trip, data.people),
        );
      case 'group' || 'groupsettle' || 'groupadd' || 'groupexpense':
        // The sample trip's page (money://splits/group/<id>); scrolled to
        // its settle-up, or with "Add your payments" or "Someone else
        // paid" open.
        final trip = data.groups.firstWhere((g) => !g.archived);
        unawaited(_opener(context, GroupRoute(trip.id)));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        switch (what) {
          case 'groupsettle':
            // Its title clear of the top bar.
            if (_find(top, const ValueKey('group-settle-title')) case final title?) {
              await Scrollable.ensureVisible(title, alignment: 0.08);
            }
          case 'groupadd':
            await showAddPayments(top, groups: _source.groups, group: trip, txns: data.txns, now: _sampleNow);
          case 'groupexpense':
            await showExpenseSheet(top, groups: _source.groups, group: trip, now: _sampleNow);
        }
      case 'newgroup':
        await showGroupEditor(context, groups: _source.groups, knownPeople: data.knownPeople);
      case 'ask' || 'askunknown' || 'askfresh':
        await _opener(context, const AskRoute());
      case 'budget':
        await _opener(context, const BudgetRoute());
      case 'subscriptions':
        await _opener(context, const SubscriptionsRoute());
      case 'bill' || 'billpaid':
        // A card bill's sheet: the one due, or the one paid from the bank.
        final bill = data.cardBills.where((b) => b.settled == (what == 'billpaid')).firstOrNull;
        if (bill != null) await _opener(context, bill.route);
      case 'budgetsheet':
        // The sheet for a category budget (Food), with its hint.
        unawaited(_opener(context, const BudgetRoute()));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final top = _nav.currentContext;
        if (top == null || !top.mounted) return;
        final food = data.budgets.where((b) => b.category == Category.food.name).firstOrNull;
        await showBudgetSheet(
          top,
          actions: _source,
          category: Category.food,
          current: food?.limitMinor,
          suggestion: budgetSuggestion(data, Category.food),
          lastMonth: DateTime(data.asOf.year, data.asOf.month - 1),
        );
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
    _lock.dispose();
    _prefs.dispose();
    _activity.dispose();
    _updates.dispose();
    _modelNudge.dispose();
    if (activeCategories == _categoryActions) activeCategories = null;
    super.dispose();
  }

  void _openSettings(BuildContext context, {String? section}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SampleSettingsPage(
        themeMode: _mode,
        prefs: _prefs,
        nudges: _nudges,
        jobs: JobLog(_kv),
        lock: _lock,
        backup: _backup,
        section: section,
        onBudgets: () => _opener(context, const BudgetRoute()),
        onSubscriptions: () => _opener(context, const SubscriptionsRoute()),
        modelNotes: _modelNotes,
        statements: _statements,
        categories: _categoryActions,
        source: _source,
      ),
    ),
  );

  late final _categoryActions = CategoryActions(prefs: _prefs, forgetting: _source, now: () => _sampleNow);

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
                // ?text=2: a larger text size, as a phone's font setting would.
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: switch (double.tryParse(Uri.base.queryParameters['text'] ?? '')) {
                      final f? when f > 0 => TextScaler.linear(f),
                      _ => MediaQuery.textScalerOf(context),
                    },
                  ),
                  child: LockGate(lock: _lock, child: child!),
                ),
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
          ? FirstRunPage(actions: _setup, backup: _backup, prefs: _prefs, onDone: _firstRunDone)
          : AppShell(
              initialTab: _sampleFilters(Uri.base.queryParameters['open']).isEmpty
                  ? int.tryParse(Uri.base.queryParameters['tab'] ?? '') ?? 0
                  : 1,
              links: _links,
              onRoute: _opener.call,
              gate: _lock.gate,
              prefs: _prefs,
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
                      details: _source,
                      decisions: _source,
                      splits: _source,
                      onSplits: () => go(2),
                      entries: _source,
                      receipts: _receipts,
                      payees: _source,
                      now: _sampleNow,
                      onBudget: () => _opener(context, const BudgetRoute()),
                      onSubscriptions: () => _opener(context, const SubscriptionsRoute()),
                      onBill: (bill) => _opener(context, bill.route),
                      onAsk: () => _opener(context, const AskRoute()),
                      reminders: _source.reminders,
                      studio: _studio,
                      modelNudge: _modelNudge,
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
                    receipts: _receipts,
                    payees: _source,
                    payeeMemory: data.payees,
                    accounts: data.accounts,
                    lastEntryAccount: data.lastEntryAccount,
                    trackedFrom: data.trackedFrom,
                    focus: _activity,
                    groups: data.groups,
                    reminders: _source.reminders,
                    // ?open=filters|filtered|nomatch: Activity's filter
                    // sheet over sample filters, those filters on, or
                    // filters nothing matches (F1 screenshots).
                    initialFilters: _sampleFilters(Uri.base.queryParameters['open']),
                    openFilters: Uri.base.queryParameters['open'] == 'filters',
                    prefs: _prefs,
                  ),
                ),
                MoneyView(
                  model: _money,
                  title: 'Spaces',
                  builder: (_, data) => SplitsPage(
                    people: data.people,
                    txns: data.txns,
                    actions: _source,
                    details: _source,
                    decisions: _source,
                    knownPeople: data.knownPeople,
                    entries: _source,
                    receipts: _receipts,
                    payees: _source,
                    payeeMemory: data.payees,
                    accounts: data.accounts,
                    trackedFrom: data.trackedFrom,
                    reminders: _source.reminders,
                    groups: data.groups,
                    openGroup: _opener.openGroup,
                  ),
                ),
                MoneyView(
                  model: _money,
                  title: 'Review',
                  builder: (_, data) =>
                      ReviewPage(
                        items: [
                          ...data.review,
                          if (Uri.base.queryParameters['review'] == 'statements') ...sampleStatementReview(data.txns),
                          if (Uri.base.queryParameters['review'] == 'moves') ...sampleMoveReview(),
                        ],
                        settled: data.settled,
                        actions: _source,
                        messages: _source,
                        statements: _statements,
                        moves: _source,
                      ),
                ),
              ],
            ),
    );
  }
}
