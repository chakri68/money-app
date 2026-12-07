import '../app/snapshot.dart';
import '../app/statements.dart';

/// Statement import in the preview (F4f): a synthetic file and a few
/// imports in each state, all in memory. No file is picked or read.
class SampleStatements extends StatementActions {
  SampleStatements({DateTime? now}) : _now = now ?? DateTime(2026, 12, 7, 10);

  final DateTime _now;

  static const _acme = StatementInstitution('acme', 'Acme Bank');
  static const _orbit = StatementInstitution('orbit', 'Orbit Card');

  static const _header = ['Date', 'Narration', 'Chq./Ref.No.', 'Value Dt', 'Withdrawal Amt.', 'Deposit Amt.', 'Closing Balance'];
  static const _rows = [
    ['01/11/26', 'UPI-SAMPLE KITCHEN-kitchen@okbank', '612345678901', '01/11/26', '648.00', '', '84,352.00'],
    ['02/11/26', 'NEFT CR-ACME CORP-SALARY NOV', '', '02/11/26', '', '1,20,000.00', '2,04,352.00'],
    ['03/11/26', 'ACH D- SAMPLE MUTUAL FUND', '', '03/11/26', '5,000.00', '', '1,99,352.00'],
    ['05/11/26', 'POS 512345XXXXXX1111 SAMPLE MART', '', '05/11/26', '1,240.50', '', '1,98,111.50'],
    ['07/11/26', 'ATM WDL SAMPLE CITY', '', '07/11/26', '2,000.00', '', '1,96,111.50'],
    ['09/11/26', 'UPI-SAMPLE TAXI-taxi@okbank', '', '09/11/26', '312.00', '', '1,95,799.50'],
  ];

  late var _imports = <StatementImportView>[
    StatementImportView(
      id: 4,
      account: 'Acme Bank ••2222',
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 11, 30),
      rows: 212,
      checked: true,
      state: StatementImportState.done,
      cursor: 212,
      matched: 180,
      added: 25,
      review: 7,
      coverage: 180 / 212,
      notOnStatement: [
        StatementMissingView(title: 'Sample Cafe', at: DateTime(2026, 11, 12, 13, 5), amountMinor: 18500),
        StatementMissingView(title: 'Acme Store', at: DateTime(2026, 11, 21, 19, 40), amountMinor: 64900),
      ],
    ),
    StatementImportView(
      id: 3,
      account: 'Orbit Card ••2391',
      from: DateTime(2026, 10, 14),
      to: DateTime(2026, 11, 13),
      rows: 41,
      checked: false,
      state: StatementImportState.done,
      cursor: 41,
      matched: 33,
      added: 0,
      review: 8,
      checksFailed: true,
      coverage: 33 / 41,
    ),
    StatementImportView(
      id: 2,
      account: 'Acme Bank ••2222',
      from: DateTime(2026, 9, 1),
      to: DateTime(2026, 9, 30),
      rows: 198,
      checked: true,
      state: StatementImportState.undone,
      cursor: 198,
    ),
  ];

  /// The preview's states for screenshots.
  void showRunning() {
    _imports = [
      StatementImportView(
        id: 5,
        account: 'Acme Bank ••2222',
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30),
        rows: 5000,
        checked: true,
        state: StatementImportState.deciding,
        cursor: 1200,
      ),
      ..._imports,
    ];
    notifyListeners();
  }

  void showFailed() {
    _imports = [
      StatementImportView(
        id: 6,
        account: 'Acme Bank ••2222',
        from: DateTime(2026, 8, 1),
        to: DateTime(2026, 8, 31),
        rows: 180,
        checked: true,
        state: StatementImportState.failed,
        cursor: 90,
      ),
      ..._imports,
    ];
    notifyListeners();
  }

  @override
  List<StatementImportView> get imports => List.unmodifiable(_imports);

  @override
  List<StatementInstitution> get institutions => const [_acme, _orbit, StatementInstitution('north', 'North Bank')];

  @override
  List<StatementAccount> get recentAccounts => const [
    StatementAccount(institution: _acme, last4: '2222', kind: StatementAccountKind.bank),
  ];

  @override
  DateTime? get trackFrom => DateTime(2026, 11, 15);

  @override
  List<StatementBalanceView> get balances => [
    StatementBalanceView(
      account: 'Acme Bank ••2222',
      day: DateTime(2026, 11, 30),
      balanceMinor: 8435200,
      inSinceMinor: 1200000,
      outSinceMinor: 540000,
    ),
    StatementBalanceView(
      account: 'Orbit Card ••2391',
      day: DateTime(2026, 11, 13),
      balanceMinor: 2318000,
      owed: true,
      checked: false,
    ),
  ];

  @override
  Future<void> refresh() async {
    var changed = false;
    _imports = [
      for (final i in _imports)
        if (i.state == StatementImportState.deciding && i.cursor < i.rows)
          () {
            changed = true;
            final next = i.cursor + 400 >= i.rows ? i.rows : i.cursor + 400;
            return StatementImportView(
              id: i.id,
              account: i.account,
              from: i.from,
              to: i.to,
              rows: i.rows,
              checked: i.checked,
              state: next >= i.rows ? StatementImportState.done : i.state,
              cursor: next,
              matched: next >= i.rows ? (i.rows * 0.8).round() : 0,
              added: next >= i.rows ? i.rows - (i.rows * 0.8).round() : 0,
            );
          }()
        else
          i,
    ];
    if (changed) notifyListeners();
  }

  @override
  Future<bool> pick() async => true;

  @override
  void discard() {}

  /// The sample file's draft with [roles].
  StatementDraft draft({
    List<StatementRole>? roles,
    bool owed = false,
    bool confirmed = false,
    bool needsConfirm = false,
    bool ambiguous = false,
    bool? dayFirst,
    List<String> sheets = const ['Statement'],
  }) {
    final r =
        roles ??
        const [
          StatementRole.date,
          StatementRole.narration,
          StatementRole.reference,
          StatementRole.valueDate,
          StatementRole.moneyOut,
          StatementRole.moneyIn,
          StatementRole.balance,
        ];
    final outCol = r.indexOf(StatementRole.moneyOut);
    final inCol = r.indexOf(StatementRole.moneyIn);
    final ok = r.contains(StatementRole.date) && outCol >= 0 && inCol >= 0;
    int paise(String s) {
      final v = double.tryParse(s.replaceAll(',', ''));
      return v == null ? 0 : (v * 100).round();
    }

    return StatementDraft(
      sheetNames: sheets,
      sheet: 0,
      lines: [
        const ['Acme Bank Ltd'],
        const ['Account No :', 'XXXXXXXX2222'],
        const [],
        _header,
        ..._rows,
      ],
      headerRow: 3,
      roles: r,
      owed: owed,
      dateOrderAmbiguous: ambiguous,
      dayFirst: dayFirst ?? true,
      dateOrderChosen: dayFirst != null,
      // The header names column 3 ("Value Dt") the value date.
      datedByValue: r.indexOf(StatementRole.date) == 3,
      directionNeedsConfirm: needsConfirm,
      directionConfirmed: confirmed,
      suggestedLast4: '2222',
      problem: ok ? null : 'Pick the date, money out and money in columns.',
      samples: ok
          ? [
              for (final row in _rows)
                () {
                  final p = row[3].split('/');
                  final out = row[outCol].isNotEmpty;
                  return StatementSampleRow(
                    day: dayFirst ?? true
                        ? DateTime(2000 + int.parse(p[2]), int.parse(p[1]), int.parse(p[0]))
                        : DateTime(2000 + int.parse(p[2]), int.parse(p[0]), int.parse(p[1])),
                    out: owed ? !out : out,
                    amountMinor: paise(out ? row[outCol] : row[inCol]),
                    details: row[1],
                  );
                }(),
            ]
          : const [],
    );
  }

  @override
  Future<StatementOpenResult> open({String? password, int? sheet, bool owed = false}) async =>
      StatementOpened(draft(owed: owed));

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
    final roles = [...draft.roles];
    if (column != null && role != null && column < roles.length) {
      // One column per role (as the device keeps it).
      if (role != StatementRole.ignore) {
        for (var i = 0; i < roles.length; i++) {
          if (roles[i] == role) roles[i] = StatementRole.ignore;
        }
      }
      roles[column] = role;
    }
    return this.draft(
      roles: roles,
      owed: owed ?? draft.owed,
      needsConfirm: draft.directionNeedsConfirm,
      // A changed convention or sign drops a confirmation.
      confirmed: owed == null && negativeIsOut == null && draft.directionConfirmed,
      ambiguous: draft.dateOrderAmbiguous,
      dayFirst: dayFirst ?? (draft.dateOrderChosen ? draft.dayFirst : null),
    );
  }

  @override
  Future<StatementDraft> confirmDirection(StatementDraft draft, StatementSampleRow sample) async =>
      this.draft(
        roles: draft.roles,
        owed: draft.owed,
        needsConfirm: true,
        confirmed: true,
        ambiguous: draft.dateOrderAmbiguous,
        dayFirst: draft.dateOrderChosen ? draft.dayFirst : null,
      );

  @override
  Future<StatementChecksView> check(StatementDraft draft, StatementAccount account) async =>
      StatementChecksView(rows: draft.samples.length, checked: true, continuity: 1);

  @override
  Future<StatementStageResult> stage(
    StatementDraft draft,
    StatementAccount account, {
    bool unchecked = false,
    bool anyway = false,
  }) async {
    _imports = [
      StatementImportView(
        id: 7,
        account: account.label,
        from: draft.samples.firstOrNull?.day,
        to: draft.samples.lastOrNull?.day,
        rows: draft.samples.length,
        checked: !unchecked,
        state: StatementImportState.deciding,
        checksFailed: unchecked,
      ),
      ..._imports,
    ];
    notifyListeners();
    return const StatementStaged(7);
  }

  @override
  Future<void> undo(int importId) async {
    _imports = [
      for (final i in _imports)
        i.id == importId
            ? StatementImportView(
                id: i.id,
                account: i.account,
                from: i.from,
                to: i.to,
                rows: i.rows,
                checked: i.checked,
                state: StatementImportState.undone,
                cursor: i.rows,
              )
            : i,
    ];
    notifyListeners();
  }

  @override
  Future<void> pause() async {}

  @override
  Future<int> addAll(int importId) async => _imports.where((i) => i.id == importId).firstOrNull?.review ?? 0;

  @override
  Future<({int moneyOut, int moneyIn})> addAllSummary(int importId) async {
    final n = _imports.where((i) => i.id == importId).firstOrNull?.review ?? 0;
    return (moneyOut: n - n ~/ 4, moneyIn: n ~/ 4);
  }

  @override
  Future<String?> countFrom(DateTime day) async => 'Counting from ${statementDay(day)}.';

  @override
  Future<void> separate(String messageId) async {}

  @override
  Future<void> sameAs(String messageId, String txnId, {bool remember = false, bool separate = false}) async {}

  @override
  Future<String?> rememberLabel(String messageId, String txnId) async => 'Card ••1111 is a card on account ••2222';

  @override
  Future<void> setAccountKind(String accountId, StatementAccountKind kind) async {}

  /// A statement time of the sample month.
  DateTime get now => _now;
}


/// Statement rows waiting on Review (`?review=statements`): one only on the
/// statement, one maybe recorded on the card (D6e), of the sample import 4,
/// and one of the unchecked import 3.
List<ReviewItem> sampleStatementReview(List<Txn> txns) {
  final card = txns.where((t) => !t.credit).firstOrNull;
  return [
    const ReviewItem(
      id: 'stmt:sample-1',
      kind: ReviewKind.check,
      title: 'Only on your statement',
      detail: 'ATM WDL SAMPLE CITY · 7 Nov. No message has this payment. Add it?',
      amountMinor: 200000,
      statementImportId: 4,
    ),
    const ReviewItem(
      id: 'stmt:sample-2',
      kind: ReviewKind.check,
      title: 'Only on your statement',
      detail: 'Sample Mutual Fund · 3 Nov. No message has this payment. Add it?',
      amountMinor: 500000,
      statementImportId: 4,
    ),
    ReviewItem(
      id: 'stmt:sample-3',
      kind: ReviewKind.check,
      title: 'Recorded on another account?',
      detail: 'Sample Mart · 5 Nov. A payment like this is recorded on another account at this bank, '
          'such as its debit card. Is it the same one?',
      amountMinor: card?.amountMinor ?? 124050,
      statementImportId: 4,
      otherAccount: true,
      candidates: [
        if (card != null)
          ReviewCandidate(txnId: card.id!, title: card.title, amountMinor: card.amountMinor, at: card.at, account: card.account),
      ],
    ),
    const ReviewItem(
      id: 'stmt:sample-4',
      kind: ReviewKind.check,
      title: 'Only on your statement',
      detail: 'ORBIT CARD FEE · 13 Nov. No message has this payment. Add it?',
      amountMinor: 59000,
      statementImportId: 3,
      statementUnchecked: true,
    ),
  ];
}
