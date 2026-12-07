// F4f statement screens. Every account, narration and amount here is
// synthetic test data.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_app/app/amount.dart';
import 'package:money_app/app/review_actions.dart';
import 'package:money_app/app/snapshot.dart';
import 'package:money_app/app/statements.dart';
import 'package:money_app/app/theme.dart';
import 'package:money_app/app/txn_detail.dart';
import 'package:money_app/app/quick_labels.dart' show leftAsOther, quickLabelable;
import 'package:money_app/app/unusual_charges.dart' show unusualCandidate;
import 'package:money_app/features/activity/txn_sheet.dart';
import 'package:money_app/features/review/review_page.dart';
import 'package:money_app/features/statements/import_flow.dart';
import 'package:money_app/features/statements/statements_page.dart';
import 'package:money_app/preview/sample_statements.dart';

/// [SampleStatements] that records what the screens asked, and answers
/// [open] from [opens] in turn.
class _Fake extends SampleStatements {
  final calls = <String>[];
  final opens = <StatementOpenResult>[];
  StatementChecksView checks = const StatementChecksView(rows: 6, checked: true, continuity: 1);
  final stages = <StatementStageResult>[];
  Object? throwOnSettle;
  List<StatementAccount>? recent;

  @override
  List<StatementAccount> get recentAccounts => recent ?? super.recentAccounts;

  @override
  Future<void> refresh() async {}

  @override
  Future<bool> pick() async {
    calls.add('pick');
    return true;
  }

  @override
  Future<StatementOpenResult> open({String? password, int? sheet, bool owed = false}) async {
    calls.add('open ${password != null ? 'password' : '-'} ${sheet ?? '-'}');
    return opens.isEmpty ? StatementOpened(draft()) : opens.removeAt(0);
  }

  @override
  Future<StatementDraft> update(
    StatementDraft draft, {
    int? headerRow,
    int? column,
    StatementRole? role,
    bool? dayFirst,
    bool? owed,
    bool? negativeIsOut,
    Map<String, String>? totalsLabels,
  }) async {
    calls.add(['update', ?column, ?role?.name, ?owed, ?dayFirst].join(' '));
    return super.update(draft, column: column, role: role, owed: owed);
  }

  @override
  Future<StatementDraft> confirmDirection(StatementDraft draft, StatementSampleRow sample) async {
    calls.add('confirm');
    return super.confirmDirection(draft, sample);
  }

  @override
  Future<StatementChecksView> check(StatementDraft draft, StatementAccount account) async {
    calls.add('check ${account.label}');
    return checks;
  }

  @override
  Future<StatementStageResult> stage(
    StatementDraft draft,
    StatementAccount account, {
    bool unchecked = false,
    bool anyway = false,
  }) async {
    calls.add('stage unchecked=$unchecked anyway=$anyway');
    return stages.isEmpty ? const StatementStaged(9) : stages.removeAt(0);
  }

  @override
  Future<void> undo(int importId) async => calls.add('undo $importId');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<int> addAll(int importId) async {
    calls.add('addAll $importId');
    return 2;
  }

  @override
  Future<String?> countFrom(DateTime day) async {
    calls.add('countFrom ${statementDay(day)}');
    return 'Counting.';
  }

  @override
  Future<void> separate(String messageId) async => calls.add('separate $messageId');
  @override
  Future<void> sameAs(String messageId, String txnId, {bool remember = false, bool separate = false}) async {
    calls.add('sameAs $messageId $txnId remember=$remember');
    if (throwOnSettle case final e?) throw e;
  }

  @override
  Future<void> setAccountKind(String accountId, StatementAccountKind kind) async =>
      calls.add('kind $accountId ${kind.name}');
}

class _Review implements ReviewActions {
  Object? fail;
  final calls = <String>[];
  @override
  Future<void> settle(String messageId, Settlement settlement) async {
    calls.add('settle $messageId $settlement');
    if (fail case final e?) throw e;
  }

  @override
  Future<void> undo(String messageId) async {}
}

class _Details implements TxnDetailSource {
  _Details(this.value);
  final TxnDetail value;
  @override
  Future<TxnDetail> detail(String txnId) async => value;
}

/// The page's own scroller (the columns table scrolls sideways too).
final _vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      (AppFonts.display, 'assets/fonts/manrope/Manrope-Variable.ttf'),
      (AppFonts.body, 'assets/fonts/geist/Geist-Variable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  late _Fake fake;
  setUp(() => fake = _Fake());
  tearDown(() => activeStatements = null);

  Future<void> show(
    WidgetTester t,
    Widget page, {
    Brightness brightness = Brightness.dark,
    double scale = 1,
    bool privacy = false,
  }) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: PrivacyMode(notifier: ValueNotifier(privacy), child: child!),
        ),
        home: Scaffold(body: page),
      ),
    );
    await t.pumpAndSettle();
  }

  group('Settings → Statements', () {
    testWidgets('imports with their counts and states; a running one shows its progress', (t) async {
      fake.showRunning();
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)));
      expect(find.text('Statements'), findsWidgets);
      expect(find.text('1–30 Nov 2026 · Adding · 1,200 of 5,000'), findsOneWidget);
      expect(find.text('212 rows · 180 matched · 25 new · 7 to review'), findsOneWidget);
      expect(find.text('1–30 Sep 2026 · Undone'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      // One import at a time.
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('statement-import'))).onPressed, isNull);
      expect(find.text('An import is running. You can leave this page; it carries on.'), findsOneWidget);
    });

    testWidgets('a failed import says so, with Undo', (t) async {
      fake.showFailed();
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)));
      expect(find.text('1–31 Aug 2026 · Couldn\'t finish'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-import-6')));
      await t.pumpAndSettle();
      expect(find.textContaining('Adding this statement stopped on an error'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-undo')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('statement-undo-confirm')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('undo 6'));
    });

    testWidgets('results: counts, Count from (on a tap only), Add all and Undo', (t) async {
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)));
      await t.tap(find.byKey(const ValueKey('statement-import-4')));
      await t.pumpAndSettle();
      expect(find.text('Matched a payment you had'), findsOneWidget);
      expect(find.text('180'), findsOneWidget);
      expect(find.text('Rows before 15 Nov 2026 are saved but not counted.'), findsOneWidget);
      expect(fake.calls.where((c) => c.startsWith('countFrom')), isEmpty, reason: 'never moved by itself');
      await t.tap(find.byKey(const ValueKey('statement-count-from')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('countFrom 1 Nov 2026'));
      await t.tap(find.byKey(const ValueKey('statement-addall')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('addAll 4'), reason: 'a checked import adds without a warning');
    });

    testWidgets('Add all on an import whose checks failed warns first', (t) async {
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)));
      await t.tap(find.byKey(const ValueKey('statement-import-3')));
      await t.pumpAndSettle();
      expect(find.textContaining("Its balances didn't add up"), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-addall')));
      await t.pumpAndSettle();
      expect(find.text('Add them unchecked?'), findsOneWidget);
      expect(fake.calls.where((c) => c.startsWith('addAll')), isEmpty);
      await t.tap(find.byKey(const ValueKey('statement-addall-confirm')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('addAll 3'));
    });

    testWidgets('a running import offers Pause, worded as a pause', (t) async {
      fake.showRunning();
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)));
      await t.tap(find.byKey(const ValueKey('statement-import-5')));
      await t.pumpAndSettle();
      expect(find.text('Pausing keeps what is done; it carries on the next time the app opens.'), findsOneWidget);
      expect(find.byKey(const ValueKey('statement-undo')), findsNothing);
      await t.tap(find.byKey(const ValueKey('statement-pause')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('pause'));
    });

    testWidgets('at 2x text the page and its result fit', (t) async {
      fake.showFailed();
      await show(t, StatementsPage(actions: fake, poll: const Duration(days: 1)), scale: 2, brightness: Brightness.light);
      expect(t.takeException(), isNull);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-import-4')), 300);
      await t.ensureVisible(find.byKey(const ValueKey('statement-import-4')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('statement-import-4')));
      await t.pumpAndSettle();
      expect(find.text('Matched a payment you had'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('picking and opening', () {
    testWidgets('a protected file asks its password, says when it was wrong, then picks a sheet', (t) async {
      fake.opens.addAll([
        const StatementNeedsPassword(),
        const StatementNeedsPassword(wrong: true),
        StatementOpened(fake.draft(sheets: const ['Summary', 'Statement'])),
        StatementOpened(fake.draft()),
      ]);
      await show(
        t,
        Builder(
          builder: (context) => TextButton(onPressed: () => startStatementImport(context, fake), child: const Text('go')),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      final field = t.widget<TextField>(find.byKey(const ValueKey('statement-password')));
      expect((field.obscureText, field.enableSuggestions, field.autocorrect), (true, false, false));
      expect(find.text('Used to open this file only. Not saved anywhere.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('statement-password')), 'synthetic-1');
      await t.tap(find.byKey(const ValueKey('statement-password-open')));
      await t.pumpAndSettle();
      expect(find.text("That password didn't open it."), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('statement-password')), 'synthetic-2');
      await t.tap(find.byKey(const ValueKey('statement-password-open')));
      await t.pumpAndSettle();
      expect(find.text('Which sheet?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-sheet-1')));
      await t.pumpAndSettle();
      expect(find.text('Map the columns'), findsWidgets);
      expect(fake.calls, ['pick', 'open - -', 'open password -', 'open password -', 'open password 1']);
    });

    testWidgets('an unreadable file says why', (t) async {
      fake.opens.add(const StatementUnreadable("This kind of file can't be read yet."));
      await show(
        t,
        Builder(
          builder: (context) => TextButton(onPressed: () => startStatementImport(context, fake), child: const Text('go')),
        ),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text("This kind of file can't be read yet."), findsOneWidget);
    });
  });

  group('the mapping page', () {
    Future<void> page(WidgetTester t, StatementDraft d, {StatementAccount? account, double scale = 1}) => show(
      t,
      Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => StatementMappingPage(actions: fake, draft: d, account: account),
        ),
      ),
      scale: scale,
    );

    testWidgets('the first rows with month names; roles changed by chip; the kind sets the convention', (t) async {
      await page(t, fake.draft(), account: fake.recentAccounts.first);
      await t.scrollUntilVisible(scrollable: _vertical, find.text('1 Nov 2026'), 200);
      expect(find.text('1 Nov 2026'), findsOneWidget);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-column-1')), -200);
      await t.tap(find.byKey(const ValueKey('statement-column-1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('statement-role-ignore')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('update 1 ignore'));
      await t.scrollUntilVisible(scrollable: _vertical, find.text('Card'), -300);
      await t.ensureVisible(find.text('Card'));
      await t.pumpAndSettle();
      await t.tap(find.text('Card'));
      await t.pumpAndSettle();
      expect(fake.calls, contains('update true'));
    });

    testWidgets('continue needs the bank and 4 digits', (t) async {
      fake.recent = const [];
      await page(t, fake.draft());
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-continue')), 300);
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('statement-continue'))).onPressed, isNull);
      expect(find.text('Choose the bank and enter the last 4 digits to go on.'), findsOneWidget);
    });

    testWidgets('an ambiguous date order asks, showing the first row with its month', (t) async {
      await page(t, fake.draft(ambiguous: true), account: fake.recentAccounts.first);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-date-order')), 200);
      expect(find.text('The first row reads as 1 Nov 2026.'), findsOneWidget);
      await t.tap(find.text('Month first'));
      await t.pumpAndSettle();
      expect(fake.calls, contains('update false'));
    });

    testWidgets('an unconfirmed direction asks one row, and confirms only that mapping', (t) async {
      await page(t, fake.draft(needsConfirm: true), account: fake.recentAccounts.first);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-direction-right')), 200);
      await t.ensureVisible(find.byKey(const ValueKey('statement-direction-right')));
      await t.pumpAndSettle();
      expect(find.textContaining('reads as money out. Is that right?'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-direction-right')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('confirm'));
      expect(find.byKey(const ValueKey('statement-direction-confirm')), findsNothing);
    });

    testWidgets('failed checks: fix the mapping, or import as unchecked; then an overlap asks', (t) async {
      fake.checks = const StatementChecksView(rows: 6, checked: false, continuity: -1, firstBadRow: 37);
      fake.stages.add(
        StatementOverlaps(StatementOverlapView(from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 9), added: 2, missing: 1)),
      );
      await page(t, fake.draft(), account: fake.recentAccounts.first);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-continue')), 300);
      await t.tap(find.byKey(const ValueKey('statement-continue')));
      await t.pumpAndSettle();
      expect(find.text("Row 37: the balance doesn't follow. Check money in and out."), findsOneWidget);
      expect(find.byKey(const ValueKey('statement-import-confirm')), findsNothing);
      await t.tap(find.byKey(const ValueKey('statement-fix')));
      await t.pumpAndSettle();
      expect(fake.calls.where((c) => c.startsWith('stage')), isEmpty);
      await t.tap(find.byKey(const ValueKey('statement-continue')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('statement-unchecked')));
      await t.pumpAndSettle();
      expect(find.text('Already imported in part'), findsOneWidget);
      expect(find.textContaining('2 new, 1 missing'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-overlap-anyway')));
      await t.pumpAndSettle();
      expect(fake.calls.where((c) => c.startsWith('stage')), ['stage unchecked=true anyway=false', 'stage unchecked=true anyway=true']);
    });

    testWidgets('passing checks import at once', (t) async {
      await page(t, fake.draft(), account: fake.recentAccounts.first);
      await t.scrollUntilVisible(scrollable: _vertical, find.byKey(const ValueKey('statement-continue')), 300);
      await t.tap(find.byKey(const ValueKey('statement-continue')));
      await t.pumpAndSettle();
      expect(find.text('Balances add up for all 6 rows'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('statement-import-confirm')));
      await t.pumpAndSettle();
      expect(fake.calls.last, 'stage unchecked=false anyway=false');
    });

    testWidgets('amounts follow privacy mode; 2x text fits', (t) async {
      await show(
        t,
        StatementMappingPage(actions: fake, draft: fake.draft(), account: fake.recentAccounts.first),
        privacy: true,
        scale: 2,
      );
      expect(t.takeException(), isNull);
      expect(find.textContaining('648'), findsNothing, reason: 'amounts are hidden, in the table too');
      await t.scrollUntilVisible(scrollable: _vertical, find.text('1 Nov 2026'), 300);
      // The first rows' amounts are blurred (Amount), never shown plain.
      final shown = find.textContaining('648');
      expect(shown, findsWidgets);
      expect(
        find.descendant(of: find.byType(ImageFiltered), matching: shown).evaluate().length,
        shown.evaluate().length,
      );
    });
  });

  group('Review', () {
    final rows = sampleStatementReview(const []);

    testWidgets('statement rows grouped by import, with Add all; a failed-check import warns first', (t) async {
      await show(t, ReviewPage(items: rows, actions: _Review(), statements: fake));
      expect(find.text('From your statement'), findsWidgets);
      expect(find.textContaining('Acme Bank ••2222 · 1–30 Nov 2026'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('review-addall-4')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('addAll 4'));
    });

    testWidgets('Same as on another account asks to remember the link', (t) async {
      final card = [
        ReviewItem(
          id: 'stmt:x',
          kind: ReviewKind.check,
          title: 'Recorded on another account?',
          detail: 'A row.',
          amountMinor: 1000,
          statementImportId: 4,
          otherAccount: true,
          candidates: [ReviewCandidate(txnId: 'txn:7', title: 'Sample Mart', amountMinor: 1000, at: DateTime(2026, 11, 5))],
        ),
      ];
      await show(t, ReviewPage(items: card, actions: _Review(), statements: fake));
      await t.tap(find.text('Same'));
      await t.pumpAndSettle();
      expect(find.textContaining('Card ••1111 is a card on account ••2222'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('review-remember')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('sameAs stmt:x txn:7 remember=true'));
    });

    testWidgets('a row no longer waiting says it is already recorded', (t) async {
      final review = _Review()..fail = const StatementAlreadyRecorded('txn:1');
      await show(t, ReviewPage(items: [rows.first], actions: review, statements: fake));
      await t.tap(find.text("It's a payment"));
      await t.pumpAndSettle();
      expect(find.textContaining('Already recorded'), findsOneWidget);
    });
  });

  group('the payment sheet', () {
    final txn = Txn(
      id: 'txn:5',
      at: DateTime(2026, 11, 5, 19),
      title: 'Sample Mart',
      amountMinor: 124050,
      category: Category.shopping,
      account: 'Acme Bank ••2222',
      accountId: 'acct:acme:2222',
    );

    testWidgets('a statement row shows its narration; Not the same payment and Account type act on it', (t) async {
      activeStatements = fake;
      final detail = TxnDetail(
        messages: [
          LinkedMessage(sender: 'AX-ACMEBK', kind: MessageKind.sms, reader: TxnSource.ai, body: 'Sample SMS', messageId: 'sms:1'),
          LinkedMessage(
            sender: 'Statement',
            kind: MessageKind.statement,
            reader: TxnSource.parser,
            body: 'POS 512345XXXXXX1111 SAMPLE MART',
            at: DateTime(2026, 11, 5, 12),
            messageId: 'stmt:abc',
          ),
        ],
      );
      await show(t, Builder(builder: (context) => TextButton(onPressed: () => showTxnSheet(context, txn, details: _Details(detail)), child: const Text('open'))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('txn-statement-separate-stmt:abc')));
      await t.pumpAndSettle();
      expect(find.text('POS 512345XXXXXX1111 SAMPLE MART'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('txn-statement-separate-stmt:abc')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-statement-separate-confirm')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('separate stmt:abc'));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('txn-account-kind')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-account-kind')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('txn-account-kind-card')));
      await t.pumpAndSettle();
      expect(fake.calls, contains('kind acct:acme:2222 card'));
    });
  });

  test('statement-only payments stay out of nudges (owner answer 4)', () {
    final now = DateTime(2026, 11, 5, 20);
    Txn t({bool statementOnly = false}) => Txn(
      id: 'txn:1',
      at: DateTime(2026, 11, 5, 19),
      title: 'sample@okbank',
      payee: 'sample@okbank',
      amountMinor: 50000,
      category: Category.other,
      upi: true,
      statementOnly: statementOnly,
    );
    expect(unusualCandidate(t(), now), isTrue);
    expect(unusualCandidate(t(statementOnly: true), now), isFalse);
    expect(leftAsOther(t(statementOnly: true), const []), isFalse);
    expect(quickLabelable(t(statementOnly: true), null, const []), isFalse);
  });
}
